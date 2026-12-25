#!/usr/bin/env python3
"""Produce a local Godot Web Play export plus authored-asset pack."""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess
import sys
import re
import tempfile
import fnmatch
import json
_HERE = str(Path(__file__).resolve().parent)
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)
from build_remaster_assets import (GODOT_FILES, GODOT_RECEIPT, generated_lock, guard_output, output_identity,
                                   install_outputs, stage_assets, fingerprint)


# --- clone-first copies: APFS clones on macOS, plain shutil elsewhere (rule: "Reference inputs; clone, never copy") ---
import shutil as _cc_shutil


def _cc_build():
    import ctypes
    import os
    import sys

    names = ('copyfile', 'copy', 'copy2', 'copytree')
    orig = {n: getattr(_cc_shutil, n) for n in names}
    clonefile = None
    if sys.platform == 'darwin':
        try:
            clonefile = ctypes.CDLL(None, use_errno=True).clonefile
            clonefile.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint32)
            clonefile.restype = ctypes.c_int
        except (OSError, AttributeError):
            clonefile = None
    umask = os.umask(0)
    os.umask(umask)

    def clone(name, src, dst, follow):
        # Clone only when shutil is unpatched, src is a regular file and dst does not exist yet; else plain shutil.
        if clonefile is None or any(getattr(_cc_shutil, n) is not orig[n] for n in names):
            return False  # a test has patched shutil: let the patched function handle it
        if os.path.lexists(dst) or not (os.path.isfile(src) and (follow or not os.path.islink(src))):
            return False
        if clonefile(os.fsencode(src), os.fsencode(dst), 0 if follow else 1) != 0:
            return False
        os.chflags(dst, 0, follow_symlinks=False)  # clones inherit the source's flags (e.g. uchg)
        if name == 'copy2':
            _cc_shutil.copystat(src, dst, follow_symlinks=follow)
            os.chflags(dst, 0, follow_symlinks=False)  # copystat copies st_flags back on macOS
        else:
            if name == 'copy':
                _cc_shutil.copymode(src, dst, follow_symlinks=follow)
            else:
                os.chmod(dst, 0o666 & ~umask)
            os.utime(dst, None)
        return True

    def copyfile(src, dst, *, follow_symlinks=True):
        if clone('copyfile', src, dst, follow_symlinks):
            return dst
        return getattr(_cc_shutil, 'copyfile')(src, dst, follow_symlinks=follow_symlinks)

    def make(name):
        def copier(src, dst, *, follow_symlinks=True):
            target = os.path.join(dst, os.path.basename(src)) if os.path.isdir(dst) else dst
            if clone(name, src, target, follow_symlinks):
                return target
            return getattr(_cc_shutil, name)(src, dst, follow_symlinks=follow_symlinks)
        return copier

    copy, copy2 = make('copy'), make('copy2')
    mapped = {orig['copy2']: copy2, orig['copy']: copy, orig['copyfile']: copyfile}

    def copytree(src, dst, *args, **kwargs):
        patched = any(getattr(_cc_shutil, n) is not orig[n] for n in names)
        if len(args) < 3 and not patched:  # copy_function not passed positionally; shutil not patched by a test
            fn = kwargs.get('copy_function', orig['copy2'])
            kwargs['copy_function'] = mapped.get(fn, fn)
        return getattr(_cc_shutil, 'copytree')(src, dst, *args, **kwargs)

    return copyfile, copy, copy2, copytree


_cc_copyfile, _cc_copy, _cc_copy2, _cc_copytree = _cc_build()
# --- end clone-first copies ---


ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / '.runtime/Godot.app/Contents/MacOS/Godot'
ENGINE = '4.8.stable'  # the templates are in the folder named after it
WEB = ROOT / 'web-prototype/.generated/godot'
PRESENTATION_DIRS = ('scripts', 'assets', 'data', 'scenes')
IGNORED_INPUTS = ('.DS_Store', '__pycache__', '*.pyc')


