#!/usr/bin/env python3
"""Offline installation of full-sentence PC bearing TTS after blinded wording QA.

Retains the five previously accepted takes. Each new master must match its own
batch script, receipt, caption and independent transcript. No game files or
mixed recordings are read. Nothing is installed until the whole set validates.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
try:
    from tools.generate_crew_voice import FALLBACK, PREFERRED, validate_wav, pronounce_headings
    from tools.install_pc_crew_voice import _repo_rel, check_take
    from tools.pc_crew_voice import BEARINGS
    from tools.pc_state_store import atomic_write
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from generate_crew_voice import FALLBACK, PREFERRED, validate_wav, pronounce_headings
    from install_pc_crew_voice import _repo_rel, check_take
    from pc_crew_voice import BEARINGS
    from pc_state_store import atomic_write

ROOT=Path(__file__).resolve().parents[1]


def _check_voice_metadata(name,voice,script):
    cue=script['cues'][name]
    role_name=cue['role']
    role=script['roles'][role_name]
    if voice.get('generator') not in (PREFERRED,FALLBACK):
        raise ValueError(f'unexpected generator for {name}')
    if voice.get('role')!=role_name or voice.get('voice')!=role['voice']:
        raise ValueError(f'voice casting differs for {name}')
    if voice.get('direction')!=role['style']+' '+cue['direction']:
        raise ValueError(f'voice direction differs for {name}')


def prepare(source,receipt_path=None):
    # Receipts ship in packages with repo-relative masters; refuse an outside batch before any WAV/QA work.
    if not Path(source).resolve().is_relative_to(ROOT.resolve()):
        raise ValueError(f'--source must be inside the repository (e.g. local-audio/...): {source}')
    script=json.loads(BEARINGS.read_text());voices={};payloads={}
    # A repair may supersede an installed take only when custody says that take is what is installed.
    receipt_path=receipt_path or ROOT/'godot/assets/audio/pc_bearing_provenance.json'
    installed=json.loads(receipt_path.read_text())['voices'] if receipt_path.exists() else {}
    repair_folder=source/'repairs'
    repairs={};repair_qa={};repair_numbers={}
    if repair_folder.exists():
        repair_manifest=json.loads((repair_folder/'manifest.json').read_text())
        repair_script=source/'repair-script.json'
        if repair_manifest['script_sha256']!=hashlib.sha256(repair_script.read_bytes()).hexdigest():
            raise ValueError('repair script changed')
        repair_data=json.loads(repair_script.read_text())
        if repair_data.get('roles')!=script['roles']:
            raise ValueError('repair script roles differ from runtime script')
        repairs=repair_manifest['voices']
        if repairs.keys()!=repair_data.get('cues',{}).keys():
            raise ValueError('repair manifest and script coverage differ')
        for rname in repairs:
            if repair_data['cues'][rname]!=script['cues'].get(rname):
                raise ValueError('repair and runtime script cue differ')
        repair_qa=json.loads((repair_folder/'qa-first/transcription-check.json').read_text())['results']
        repair_number_file=repair_folder/'qa-bearing-delivery/number-delivery-check.json'
        repair_numbers=json.loads(repair_number_file.read_text()) if repair_number_file.exists() else {}
        if repairs.keys()!=repair_qa.keys() or not repairs.keys()<=script['cues'].keys():
            raise ValueError('repair QA coverage differs')
    for batch in range(4):
        folder=source/f'batch-{batch}'
        generation=json.loads((folder/'manifest.json').read_text())
        script_path=source/f'script-{batch}.json'
        batch_script=json.loads(script_path.read_text())
        if generation['script_sha256']!=hashlib.sha256(script_path.read_bytes()).hexdigest():
            raise ValueError('generation batch script changed')
        if batch_script.get('roles')!=script['roles']:
            raise ValueError('batch script roles differ from runtime script')
        if generation['voices'].keys()!=batch_script['cues'].keys():
            raise ValueError('incomplete generation batch')
        qa=json.loads((folder/'qa-first/transcription-check.json').read_text())['results']
        number_file=folder/'qa-bearing-delivery/number-delivery-check.json'
        numbers=json.loads(number_file.read_text()) if number_file.exists() else {}
        if qa.keys()!=generation['voices'].keys():raise ValueError('incomplete wording QA')
        for name,voice in generation['voices'].items():
            if not re.fullmatch(r'pc_hit_[a-z_]+',name) or name in voices:
                raise ValueError('duplicate/unsafe bearing cue')
            if batch_script['cues'][name]!=script['cues'].get(name):
                raise ValueError('batch and runtime script differ')
            if (voice['text']!=script['cues'][name]['caption'] or
                    voice['performed_text']!=pronounce_headings(script['cues'][name]['text'])):
                raise ValueError('generated words differ from runtime caption')
            master_folder=folder
            original_hash=voice['sha256']
            transcript=qa[name]
            delivery=numbers.get(name)
            if name in repairs:
                voice=repairs[name]
                master_folder=repair_folder
                transcript=repair_qa[name]
                delivery=repair_numbers.get(name)
                if (voice['text']!=script['cues'][name]['caption'] or
                        voice['performed_text']!=pronounce_headings(script['cues'][name]['text'])):
                    raise ValueError('repair words differ from runtime caption')
            _check_voice_metadata(name,voice,script)
            raw=(master_folder/f'voice_{name}.wav').read_bytes()
            if any(voice[k]!=v for k,v in validate_wav(raw).items()):
                raise ValueError('WAV differs from generation receipt')
            check_take(voice,transcript,delivery)
            path=ROOT/'godot/assets/audio'/f'voice_{name}.wav'
            previous_take_sha256=None
            if path.exists():
                current=path.read_bytes()
                current_sha=hashlib.sha256(current).hexdigest()
                if current!=raw:
                    if name not in repairs or (installed.get(name) or {}).get('sha256')!=current_sha:
                        raise ValueError('refusing to replace different installed voice')
                    previous_take_sha256=current_sha
                elif name in repairs:
                    previous_take_sha256=(installed.get(name) or {}).get('previous_take_sha256') or original_hash
            elif name in repairs:
                previous_take_sha256=original_hash
            voices[name]=voice|{'source_master':_repo_rel(master_folder/f'voice_{name}.wav'),
                'processing':'Unmodified generated dry master','transcript_qa':transcript,
                'previous_take_sha256':previous_take_sha256,
                'number_delivery_qa':delivery}
            payloads[path]=raw
    if voices.keys()!=script['cues'].keys():raise ValueError('bearing bank coverage differs')
    return payloads,{'provider':'Google Gemini','script_sha256':hashlib.sha256(BEARINGS.read_bytes()).hexdigest(),
        'scope':'355 added full-sentence bearings; existing five retained; automated wording QA, human mix acceptance open',
        'voices':voices}


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=Path,required=True)
    p.add_argument('--dry-run',action='store_true');args=p.parse_args()
    if not args.source.resolve().is_relative_to(ROOT.resolve()):
        p.error(f'--source must be inside the repository (e.g. local-audio/...): {args.source}')
    payloads,receipt=prepare(args.source)
    provenance=ROOT/'godot/assets/audio/pc_bearing_provenance.json'
    # prepare() admits a differing installed take only as a custody-checked repair.
    added=[path for path in payloads if not path.exists()]
    replaced=[path for path,raw in payloads.items() if path.exists() and path.read_bytes()!=raw]
    if not args.dry_run:
        for path in (*payloads,provenance):
            if path.is_symlink():
                raise ValueError(f'refusing to write through symbolic link: {path}')
        for path in added+replaced:atomic_write(path,payloads[path])
        atomic_write(provenance,(json.dumps(receipt,indent=2)+'\n').encode('utf-8'))
    print(f'PC_BEARINGS: {len(payloads)} fully verified takes; {len(added)} new, {len(replaced)} repaired, '
          f'{len(payloads)-len(added)-len(replaced)} unchanged'+(' (dry run, nothing written)' if args.dry_run else ''))


if __name__=='__main__':main()
