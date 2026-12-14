#!/usr/bin/env python3
"""Explicit, one-shot paid media calls. Secrets stay in the requesting process."""
import argparse
import base64
import fcntl
import hashlib
import json
import math
import mimetypes
import os
import tempfile
import subprocess
import time
import wave
from pathlib import Path

import requests

from output_guard import guarded_output, output_file

ROOT = Path(__file__).resolve().parents[2]
BASE = "https://openrouter.ai/api/v1"


def secret(service, account=None):
    cmd = ["security", "find-generic-password", "-s", service]
    if account:
        cmd += ["-a", account]
    result = subprocess.run(cmd+["-w"], capture_output=True)
    if result.returncode:
        raise RuntimeError(f"Keychain credential unavailable for {service}")
    return result.stdout.decode().strip()


def data_url(path):
    return "data:" + (mimetypes.guess_type(path)[0] or "image/png") + ";base64," + base64.b64encode(Path(path).read_bytes()).decode()


def request(method, path, **kwargs):
    # Never forward credentials to a media-download host or redirect.
    response = requests.request(method, BASE+path, headers={"Authorization":"Bearer "+secret("openrouter")}, timeout=600, allow_redirects=False, **kwargs)
    if response.status_code not in (200, 201, 202):
        raise RuntimeError(f"OpenRouter {method} {path}: HTTP {response.status_code}: {response.text[:1000]}. No automatic paid retry.")
    return response


def receipt_path(out, action):
    if not action or Path(action).name != action or '\\' in action:
        raise ValueError('Expected a single receipt action name')
    return output_file(out, action + '-receipt.json')


def prepare_media(out, *names):
    for name in names:
        output_file(out, Path('motion/media') / name)
    (out/'motion/media').mkdir(parents=True, exist_ok=True)


def write_ledger(path, ledger):
    # Keep the previous reservations intact if writing the replacement fails.
    fd, temporary = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, 'w') as stream:
            json.dump(ledger, stream, indent=2, allow_nan=False)
            stream.write('\n')
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
        directory = os.open(path.parent, os.O_RDONLY)
        try: os.fsync(directory)
        finally: os.close(directory)
    finally:
        Path(temporary).unlink(missing_ok=True)


