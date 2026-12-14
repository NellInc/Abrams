#!/usr/bin/env python3
"""Developer ID-sign an assembled Abrams app. Does not submit to Apple.

Use a new build, preserving previous apps for rollback. Credentials and the
private signing key stay in Keychain. All nested native code is signed first.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
ROOT_FOR_IMPORT = Path(__file__).resolve().parents[2]
if str(ROOT_FOR_IMPORT) not in sys.path: sys.path.insert(0, str(ROOT_FOR_IMPORT))
from tools.standalone.build import verify
from tools.standalone.runtime import sha, write_json
from tools.source_guard import inside_source

MACH_O = {b'\xcf\xfa\xed\xfe', b'\xfe\xed\xfa\xcf', b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca'}
INSPECT_TIMEOUT = 30
CODESIGN_TIMEOUT = 120


def signing_targets(bundle):
    bundle = bundle.resolve()
    if bundle.suffix != '.app' or not (bundle/'Contents/Info.plist').is_file():
        raise ValueError('Expected an assembled .app bundle')
    native = set()
    containers = set()
    for path in bundle.rglob('*'):
        if path.is_symlink():
            if not path.resolve().is_relative_to(bundle):
                raise ValueError('External bundle symlink')
            continue
        if path.is_file():
            with path.open('rb') as stream:
                if stream.read(4) in MACH_O:
                    native.add(path)
        elif path.suffix in ('.framework', '.app'):
            containers.add(path)
    if not native:
        raise ValueError('Bundle contains no native code')
    # Re-seal frameworks/apps after their code and resources are signed. Never
    # use codesign --deep to sign: it cannot express this explicit ownership.
    return sorted(native, key=lambda p: (-len(p.parts), str(p))) + sorted(containers, key=lambda p: (-len(p.parts), str(p))) + [bundle]


def signature_details(path):
    result = subprocess.run(['codesign','--display','--verbose=4',str(path)],
                            check=True,capture_output=True,text=True,timeout=INSPECT_TIMEOUT)
    fields = result.stdout + result.stderr
    lines = fields.splitlines()
    authorities = [line.split('=',1)[1] for line in lines if line.startswith('Authority=')]
    team = next((line.split('=',1)[1] for line in lines if line.startswith('TeamIdentifier=')), None)
    timestamp = next((line.split('=',1)[1] for line in lines if line.startswith('Timestamp=')), None)
    hardened_runtime = any(
        'runtime' in (flag.strip() for flag in match.group(1).split(','))
        for line in lines if line.startswith('CodeDirectory ')
        for match in (re.search(r'\bflags=0x[0-9a-fA-F]+\(([^)]*)\)', line),) if match
    )
    return {'developer_id': any(a.startswith('Developer ID Application:') for a in authorities),
            'team_id':team, 'secure_timestamp':timestamp,
            'hardened_runtime':hardened_runtime, 'authorities':authorities}


def refresh_payload(bundle, before, team):
    resources = bundle/'Contents/Resources'
    manifest_path = resources/'RUNTIME.json'
    manifest = json.loads(manifest_path.read_text())
    core = resources/'kit/.runtime/pc-core/abrams-trace.dylib'
    receipt_path = core.with_suffix('.json')
    receipt = json.loads(receipt_path.read_text())
    # Signing changes Mach-O file bytes even though the executable text is
    # unchanged. The core loader pins the shipped bytes; the pre-signing
    # identity is recorded so the checkpoint store can key slots on code
    # identity rather than signed bytes. A repeat signing (e.g. a notarization
    # retry) must keep the first pre-signing identity, not the signed hash.
    receipt.setdefault('unsigned_trace_sha256', receipt['trace_sha256'])
    receipt['trace_sha256'] = sha(core)
    write_json(receipt_path, receipt)
    signed_kit_paths = {'.runtime/pc-core/abrams-trace.dylib', '.runtime/pc-core/abrams-trace.json'}
    for row in manifest['files']:
        if row['path'] in signed_kit_paths:
            path = resources/'kit'/row['path']
            row['sha256'] = sha(path)
            row['size'] = path.stat().st_size
    # A repeat signing keeps the first pre-signing identity, as the receipt does.
    unsigned_id = manifest.get('unsigned_build_id') or before['build_id']
    manifest['unsigned_build_id'] = unsigned_id
    manifest['build_id'] = hashlib.sha256(json.dumps({'unsigned_build_id':unsigned_id,
        'files':manifest['files'],'team':team},sort_keys=True).encode()).hexdigest()[:20]
    manifest['signing'] = {'developer_id':True,'team_id':team,'notarization':'pending'}
    write_json(manifest_path, manifest)
    return unsigned_id


def sign(bundle, identity, team):
    # signing_targets() yields resolved paths; compare like with like.
    bundle = bundle.resolve()
    before = verify(bundle)
    unsigned_id = before['build_id']
    targets = signing_targets(bundle)
    core = bundle/'Contents/Resources/kit/.runtime/pc-core/abrams-trace.dylib'
    original_text = subprocess.check_output(['otool','-s','__TEXT','__text',str(core)], timeout=INSPECT_TIMEOUT)
    for path in targets:
        if path == bundle:
            signed_text = subprocess.check_output(['otool','-s','__TEXT','__text',str(core)], timeout=INSPECT_TIMEOUT)
            if signed_text != original_text:
                raise ValueError('Core executable text changed during signing')
            unsigned_id = refresh_payload(bundle,before,team)
        subprocess.run(['codesign','--force','--sign',identity,'--options','runtime',
                        '--timestamp',str(path)],check=True,timeout=CODESIGN_TIMEOUT)
        details = signature_details(path)
        if not details['developer_id'] or details['team_id'] != team or not details['secure_timestamp'] or not details['hardened_runtime']:
            raise ValueError('Incomplete Developer ID signature: '+str(path))
    report = verify(bundle)
    report['signing'] = signature_details(bundle)
    report['notarization'] = 'pending, no submission made by this tool'
    report['signed_targets'] = len(targets)
    report['unsigned_build_id'] = unsigned_id
    report['core_executable_text_unchanged'] = True
    return report


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--app',type=Path,required=True)
    p.add_argument('--identity',required=True,help='Developer ID Application certificate name or SHA-1')
    p.add_argument('--team',required=True)
    p.add_argument('--report',type=Path,required=True)
    a = p.parse_args()
    if sys.platform != 'darwin':p.error('macOS signing tools are required')
    if inside_source(a.app):p.error('Keep the app outside original sources and pinned evidence')
    if a.report.is_symlink() or a.report.exists():p.error('Use a new report path')
    if inside_source(a.report.resolve()) or inside_source(a.report,a.app.resolve().parent,(a.app.resolve().name,)):p.error('Keep the report outside original sources and the sealed bundle')
    result = sign(a.app.resolve(),a.identity,a.team)
    a.report.parent.mkdir(parents=True,exist_ok=True)
    tmp = None
    try:
        fd, tmp_name = tempfile.mkstemp(dir=a.report.parent, prefix=f'.{a.report.name}.', suffix='.tmp')
        tmp = Path(tmp_name)
        with os.fdopen(fd, 'w', encoding='utf-8') as stream:
            stream.write(json.dumps(result, indent=2) + '\n')
            stream.flush()
            os.fsync(stream.fileno())
        try:
            os.link(tmp, a.report)
        except FileExistsError:
            p.error('Use a new report path')
    finally:
        if tmp is not None:
            tmp.unlink(missing_ok=True)
    print(json.dumps(result,indent=2))

if __name__ == '__main__':main()
