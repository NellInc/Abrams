#!/usr/bin/env python3
"""Compare a bounded original damage or smoke-warning route with its baseline.

This fixture stops at first SIM exit. Its RAM-only snapshot does not establish
matching disk-dependent debrief outcomes or whole-game dialogue coverage.
"""
import argparse
import hashlib
import json
from pathlib import Path
try:
    from tools.verify_pc_audio_trace import CORE_MANIFEST, ROOT, check_core_pins, inside_source, load_manifest, recorded
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from verify_pc_audio_trace import CORE_MANIFEST, ROOT, check_core_pins, inside_source, load_manifest, recorded


def verify(trace,baseline,manifest=None):
    # Every profile is parity evidence only for a trace run against the distinct pinned baseline core.
    # Dialogue traces captured before capture_pc_dialogue recorded the trace header carry none.
    pins=check_core_pins(trace,baseline,load_manifest() if manifest is None else manifest,require_header=False)
    result=(verify_warnings if trace.get('profile')=='smoke-warnings' else
            verify_radio if trace.get('profile')=='radio-retrieval' else verify_damage)(trace,baseline)
    result['checks'].update(pins)
    return result


def verify_damage(trace,baseline):
    first={}
    for change in trace['changes']:
        for message in change['messages']:
            first.setdefault(message['id'],(change['frame_index'],message))
    barks=[e for e in trace['audio_events'] if e['kind']=='crew_visible']
    expected_ids=list(range(1,15))+[16,17]
    by_id={e['message_id']:e for e in barks}
    proof=all(e['message_id'] in first and
        first[e['message_id']][0]==e['frame_index'] and
        first[e['message_id']][1]['text']==e['text'] and
        first[e['message_id']][1]['parts']==e['parts'] and
        first[e['message_id']][1]['assignment_ip']==e['ip'] for e in barks)
    epochs=trace['message_epochs'];assignments=epochs[0]['assignments'] if epochs else []
    checks={
        'same_snapshot':trace['state_sha256']==baseline['state_sha256'],
        'same_baseline_core':trace['state_core_sha256']==baseline['core_sha256'],
        'all_8576_inputs_RAM_video_and_queued_states_equal':len(trace['frames'])==8576 and trace['frames']==baseline['frames'],
        'same_final_state_and_program':trace['final_state']==baseline['final_state'] and trace['final_program']==baseline['final_program'],
        'one_SIM_message_epoch':len(epochs)==1,
        'all_17_original_assignments_observed':len(assignments)==17 and [m['id'] for m in assignments]==list(range(1,18)),
        '16_complete_visible_assignments':sorted(first)==expected_ids,
        'exactly_one_bark_per_visible_assignment':[e['message_id'] for e in barks]==expected_ids,
        '14_distinct_observed_voice_assets':len({e['voice'] for e in barks})==14,
        'each_bark_at_first_complete_pixel_verified_display':proof,
        'same_041_bearing_three_distinct_occurrences':all(by_id.get(i,{}).get('text')=="We've been hit! Bearing 041" for i in (2,3,4)),
        'unseen_COAX_destroyed_stays_silent':len(assignments)>14 and bool(assignments[14]['parts']) and assignments[14]['parts'][-1]['text']==' destroyed' and 15 not in first and 15 not in by_id,
        'voice_only_original_gate_and_portrait':all(e['sample'] is None and e['speaker']==3 and e['enabled'] for e in barks),
        'radio_unobserved_and_unsounded':bool(epochs) and epochs[0]['counts'].get('radio',0)==0 and not any('radio' in e['voice'] and e['text']!='Radio Equipment damaged' for e in barks),
    }
    return {'checks':checks,'visible_barks':barks,'text_epochs':trace['text_epochs'],
            'scope':__doc__}


def verify_warnings(trace,baseline):
    first={}
    for change in trace['changes']:
        for message in change['messages']:
            first.setdefault(message['id'],(change['frame_index'],message))
    barks=[e for e in trace['audio_events'] if e['kind']=='crew_visible']
    expected=[(631,1,True),(759,2,False),(944,3,True)]
    steps=json.loads((Path(__file__).resolve().parents[1]/'godot/tests/fixtures/pc_warning_steps.json').read_text())
    keys=[held for count,held in steps for _ in range(count)]
    epochs=trace['message_epochs']
    proof=all(e['message_id'] in first and
        first[e['message_id']][0]==e['frame_index'] and
        all(first[e['message_id']][1][a]==e[b] for a,b in
            [('text','text'),('parts','parts'),('assignment_ip','ip'),('speaker','speaker')]) for e in barks)
    checks={
        'same_warning_profile':baseline.get('profile')=='smoke-warnings',
        'same_snapshot':trace['state_sha256']==baseline['state_sha256'],
        'same_baseline_core':trace['state_core_sha256']==baseline['core_sha256'],
        'all_1060_inputs_RAM_video_and_queued_states_equal':len(trace['frames'])==1060 and trace['frames']==baseline['frames'],
        'committed_station_reload_smoke_and_mute_inputs':[f['keys'] for f in trace['frames']]==keys,
        'same_final_state_and_SIM_program':trace['final_state']==baseline['final_state'] and trace['final_program']==baseline['final_program'] and (trace['final_program'] or {}).get('name')=='SIM',
        'three_original_assignments_one_epoch':len(epochs)==1 and [m['id'] for m in epochs[0]['assignments']]==[1,2,3],
        'three_complete_visible_messages':sorted(first)==[1,2,3],
        'exact_first_visible_frame_identity_and_sound_gate':[(e['frame_index'],e['message_id'],e['enabled']) for e in barks]==expected,
        'each_bark_at_first_complete_pixel_verified_display':proof,
        'exact_original_smoke_warning_and_source':all(e['sample'] is None and e['speaker']==1 and e['voice']=='pc_no_smoke_mortars' and e['text']=='No smoke mortars left' and e['ip']==0x3d8e and [p['source_pointer'] for p in e['parts']]==[0xf94] for e in barks),
    }
    return {'checks':checks,'visible_barks':barks,'text_epochs':trace['text_epochs'],
        'scope':'All 1060 original inputs and paired RAM/video/queued records compared. Smoke exhaustion, F5 mute, F5 restore and fresh warning only. Native player starts, rendered pixels, other warnings and whole-game outcomes require separate evidence.'}


