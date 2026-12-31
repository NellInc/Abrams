# Generative crew speech

Nell requested proper generative TTS, preferring Gemini 3.8 Flash TTS with Gemini
3.1 Flash TTS as fallback. Local API discovery confirmed both models are available.
The source script is `godot/data/crew_voice_script.json`; it preserves the nine
existing calibration-range cue identifiers, roles and caption words.

## Casting and direction

| Role | Prebuilt voice | Direction |
|---|---|---|
| Commander | Orus | Experienced, firm, controlled American delivery. |
| Gunner | Iapetus | Clear, alert, clipped calls. |
| Loader | Fenrir | Energetic, physically engaged, intelligible short reports. |
| Driver | Algenib | Low, slightly gravelly, matter of fact. |

Gemini 3.8 receives the spoken script separately from structured acting direction
in `speech_metadata`. Inline pauses are used where appropriate. The initial
loader exhalation and readiness pause were removed during wording QA; an effect
should not encourage an added or substituted command. The cease-fire performance
retains a short scripted pause. Captions contain spoken words, without vocal tags.

Bearing and heading barks use three separately spoken digits, as Nell requested:
`heading 280` becomes “heading two eight zero”, and `bearing 045` becomes “bearing
zero four five”. Numeric captions remain unchanged. This conversion is applied
before either TTS model receives a script; ordinary ammunition counts and distances
are unaffected. Nell also accepts the aviation pronunciation “niner” for the
digit nine. QA permits either form in bearing/heading calls while still rejecting
whole-number phrases and incorrect digits. Working if: request payload tests contain the digit words, and
the corresponding caption still contains its numeric bearing.

