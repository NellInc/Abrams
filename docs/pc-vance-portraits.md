# Comic-Native VANCE Living Portraits

Abrams adapts the VANCE portrait animation pipeline to the remaster's 1989 comic-inked crew and Colonel Wilson portraits (`godot/scripts/pc_vance_engine.gd`, `godot/scripts/pc_vance_phonetics.gd`, `godot/scripts/pc_vance_portrait.gdshaderinc`). Original DOS/EGA pixels, coverage masks, dialogue boxes, and simulation timing remain authoritative. Enabling Reduced Motion restores bit-exact static donor artwork immediately (`vance_enabled = false`).

## Architecture

- **16x16 (`2560x2560`, 256-tile @ `160x160`/tile, supersampled from `256x256`) dense comic + optical-flow interstitial atlases** (`tools/generate_comic_visemes.py`, `tools/build_comic_atlases.py`):
  - **236 distinct crisp mouth positions per actor** (`0=rest`, 40 hand-inked Nano Banana 3 key plates, plus 195 forward-backward consistency-gated elastic DIS optical-flow interstitial tiles across 65 articulatory edges with mustache anchoring and `max_shift=4` alignment), curated at runtime to use only visually verified natural plates with zero grotesque/screaming frames.
  - **1989 OVA Anime Kuchipaku & Locked 24 fps Cel Cadence** (`pc_vance_engine.gd`, `pc_vance_phonetics.gd`): all portrait animations are clocked to exact **24 fps** (`ANIM_FPS := 24.0`, `ANIM_DT := 1/24 s`). Live playback renders **100% pure single hand-drawn NB3 cels** (`vis_blend = 0.0`, `vis_a <= 40`, zero optical-flow warps and zero banned/grotesque plates), stepping **on ones (`41.7 ms`)** through hand-drawn passing cels (`part_1`, `part_2`, `mid_round`, `oo_mid`, `proud_part_2`, `proud_oh`) and holding **on twos (`83.3 ms`)** on key mouth poses. Real 25 Hz WAV loudness drives syllable aperture tiers while phonetics selects the shape family, gated by a strict Schmitt silence trigger (`>= 0.13` onset, `< 0.08` for 2 ticks to close) so silent gaps and Whisper-padded edges stay cleanly closed.
  - **Solid Anime Cel Ink & Unified Desk-Pinned Wilson Layer** (`pc_vance_portrait.gdshaderinc`): zero rubber-skin UV warps and zero neck-splitting distortion (`split_head = false` on Col. Wilson so head and shoulders move as one crisp desk-pinned cel with calm breathing and purposeful emphasis nods); crisp 4-frame hand-drawn anime blinks (`open -> 238 [1f] -> 240 [2f] -> 238 [1f] -> open`), pure hand-drawn upper-face acting plates (`243/246/249/252/255`) held calmly per phrase, and locked viewer eye contact during speech (`<= 1.0 px` iris-core glances on pauses only).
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
