# Comic-Native VANCE Living Portraits

Abrams adapts the VANCE portrait animation pipeline to the remaster's 1989 comic-inked crew and Colonel Wilson portraits (`godot/scripts/pc_vance_engine.gd`, `godot/scripts/pc_vance_phonetics.gd`, `godot/scripts/pc_vance_portrait.gdshaderinc`). Original DOS/EGA pixels, coverage masks, dialogue boxes, and simulation timing remain authoritative. Enabling Reduced Motion restores bit-exact static donor artwork immediately (`vance_enabled = false`).

## Architecture

- **16x16 (`2560x2560`, 256-tile @ `160x160`/tile, supersampled from `256x256`) dense comic + optical-flow interstitial atlases** (`tools/generate_comic_visemes.py`, `tools/build_comic_atlases.py`):
  - **236 distinct crisp mouth positions per actor** (`0=rest`, 40 hand-inked Nano Banana 3 key plates, plus 195 forward-backward consistency-gated elastic DIS optical-flow interstitial tiles across 65 articulatory edges with mustache anchoring and `max_shift=4` alignment), curated at runtime to use only visually verified natural plates with zero grotesque/screaming frames.
  - **Locked 24 fps fluid cel cadence & strict acoustic silence gating** (`pc_vance_engine.gd`, `pc_vance_phonetics.gd`): all portrait animations are clocked to exact **24 fps** (`ANIM_FPS := 24.0`, `ANIM_DT := 1/24 s`) with a per-portrait accumulator so motion stays rock-solid across 30/60/120 Hz viewports. A strict Schmitt-trigger acoustic voice-activity gate (`>= 0.14` onset, `< 0.08` for 2 ticks to close) prevents unprompted mouth movement during leading/trailing silence or Whisper-padded gaps (e.g. `wilson_classic_062` leading silence), while a continuous ease-in/ease-out fractional cursor glides through all 3 optical-flow interstitials per edge (`< 1.5 px` adjacent-neighbor Hermite blend, zero dead-stop freezes, zero ghosting).
  - **Solid comic ink (zero rubber-skin UV warps) & smooth multi-stage upper-face cels** (`pc_vance_portrait.gdshaderinc`): zero skin-stretching UV deformation on cheeks, chin, moustache, brows, or Wilson's hands so 1989 ink lines stay rock-solid; smooth 5-stage optical-flow cel blinks (`236..240`, no downward-nod eyelid flicker), smooth 3-stage phrase-level upper-face acting cels (`brow_up`, `squint`, `glare`, `skeptical_brow`, Commander `cheek_grit`) with long calm holds (`1.6-2.0 s`), slow iris-core-only gaze (`<= 1.2 px`, 4-6 s holds), and pose-locked climax expression plates on Col. Wilson Poses 3, 4, and 5.
- **Exact word-level + 25 Hz spectral & F0 pitch acoustic alignment** (`tools/align_vance_words.py`):
  - Aligns all 864 crew and Wilson voice WAVs locally via `whisper-cli` (`ggml-base.en.bin`) into `local-art/pc-vance-v1/speech_timings.json` (`words: [[t0, t1, word], ...]`) alongside 25 Hz RMS `energy`, high-frequency sibilant burst (`sib`, `> 3.2 kHz`), formant brightness (`tilt`), and speaker-normalized vocal `F0` pitch contour (`pitch`) arrays.
  - `pc_vance_phonetics.gd` and `pc_vance_engine.gd` expand numeric bearings (`048`, `215`) and alphanumeric military designations (`M113`, `T80`, `M1A1`, `BMP2`), snap sibilants and vowels to real spectral features, and drive natural rising-pitch chin/eye lifts and falling-pitch authoritative nods directly from the voice actor's pitch curve.
- **Steady QuasiRay-inspired cockpit GI** (`pc_vance_portrait.gdshaderinc`):
  - Bespoke 1989 comic M1 Abrams turret/hull interiors (`local-art/pc-vance-v1/backgrounds/`) with wide-radius (`0.028` UV) macro-curvature diffuse lighting, steady station console bounce, 2-tap screen-space cast shadows onto the armored bulkhead, jet-black ink protection, and strictly head-motion-driven sunglasses reflections (zero surging or pulsing lights).
- **Motion coupling & hit/damage jostling**:
  - Live tank speed (`speed_display`) and hull dynamics (`tactical_dynamics.shift`) drive slow, weighted low-frequency M1 Abrams suspension heave (`0.85-2.05 rad/s`, zero high-frequency vibration) above `2 mph` and drop to zero road sway when stationary or near-stationary (`<= 2 mph`).
  - Incoming shell impacts, subsystem damage warnings, main-gun cannon fire, and coax machine gun bursts (`pc_audio.gd` `combat_impulse`) physically jostle speaking and visible crew even when parked.
- **Col. Wilson desk & chair alignment**:
  - Two-part articulation moves Wilson's head on slow $C^2$ overdamped springs above his collar while pinning his forearms to the desk blotter (`desk_pin`) with zero hand/shirt UV distortion, and subtle frustrated shake/sigh on Pose 2 (facepalm).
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