def verify_radio(trace,baseline):
    first={}
    for change in trace['changes']:
        for message in change['messages']:
            first.setdefault(message['id'],(change['frame_index'],message))
    barks=[e for e in trace['audio_events'] if e['kind']=='radio_visible']
    alerts=[e for e in trace['audio_events'] if e.get('sample')=='radio']
    steps=json.loads((Path(__file__).resolve().parents[1]/'godot/tests/fixtures/pc_radio_steps.json').read_text())
    keys=[held for count,held in steps for _ in range(count)]
    epochs=trace['message_epochs'];assignments=epochs[0]['assignments'] if epochs else []
    radio=[m for m in assignments if m['channel']=='radio']
    expected_text='M1, object airborne your sector!'
    proof=all(e['message_id'] in first and first[e['message_id']][0]==e['frame_index'] and
        first[e['message_id']][1]['channel']=='radio' and
        all(first[e['message_id']][1][a]==e[b] for a,b in
            [('text','text'),('parts','parts'),('assignment_ip','ip'),('speaker','speaker')]) for e in barks)
    checks={
        'same_radio_profile':baseline.get('profile')=='radio-retrieval',
        'same_snapshot':trace['state_sha256']==baseline['state_sha256'],
        'same_baseline_core':trace['state_core_sha256']==baseline['core_sha256'],
        'all_3716_inputs_RAM_video_and_queued_states_equal':len(trace['frames'])==3716 and trace['frames']==baseline['frames'],
        'committed_driving_station_retrieval_and_mute_inputs':[f['keys'] for f in trace['frames']]==keys,
        'same_final_state_and_SIM_program':trace['final_state']==baseline['final_state'] and trace['final_program']==baseline['final_program'] and (trace['final_program'] or {}).get('name')=='SIM',
        'one_queue_three_retrievals_one_SIM_epoch':len(epochs)==1 and [(m['id'],m['ip']) for m in radio]==[(3,0x3c90),(4,0x3f73),(5,0x3f73),(6,0x3f73)] and all(m['speaker'] is None and m['parts']==[{'pointer':48334,'text':expected_text}] for m in radio),
        'unopened_queue_never_disclosed_or_spoken':3 not in first and all(e['message_id']!=3 for e in barks),
        'one_source_notification_without_speech':len(alerts)==1 and all(alerts[0].get(k)==v for k,v in {'frame_index':2614,'ip':0x9107,'return_ip':0x3c97,'value':11,'voice':None,'enabled':True}.items()),
        'three_complete_radio_displays':sorted(i for i,(_,m) in first.items() if m['channel']=='radio')==[4,5,6],
        'exact_first_visible_frame_identity_and_sound_gate':[(e['frame_index'],e['message_id'],e['enabled']) for e in barks]==[(2868,4,True),(3145,5,False),(3482,6,True)],
        'each_bark_at_first_complete_pixel_verified_display':proof,
        'exact_original_radio_caption_pointer_and_source':all(e['sample'] is None and e['speaker'] is None and e['voice']=='pc_radio_airborne' and e['text']==expected_text and e['ip']==0x3f73 and [p['source_pointer'] for p in e['parts']]==[48334] for e in barks),
    }
    return {'checks':checks,'visible_barks':barks,'alerts':alerts,'text_epochs':trace['text_epochs'],
        'scope':'All 3716 original input and paired RAM/video/queued records compared. Escort airborne radio notification, three R retrievals, mute/restore only. Six other radio captions, mission outcomes and native player starts require separate evidence.'}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--trace',type=Path,required=True);p.add_argument('--baseline',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True);p.add_argument('--manifest',type=Path,default=CORE_MANIFEST)
    a=p.parse_args()
    if inside_source(a.output,ROOT): p.error('output must be outside original sources')
    result=verify(json.loads(a.trace.read_text()),json.loads(a.baseline.read_text()),load_manifest(a.manifest))
    result['inputs']=[{'path':recorded(f,ROOT),'sha256':hashlib.sha256(f.read_bytes()).hexdigest()} for f in (a.trace,a.baseline)]
    result.update(passed=all(result['checks'].values()),trace_sha256=result['inputs'][0]['sha256'],baseline_sha256=result['inputs'][1]['sha256'])
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({'checks':result['checks'],'text_epochs':result['text_epochs']},indent=2))
    if not all(result['checks'].values()):raise SystemExit(1)


if __name__=='__main__':main()
