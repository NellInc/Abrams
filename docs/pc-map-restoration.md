# Source-shaped map and mission frame

`pc_map_art.gd` supplies a resolution-independent FRAME surround for the original
START and END screens. It replaces the bevel, green inset rule and all twelve
fasteners. The original content rectangle `(10,10,300,166)` remains untouched. The
lower patterned strip `(0,187,320,13)` is rebuilt as a continuous matte-metal
surface only after its complete original bytes pass the border fingerprint. Original frontend typography can render
above it independently. The surround and footer are implemented; dynamic tactical map contents retain
their separately documented rendering paths.

## Source custody and Genesis correspondence

The resource is the fingerprinted `GAME/FRAME`, decoded through the existing
resource/packed-plate implementation. Original START at `0000:0be1` calls loader
`0760:07fa` with DS:02d0, and END at `0000:02e4` calls `0477:0802` with DS:03aa.
Both strings are `frame`. `pc_map_frame_oracle.py` executes each unchanged
argument block in an isolated CPU, stopping before file loading; it also verifies
each original far-call target. This proves the source reference rather than a
full-screen live rendering path.

The twelve PC fasteners occupy four rotated forms of one exact 5x5 motif. The
same 25-pixel geometry occurs ten times in the existing original Genesis commander
donor after matching its grayscale palette roles. The source catalog records all
twelve placements, quarter turns, ten donor matches and hashes. The vector drawing
retains the original fastener position and lighting orientation and uses the
Genesis gray/white palette. No new bitmap texture or world model is introduced.

`build_pc_map_frame_catalog.py` reproduces the catalog under
`local-art/pc-map-frame-v1`. Runtime loading validates catalog, source executable,
FRAME and donor hashes. Each displayed frame must exactly match the complete
source border, including the footer, before any replacement appears.
Wrong programs, stale supplied frontend program identity, partial borders,
changed pixels and unsupported image formats clear the replacement. The module
reads no gameplay, campaign or tactical object state.

## Existing map domain and remaining work

The manual describes two commander overhead views, selected by Z: whole scenario
and local close-up. Source inspection identifies SIM `11b0` as the overview
refresh wrapper, `0f6a` as its 144x96 rectangle at `(16,63)` with 3x2 cell draws,
and `10de` as the pixel-marker save/restore and current marker draw route. `11ea`
selects the close-up path at `0ee8` when DS:799f is nonzero; its explicit two-line
marker calls are at `1263` and `1279`. The keyboard handler at `2002..2012` toggles
that original byte and requests the original refresh. These source findings do
not establish a fresh live trace or permission to disclose unseen entities.

The current observer does not provide complete source-command identity for these
map draws. A future dynamic map implementation needs observed original draw
commands and page/scanout pairing, then exact current-pixel verification of the
complete map region. Terrain, object visibility, marker colour/blink and zoom must
remain source-selected. Inferred markers from colours or fresh game-state reads
would weaken the existing visibility guarantee. Both dynamic map views therefore
remained original pixels in this pass. (Superseded: see the source-owned vector
path and Tactical cartographic sections below. The overview is now rendered from
observed source draws; local-view terrain and contacts remain the original
raster.)

## Validation

- Original isolated argument-block oracle: 2 cases pass.
- Python catalog/custody/full-border tests: 2 pass.
- Godot headless acceptance/mutation checks: 18 pass.
- Native Compatibility rendering: 28 checks pass at 1280x800 and 1920x1200;
  every content pixel matches nearest-neighbour original bytes, and the guarded
  footer renders at native resolution.
- The native screenshot was visually inspected for fastener placement, rule width,
  clean frame borders and retained text. This is author review, not independent
  human design acceptance or integrated live gameplay proof.

Evidence: `artifacts/finish-20260928/maps/`; integration hooks and remaining
boundaries are recorded in `artifacts/finish-20260928/map-report.md`.

## Dynamic commander maps, source-owned vector path

`pc_dynamic_map.py` observes the original overview clear and line calls at
`0F73`, `1011`, `102C`, the overview player dot at `1197`, and the local player
mark at `1263` and `1279`. `abrams_trace.h` events 43 to 45 carry those visible draw
arguments and a completed 144×96 map readback. These hooks read the original
stack, rendering mode, page and planar framebuffer only. They introduce no guest
writes, new simulation, hidden object lists, or checkpoint fields.

The overview intentionally consists of 3×2 cells. The local player mark consists
of two horizontal 2-pixel lines. `pc_dynamic_map_art.gd` renders those exact
source-colour rectangles at the presentation resolution. It preserves the
original grid style. Local terrain and contacts remain the complete original
map raster: the exported commander draw-pass camera covers the periscope, not
the local map. No inferred additional map detail is introduced.