def budget(out, action, reserve):
    receipt_path(out, action)
    with output_file(out, 'paid-ledger.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        return reserve_budget(out,action,reserve)


def reserve_budget(out, action, reserve):
    auth = json.loads((out / "authorization.json").read_text())
    if auth.get("paid_generation_approved") is not True:
        raise RuntimeError("Paid generation has not been authorized")
    # Fail closed: an absent state file is not an approved script.
    state_path = out / 'production-state.json'
    state = json.loads(state_path.read_text()) if state_path.exists() else {}
    if state.get('script_status') != 'approved':
        raise RuntimeError(f'Third-party generation is on hold until Nell approves the narration script; {state_path} must record script_status "approved"')
    ledger_path = output_file(out, 'paid-ledger.json')
    ledger = json.loads(ledger_path.read_text()) if ledger_path.exists() else []
    if any(item["action"] == action for item in ledger):
        raise RuntimeError("This action already has a ledger reservation. Inspect its receipt before any deliberate retry.")
    committed=[item.get('actual_cost_usd',item['reserved_usd']) if item.get('state')=='completed' else item['reserved_usd'] for item in ledger]
    if any(type(value) not in (float, int) or not math.isfinite(value) or value < 0
           for value in [reserve, auth["budget_usd"], *committed]):
        raise RuntimeError("Invalid production budget or reservation")
    if sum(committed)+reserve > auth["budget_usd"]:
        raise RuntimeError("Conservative reservation exceeds the approved production budget")
    ledger.append({"action":action,"reserved_usd":reserve,"state":"submitted_or_uncertain"})
    write_ledger(ledger_path, ledger)


def receipt(out, action, metadata, media=None):
    if media:
        metadata["media_sha256"] = hashlib.sha256(media.read_bytes()).hexdigest()
        metadata["media_path"] = str(media)
    receipt_path(out, action).write_text(json.dumps(metadata,indent=2)+"\n")


def free_get(path, deadline):
    """Free status/content GET. Retries only transient faults, never past deadline."""
    delay=5
    while True:
        try:
            response=requests.request("GET",BASE+path,headers={"Authorization":"Bearer "+secret("openrouter")},timeout=600,allow_redirects=False)
            if response.status_code in (200, 201, 202):
                return response
            if response.status_code < 500 and response.status_code != 429:
                raise RuntimeError(f"OpenRouter GET {path}: HTTP {response.status_code}: {response.text[:1000]}")
            fault=f"HTTP {response.status_code}"
        except (requests.ConnectionError, requests.Timeout) as error:
            fault=type(error).__name__
        if time.monotonic()+delay > deadline:
            raise RuntimeError(f"OpenRouter GET {path} still failing ({fault}) at the deadline; the job ID is retained for recover-<action>.")
        time.sleep(delay);delay=min(delay*2,60)


def complete(out, action, state='completed'):
    with output_file(out, 'paid-ledger.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        ledger_path=output_file(out, 'paid-ledger.json');ledger=json.loads(ledger_path.read_text())
        for item in ledger:
            if item["action"]==action:item["state"]=state
        write_ledger(ledger_path, ledger)


def image(brief, out):
    # Paid results land here; create it before spending, never after.
    prepare_media(out, 'tank-keyframe-response.json', 'tank-keyframe.png')
    budget(out,"keyframe",1.5)
    prompt = "Create a 16:9 cinematic promotional illustration for Abrams Battle Tank Fan Remaster, grounded in the supplied restored game cover. Preserve this same olive-drab early M1 Abrams tank, angular turret, single main gun, dark running gear and the established painterly realism. Tank in three-quarter front view, moving across a European training landscape at late afternoon, restrained dust, red-gold light breaking through cloud. Keep the tank fully inside the frame and keep room for an editorial title in the lower left. No text, no logos, no UI, no giant explosions, no extra barrels, no later-generation reactive armour. This is an illustrated promo sequence, not a gameplay screenshot. Reference image is identity and art-direction guidance."
    r=request("POST","/images",json={"model":brief['image_model'],"prompt":prompt,"aspect_ratio":"16:9","quality":"medium","n":1,"input_references":[{"type":"image_url","image_url":{"url":data_url(ROOT/'branding/abrams-cover-remastered.png')}}]})
    # Keep the paid body and a receipt before parsing; a surprise shape must not lose it.
    raw=out/'motion/media/tank-keyframe-response.json';raw.write_bytes(r.content)
    metadata={'model':brief['image_model'],'prompt':prompt,'content_type':r.headers.get('content-type',''),'generation_id':r.headers.get('x-generation-id')}
    receipt(out,'keyframe',{**metadata,'status':'response_unparsed'},raw)
    try:
        j=r.json();picture=base64.b64decode(j['data'][0]['b64_json'],validate=True)
    except (ValueError,KeyError,IndexError,TypeError) as error:
        raise RuntimeError(f'Unexpected image response; raw body retained at {raw}. Inspect without resubmitting.') from error
    target=out/'motion/media/tank-keyframe.png'
    target.write_bytes(picture)
    receipt(out,'keyframe',{**metadata,'usage':j.get('usage'),'created':j.get('created'),'raw_response_sha256':hashlib.sha256(r.content).hexdigest()},target)
    complete(out,'keyframe')
    print('KEYFRAME_COMPLETE',target)


def speech(brief,out,action='narration'):
    prepare_media(out, action+'-response.pcm', action+'-dry.wav')
    budget(out,action,1 if action=='narration' else .3)
    payload={'model':brief['speech_model'],'input':brief['narration'],'voice':brief['voice'],'response_format':'pcm','provider':{'only':['google-ai-studio'],'allow_fallbacks':False,'options':{'google-ai-studio':{'speech_metadata':{'style':brief['narration_direction']}}}}}
    r=request('POST','/audio/speech',json=payload)
    raw=out/'motion/media'/(action+'-response.pcm');raw.write_bytes(r.content)
    content_type=r.headers.get('content-type','')
    if 'audio/pcm' not in content_type or 'rate=24000' not in content_type or 'channels=1' not in content_type or len(r.content)%2:
        receipt(out,action,{'request':payload,'content_type':content_type,'generation_id':r.headers.get('x-generation-id'),'status':'decode_contract_unverified'},raw)
        raise RuntimeError('Unexpected PCM contract; raw response retained. Inspect without resubmitting.')
    target=out/'motion/media'/(action+'-dry.wav')
    with wave.open(str(target),'wb') as wav:
        wav.setnchannels(1);wav.setsampwidth(2);wav.setframerate(24000);wav.writeframes(r.content)
    receipt(out,action,{'request':payload,'content_type':content_type,'generation_id':r.headers.get('x-generation-id'),'pcm_contract':'signed 16-bit little-endian mono 24000 Hz','raw_sha256':hashlib.sha256(r.content).hexdigest()},target)
    complete(out,action)
    print('NARRATION_COMPLETE',target)


def video(brief,out,action):
    model=brief['atmosphere_model'] if action=='veo-opening' else brief['motion_model']
    prepare_media(out, action+'.mp4')
    budget(out,action,1.6 if action=='veo-opening' else 4)
    direction = ('A slow restrained dolly toward the tank, painterly red-gold clouds shifting gently, almost still commemorative opening. The tank rolls forward very slowly; atmospheric dust stays subtle.' if action=='veo-opening' else 'Smooth low side-tracking camera as the olive-drab early M1 Abrams tank moves steadily forward. Treads roll coherently, hull gently responds to the ground, a restrained dust wake trails behind. Preserve the tank proportions and single gun throughout.')
    prompt=direction+' Match the first-frame illustration and tank identity exactly. Cinematic documentary promo illustration for a retro simulation remaster, warm late-afternoon light, European terrain. No text, no UI, no added weaponry, no explosions, no cuts. This footage is an illustrative exterior sequence and must not resemble fabricated game footage.'
    payload={'model':model,'prompt':prompt,'duration':8,'aspect_ratio':'16:9','resolution':'720p','generate_audio':False,'frame_images':[{'type':'image_url','image_url':{'url':data_url(out/'motion/media/tank-keyframe.png')},'frame_type':'first_frame'}]}
    j=request('POST','/videos',json=payload).json()
    receipt(out,action,{'model':model,'prompt':prompt,'job_id':j.get('id'),'status':j.get('status'),'usage':j.get('usage')})
    if not j.get('id'):
        raise RuntimeError('Submission returned no recoverable job ID. Stop without retry.')
    finish_video(out,action,model,prompt,j)


def finish_video(out,action,model,prompt,j):
    job_id=j['id'];deadline=time.monotonic()+1800
    while j.get('status') not in ('completed','succeeded','failed','cancelled','canceled'):
        if time.monotonic()>deadline:
            raise RuntimeError(f'Job remains unresolved after thirty minutes; its ID is retained. Run recover-{action} later; it never resubmits.')
        time.sleep(30)
        j=free_get('/videos/'+job_id,deadline).json()
        receipt(out,action,{'model':model,'prompt':prompt,'job_id':job_id,'status':j.get('status'),'usage':j.get('usage')})
    if j.get('status') not in ('completed','succeeded'):
        # Provider-reported outcome: recorded, reservation kept, never resubmitted.
        complete(out,action,'provider_failed')
        raise RuntimeError('Video generation ended with '+str(j.get('status')))
    prepare_media(out, action+'.mp4')
    target=out/'motion/media'/(action+'.mp4')
    response=free_get('/videos/'+job_id+'/content?index=0',time.monotonic()+600)
    if response.headers.get('content-type','').startswith('video/'):
        target.write_bytes(response.content)
    else:
        raise RuntimeError(f'Completed job content was not video; run recover-{action} without resubmitting.')
    receipt(out,action,{'model':model,'prompt':prompt,'job_id':job_id,'status':j.get('status'),'usage':j.get('usage')},target)
    complete(out,action)
    print('VIDEO_COMPLETE',action,target)


def recover_video(out,action):
    """Resume polling/downloading an already submitted job. No budget, no POST."""
    prior=json.loads((out/(action+'-receipt.json')).read_text())
    if not prior.get('job_id'):
        raise RuntimeError('Receipt holds no job ID; nothing to recover.')
    finish_video(out,action,prior['model'],prior['prompt'],{'id':prior['job_id'],'status':None})


def music(brief,out):
    if brief.get('music_provider') != 'elevenlabs':
        raise RuntimeError('Suno is selected for the score. The ElevenLabs adapter is disabled; use approved Suno access after script approval.')
    # Separate ElevenLabs credential, not the OpenRouter bearer token.
    key=secret('elevenlabs','api-key')
    prepare_media(out, 'music-elevenlabs.mp3')
    budget(out,'elevenlabs-music',2)
    r=requests.post('https://api.elevenlabs.io/v1/music',headers={'xi-api-key':key},json={'prompt':brief['music_direction'],'music_length_ms':60000,'model_id':'music_v2_5','force_instrumental':True},timeout=600,allow_redirects=False)
    if r.status_code!=200:
        raise RuntimeError(f'ElevenLabs music HTTP {r.status_code}. No automatic paid retry.')
    target=out/'motion/media/music-elevenlabs.mp3';target.write_bytes(r.content)
    receipt(out,'elevenlabs-music',{'provider':'ElevenLabs','model':'music_v2_5','direction':brief['music_direction'],'song_id':r.headers.get('song-id')},target)
    complete(out,'elevenlabs-music')
    print('MUSIC_COMPLETE',target)


def production_narration(out):
    """(path, narration) of this production's own approved script, or None."""
    for name in ('approved-script.json','production-brief.json'):
        path=out/name
        if path.exists():return path,json.loads(path.read_text()).get('narration')
    return None


def main():
    p=argparse.ArgumentParser();p.add_argument('action',choices=['keyframe','narration','narration-name-fix','narration-pronunciation-v2','narration-pronunciation-v2-phonetic','narration-pronunciation-v2-syllables','veo-opening','seedance-exterior','recover-veo-opening','recover-seedance-exterior','music']);p.add_argument('--output',type=Path,required=True);args=p.parse_args()
    out=guarded_output(p,args.output);brief=json.loads((ROOT/'tools/promo/brief.json').read_text())
    if args.action=='keyframe':image(brief,out)
    elif args.action=='narration':
        approved=production_narration(out)
        if approved is None and brief.get('narration_status')=='superseded':
            raise RuntimeError(f"tools/promo/brief.json narration is the superseded v1 template and {out/'approved-script.json'} does not exist; put this production's approved script there first. Nothing was submitted.")
        if approved and not isinstance(approved[1],str):
            raise RuntimeError(f"{approved[0]} has no narration string; this production's approved script must carry one. Nothing was submitted.")
        if approved and approved[1]!=brief['narration']:
            raise RuntimeError(f"tools/promo/brief.json narration is the superseded v1 template; {approved[0]} holds this production's approved script. Nothing was submitted.")
        speech(brief,out)
    elif args.action=='narration-name-fix':
        brief['narration']='Abrams Battle Tank by Dynamix was a revolution in its time.'
        brief['narration_direction']='Same firm, clear, energetic Orus military-command promo delivery, mid-low warm register, steady brisk rhythm, approximately 180 words per minute. Important pronunciation: Dynamix is DYE-nuh-micks, ending with the short i vowel in mix and kicks. Never pronounce it Dynamax or macks. Read only the supplied sentence, no acting directions. This is an assured enthusiastic historical reference to the PC game.'
        speech(brief,out,args.action)
    elif args.action in ['narration-pronunciation-v2','narration-pronunciation-v2-phonetic']:
        brief['narration']='Abrams Battle Tank by Dynamix was a revolution in its time.' if args.action=='narration-pronunciation-v2' else 'Abrams Battle Tank by Dye-Nahh-Mix was a revolution in its time.'
        brief['narration_direction']='Same firm, clear, energetic Orus military-command promo delivery, mid-low warm register, steady brisk rhythm, approximately 180 words per minute. Nell specifies this pronunciation of the studio name: DYE-NAHH-MIX. First syllable DYE rhymes with eye. Middle syllable NAHH has the broad ah vowel of father, deliberately audible, not the weak uh sound. Final MIX has the short i vowel of mix and kicks, never max. Say the three syllables naturally as one name, DYE-NAHH-MIX. Read only the supplied sentence, no directions or phonetic spelling aloud.'
        speech(brief,out,args.action)
    elif args.action=='narration-pronunciation-v2-syllables':
        # Pickup take for revise.py --build-ah-only; request text from its v2 receipt.
        brief['narration']='Dye. Nah. Mix.'
        brief['narration_direction']='Orus. Confident warm mid-low promo narration voice. This is a phoneme pickup, say three separate English words with small pauses. Dye rhymes with eye. Nah is the casual refusal word nah, the broad open AH sound as in father and spa, lightly stressed. Mix rhymes with kicks. Keep the same mid-low voice and pace for all three words. Speak exactly these three words, no introduction, no explanation, no extra words. Each word spoken naturally.'
        speech(brief,out,args.action)
    elif args.action=='music':music(brief,out)
    elif args.action.startswith('recover-'):recover_video(out,args.action.removeprefix('recover-'))
    else:video(brief,out,args.action)


if __name__=='__main__':main()
