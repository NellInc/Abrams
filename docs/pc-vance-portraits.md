# Comic-Native VANCE Living Portraits

Abrams adapts the VANCE portrait animation pipeline to the remaster's 1989 comic-inked crew and Colonel Wilson portraits (`godot/scripts/pc_vance_engine.gd`, `godot/scripts/pc_vance_phonetics.gd`, `godot/scripts/pc_vance_portrait.gdshaderinc`). Original DOS/EGA pixels, coverage masks, dialogue boxes, and simulation timing remain authoritative. Enabling Reduced Motion restores bit-exact static donor artwork immediately (`vance_enabled = false`).

## Architecture

- **6x5 (`3072x2560`, 30-tile) hand-inked comic atlases** (`tools/generate_comic_visemes.py`, `tools/build_comic_atlases.py`):
  - **23 mouth shapes** (`0=rest` plus 22 hand-inked Nano Banana 3 tiles), including smiling consonants (`proud_mbp`, `proud_fv`, `proud_th_l`), emotion-colored stern `grit_ee` and alarmed `alarmed_aa`, and tight forward-pursed `tight_oo`.
  - **4-stage hand-inked cel blinks** (`open -> half_blink -> blink -> half_blink -> open`) with gaze-coupled downward eyelid follow-through and involuntary startle flinch-blinks on hits/cannon fire for Gunner and Loader (Commander and Driver wear opaque sunglasses and never blink).
  - **Calm phrase-level upper-face acting cels** (`brow_up`, `squint`, `glare`, plus Col. Wilson's asymmetric `skeptical_brow` for sarcastic/questioning lines) gated by a state machine (`0.68s` to `0.85s` minimum hold, `1.35s` post-raise cooldown, `130ms` rise / `190ms` settle) so eyebrows shift naturally on clauses rather than flapping on rapid syllables.
  - **Subtle anatomical micro-coupling**: jaw-hinged chin drop (`<= 2.2 px`, guarded off Driver's boom mic) on wide open vowels, lower-eyelid cheek lift on proud smiles, pre-speech breath parting (`inhale_part`), stressed-syllable 25 Hz RMS peak snapping inside Whisper word spans, and Commander `cheek_grit` clench beneath sunglasses.
- **Exact word-level forced alignment** (`tools/align_vance_words.py`):
  - Aligns all 864 crew and Wilson voice WAVs locally via `whisper-cli` (`ggml-base.en.bin`) into `local-art/pc-vance-v1/speech_timings.json` (`words: [[t0, t1, word], ...]`) alongside 25 Hz acoustic RMS energy envelopes.
  - `pc_vance_phonetics.gd` expands numeric bearings (`048`, `215`) and alphanumeric military designations (`M113`, `T80`, `M1A1`, `BMP2`) into full spoken phoneme sequences.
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
  - `catalog.json`, `speech_timings.json`, `atlases/*.png` (14 files), `expressions/*.png` (40 files), `backgrounds/*.png` (4 files), `maps/*.png` (32 files).
- **Authoring-only intermediates (excluded from standalone/private bundles)**:
  - `local-art/pc-vance-v1/comic_visemes_raw/`, `local-art/pc-vance-v1/neural/`, `dental_atlas.png`, `lash_atlas.png`.

## Verification

```sh
./tools/godot.sh --headless --path godot --script res://tests/test_pc_vance_portraits.gd
./tools/godot.sh --path godot --script res://tests/test_pc_vance_portraits.gd -- --native --output artifacts/pc-vance-comic-qa-v10
```