The observer reconstructs every overview pixel from the observed clear/cells/dot
and rejects a mismatch. Local observations verify both mark lines. Both modes
require complete map RGB equality with the scanout-paired framebuffer before
export. Godot checks the full-region hash and independently rasterizes the
proposed vector rectangles back onto the original map before drawing. Missing
entries after a mid-draw attachment fall back until a complete draw is observed.
The map never selects targets or reveals positions beyond original visible ink.

## Tactical cartographic presentation

`pc_tactical_map.gd` reuses the complete-raster custody gate and adds strict
cell-row/player-line shape checks before presenting the map after Tactical's
general HUD shader. The original map texture and proof remain immutable. The
presentation reconstructs the original OVERVIEW 48×48 terrain cells from the
observed background and cell draws, excluding the player dot. LOCAL retains its
144×96 raster and protects the player footprint plus its recognition stencil.
The current source-selected player ink is drawn last, including black.

Continuous shared-patch contours replace stair steps along roads, riverbanks
and terrain boundaries. Only two-class, non-diagonal 2×2 patches are contoured;
diagonal, multi-class, unknown-ink and small-component patches retain their
original shape. Every shared edge crosses at the same midpoint. Quintic Hermite
arcs (the cubic's edge midpoints and endpoint tangents, plus zero endpoint
curvature where the next patch is straight) round bends and endcaps within the original corner's half-cell, meeting
neighbouring straight edges tangentially. Diagonal continuations remain straight
rather than acquiring repeated scallops. These bounded curves retain finite
cell-centre cores and cardinal corridors, preserving the original
region connections, holes and separate junctions. Antialiasing is capped at
0.06 cell distance so it cannot consume those cores. Roads have fine casings
and water has a restrained bank highlight. These are surface styling, not new
features or additional map information.

LOCAL's exact, screen-phased black/brown and gray/brown checker recipes can
become continuous earth materials. The recipes match original material words
17 (`1792,7`) and 26 (`1795,775`), with parity defined by
`tools/pc_materials.py`, including crop origin `(16,63)`. Only complete 2×2
periods in cardinally connected coverage of at least 16 unique pixels qualify.
This is an exact-pattern presentation heuristic, not proof that an individual
region belongs to a hill: local object identity is not exported. It deliberately
replaces the original stipple texture; unmatched, tiny and protected ink keeps
its original appearance. No majority filter, hidden-unit lookup or new object
classification is used. Cached surfaces exclude player blinking from their
identity. Missing or invalid evidence clears the replacement immediately.
Protected patches retain their nearest-cell shape and styled palette without
restoring neighbouring stipple. Only LOCAL's player stencil reads the raw crop,
at explicit texel centres so shared WebGL sampler filtering cannot blend palette
indices into unrecognised colours.

LOCAL and OVERVIEW labels come from the verified original mode. The small
plotting grid has no distance or coordinate claims. Unrecognised RGB receives
no palette substitution.

Working if: both modes retain every visible source feature, changing marker
colours including black stays source-selected, small contacts remain visible,
stale evidence removes the new map immediately, and Restored/Modernized keeps
the existing rendering path.

Root integration: create a `pc_dynamic_map_art.gd` child in the authored tandem
path, clear it when clearing presentation, and call `set_frame(source,
presentation)`. It consumes `presentation.dynamic_map`, and the original source
texture remains underneath. Its local mode draws only the player mark; its
other pixels are transparent. Do not apply the module in Original mode.

Checks:

```
.runtime/pc-analysis-venv/bin/python tools/pc_dynamic_map_oracle.py --output artifacts/finish-20260928/maps/dynamic-oracle.json
python3 -m unittest tests.test_pc_dynamic_map tests.test_pc_render_trace
./tools/godot.sh --headless --script res://tests/test_pc_dynamic_map.gd -- --live
./tools/godot.sh --script res://tests/test_pc_dynamic_map.gd -- --native --live
```

The local live gate uses `tools/verify_pc_dynamic_map.py` separately in trace and
baseline modes from the same source-baseline mission-entry checkpoint. Its
455-frame keyboard route covers commander entry, both Z map toggles, station
exit and commander return. `--compare TRACE BASELINE` then checks the two
reports: identical RAM/video/input frames and stage states, both map modes
observed, and both core pins plus the trace header equal to the current
`.runtime/pc-core/abrams-trace.json` receipt. It prints the parity JSON and exits
non-zero on any mismatch, so evidence captured against an earlier core fails.
This short gate does not renew long endurance evidence obtained against an
earlier core.

For complete paired-presentation integration, capture to
`artifacts/finish-20260928/maps/live-integration` with the verifier above, then add
`--integrated` to the Godot test command. The integration fixture retains the
original program and full presentation, including actual masks and world pass.
The test runs the real tandem child, replays that world, and checks EGA/Genesis
clearing plus exact Upscaled packet/native-pixel restoration after each switch.
