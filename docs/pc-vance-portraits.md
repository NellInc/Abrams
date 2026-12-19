# Comic-Native VANCE Living Portraits

Abrams adapts the VANCE portrait animation pipeline to the remaster's 1989 comic-inked crew and Colonel Wilson portraits (`godot/scripts/pc_vance_engine.gd`, `godot/scripts/pc_vance_phonetics.gd`, `godot/scripts/pc_vance_portrait.gdshaderinc`). Original DOS/EGA pixels, coverage masks, dialogue boxes, and simulation timing remain authoritative. Enabling Reduced Motion restores bit-exact static donor artwork immediately (`vance_enabled = false`).

## Architecture

- **16x16 (`2560x2560`, 256-tile @ `160x160`/tile, supersampled from `256x256`) dense comic + optical-flow interstitial atlases** (`tools/generate_comic_visemes.py`, `tools/build_comic_atlases.py`):
  - **236 distinct crisp mouth positions per actor** (`0=rest`, 40 hand-inked Nano Banana 3 key plates covering neutral, proud, stern, and alarmed half-way shapes, plus 195 occlusion-aware bidirectional DIS optical-flow interstitial tiles across 65 canonical articulatory edges) — >10x denser than v11, rendered as 100% pure single ink tiles per frame (`vis_blend = 0.0`, zero semi-transparent ghost smear).
  - **Anti-flapping fluid trajectory engine** (`pc_vance_engine.gd`): BFS shortest-path traversal along the articulatory graph keeps connected syllables flowing smoothly across coarticulated interstitials, holds relaxed parted shapes during brief `< 140 ms` mid-phrase valleys instead of flapping shut to rest, guarantees arrival holds on iconic `M/B/P`, `F/V`, `TH/L`, and `tight_oo` consonants, and finishes every line with a `90 ms` lip-seal settle + `0.4 s` held eye contact.
  - **5-stage optical-flow cel blinks** (`open -> 20% -> 40% -> 55% half_blink -> 80% -> 100% closed`) with gaze-coupled downward eyelid follow-through and involuntary startle flinch-blinks on hits/cannon fire for Gunner and Loader (Commander and Driver wear opaque sunglasses and never blink).
  - **Calm 3-stage phrase-level upper-face acting cels** (`brow_up`, `squint`, `glare`, plus Col. Wilson's asymmetric `skeptical_brow`) gated by a strict anti-flap state machine (`0.85s` to `1.05s` minimum hold, `1.55s` post-raise cooldown).
  - **Subtle anatomical micro-coupling & character signatures**: jaw-hinged chin drop (`<= 2.2 px`, guarded off Driver's boom mic), mustache/upper-lip micro-lift (`<= 1.6 px` on Commander & both Wilsons), lower-eyelid cheek lift on proud smiles, pre-speech breath parting, Commander `cheek_grit` clench, and distinct gaze/nod/breath acting signatures per crew member and Col. Wilson.
- **Exact word-level + 25 Hz spectral acoustic alignment** (`tools/align_vance_words.py`):
  - Aligns all 864 crew and Wilson voice WAVs locally via `whisper-cli` (`ggml-base.en.bin`) into `local-art/pc-vance-v1/speech_timings.json` (`words: [[t0, t1, word], ...]`) alongside 25 Hz RMS `energy`, high-frequency sibilant burst (`sib`, `> 3.2 kHz`), and formant brightness (`tilt`) arrays.
  - `pc_vance_phonetics.gd` expands numeric bearings (`048`, `215`) and alphanumeric military designations (`M113`, `T80`, `M1A1`, `BMP2`) into full spoken phoneme sequences and snaps sibilants and rounded/open vowels directly to real spectral features.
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