This follows Google's current [3.8 model documentation](https://ai.google.dev/gemini-api/docs/models/gemini-3.8-flash-tts)
and [speech-generation guide](https://ai.google.dev/gemini-api/docs/speech-generation).
Version 3.8 returns a WAV file directly. The 3.1 fallback uses its older request
shape and returns PCM that is wrapped once in a WAV header.

## Files and reproducibility

`tools/generate_crew_voice.py` writes dry mono masters, per-cue requests and source
receipts outside Godot. It reads the selected Keychain item only when making a
request. No key is written to an argument, request JSON or receipt. Only authored
dialogue and performance direction are sent for generation. Generated speech may
be sent back for transcription QA; original game audio and ROM data are not.

```sh
python3 tools/generate_crew_voice.py \
  --output local-audio/crew-new
python3 tools/generate_crew_voice.py \
  --model gemini-3.1-flash-tts-preview --cue loaded \
  --output local-audio/crew-loader-fallback
```

Use `--dry-run` to save requests without reading credentials or calling the API.
The Keychain service/account are configurable. Since 15 October 2026 the defaults
select Nell's personal Google key (service `GOOGLE_API_KEY`, account `nellwatson`),
so crew-voice generation no longer bills to the AI Guardians project's key
(`aiguardians-google-ai`). No key is copied into this project.

Working if: `security find-generic-password -s GOOGLE_API_KEY -a nellwatson` finds the
item (without `-w`, so nothing prints the secret) and a `--dry-run` reads no credential. Existing output directories cannot be overwritten, and failed
HTTP calls stop without automatic paid retries.

## Verification and integration

The first pass produced nine Gemini 3.8 files. Automated transcription matched
seven scripts and flagged two possible wording errors. An isolated follow-up
returned an incomplete response, so it established no verdict. A revised readiness
take then matched its script. The revised loader take transcribed as “Hup”; that
line moved to the explicitly authorized 3.1 fallback rather than repeating the
same unsuccessful 3.8 direction.
The 3.1 take transcribed as “up”. All nine selected clips now match their caption
words in automated transcription: eight 3.8 performances and one 3.1 performance.

Dry generated masters and rejected variants remain under `local-audio/`. The
selected set is installed as the existing `godot/assets/audio/voice_*.wav` names,
with per-cue provider, model, voice, performed text, duration and SHA-256 recorded
in `provenance.json`. Installation does not change simulation events or captions.
The previous eSpeak takes are retained locally for recovery.

The legacy effects builder preserves speech by default. Its explicit
`--scratch-voices` option refuses to overwrite generative voices.

Working if: all nine Godot resources load with the receipt's format and duration,
their hashes and caption words match, and a default effects rebuild leaves the
installed speech untouched.

Automated transcription checks intelligibility and wording, with expected words
withheld from the recognizer. It does not establish final casting, acting quality
or listening approval. The entire PC dialogue catalogue, mission briefings and
final mixes remain separate unfinished parts of the remaster.

## Original PC tandem use

Default tandem audio reuses “On the way!” at the
original accepted cannon request and “Smoke out.” at the original smoke request.
It does not borrow training-range outcomes or interpret “Good hit” as an incoming
hit. The loader says “Up!” after an original reload and a strictly newer,
pixel-verified READY display, with mute, freshness and duplicate safeguards.
All bearing calls still require digit-wise speech with numeric captions.
See [original audio research](pc-audio-research.md) for the live event boundary.


## Original PC crew catalogue

`godot/data/pc_crew_voice_script.json` is the bounded PC-source catalogue, separate
from the calibration-range script. Fourteen Gemini 3.8 takes use Orus for original
portrait index 3: five observed hit bearings and nine damage reports. The named
crew role is unknown; the cast is authored. Native dry WAV masters remain in
`local-audio/pc-crew-gemini-3.8-v1`, installed unchanged beside the range clips.
Their receipt is `godot/assets/audio/pc_crew_provenance.json`.

The first blinded transcription matched all nine damage lines. Its five bearing
transcripts used separated numerals such as `0 4 3`, despite asking for literal
spoken words. That first check correctly failed the strict word-form gate.
A separate blinded number-delivery question then classified all five clips as
individual digits and returned each literal three-word sequence, including
leading zeroes. Both responses and audio hashes are retained. Numeric text alone
never establishes digit-by-digit delivery. The offline installer requires either
matching literal words, or the separated-digit transcript plus the independently
matching phonetic classification. Whole-number transcripts remain rejected.

`tools/check_crew_transcripts.py` sends only fingerprinted generated WAVs, neutral
clip IDs and a generic transcription/classification question. Expected words,
cue identifiers and reference game files are withheld. No original recording,
ROM or game binary is sent. `--number-delivery --cue <cue>` selects the second
question when needed. Each call uses a fresh output directory and never retries
a paid request automatically. The API shape follows Google's
[audio documentation](https://ai.google.dev/gemini-api/docs/audio).

```sh
python3 tools/generate_crew_voice.py \
  --script godot/data/pc_crew_voice_script.json --output local-audio/pc-crew-new
python3 tools/check_crew_transcripts.py --directory local-audio/pc-crew-new \
  --output local-audio/pc-crew-new/qa-first
# After the separately selected bearing classification, verify/install offline:
python3 tools/install_pc_crew_voice.py --source local-audio/pc-crew-new --dry-run
python3 tools/install_pc_crew_voice.py --source local-audio/pc-crew-new
```

Working if: installed bytes match generated hashes, numeric captions remain
unchanged, and live voices start once per fully displayed original assignment.
These checks passed for the observed set. Automated wording and native playback
proof do not establish human performance approval or all-PC-dialogue coverage.

## Full hit-bearing coverage, 28 September 2026

The five original selected bearing takes are retained. A second catalogue,
`godot/data/pc_bearing_voice_script.json`, adds 355 full-sentence Gemini 3.8
Flash TTS performances in the same Orus casting, covering every remaining value
from 000 through 359. These are complete generated lines, not spliced digits or
recorded game audio. Every installed master passed blinded wording QA. Two
initial “niner” takes were replaced before Nell clarified that niner is accepted;
the earlier and replacement takes are both retained. Current QA accepts nine or
niner as one digit and still rejects compound numbers, omissions or wrong digits.

`tools/install_pc_bearings.py` verifies the four generation receipts, selected
repair receipts, unchanged WAV bytes and matching transcripts before installing
anything. It refuses a differing installed voice unless that cue is in the
selected repair set and the installed bytes match the current
`pc_bearing_provenance.json` hash; such a custody-checked repair replaces the
take and records `previous_take_sha256`. The install line reports new, repaired
and unchanged counts. `pc_bearing_provenance.json` records each selected source, script, model, voice, hash and QA result. Dry
masters and batch scripts remain in `local-audio/pc-bearings-gemini-3.8-v2/`.

The existing original message identity, visible two-part text, speaker, source IP,
F5/pause and freshness gates are unchanged. Numeric captions are unchanged. The
real one-frame native approach replay reaches bearing 058 and starts its newly
installed stream once, paired with the complete original displayed message.
Receipt: `artifacts/pc-full-bearings-native-01/report.json`, 1,680 packets,
one voice start, no errors and original child exit 0. Audio remains a presentation
layer. Human performance/mix acceptance and the other dialogue families remain open.

Working if: all 360 bearing captions select their own installed full-sentence
sample, a new bearing speaks on its original visible frame, and muted, hidden,
stale or repeated source messages cannot queue speech.

## Remaining two-part damage reports, 28 September 2026

`godot/data/pc_damage_voice_script.json` adds 15 Orus performances using Gemini
3.8 Flash TTS. Together with the original nine reports, the bank covers 24
captions: damaged/destroyed for nine turret subsystems, and damaged/getting
really bad for left tread, right tread and engine. The latter suffix is the
original wording; it is not replaced with an invented “destroyed” message.

`tools/pc_damage_voice_oracle.py` executes original isolated instructions and
matches `godot/tests/fixtures/pc_damage_voice_oracle.json`. All 36 cases pass:
24 two-part assignments and 12 already-terminal-condition suppressions.
Subsystem cases start after random subsystem selection, supplying the selected
record and stack locals. Mobility cases execute the full original routine.
Original data, source pointers, speaker 3 and assignment IP 3dd2 are recovered
from actual CPU results. This is source-path evidence, not live occurrence or
historical timing proof. Nothing writes live game RAM.

Generation masters and blinded QA are in `local-audio/pc-damage-gemini-3.8-v1`.
All 15 independent transcripts match, with expected words and cue names withheld
from the model. `godot/assets/audio/pc_damage_provenance.json` retains each dry
WAV hash, provider, request wording and QA result. No mixed recordings or original
binary were sent. Installed audio is byte-identical to its generated master.

```sh
.runtime/pc-analysis-venv/bin/python tools/pc_damage_voice_oracle.py \
  --check-fixture godot/tests/fixtures/pc_damage_voice_oracle.json \
  --output artifacts/pc-damage-oracle-check.json
python3 tools/install_pc_crew_voice.py --bank damage \
  --source local-audio/pc-damage-gemini-3.8-v1 --dry-run
```

Python and Godot share the additional catalogue. The existing speaker, original
assignment, complete two-part visibility, original sound gate, epoch, age and
once-only checks are unchanged. Unknown or partial messages still stay silent.
The native audio gate passes 642 checks, including actual player starts for all
15 additions and repeat suppression (`pc-combat-outcome-work-01/damage-native-audio.log`).
Those starts use source-qualified synthetic test packets. Individual live combat
occurrence and human performance/mix acceptance remain open.

Working if: all 24 source captions select their own verified dry take only after
the complete original message is displayed, while unrecognized, partial, old or
muted messages never catch up audibly later.

## Source warnings and outcome calls, 28 September 2026

`godot/data/pc_warning_voice_script.json` adds eight dry Gemini 3.8 Flash TTS
performances: out of fuel, overheating, assigned-area boundary, non-amphibious
vehicle, steep slope, inoperable smoke dischargers, exhausted smoke mortars and
destroyed convoy. The original captions are unchanged. Orus, Iapetus and Algenib
are authored casting choices for original portrait indices 0, 1 and 2. These
indices do not establish named crew roles. The PC message catalogue now has
392 performances, including its 360 bearings and 24 damage reports.

`tools/pc_warning_voice_oracle.py` executes nine original assignment blocks in
pinned Unicorn 2.1.4. The assigned-area caption has two distinct original pointer
variants. Eight blocks use setter completion 3d8e; overheating uses 3dd2. The
oracle proves wording, portrait index, pointers and setter identity after the
caller selects the branch. It does not prove branch eligibility, whole-routine
behaviour, timing or occurrence during play. No live RAM or original instruction
is modified. The fixture is `godot/tests/fixtures/pc_warning_voice_oracle.json`.

Generation and blind-transcription masters are retained under
`local-audio/pc-warning-gemini-3.8-v1`. Seven transcriptions matched immediately.
The eighth transcribed “M1” as the correctly spoken “M one”. The comparator now
accepts that exact lexical equivalence only when the expected script contains
the designation M1. It rejects M two, M eleven, M won and M1A1; bearings retain
their separate digit-word checks. The original failed comparison is preserved
as `qa-first/transcription-check-original.json`. The corrected report reevaluates
the same raw recognition response offline, with an explicit revalidation record.
Neither speech nor transcript was changed and no second recognition was claimed.

`godot/assets/audio/pc_warning_provenance.json` retains the model, authored voice,
request, unmodified WAV hashes, original transcript, corrected comparison and
revalidation custody. All eight installed files equal their generated masters.
They are mono 16-bit 24 kHz WAVs. Automated wording checks do not substitute for
human listening or final mix acceptance.

Python and Godot both require the exact source caption, portrait, assignment IP
and an allowed pointer sequence. Single-part warnings qualify only with their
single expected part; the overheating prefix and suffix must both be complete.
Existing pixel ownership, current-frame visibility, monotone message identity,
epoch, age and original sound gates remain authoritative. Headless and native
Godot checks each pass 731 assertions, including all eight new sample players
and both assigned-area source variants. These per-cue tests use qualified
synthetic packets; seven of the new calls still lack individual live occurrence
evidence. Smoke exhaustion has a separate real-source/native route below.

```sh
.runtime/pc-analysis-venv/bin/python tools/pc_warning_voice_oracle.py \
  --check-fixture godot/tests/fixtures/pc_warning_voice_oracle.json \
  --output artifacts/pc-warning-oracle-check.json
python3 tools/install_pc_crew_voice.py --bank warning \
  --source local-audio/pc-warning-gemini-3.8-v1 --dry-run
```

Working if: each installed warning can speak only on its complete original
displayed assignment, and a warning first displayed under F5 mute is consumed
silently without replay when sound returns.

### Live smoke-warning acceptance

`pc_warning_steps.json` uses ordinary F2/F1 station changes to reestablish
original cockpit provenance after the diagnostic RAM snapshot. It exhausts all
six smoke mortars, requests an empty discharge, mutes with F5, requests another,
restores sound and requests a fresh warning. The initial neutral frame matches
the production host's ready packet; each later request advances one PC frame.

`artifacts/pc-warning-trace-03/comparison.json` passes eleven checks. All 1,060
original input, paired RAM, framebuffer and queued-message records match
`pc-warning-baseline-03`. The final source state/program matches. Complete
warnings first appear at route indices 631, 759 and 944, with sound gates true,
false and true and identities 1, 2 and 3.

`artifacts/pc-warning-native-02/report.json` passes 7,549 checks through the actual
production viewer and source host. [15 October 2026 note: that total counted one
constant-true `vehicle_art` check per frame; tests now count it once per run, so
a rerun reports fewer. Re-quote from the next `VALIDATE_LIVE=1 ./tools/validate.sh`
run.] All source RAM/video boundaries and audio
events match the parity-tested trace. Every warning's current RGB crop matches
its original hash; high-resolution type, portrait and Genesis cockpit are active.
Two generated sample starts and one silent consumption are observed. The 98
frames after F5 restore before the fresh warning stay silent. The native process
and its original-PC child exit successfully, with no script/engine errors.

```sh
python3 tools/capture_pc_dialogue.py --mode trace --warnings --capture-ui \
  --state artifacts/pc-source-boot-01/mission-entry/reference.state \
  --output artifacts/pc-warning-trace-new
python3 tools/capture_pc_dialogue.py --mode baseline --warnings \
  --state artifacts/pc-source-boot-01/mission-entry/reference.state \
  --output artifacts/pc-warning-baseline-new
python3 tools/verify_pc_dialogue.py \
  --trace artifacts/pc-warning-trace-new/report.json \
  --baseline artifacts/pc-warning-baseline-new/report.json \
  --output artifacts/pc-warning-trace-new/comparison.json
./tools/godot.sh --script res://tests/test_pc_warning_bridge.gd -- \
  --fixture "$PWD/artifacts/pc-warning-trace-new/report.json" \
  --output "$PWD/artifacts/pc-warning-native-new" \
  --capture --trace --play --frame-audit
```

Since 15 October 2026 `verify_pc_dialogue` (like `verify_pc_audio_trace`; see
[PC audio research](pc-audio-research.md)) accepts only a `mode: trace` report
against a `mode: baseline` report from a distinct core, with both core hashes
matching `.runtime/pc-core/abrams-trace.json` (`--manifest` overrides it). A
recorded `trace_header_sha256` must match that receipt; dialogue traces captured
before the header was recorded are exempt. After a trace-core rebuild only the
trace halves need recapture; a baseline stays valid while `baseline_sha256` is
unchanged.

Working if: verifying a dialogue report against itself fails
`core_pins_distinct_and_match_receipt`.

## Original radio reports, 28 September 2026

Seven distinct captions now have dry Gemini 3.8 Flash TTS performances, with
Charon cast as an American radio operator. Five captions occur in eight scenario
message entries; two fixed captions reside in SIM. The PC message banks total
399 performances: 360 bearings, 24 damage, eight warnings and seven radio reports.
`godot/data/pc_radio_voice_script.json` retains exact original captions and source
locations. Only the spoken script expands the airborne report's M1 to “M one”.

Six initial takes passed blind transcription. The airborne take instead produced
“Mark one”, and a second attempt produced “Mike one”. Both are genuine wording
failures and remain excluded. Explicit “M one” in the third take's spoken script
passed a fresh blind transcription. None of those transcripts was rewritten or
normalized into a passing result. Original request, generation and QA files are
retained in `local-audio/pc-radio-gemini-3.8-v1`, `v2` and `v3` (with the same
`pc-radio-gemini-3.8-` prefix for each folder).

The offline installer accepts a fingerprinted original script and an independently
validated repair subset. It checks each selected cue and casting against the
current script, the unchanged WAV, original manifest, and that take's own blind
transcript. `pc_radio_provenance.json` records each selected master, original
script hash and QA inputs. Six original takes and the third airborne take are
installed without audio processing. Human listening/mix approval remains open.

```sh
python3 tools/install_pc_crew_voice.py --bank radio \
  --source local-audio/pc-radio-gemini-3.8-v1 \
  --source-script local-audio/pc-radio-gemini-3.8-v1/script.json \
  --repair-source local-audio/pc-radio-gemini-3.8-v3 --dry-run
.runtime/pc-analysis-venv/bin/python tools/pc_radio_voice_oracle.py \
  --check-fixture godot/tests/fixtures/pc_radio_voice_oracle.json \
  --output artifacts/pc-radio-oracle-new.json
```

The isolated source oracle executes 30 selection/equipment/retrieval cases and
the no-message sentinel without replacing original instructions. It proves the
radio condition gate, original queue pointers and timers, dispatcher 11 caller,
and R retrieval. It does not prove all mission triggers or live visibility.

Speech uses the existing complete current-pixel message proof. Radio identities
have a separate once-only consumer from crew identities; queued text never enters
speech. The source's R retrieval or a new report drawn while the radio is already
open may qualify. Exact caption, assignment IP and one complete source run are
required; fixed SIM captions additionally require their exact string pointer.
F5 mute consumes a newly displayed report silently. Restoring sound alone cannot
replay it, while a new original R retrieval can speak again.

`radio.wav` is an authored 950 Hz attention sample with shaped short/long bursts.
It contains no message words or encoded tactical information. Only verified
original dispatcher-11 calls at return IP 3c97 or 3cdb request it. All 409 prior
WAV files remain byte-identical after adding this effect.

Working if: a pending report plays only the notification sample, and speech first
occurs with the complete original displayed message; muted retrievals never catch
up after sound restoration.


### Live radio acceptance

`pc_radio_steps.json` records 3,716 ordinary original input frames from an Escort
mission snapshot. `pc-radio-trace-01/comparison.json` passes 13 checks against the
untouched baseline, including every input, paired RAM/video and queued state.
Only the attention sample fires at index 2614. R produces complete displayed
radio assignments at 2868, 3145 and 3482, with enabled states true/false/true.

`pc-radio-native-01/report.json` passes 26,142 checks through the production Godot
viewer and original-PC host. [15 October 2026 note: that total counted one
constant-true `vehicle_art` check per frame; re-quote from the next
`VALIDATE_LIVE=1 ./tools/validate.sh` run.] All 3,716 full RAM/video boundaries and source audio
events match the parity-tested trace. Genesis cockpit and high-resolution radio
type are active. Each original message crop matches its current pixel digest.
One attention sample and two generated voice streams start; the muted retrieval
is consumed silently. All 98 frames between F5 restore and the fresh R report
remain silent. Native process and child exit successfully. The seven-cue player
contract adds 229 passing checks; the six other radio captions still lack live
occurrence coverage. This route also observes original overheating and steep-slope
messages, extending their source occurrence evidence beyond isolated assignments.

```sh
python3 tools/capture_pc_dialogue.py --mode trace --radio --capture-ui \
  --state artifacts/pc-radio-scout-01/entry/reference.state \
  --output artifacts/pc-radio-trace-new
python3 tools/capture_pc_dialogue.py --mode baseline --radio \
  --state artifacts/pc-radio-scout-01/entry/reference.state \
  --output artifacts/pc-radio-baseline-new
python3 tools/verify_pc_dialogue.py \
  --trace artifacts/pc-radio-trace-new/report.json \
  --baseline artifacts/pc-radio-baseline-new/report.json \
  --output artifacts/pc-radio-trace-new/comparison.json
./tools/godot.sh --script res://tests/test_pc_radio_bridge.gd -- \
  --fixture "$PWD/artifacts/pc-radio-trace-new/report.json" \
  --output "$PWD/artifacts/pc-radio-native-new" \
  --capture --trace --play --frame-audit
```

## Remaining original crew assignments, 28 September 2026

The source catalogue now contains 449 original-PC message performances. The new
`pc_remaining_voice_script.json` adds 50: 20 scenario crew reports, 27 distinct
class-name destruction reports and three original game-speed announcements.
`pc_remaining_voice_oracle.py` executes 54 original assignment paths, including
all 31 class records and their duplicate visible names. It proves the actual
portrait, wording, source pointers and setter. It establishes neither mission
eligibility nor live occurrence of every line.

All 50 selected dry masters passed blind wording QA: 49 Gemini 3.8 Flash TTS
performances and one 3.1 fallback after a 3.8 HTTP 503. The interrupted first
batch and its failed request remain intact. Unattempted cues were generated in
fresh, disjoint batches. Two unclear performances were replaced with explicitly
pronounced 3.8 takes. Model-designation word transcripts use narrow, tested
lexical equivalences, for example “M one one three” for M113. Wrong numbers,
model suffixes and whole-number bearings are rejected. “Com station” and “comm
station” are equivalent spellings of the same spoken abbreviation; “comms
station” remains rejected. Reevaluation is offline against unchanged blinded
responses, with the original failed comparisons retained.

`pc_remaining_provenance.json` records each selected master, source batch, model,
script fingerprint and independent transcript. The installer now accepts
disjoint partial batches via `--additional-source`, refuses duplicate selections
or incomplete coverage, and still requires exact cue/casting custody for every
selected take. Masters are unchanged by installation.

Runtime uses the same complete current-pixel message and original assignment
identity as the existing crew bank. Scenario text additionally needs its exact
portrait and setter; class/speed text requires exact source pointers. Muted,
partial, stale and repeated messages never catch up later. No new queued-text
speech path exists. Numeric source captions remain unchanged.

Native tests start all 50 selected streams once, check repeat suppression and
cleanly drain playback: `artifacts/audio-finish-work/remaining-native.log`.
These are source-qualified synthetic packets, separate from individual live
mission occurrence and human listening approval. Briefing/debriefing paragraphs
are still unvoiced: they need a complete utterance identity and interruption
contract before narration can safely follow their visible text.

Working if: each of the 54 source assignments resolves to its own checked take,
only complete displayed source messages can speak, and transport/mute release
never plays previously consumed lines.

## Bearing 182 PCM repair, 28 September 2026

The complete PCM audit found three full-scale samples in the previously installed
182 take. `local-audio/pc-bearing-182-repair-20260928` retains a fresh Gemini 3.8
Flash TTS dry master, blind transcription and separate spoken-number QA. Both
checks identify “one eight two”; the replacement has zero full-scale samples
and a -1.18 dBFS sample peak. Only that installed WAV and its provenance entry
changed. The prior master remains at its original path, and the receipt records
its hash. This is an automated wording, custody and sample-headroom result,
without an independent human listening verdict. See `pc-audio-completeness.md`
for the complete source denominator and asset gate.

## Line-specific performance direction, 28 September 2026

The 50 destruction, mission and speed-setting calls and seven radio calls now
have individual acting direction. Confirmed enemy destruction calls carry pride,
adrenaline and an emphatic finish on “destroyed”. Success reports carry relief
and satisfaction; threat reports have urgency; loss reports have concern. A
class-only caption for an allied or ambiguous vehicle or structure stays serious
rather than assuming a victory. Existing prebuilt voices, words and source
triggers are retained. Incoming bearing and subsystem-damage banks are unchanged.

Google's current [speech guide](https://ai.google.dev/gemini-api/docs/speech-generation)
separates whole-line emotion, pace and emphasis in `speech_metadata.style` from
momentary inline tags such as `<breath>` or `<short pause>`. The generator already
uses that schema. This pass supplies richer line-specific metadata and keeps
these short calls free of added breaths, laughter or interjections. One
`<short pause>` separates “com” from “station” after two takes were transcribed
as “comms station”; the original caption stays unchanged.
“Proud” is a delivery instruction, never a word embedded in the transcript.

For example, the T-62 call requests a quick confident target-name attack, audible
adrenaline and professional pride, strong emphasis on “destroyed”, and a decisive
downward finish. A blinded automated comparison of the first replacement against
the preceding take identified the new performance as more energetic, particularly
on “destroyed”, with no concern flagged. This is automated performance evidence,
not independent human listening acceptance.

Dry masters, exact requests, blinded wording QA, previous scripts and rollback
copies are retained in `local-audio/bark-direction-20260928/`. Installed receipts
record each direction, generated master, QA and preceding take hash. Working if:
all 57 installed takes match the directed requests and verified generated hashes,
while captions, casting, event mappings and every other installed WAV stay
unchanged.

## Colonel Wilson dual-voice banks & Loader tread retake (December 2026)

- **Loader tread retake (`voice_pc_right_tread_is_getting_really_bad.wav`)**: Regenerated with Gemini 3.1 Flash TTS (`Orus`) and verified via blind transcription and `tools/audit_pc_audio.py` (`0` errors, `0` timing advisories), with SHA-256 provenance updated in `godot/assets/audio/pc_damage_provenance.json`.
- **Col. Wilson Classic White & EGA Black banks (`local-audio/pc-wilson-voices-v1/`)**: All 203 unique `BRIEF.EXE` and `END.EXE` dialogue lines (`godot/data/pc_wilson_voice_script.json`) are voiced for both portraits via Gemini 3.1 Flash TTS (`tools/generate_wilson_voices_batch.py`, `tools/generate_wilson_voices.py`): 203 Classic White takes (`Alnilam`) and 203 EGA Black takes (`Algieba`), 406 mono 24 kHz 16-bit WAVs total, indexed with SHA-256 verification in `local-audio/pc-wilson-voices-v1/manifest.json`.
- **Playback, leveling & forced alignment**: `pc_audio.gd` resolves progressive typewriter text via canonical lookup and unique prefix matching, muffles him in Pose 2 (facepalm), where his hands cover his mouth, applies a `35ms` soft fade-out on rapid page skips (`stop_wilson(true)`), and brings Wilson's lines closer together in loudness (`_wilson_volume_db()`, `docs/pc-vance-portraits.md`). All 864 crew and Wilson WAVs carry local `whisper-cli` (`ggml-base.en.bin`) word timestamps in `local-art/pc-vance-v1/speech_timings.json` (`tools/align_vance_words.py`); automated WER audit across all 406 Wilson WAVs found zero garbled or clipped takes.