def patch_audio_shutdown(text: str) -> str:
    """Keep Godot 4.8 audio alive until pending worklets finish teardown.

    Normal mixing/startup and licence notices remain byte-exact. The pinned
    export must match both reviewed functions; template drift fails closed.
    Working if: pending/rejected/absent worklet cleanup settles, the context
    closes last, and the real browser emits its normal exit callback.
    """
    replacements = [
        (
            'close_async:function(resolve,reject){const ctx=GodotAudio.ctx;GodotAudio.ctx=null;if(!ctx){resolve();return}if(GodotAudio.sample_driver){GodotAudio.sample_driver.clear();GodotAudio.sample_driver=null}if(GodotAudio.interval){clearInterval(GodotAudio.interval);GodotAudio.interval=0}if(GodotAudio.input){GodotAudio.input.disconnect();GodotAudio.input=null}let closed=Promise.resolve();if(GodotAudio.driver){closed=GodotAudio.driver.close()}closed.then(function(){return ctx.close()}).then(function(){ctx.onstatechange=null;resolve()}).catch(function(e){ctx.onstatechange=null;GodotRuntime.error("Error closing AudioContext",e);resolve()})}',
            'close_async:function(resolve,reject){if(GodotAudio._closing){GodotAudio._closing.then(resolve,resolve);return}const ctx=GodotAudio.ctx;if(!ctx){resolve();return}if(GodotAudio.sample_driver){try{GodotAudio.sample_driver.clear()}catch(e){GodotRuntime.error("Error clearing the sample player",e)}GodotAudio.sample_driver=null}if(GodotAudio.interval){clearInterval(GodotAudio.interval);GodotAudio.interval=0}if(GodotAudio.input){try{GodotAudio.input.disconnect()}catch(e){GodotRuntime.error("Error disconnecting the audio input",e)}GodotAudio.input=null}let done;GodotAudio._closing=new Promise(function(r){done=r});function finish(){ctx.onstatechange=null;if(GodotAudio.ctx===ctx){GodotAudio.ctx=null}GodotAudio._closing=null;done();resolve()}const closed=Promise.resolve().then(function(){if(GodotAudio.driver){return GodotAudio.driver.close()}});closed.catch(function(e){GodotRuntime.error("Error closing audio driver",e)}).then(function(){return ctx.close()}).then(finish).catch(function(e){GodotRuntime.error("Error closing AudioContext",e);finish()})}',
        ),
        (
            'start:function(in_buf,out_buf,state){GodotAudioWorklet.promise.then(function(){const node=GodotAudioWorklet.worklet;node.connect(GodotAudio.ctx.destination);node.port.postMessage({cmd:"start",data:[state,in_buf,out_buf]});node.port.onmessage=function(event){GodotRuntime.error(event.data)}})}',
            'start:function(in_buf,out_buf,state){if(!GodotAudioWorklet.promise){return}GodotAudioWorklet.promise.then(function(){const node=GodotAudioWorklet.worklet;if(!node||!GodotAudio.ctx){return}node.connect(GodotAudio.ctx.destination);node.port.postMessage({cmd:"start",data:[state,in_buf,out_buf]});node.port.onmessage=function(event){GodotRuntime.error(event.data)}}).catch(function(err){GodotRuntime.error(err)})}',
        ),
        (
            'GodotAudioWorklet.ring_buffer=new RingBuffer;GodotAudioWorklet.promise.then(function(){const node=GodotAudioWorklet.worklet;const buffer=GodotRuntime.heapSlice(HEAPF32,p_out_buf,p_out_size);node.connect(GodotAudio.ctx.destination);node.port.postMessage({cmd:"start_nothreads",data:[buffer,p_in_size]});node.port.onmessage=function(event){if(!GodotAudioWorklet.worklet){return}if(event.data["cmd"]==="read"){const read=event.data["data"];GodotAudioWorklet.ring_buffer.consumed(read,GodotAudioWorklet.worklet.port)}else if(event.data["cmd"]==="input"){const buf=event.data["data"];if(buf.length>p_in_size){GodotRuntime.error("Input chunk is too big");return}GodotAudioWorklet.ring_buffer.receive(buf)}else{GodotRuntime.error(event.data)}}})}',
            'GodotAudioWorklet.ring_buffer=new RingBuffer;if(!GodotAudioWorklet.promise){return}GodotAudioWorklet.promise.then(function(){const node=GodotAudioWorklet.worklet;if(!node||!GodotAudio.ctx){return}const buffer=GodotRuntime.heapSlice(HEAPF32,p_out_buf,p_out_size);node.connect(GodotAudio.ctx.destination);node.port.postMessage({cmd:"start_nothreads",data:[buffer,p_in_size]});node.port.onmessage=function(event){if(!GodotAudioWorklet.worklet){return}if(event.data["cmd"]==="read"){const read=event.data["data"];GodotAudioWorklet.ring_buffer.consumed(read,GodotAudioWorklet.worklet.port)}else if(event.data["cmd"]==="input"){const buf=event.data["data"];if(buf.length>p_in_size){GodotRuntime.error("Input chunk is too big");return}GodotAudioWorklet.ring_buffer.receive(buf)}else{GodotRuntime.error(event.data)}}}).catch(function(err){GodotRuntime.error(err)})}',
        ),
        (
            'close:function(){return new Promise(function(resolve,reject){if(GodotAudioWorklet.promise===null){return}const p=GodotAudioWorklet.promise;p.then(function(){GodotAudioWorklet.worklet.port.postMessage({cmd:"stop",data:null});GodotAudioWorklet.worklet.disconnect();GodotAudioWorklet.worklet.port.onmessage=null;GodotAudioWorklet.worklet=null;GodotAudioWorklet.promise=null;resolve()}).catch(function(err){GodotRuntime.error(err)})})}',
            'close:function(){return new Promise(function(resolve,reject){const p=GodotAudioWorklet.promise;function finish(){const node=GodotAudioWorklet.worklet;if(node){node.port.onmessage=null;try{node.port.postMessage({cmd:"stop",data:null})}catch(e){GodotRuntime.error(e)}try{node.disconnect()}catch(e){GodotRuntime.error(e)}}GodotAudioWorklet.worklet=null;GodotAudioWorklet.promise=null;GodotAudioWorklet.ring_buffer=null;resolve()}if(p===null){finish();return}p.then(finish,function(err){GodotRuntime.error(err);finish()})})}',
        ),
    ]
    for original, replacement in replacements:
        if text.count(original) != 1:
            raise ValueError('Godot audio loader changed; review the shutdown patch')
        text = text.replace(original, replacement)
    return text


