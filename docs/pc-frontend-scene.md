# Opening scenario preview

The opening scenario selector uses START's separate `ANIM.TBL` renderer.
Previously only its typography and FRAME surround were upgraded. The scenery
now participates in Upscaled and Modern while the PC executable continues to
own every selection, animation step and input.

## Source binding

The observer pins START.EXE, ANIM.TBL and SHAPE.TBL. Read-only callbacks copy
completed draw data and backing VGA planes without changing guest memory,
registers, VGA latches or emulated cycles. Native hooks are stateless, so the
observer checkpoint ABI remains unchanged. Rebuild the trace core to obtain
`frontend_scene_schema: 1`.

Every replayed polygon uses the original chosen primitive, actual matrix,
camera, palette, painter order and clip. Computed vertices are checked against
the original transformed vertex buffers. A pass whose vertices or polygon size
disagree, or whose guest pointers reach past the snapshot, is dropped and the
menu keeps its original pixels; since 2 November 2026 it no longer ends Play.
Twenty-one ANIM scenery shapes have
exactly matching geometry and face colours in SHAPE.TBL; these reuse the
existing Modern scenery. ANIM-only tank components retain their own geometry,
rendered at high resolution, without being mistaken for gameplay shape IDs.

The overlay activates on the pixel-verified main menu and scenario panel.
The main menu requires all four original labels in their exact source rectangles
and pairs the complete 300 by 154 scenery region. The scenario panel retains
its smaller 300 by 98 preview. Unknown/partial menus and overwritten scenery
stay original. Every exposed
preview pixel must match a completed original draw. The separately verified
cursor is excluded from that comparison and retained above the replacement.
Missing observations, changed pixels and other screens retain original video.
The first preview frame sizes both colour and ownership viewports before mesh
construction, preventing missing bridge lines or tree silhouettes.

EGA remains untouched. Genesis keeps its existing donor/fallback behaviour.
Upscaled replays the source geometry; Modern also applies the existing material
and scenery refinements. There is no Genesis counterpart substituted for this
PC-specific animated preview.

### Tactical preview finishes

The verified non-playable START preview can show the original crossing
with a fuller steel section. This is the only exception to the source
silhouette limit. The viewer grants permission for a paired START sample
without a SIM state. Replaying a graphics choice or a resize preserves that
decision. The mesh cache distinguishes the two paths. Draw data alone cannot
enable the preview.

In START, the raw camera Y and the observed local Y run in the same
direction. The surface shaders and foliage use the opposite Y for their
material coordinates. Modern and Tactical therefore reflect the START
eye's Y once when making the shared material map. This keeps the road,
grass and sunlight fixed as the camera moves. The road junction stays at
(-2048, 6144) and the crossing at (-2048, 2048) in those coordinates.
The inverse basis, projection, original sample and SIM convention stay
unchanged.

`pc_menu_bridge.gd` requires the complete observed ANIM 19 to scenery 46
mapping, its twelve members, deck, shared joints, source colours and valid
pose. The member axes, feet, original projection and crossing remain fixed.
The shader follows the rounded positions in each frame. Flanged steel,
plates, rails, kerbs and masonry sit above the same grade as the approaches.
The wearing surface joins the four original deck corners with no vertical
face at either end. A buried face would still paint over the approach
because terrain is an underlay. The deck carries the same filtered asphalt
as the approaches. Soft contact reaches the verges and water,
while later painters and other original actors remain protected.

The four moving ANIM pieces keep their own face commands and original
strokes, with a local, face-aligned finish instead of enlarged black edges.
There is no new motion clock. Missing or inconsistent observations retain
the existing fallback. Menu panels, pointers and choices still belong to
the original. This geometry is never applied to a simulation frame.

Working if: both landmarks stay fixed through the turn, the source
corners and the rendered approach meet at grade,
an incomplete scene or an ordinary replay clears the larger crossing,
and switching back reuses the assembly. Both the six-mode selector test
and the graphics replay test check these boundaries.

## Regression checks

Generate the original menu route using `tools.capture_pc_menu_text` in baseline
and trace modes, then compare the report's complete `records` arrays. The route
covers all eight mission choices, time and skill changes, leaving the selector,
campaign/name entry, information and original exit.

```sh
python3 -m unittest tests.test_pc_frontend_scene tests.test_pc_frontend_text
python3 -m tools.capture_pc_menu_text --mode baseline --output artifacts/scene-baseline
python3 -m tools.capture_pc_menu_text --mode trace --output artifacts/scene-trace \
  --compare artifacts/scene-baseline/report.json
ABRAMS_GODOT_BACKGROUND=1 \
./tools/godot.sh --audio-driver Dummy --script res://tests/test_pc_frontend_scene.gd -- \
  --native --fixture "$PWD/artifacts/scene-trace/report.json"
```

The test checks all six graphics modes (EGA, EGA Upscaled, Genesis, Upscaled,
Modern and Tactical), pixel-exact EGA, unchanged
high-resolution menu panels, scene clearing, first-frame ownership dimensions
and the existing quarter-source-pixel Modern anchor tolerance.
`tools/validate.sh` runs this replay headless by default and natively with
`VALIDATE_NATIVE=1`, both with
`--fixture artifacts/intro-menu-20260930/trace/report.json`.

Working if: the run prints `PC_FRONTEND_SCENE: N checks, 0 errors, N selectors,
8 missions` for all six modes.
