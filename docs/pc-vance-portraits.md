# Comic-Native VANCE Living Portraits

Abrams adapts the VANCE portrait animation pipeline to the remaster's 1989 comic-inked crew and Colonel Wilson portraits (`godot/scripts/pc_vance_engine.gd`, `godot/scripts/pc_vance_phonetics.gd`, `godot/scripts/pc_vance_portrait.gdshaderinc`). Original DOS/EGA pixels, coverage masks, dialogue boxes, and simulation timing remain authoritative. Enabling Reduced Motion restores bit-exact static donor artwork immediately (`vance_enabled = false`).

## Architecture

- **100% Flow-Free 16x16 (`2560x2560`, 256-tile @ `160x160`/tile) Pure Hand-Inked NB3 Anime Atlases** (`tools/generate_comic_visemes.py`, `tools/generate_anime_inbetweens.py`, `tools/generate_crew_acting_cels.py`, `tools/generate_v22_subtle_frames.py`, `tools/build_comic_atlases.py`):
  - **107 distinct pure hand-inked NB3 mouth positions per actor** (`0=rest`, 40 key mouth plates `1..40`, 34 2-reference 50% midpoint cels `41..74`, plus 32 quarter-step spine cels `75..106`) packed with broadcast-tight lip-core masking (`1.36x` crew / `1.40x` Wilson), full moustache protection (`top_cut = cy - 0.56 * ry_up`), and per-channel affine (gain + bias) perimeter skin harmonization against each expression reference (`proud`, `stern`, `alarmed`), plus **8-stage monotonically sorted hand-inked NB3 blinks (`200..207`)**, crew alarmed blinks (`184..186`), and grounded tactical focus (`168..171`).
  - **1989 OVA Anime Dialogue Cadence & Locked 24 fps Engine** (`pc_vance_engine.gd`, `pc_vance_phonetics.gd`): all portrait animations are clocked to exact **24 fps** (`ANIM_FPS := 24.0`, `ANIM_DT := 1/24 s`). Live playback renders **100% pure single hand-drawn NB3 cels** (`vis_blend = 0.0`, zero optical-flow warps and zero banned/grotesque plates), stepping along the cohesive hand-inked key ladder (`<= 40`, strictly smiling `36/37/16/38/11` in proud mood) **on twos (`83.3 ms`)** with **3-frame (`117 ms`) syllable arrival holds**, aperture hysteresis deadbands, a `0.20 s` anti-ping-pong lock (`0` `A->B->A` reversals), and a calm Schmitt silence gate (`>= 0.11` onset, `< 0.04` for 5 ticks / `208 ms` to close).
  - **Rock-Solid Upper-Face Composure & Unified Desk-Pinned Wilson Layer** (`pc_vance_portrait.gdshaderinc`, `pc_frontend_art.gdshader`): zero rubber-skin UV warps and zero neck-splitting distortion (`split_head = false` on Col. Wilson); `alarmed` crew (Gunner & Loader) lock cleanly onto focused `#169` from frame 0 with `alarmed`-matched blinks (`184..186`), while proud, stern, sunglasses, and Col. Wilson stay locked on their pristine hand-painted expression plates punctuated only by smooth 8-stage lens-masked blinks (`200..207`).
- **Batched Hand-Inked Col. Wilson Hand & Arm Cel Animation** (`tools/generate_wilson_arm_frames.py`, `pc_frontend_art.gdshader`, `pc_frontend_art.gd`):
  - **160 pure hand-inked NB3 Wilson arm/hand frames** (`80` Classic White + `80` EGA Black, including 64 **desk-anchored, blue-binder-visible** cels so rounded elbows clear the desk and Pose 1 open-palm forearms clear the blue binder): two unified `8x9` (`1792x3528`) premultiplied-RGBA arm atlases (`wilson_{classic,ega}_arm_atlas.png`, slots `1..36` legacy, `37..40` reserve, `41..72` desk-anchored) plus `14` full-body `0<->2` facepalm transition frames (`7` per style: `wilson_{classic,ega}_fp_{0..6}.png`).
  - Premultiplied `lock_canonical_torso()` locks Wilson's red chair back (`y < 106, x >= 109`), collar eagle pin, silver name tag, and chest pocket to Pose 0 (`x=122..126` upper shader seam inside his olive torso, widening below `y=129` only for open-palm fingertips), couples arm UV sampling to Wilson's full desk-pinned rigid-body transform (`shift + roll + scale`), and drives **strictly monotonic 6-frame pose transitions on weighty anime twos (`83.3 ms/cel`, `arm_blend_t = 0.0`, zero ghosting)** (`classic`: `0->1 [41,42,43,44,46,47]`, `3->4 [53,54,55,58,59,60]`, `0->5 [61,62,63,66,67,68]`; `ega`: `0->1 [41,42,43,44,46,48]`, `3->4 [53,54,55,58,59,60]`, `0->5 [61,62,63,64,65,67]`) plus `0<->2` facepalm on twos, settling cleanly onto canonical pose art (`speaking_cycles = [0]`) during speech.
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
  - `catalog.json`, `speech_timings.json`, `atlases/*.png` (16 files: 14 portrait `16x16` face atlases + 2 unified `10x4` Wilson arm atlases), `wilson_arms/*.png` (14 facepalm transition frames), `crew_actions/*.png` (16 hand-inked crew nod/alert/brace action cels), `expressions/*.png` (46 files), `backgrounds/*.png` (4 files), `maps/*.png` (32 files).
- **Authoring-only intermediates (excluded from standalone/private bundles)**:
  - `local-art/pc-vance-v1/comic_visemes_raw/`, `local-art/pc-vance-v1/wilson_arms_raw/`, `local-art/pc-vance-v1/crew_actions_raw/`, `local-art/pc-vance-v1/neural/`, `dental_atlas.png`, `lash_atlas.png`.

## Verification

```sh
./tools/godot.sh --headless --path godot --script res://tests/test_pc_vance_portraits.gd
./tools/godot.sh --path godot --script res://tests/test_pc_vance_portraits.gd -- --native --output artifacts/pc-vance-comic-qa-v10
```