def presentation_snapshot(source):
    """Selected root identities at a checkpoint, not an atomic editor lock."""
    if source.is_symlink() or not source.is_dir():
        raise SystemExit('Missing or linked presentation source directory')
    paths = [source / 'project.godot', source / 'export_presets.cfg']
    for name in PRESENTATION_DIRS:
        directory = source / name
        if directory.is_symlink() or not directory.is_dir():
            raise SystemExit(f'Missing or linked presentation directory: {name}')
        for path in sorted(directory.rglob('*')):
            relative = path.relative_to(source)
            if any(fnmatch.fnmatchcase(part, pattern) for part in relative.parts for pattern in IGNORED_INPUTS):
                continue
            if path.is_symlink(): raise SystemExit(f'Linked presentation input: {relative}')
            if path.is_file(): paths.append(path)
    return {path.relative_to(source).as_posix(): list(fingerprint(path)) for path in paths}


def verify_presentation(source, expected):
    if presentation_snapshot(source) != expected:
        raise SystemExit('Presentation source changed during building; previous build retained')


def export_identity(snapshot, web):
    """Bind the six exported files to content, independent of local inode and mtime."""
    sources = {name: identity[-1] for name, identity in snapshot.items()}
    return {
        'schema': 1,
        'builder_sha256': fingerprint(Path(__file__))[-1],
        'sources_sha256': hashlib.sha256(json.dumps(sources, sort_keys=True).encode()).hexdigest(),
        'outputs': {name: fingerprint(web / name)[-1] for name in GODOT_FILES},
    }


