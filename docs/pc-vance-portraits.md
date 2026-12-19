# Comic-Native VANCE Living Portraits

Abrams adapts the VANCE portrait animation pipeline to the remaster's 1989 comic-inked crew and Colonel Wilson portraits (`godot/scripts/pc_vance_engine.gd`, `godot/scripts/pc_vance_phonetics.gd`, `godot/scripts/pc_vance_portrait.gdshaderinc`). Original DOS/EGA pixels, coverage masks, dialogue boxes, and simulation timing remain authoritative. Enabling Reduced Motion restores bit-exact static donor artwork immediately (`vance_enabled = false`).

## Architecture

- **16x16 (`2560x2560`, 256-tile @ `160x160`/tile, supersampled from `256x256`) dense comic + optical-flow interstitial atlases** (`tools/generate_comic_visemes.py`, `tools/build_comic_atlases.py`):
  - **236 distinct crisp mouth positions per actor** (`0=rest`, 40 hand-inked Nano Banana 3 key plates covering neutral, proud, stern, and alarmed half-way shapes, plus 195 occlusion-aware bidirectional DIS optical-flow interstitial tiles across 65 articulatory edges including 11 direct English diphthong and consonant-to-vowel shortcut chords) — >10x denser than v11, rendered as 100% pure single ink tiles per frame (`vis_blend = 0.0`, zero semi-transparent ghost smear).
  - **Asymmetric cel timing, plosive releases & Pose 1/5 closed rest** (`pc_vance_engine.gd`, `pc_vance_phonetics.gd`): ballistic opening attacks on plosive releases (`12–15 ms`/step) with distinct `P/B -> mbp_release (29)`, `F/V -> fv_open (30)`, and `TH/L -> th_open (31)` consonant release pops (while nasal `M` stays cleanly sealed), slow-in vowel apex dwells (`28–34 ms`), and soft unhurried closing releases (`23–27 ms`); holds soft parted shapes across `< 140 ms` mid-phrase valleys instead of flapping shut, rests open-mouthed donor poses (Wilson Poses 1 & 5) cleanly closed on `mbp`/`proud_mbp` when silent, adds emotion-coupled respiratory cadence + reprimand lean-in + post-speech relief exhale, and adds subtle deep-inhale idle listening breath parting.
  - **5-stage optical-flow cel blinks & corneal/spectacle parallax** (`open -> 20% -> 40% -> 55% half_blink -> 80% -> 100% closed`) with accent-timed random blink suppression during peak syllables, eyes-lead-head saccade anticipation (`~50 ms`), upward-gaze eyelid/brow lift (`<= 1.0 px`), curved-cornea catchlight parallax + cockpit tint, spectacle-to-eye glass separation parallax, and involuntary startle flinch-blinks on hits/cannon fire for Gunner and Loader (Commander and Driver wear opaque sunglasses and never blink).
  - **Calm 3-stage phrase-level upper-face acting cels** (`brow_up`, `squint`, `glare`, plus Col. Wilson's asymmetric `skeptical_brow`) gated by a strict anti-flap state machine (`0.85s` to `1.05s` minimum hold, `1.55s` post-raise cooldown).
  - **Whole-lower-face anatomical coupling & Wilson climax plates**: jaw-hinged chin drop (`<= 2.2 px`, guarded off Driver's boom mic) with `<= 2.5%` ink-protected under-chin AO shadow, `<= 1.4 px` cheek and nasolabial-fold pull coupled to mouth spread/pucker (`u_comic_cheek`) plus subtle wry micro-asymmetry, mustache/upper-lip micro-lift (`<= 1.6 px` on Commander & both Wilsons), lower-eyelid cheek lift on proud smiles, Commander `cheek_grit`, per-character acting signatures, and dedicated pose-locked climax expression plates on Col. Wilson Poses 3, 4, and 5 (Classic White & EGA Black).
- **Exact word-level + 25 Hz spectral & F0 pitch acoustic alignment** (`tools/align_vance_words.py`):
  - Aligns all 864 crew and Wilson voice WAVs locally via `whisper-cli` (`ggml-base.en.bin`) into `local-art/pc-vance-v1/speech_timings.json` (`words: [[t0, t1, word], ...]`) alongside 25 Hz RMS `energy`, high-frequency sibilant burst (`sib`, `> 3.2 kHz`), formant brightness (`tilt`), and speaker-normalized vocal `F0` pitch contour (`pitch`) arrays.
  - `pc_vance_phonetics.gd` and `pc_vance_engine.gd` expand numeric bearings (`048`, `215`) and alphanumeric military designations (`M113`, `T80`, `M1A1`, `BMP2`), snap sibilants and vowels to real spectral features, and drive natural rising-pitch chin/eye lifts and falling-pitch authoritative nods directly from the voice actor's pitch curve.
- **Steady QuasiRay-inspired cockpit GI** (`pc_vance_portrait.gdshaderinc`):
  - Bespoke 1989 comic M1 Abrams turret/hull interiors (`local-art/pc-vance-v1/backgrounds/`) with wide-radius (`0.028` UV) macro-curvature diffuse lighting, steady station console bounce, 2-tap screen-space cast shadows onto the armored bulkhead, jet-black ink protection, and strictly head-motion-driven sunglasses reflections (zero surging or pulsing lights).
- **Motion coupling & hit/damage jostling**:
  - Live tank speed (`speed_display`) and hull dynamics (`tactical_dynamics.shift`) drive cabin rumble smoothly above `2 mph` and drop to zero road jiggle when stationary or near-stationary (`<= 2 mph`).
  - Incoming shell impacts, subsystem damage warnings, main-gun cannon fire, and coax machine gun bursts (`pc_audio.gd` `combat_impulse`) physically jostle speaking and visible crew even when parked.
- **Col. Wilson desk & chair alignment**:
  - Two-part articulation moves Wilson's head on slow $C^2$ overdamped springs above his collar while pinning his forearms to the desk blotter (`desk_pin`), with localized gesture emphasis (`u_comic_gesture`) on Poses 1, 4, and 5 and subtle frustrated shake/sigh on Pose 2 (facepalm).
  - Under VANCE living mode, `pc_frontend_art.gd` applies chair- and torso-locked `WILSON_LOCKED_RECTS` across all six poses (`0..5`) so Wilson's chair, shoulders, and desk placement stay sub-pixel locked between pose switches; Reduced Motion restores each template's original `office.json` rectangle for exact static parity.

## Runtime vs Authoring Layout

- **Shipped runtime pack** (`local-art/pc-vance-v1/`, allowlisted in `tools/package/allowlist.json` `"private"`):
  - `catalog.json`, `speech_timings.json`, `atlases/*.png` (14 files), `expressions/*.png` (46 files), `backgrounds/*.png` (4 files), `maps/*.png` (32 files).
- **Authoring-only intermediates (excluded from standalone/private bundles)**:
  - `local-art/pc-vance-v1/comic_visemes_raw/`, `local-art/pc-vance-v1/neural/`, `dental_atlas.png`, `lash_atlas.png`.

## Verification

```sh
./tools/godot.sh --headless --path godot --script res://tests/test_pc_vance_portraits.gd
./tools/godot.sh --path godot --script res://tests/test_pc_vance_portraits.gd -- --native --output artifacts/pc-vance-comic-qa-v10
```
