#!/usr/bin/env python3
"""Assemble a native Windows/Linux x86_64 portable app, without game originals.

Inputs are explicit, local and versioned. No downloads, runtime installers,
publication, overwrite, or source-game modifications are performed.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile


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


ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools import package_build
from tools.standalone.build import (APP_NAME, VERSION, REPOSITORY, clone_file, freeze, native_derivations,
                                    native_excluded, check_native_payload, verify_godot_notices)
from tools.standalone.runtime import CONTENT_SHA, ROM_SHA, is_link, sha
from tools.standalone.portable_launcher import verify
from tools.pc_reference_core import core_suffix


def payload(root):
    allow=json.loads((root/'tools/package/allowlist.json').read_text(encoding='utf-8'))
    if allow.get('schema') != 1:raise ValueError('Unsupported allowlist')
    source=set(allow['source'])
    names=allow['source']+allow['private']
    if len(names)!=len(set(names)):raise ValueError('Duplicate allowlist member')
    rows=[]
    empty_sha256=hashlib.sha256(b'').hexdigest()
    banned={CONTENT_SHA,ROM_SHA}|{r['sha256'] for r in json.loads((root/'tools/package/game-inputs.json').read_text(encoding='utf-8'))['files'] if r['sha256'] != empty_sha256}
    table=native_derivations(root)
    # Same boundary scan as the review kits; pinned originals are skipped below.
    guard=package_build.boundary_guard()
    dir_entries={}
    def exact_case(rel):
        parent=root
        for part in rel.parts:
            entries=dir_entries.get(parent)
            if entries is None:
                entries=set(os.listdir(parent)) if parent.is_dir() else set()
                dir_entries[parent]=entries
            if part not in entries: return False
            parent=parent/part
        return True
    for name in sorted(names):
        package_build.validate_name(name,'source' if name in source else 'private')
        # Raw Genesis extracts, reference captures and decoded PC data are
        # derived on the player's machine; original-free inputs omit them.
        if name.startswith('GAME/') or name=='.runtime/pc-core/abrams-ref.zip' or native_excluded(name,table):continue
        if name=='.runtime/pc-core/abrams-trace.dylib':name='.runtime/pc-core/abrams-trace'+core_suffix()
        relative=Path(name)
        path=root/relative
        if any(is_link(root.joinpath(*relative.parts[:i])) for i in range(1,len(relative.parts)+1)) or not path.is_file() or not exact_case(relative):
            raise ValueError('Missing regular portable payload: '+name)
        data=path.read_bytes()
        digest=hashlib.sha256(data).hexdigest()
        if data and digest in banned:raise ValueError('Original content found outside excluded input locations: '+name)
        guard(name,data,'portable')
        rows.append({'path':name,'sha256':digest,'size':path.stat().st_size,'mode':0o755 if name.endswith(('.sh','.command')) else 0o644})
    package_build.check_source_closure(root,[r['path'] for r in rows],include_assets=True)
    check_native_payload(rows,table)
    return rows


def inspect_core():
    manifest=json.loads((ROOT/'.runtime/pc-core/abrams-trace.json').read_text())
    path=ROOT/('.runtime/pc-core/abrams-trace'+core_suffix())
    if manifest.get('commit')!='73e03aa145e0549ed4d5a20f8e65532714da33f5' or sha(path)!=manifest.get('trace_sha256'):
        raise ValueError('Unpinned native trace core')
    # The source observers and native bytes are separate provenance checks.
    for field,name in [('trace_header_sha256','abrams_trace.h'),('ownership_header_sha256','abrams_vga_ownership.h'),
                       ('plate_ownership_header_sha256','abrams_plate_ownership.h'),
                       ('observer_checkpoint_header_sha256','abrams_observer_checkpoint.h'),
                       ('state_overlay_header_sha256','abrams_state_overlay.h')]:
        if sha(ROOT/'tools/pc_core'/name)!=manifest.get(field):raise ValueError('Trace observer changed: '+name)
    return manifest


def notices(output, godot, cache, core_source):
    directory=output/'notices';directory.mkdir()
    for name in ('LICENSE','NOTICE.md'):_cc_copyfile(ROOT/name,directory/name)
    _cc_copytree(ROOT/'LICENSES',directory/'LICENSES')
    _cc_copyfile(core_source/'LICENSE',directory/'DOSBox-Pure-LICENSE.txt')
    godot_notices=directory/'Godot.json'
    subprocess.run([str(godot),'--headless','--audio-driver','Dummy','--path',str(ROOT/'godot'),
                    '--script',str(ROOT/'tools/standalone/licenses.gd'),'--',str(godot_notices)],check=True)
    verify_godot_notices(godot_notices)
    # Captured by freeze() from the interpreter that produced the shipped runtime.
    _cc_copyfile(cache/'Python-runtime.json',directory/'Python-runtime.json')


def verify_bundle(output):
    result=verify(output)
    table=native_derivations(ROOT)
    empty_sha256=hashlib.sha256(b'').hexdigest()
    banned={CONTENT_SHA,ROM_SHA}|{r['sha256'] for r in json.loads((ROOT/'tools/package/game-inputs.json').read_text(encoding='utf-8'))['files'] if r['sha256'] != empty_sha256}
    banned|={row['sha256'] for row in table['derived']}
    manifest=json.loads((output/'RUNTIME.json').read_text(encoding='utf-8'))
    check_native_payload(manifest['files'],table)
    banned|={row['sha256'] for row in manifest.get('derived',[])}
    expected={'kit/' + r['path'] for r in manifest['files']} | {r['path'] for r in manifest['portable_files']} | {'RUNTIME.json'}
    actual=set()
    for path in output.rglob('*'):
        if is_link(path):raise ValueError('Portable bundle contains a symlink or junction: '+str(path))
        relative=path.relative_to(output).as_posix()
        if relative.startswith('kit/') and native_excluded(relative[4:],table):
            raise ValueError('Original-derived data embedded in portable app: '+relative)
        if path.is_file():
            actual.add(relative)
            if path.stat().st_size > 0 and sha(path) in banned:raise ValueError('Original content embedded in portable app')
    if actual != expected:
        extra=sorted(actual - expected)
        missing=sorted(expected - actual)
        raise ValueError('Unmanifested portable bundle files: '+', '.join((extra or missing)[:5]))
    return result


def build(output,godot,python,cache,core_source):
    if sys.platform not in ('win32','linux') or platform.machine().lower() not in ('x86_64','amd64'):
        raise ValueError('Run on native Windows or Linux x86_64')
    # Append rather than replace a suffix: dotted names such as 0.1.0-alpha.10 keep every part.
    archive=output.with_name(output.name+'.zip')
    if output.exists() or is_link(output):raise ValueError('Output must be a new directory')
    if archive.exists() or is_link(archive):raise ValueError('Archive already exists')
    if shutil.disk_usage(ROOT).free<2*1024**3:raise ValueError('At least 2 GiB free build space required')
    inspect_core()
    commit=subprocess.check_output(['git','-C',str(core_source),'rev-parse','HEAD'],text=True).strip()
    if commit != '73e03aa145e0549ed4d5a20f8e65532714da33f5':raise ValueError('Unpinned core source for notices')
    rows=payload(ROOT)
    frozen=freeze(cache,python,target=sys.platform)
    output.mkdir(parents=True)
    for row in rows:
        dest=output/'kit'/row['path'];dest.parent.mkdir(parents=True,exist_ok=True)
        clone_file(ROOT/row['path'],dest);dest.chmod(row['mode'])
        if sha(dest)!=row['sha256']:raise ValueError('Payload changed during assembly: '+row['path'])
    _cc_copytree(frozen,output/'runtime/AbramsRuntime',copy_function=clone_file)
    renderer=output/'renderer'/('AbramsRenderer.exe' if os.name=='nt' else 'AbramsRenderer')
    renderer.parent.mkdir();_cc_copyfile(godot,renderer);renderer.chmod(0o755)
    # Bundle the full Godot Windows executable, not its tiny console wrapper.
    notices(output,godot,cache,core_source)
    if os.name=='nt':
        icon=cache/'Abrams.ico'
        subprocess.run([str(python),'-c','from PIL import Image;import sys;Image.open(sys.argv[1]).save(sys.argv[2],format="ICO",sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])',str(ROOT/'branding/abrams-icon.png'),str(icon)],check=True)
        resource=cache/'launcher.rc';resource.write_text('1 ICON "'+icon.as_posix()+'"\n',encoding='utf-8')
        obj=cache/'launcher-icon.o'
        subprocess.run(['windres',str(resource),'-o',str(obj)],check=True)
        subprocess.run(['gcc','-Os','-municode','-mwindows','-static',str(ROOT/'tools/standalone/portable_launcher.c'),str(obj),'-o',str(output/(APP_NAME+'.exe'))],check=True)
        (output/(APP_NAME+'.cmd')).write_bytes(b'@echo off\r\n"%~dp0runtime\\AbramsRuntime\\AbramsRuntime.exe" --launcher %*\r\n')
    else:
        launcher=output/(APP_NAME+'.sh')
        launcher.write_text('#!/bin/sh\nset -eu\nHERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)\nexec "$HERE/runtime/AbramsRuntime/AbramsRuntime" --launcher "$@"\n',encoding='utf-8')
        launcher.chmod(0o755)
    runtime_files=[{'path':p.relative_to(output).as_posix(),'sha256':sha(p),'size':p.stat().st_size}
        for p in sorted(output.rglob('*')) if p.is_file() and not p.is_relative_to(output/'kit')]
    table=native_derivations(ROOT);derived=table['derived']
    identity=hashlib.sha256(json.dumps({'files':rows,'derived':derived,'runtime':runtime_files},sort_keys=True).encode()).hexdigest()[:20]
    manifest={'schema':1,'version':VERSION,'repository':REPOSITORY,'build_id':identity,'originals_included':False,
              'files':rows,'derived':derived,'portable_files':runtime_files,'platform':sys.platform+' x86_64',
              'release_ready':False,'minimum_os':'Windows 10' if os.name=='nt' else 'glibc 2.35 Linux',
              'godot_sha256':sha(godot),'runtime_entry_sha256':sha(ROOT/'tools/standalone/entry.py')}
    (output/'RUNTIME.json').write_text(json.dumps(manifest,indent=2)+'\n')
    verify_bundle(output)
    # ZIP member permissions preserve Linux launchability across extraction.
    with tempfile.TemporaryDirectory(prefix='.archive-stage-',dir=output.parent) as stage:
        tmp_zip=Path(shutil.make_archive(str(Path(stage)/output.name),'zip',root_dir=output.parent,base_dir=output.name))
        if archive.exists() or is_link(archive):
            raise ValueError('Archive already exists')
        tmp_zip.replace(archive)
    return {'bundle':str(output),'archive':str(archive),'build_id':identity,'originals_included':False,
            'integrity_verified':True,'native_runtime_acceptance':'requires platform smoke tests'}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--output',type=Path);p.add_argument('--godot',type=Path);p.add_argument('--python',type=Path)
    p.add_argument('--cache',type=Path,default=ROOT/'.runtime/portable-build-cache');p.add_argument('--verify',type=Path)
    p.add_argument('--core-source',type=Path,default=ROOT/'.runtime/dosbox-pure-source')
    a=p.parse_args()
    if a.verify:result=verify_bundle(a.verify.resolve())
    else:
        if not all((a.output,a.godot,a.python)):p.error('--output, --godot and --python required')
        from tools.source_guard import inside_source
        out=a.output.resolve()
        if any(inside_source(path) for path in (out,out.with_name(out.name+'.zip'),a.cache.resolve())): p.error('refusing to write inside original sources or pinned evidence')
        result=build(out,a.godot.resolve(),a.python.absolute(),a.cache.resolve(),a.core_source.resolve())
    print(json.dumps(result,indent=2))

if __name__=='__main__':main()