def stage_export(stage, web):
    for target in (stage, web, stage.parent / 'export-sources.json', stage.parent / 'export.log'):
        guard_output(target, ROOT)
        if target.is_symlink() or target.exists():
            raise SystemExit('Export staging requires fresh private paths')
    web.mkdir(parents=True)
    stage.mkdir()
    # Export from a clean presentation project. The desktop checkout contains
    # original-PC diagnostic snapshots under godot/artifacts; those must never
    # be copied into a browser pack, even as incidental all_resources inputs.
    source = ROOT / 'godot'
    snapshot = presentation_snapshot(source)
    # Verify the raw copied namespace before applying Web-only transforms.
    for name in ('project.godot', 'export_presets.cfg'):
        _cc_copy2(source / name, stage / name)
    for name in PRESENTATION_DIRS:
        _cc_copytree(source / name, stage / name,
                        ignore=shutil.ignore_patterns(*IGNORED_INPUTS))
    copied = presentation_snapshot(stage)
    if set(copied) != set(snapshot) or any(copied[name][-1] != snapshot[name][-1] for name in snapshot):
        raise SystemExit('Staged presentation differs from its source snapshot')
    verify_presentation(source, snapshot)
    (stage.parent / 'export-sources.json').write_text(json.dumps({'schema': 1, 'files': snapshot}, indent=2) + '\n')
    project = (stage / 'project.godot').read_text()
    main_scene = 'run/main_scene="res://scenes/main.tscn"'
    if project.count(main_scene) != 1:
        raise SystemExit('Desktop development main scene changed; review the Web entry point')
    # Exported Web templates start the project MainLoop, not an editor-style
    # `-s` script. Register Play as that loop in staging so the unrelated
    # development range can never become the browser game.
    (stage / 'project.godot').write_text(project.replace(
        main_scene, 'run/main_scene="res://scenes/web_entry.tscn"\n'
                    'run/main_loop_type="AbramsWebPlayLoop"'))
    viewer = stage / 'scripts/pc_bridge_viewer.gd'
    viewer.write_text('class_name AbramsWebPlayLoop\n' + viewer.read_text())
    # The Web template insists on a main-scene resource even with a custom
    # MainLoop. This inert scene is never the development range.
    (stage / 'scenes/web_entry.tscn').write_text(
        '[gd_scene format=3]\n\n[node name="WebEntry" type="Node"]\n')
    preset = (stage / 'export_presets.cfg').read_text()
    preset = preset.replace('../.runtime/godot-web-templates-4.8/',
                            str(ROOT / '.runtime/godot-web-templates-4.8') + '/')
    (stage / 'export_presets.cfg').write_text(preset)
    raw_timeout = os.environ.get('ABRAMS_EXPORT_TIMEOUT', '').strip()
    try:
        export_timeout = int(raw_timeout) if raw_timeout else 300
    except ValueError:
        raise SystemExit('ABRAMS_EXPORT_TIMEOUT must be a positive integer') from None
    if export_timeout <= 0:
        raise SystemExit('ABRAMS_EXPORT_TIMEOUT must be a positive integer')
    result = subprocess.run([str(GODOT), '--headless', '--audio-driver', 'Dummy', '--path', str(stage),
                             '--export-release', 'Abrams Web local', str(web / 'index.html')],
                            capture_output=True, text=True, cwd=ROOT, timeout=export_timeout)
    log = result.stdout + '\n' + result.stderr
    (stage.parent / 'export.log').write_text(log)
    if result.returncode or re.search(r'\b(?:SCRIPT ERROR|Parse Error|SHADER ERROR|ERROR:)', log, re.I):
        raise SystemExit(f'Godot Web export failed (exit {result.returncode}):\n{log}')
    if f'Godot Engine v{ENGINE}.' not in log:
        raise SystemExit(f'The Web templates need the Godot {ENGINE} editor; .runtime/Godot.app is another version')
    verify_presentation(source, snapshot)
    for name in GODOT_FILES:
        path = web / name
        if path.is_symlink() or not path.is_file() or path.stat().st_size == 0:
            raise SystemExit(f'Incomplete Godot Web export: {name}')
    # Generated HTML/PWA files are never installed. Only the reviewed wrapper
    # may launch the original-game Play loop.
    loader = web / 'index.js'
    loader.write_text(patch_audio_shutdown(loader.read_text()))
    return {'godot/' + name: web / name for name in GODOT_FILES}


def main():
    if not GODOT.is_file():
        raise SystemExit(f'Pinned local Godot {ENGINE} editor is missing')
    generated = WEB.parent
    guard_output(ROOT / '.runtime', ROOT)
    recipe = fingerprint(Path(__file__))[-1]
    with generated_lock(generated):
        expected = output_identity(generated, include_godot=True)
        # Unique task-owned staging, never delete another invocation's project.
        with tempfile.TemporaryDirectory(prefix='abrams-web-', dir=ROOT / '.runtime') as temporary:
            workspace = Path(temporary)
            inputs = stage_export(workspace / 'project', workspace / 'export')
            inputs.update(stage_assets(workspace / 'assets'))
            # The original baseline is carried through asset staging; never
            # recapture newer source and call it the candidate's source state.
            receipt = json.loads((workspace / 'export-sources.json').read_text())
            if receipt.get('schema') != 1 or not isinstance(receipt.get('files'), dict):
                raise SystemExit('Missing verified presentation source receipt')
            verify_presentation(ROOT / 'godot', receipt['files'])
            identity = export_identity(receipt['files'], workspace / 'export')
            if identity['builder_sha256'] != recipe:
                raise SystemExit('Web export recipe changed during building; previous build retained')
            record = workspace / GODOT_RECEIPT
            record.write_text(json.dumps(identity, indent=2) + '\n')
            inputs['godot/' + GODOT_RECEIPT] = record
            install_outputs(inputs, generated, expected, include_godot=True)
    print('Local Web Play export ready under ignored web-prototype/.generated/')


if __name__ == '__main__':
    main()
