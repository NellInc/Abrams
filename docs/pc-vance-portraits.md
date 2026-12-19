# Comic-Native VANCE Living Portraits

Abrams adapts the VANCE portrait animation pipeline to the remaster's 1989 comic-inked crew and Colonel Wilson portraits (`godot/scripts/pc_vance_engine.gd`, `godot/scripts/pc_vance_phonetics.gd`, `godot/scripts/pc_vance_portrait.gdshaderinc`). Original DOS/EGA pixels, coverage masks, dialogue boxes, and simulation timing remain authoritative. Enabling Reduced Motion restores bit-exact static donor artwork immediately (`vance_enabled = false`).

## Architecture

- **100% Flow-Free 16x16 (`2560x2560`, 256-tile @ `160x160`/tile) Pure Hand-Inked NB3 Anime Atlases** (`tools/generate_comic_visemes.py`, `tools/generate_anime_inbetweens.py`, `tools/build_comic_atlases.py`):
  - **75 distinct pure hand-inked NB3 mouth positions per actor** (`0=rest`, 40 key mouth plates `1..40`, plus 34 2-reference hand-inked NB3 50% midpoint cels `41..74` across every clean articulation edge, with zero optical flow and zero crossfade ghosting), plus **8-stage monotonically sorted hand-inked NB3 blinks (`200..207`)**, **8-stage upper-face acting cels** (`brow_up 208..215`, `glare 216..223`, `squint 224..231`, `skeptical_brow 232..239`, `cheek_grit 240..247`), and **4-stage drawn eye gaze cels (`248..251`)**.
  - **1989 OVA Anime Kuchipaku & Locked 24 fps Cel Cadence** (`pc_vance_engine.gd`, `pc_vance_phonetics.gd`): all portrait animations are clocked to exact **24 fps** (`ANIM_FPS := 24.0`, `ANIM_DT := 1/24 s`). Live playback renders **100% pure single hand-drawn NB3 cels** (`vis_blend = 0.0`, `vis_a <= 74`, zero optical-flow warps and zero banned/grotesque plates), stepping **on twos (`83.3 ms`)** through at most one hand-inked passing midpoint and holding **on threes (`125 ms`)** on landed vowel/consonant poses for rock-solid, readable anime articulation without lower-face boil. Real 25 Hz WAV loudness drives syllable aperture tiers while phonetics selects the shape family, gated by a strict Schmitt silence trigger (`>= 0.13` onset, `< 0.08` for 2 ticks to close) so silent gaps and Whisper-padded edges stay cleanly closed.
  - **Expression-Compatible Upper-Face & Unified Desk-Pinned Wilson Layer** (`pc_vance_portrait.gdshaderinc`, `pc_frontend_art.gdshader`): zero rubber-skin UV warps and zero neck-splitting distortion (`split_head = false` on Col. Wilson); neutral upper-face acting/gaze tiles never overwrite incompatible `alarmed` or `proud` expression plates (preserving hand-painted worried/smiling eyes and brows while running clean 8-stage blinks).
- **Batched Hand-Inked Col. Wilson Hand & Arm Cel Animation** (`tools/generate_wilson_arm_frames.py`, `pc_frontend_art.gdshader`, `pc_frontend_art.gd`):
  - **48 pure hand-inked NB3 Wilson arm/hand frames** (`24` Classic White + `24` EGA Black, generated from 12 batched `2x2` magenta-chroma sheets with sub-pixel torso registration and edge despill): two `5x4` (`1440x2048`) premultiplied-RGBA right-arm atlases (`wilson_{classic,ega}_arm_atlas.png`) plus eight full-body `0<->2` facepalm transition frames (`wilson_{classic,ega}_fp_{0..3}.png`).
  - Composited cleanly in `320x200` office space with a collar-safe two-zone seam (`y=95..103`) so Wilson's head, glasses, collar insignia, chest ribbons, chair, and left arm stay rock-solid while his right arm animates decisively across pose transitions (`0<->1`, `0<->3`, `3<->4` pistol holster draw, `0<->5` thumbs-up, `0<->2` facepalm) and calm, weighty military emphasis beats during speech (`1.25-1.55 s` cooldown, `0.55-0.68 s` hold).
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
  - `catalog.json`, `speech_timings.json`, `atlases/*.png` (16 files: 14 portrait `16x16` face atlases + 2 Wilson `5x4` arm atlases), `wilson_arms/*.png` (8 facepalm transition frames), `expressions/*.png` (46 files), `backgrounds/*.png` (4 files), `maps/*.png` (32 files).
- **Authoring-only intermediates (excluded from standalone/private bundles)**:
  - `local-art/pc-vance-v1/comic_visemes_raw/`, `local-art/pc-vance-v1/wilson_arms_raw/`, `local-art/pc-vance-v1/neural/`, `dental_atlas.png`, `lash_atlas.png`.

## Verification

```sh
./tools/godot.sh --headless --path godot --script res://tests/test_pc_vance_portraits.gd
./tools/godot.sh --path godot --script res://tests/test_pc_vance_portraits.gd -- --native --output artifacts/pc-vance-comic-qa-v10
```
