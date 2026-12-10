# Tactical light: literature review and implementation

Nell asked (2 November 2026) for a review of the most resource-efficient ways to make
the game look its best through shaders, lighting and shadows, and for the chosen
techniques to be implemented. This file records the review, the choices made under this
project's constraints, the implementation and its evidence. The user-facing summary is
in [graphics-modes.md](graphics-modes.md#tactical-screen-space-light-local-2-november-2026).

## Constraints that decide the choice

- **Renderer.** Godot 4.7.2 Compatibility (OpenGL 3.3 / WebGL 2) natively and on the
  Web. There is no compute, there is one colour target per pass, and the scenery viewport
  exposes no depth texture as data. Scenery is one painter-ordered, unshaded triangle
  stream, gated per pixel by the original ownership mask (`modern-renderer.md`).
- **Fidelity.** Presentation must not reveal tactical information the original hides. An
  actor the original painter order concealed must contribute nothing. HUD, reticle and the
  EGA, Genesis, Upscaled and Modern modes stay exact.
- **What already exists in Tactical.** A fixed world sun with facet light, filtered
  material highlights, bounded aerial perspective, analytic sky reflections on water and
  glass, and baked vehicle cavities. There was no cast shadow, no contact occlusion and no
  sun direction in the plant grounding.
- **Budget.** The moving Modern route already measured below 60 Hz (39.53 replies/s,
  `modern-renderer.md`). Additions must be fixed-cost single passes with no new full
  geometry pass. The source-depth target below re-renders only the small ownership mesh.

Baseline captures (`artifacts/gorgeous-20261102/baseline-tactical/`) showed what was
missing in practice: flat, low-contrast ground, hills reading as uniform brown cards, and
near-field plants with no sun-consistent shadow.

## Review

Primary sources were fetched and read where marked *verified*. Items marked
`[Unverified]` rest on secondary summaries.

| Technique | Source | Cost | Fit here | Decision |
|---|---|---|---|---|
| Shadow maps / cascades | Williams 1978 `[Unverified]` | Extra light-view pass per cascade | Needs every caster's depth from the sun, including actors the original hides. Their shadows would reveal them | Rejected on 2 November; **adopted 8 December** with every caster fragment validated against the same-frame ownership mask (see "Sun-view cast shadow") |
| Screen-space sun shadows | Bend Studio, Graham Aldridge: *Days Gone* (2019), SIGGRAPH 2023 deck and blog (*verified*) | 0.19 ms at 1440p on PS5 with 60 samples, using compute and LDS | Marches toward the projected light over the depth buffer, so it uses only visible depth and cannot see a concealed actor. The deck notes "individual samples should not fully shadow" | **Adopted** as a fragment version: 32 samples, quadratic spacing, per-pixel jitter |
| SSAO estimators | Mittring 2007 `[Unverified]`; Bavoil and Sainz 2008 (HBAO); McGuire et al. 2011, Alchemy AO (*verified* estimator); Jimenez et al. 2016, GTAO (*verified*: 0.5 ms at 1080p on PS4, using spatio-temporal filtering) | 8 to 16 depth taps; GTAO also needs temporal accumulation | Same visible-depth property. There is no TAA here, and captures must stay deterministic | **Adopted**: Alchemy estimator with 8 taps and no temporal pass |
| Unsharp-masked depth ("depth darkening") | Luft, Colditz and Deussen 2006, *ACM TOG* 25(3) (*verified*) | One blurred-depth comparison | Distance-independent crease cue, but it also darkens far terrain around near silhouettes (halos), and its pixel radius has no physical scale | Not adopted |
| Planar projected and blob shadows | Blinn 1988, "Me and My (Fake) Shadow" `[Unverified]` | Reuses existing geometry | The decorative plants already carry a soft ground footprint. Leaning it away from the sun gives grounding with no new pass and no overlap darkening | **Adopted** (plants only) |
| Forgiving diffuse (half-Lambert, ambient cube) | Mitchell, McTaggart and Green 2006, *Shading in Valve's Source Engine* (slides *verified* to exist) | ALU only | Tactical material light already has hemispheric fill. Retuning it would move every accepted material contract | Not changed |
| Large-scale sky visibility on slopes | Standard irradiance result: an unoccluded plane at slope θ sees (1+cos θ)/2 of the sky | ALU only | Hills read as flat cards; their feet should settle into the ground | **Adopted** as a bounded "relief" term |
| Tone mapping (ACES, AgX, Khronos PBR Neutral) | Lottes, GDC 2016 (session *verified*); Khronos and AgX comparisons (secondary) | ALU only | These map HDR scene light to the display. Scenery here is already display-referred 8-bit sRGB | **Adopted** only as a bounded, hue-preserving contrast and vibrance grade; strengthened at Nell's request |
| Bloom (pyramidal, dual filter) | Jimenez 2014, CoD: AW (*verified* abstract); Bjørge 2015, ARM (secondary) | 4 to 6 half-resolution passes | Spreads effect light over neighbouring pixels, including visible actors, lowering their contrast. The Tactical contract already excludes bloom | Rejected |
| Dither noise | Jimenez 2014, interleaved gradient noise. The constants are reproduced from widely circulated secondary code and were not checked against the deck | ALU only | Fixed per pixel, so captures stay deterministic. The constants only seed the jitter, so a wrong digit would change the noise pattern, not correctness | Used for ray and AO jitter only |
| Cloud shadows, gradient fog | *Firewatch* (Campo Santo, GDC 2015; secondary) | ALU only | Aerial perspective already exists. Cloud patches vary terrain contrast behind actors (a conspicuity change) | **Adopted** at Nell's request (2 November 2026): static, world-anchored patches on terrain only |
| Actor shadows | (any of the above) | N/A | Extends a vehicle's visual footprint beyond its original silhouette, a spotting aid of the same class as the effect-ownership union reverted on 15 October | **Adopted** at Nell's request (2 November 2026), screen-space only, so only visible vehicle pixels cast |

Bend's downloadable code was not used or transliterated. The shader was written from the
published description, so no third-party code licence applies (`release-rights.md`).

## Implementation

1. **Source-depth target** (`pc_tactical_light.gd`, `pc_tactical_depth.gdshader`). A
   second non-multisampled viewport redraws the existing ownership mesh, in the same
   original painter order and with the same camera. Each pixel's last writer is
   therefore the same visible original object as in the ID mask. It stores a 22-bit log2
   forward depth and a 2-bit light class:
   - static scenery casts;
   - source terrain casts and receives;
   - actor polygons cast but never receive;
   - sprites and round commands write nothing usable. Their runs are unprojected at a
     fixed 1024 depth, so their depth would be false. Bitmap-drawn vehicles therefore
     cast no shadow.

   The class comes from `UV2.y` of the ownership mesh, which the ID mask ignores. The
   shader pre-inverts Compatibility's
   `linear_to_srgb(srgb_to_linear_cubic(ALBEDO))` transfer (Godot 4.7.2
   `drivers/gles3/shaders/tonemap_inc.glsl`) so each byte lands exactly. The target
   follows the ownership mask's lifecycle: prepared with it, retained on exact-packet
   cache hits, and cleared with it.
2. **Shade quad** (`pc_tactical_light.gdshader`). A full-screen multiply-blend quad in the
   scenery viewport. In the alpha pass it is the last priority-1 item: after the
   decorative foliage, before the smoke and debris batch. It writes only on source
   terrain and the original ground background, and discards everywhere else. It applies
   five terms:
   - a 32-step screen-space sun shadow over visible scenery and vehicle depth;
   - an attached shadow on faces turned from the sun;
   - 8-tap contact occlusion within 96 raw units, from scenery and vehicles;
   - the slope relief term;
   - static cloud shadow. Since 9 December this is the Tactical sky's own cumulus
     density (see "Vehicle silhouettes, shade colour and cloud field" below), laid on a
     world-anchored layer at 9,000 raw units and projected down the sun direction. It
     removes up to 68% of the sun, never double-darkens ground already in shadow, and
     softens with distance. It has no clock, so it moves only as the camera does.

   Full sun loss multiplies by `light_shade`, (0.612, 0.621, 0.632) since 9 December,
   so open-sky fill replaces direct sun.
   Local terms fade out between 9,000 and 24,000 raw units, and cloud shadow between
   40,000 and 110,000. The result is clamped at ≥ 0.5 and never brightens.
3. **Sun-leaning plant footprints** (`pc_tactical_foliage.gdshader`). Each footprint is
   stretched away from the shared sun by plant height × cot(sun elevation), anchored at
   the root, with opacity raised from 0.26 to 0.34. The quad, its alpha shape and its
   verified-grass gate are unchanged.
4. **Grade** (`pc_tactical_grade.gdshaderinc`, used by `pc_tandem_frame.gdshader`).
   Applied only inside the world rectangle, under the UI mask, while the light is active.
   It is a luminance S-curve `l − 0.22·sin(2πl)/2π`, whose slope stays within 0.78 to 1.22,
   strengthened from 0.10 at Nell's request. It also lifts muted colours by up to 30% and
   adds a warm-light, cool-shade split. The split tone carries no luminance and fades out
   toward white. An earlier draft let it clip near-white channels, which collapsed
   grey-ramp slope to 0.06; a numeric check caught this before any capture. Computed
   luminance slopes over grey, olive, sky, road, red and grass ramps are 0.77 to 1.225, and
   every channel is non-decreasing.
5. **Gating.** Only the Play viewer enables the light. It needs Tactical, the Modern
   catalogue and an observed daylight horizon (sky 5 or 4 over ground 8). Night, thermal,
   smoke and flash passes are drawn in the original's own colours without it. `--no-tactical-light` turns everything off
   and restores the preceding Tactical pixels. Standalone renderer tests keep it off. The
   setting is part of the mesh-cache key and of the retained-composition key. There is no
   clock and no use of `TIME`, so pause, menus, focus and captures need no hold rules.
   Startup prewarms both new programs; the shade quad is admitted only when it visibly
   darkens an opaque target.

## Evidence

Collected locally on 2 November 2026 (Apple GPU, gl_compatibility). Artefacts are in
`artifacts/gorgeous-20261102/`.

- `test_pc_tactical_light.gd` replays all 32 recorded scenario and station packets
  through the production viewer, without the emulator. It passed **252 checks with
  0 errors**. 27 cases are daylight-active; scenario 3 and the scenario 6 gunner view do
  not show the daylight horizon and stay byte-identical. Results:
  - the shade quad changed pixels only on terrain or ground background, and brightened
    none;
  - the plant footprints changed pixels only on source terrain or ground background;
  - depth coverage matched the ownership mask at every pixel;
  - the source-depth encoding round-tripped with a worst error of 0 codes across
    20 to 120,000 raw units;
  - inserting a dynamic actor, or static scenery, wholly concealed behind a later static
    object (0 visible ownership pixels) left the lit scenery **byte-identical**;
  - a visible vehicle-sized card standing on open ground in a real view changed only
    terrain pixels beside it, all of them darker. Its own pixels stay unshaded;
  - every shader copy of the Tactical sun matches;
  - the production grade function, rendered over five 8-bit ramps, has no channel
    reversal and stays within 0.76 to 1.24 luminance slope per 32-level stride, allowing one
    output step;
  - the retained final composition recomposes when the light is toggled on an identical
    packet, and switching back restores the frame byte for byte.
- Final Tactical captures differ from the pre-change baseline in exactly the 27 daylight
  views, and only inside the 3D view for all four stations. Cupola armour, the driver
  housing and instruments, the reticle, labels and HUD panels are unchanged.
- **Timing.** Whole-frame synchronised redraw at 1280×485, ABBA ×8 with the shade quad
  visible or hidden, in four runs: 2.14 vs 1.60, 2.20 vs 2.33, 1.82 vs 1.77 and
  1.96 vs 1.80 ms. The quad's cost is within whole-frame noise on this machine. This is not
  GPU-isolated, and it is not a moving-gameplay FPS measurement. After vehicle shadows
  (32 march steps) and horizon-wide cloud shadow were added, three further runs
  measured 5.25 vs 4.31, 5.91 vs 4.58 and 5.54 vs 4.72 ms: about +1 ms, with two
  other Godot processes running. Dropping back to 20 steps is the first lever if that
  matters. Startup prewarm adds
  the two programs at 165 ms (depth) and 220 ms (shade, two draws); before this change
  the Tactical prewarm rows took about 1.73 s.
- **Regression gates** (`artifacts/gorgeous-20261102/gates/summary.txt`), all with
  0 script or shader errors:
  - native: Modern startup prewarm (PASS, prewarmed=true, every row admitted), Modern
    (159,125 checks), graphics modes (10,254,550 checks, 158 frames), tandem frame
    (384,000 exact RGB checks), presentation reuse (1,470), cow visibility (128) and
    environment polish (63);
  - headless: draw pass, Tactical world, presentation reuse, river viewer, graphics
    modes, tandem frame, Modern, cow visibility and information art.

  The packaging suite (27 tests, including source closure) and the Git boundary check
  also pass.

## Sun-view cast shadow (8 December 2026)

The screen-space march drew vehicle shadows as wedges with straight cut-offs where its
assumed thickness ran out, truncated tree and building shadows, and left stipple from
its per-pixel jitter (`artifacts/nuts-20261208/baseline/study-125-254.png`,
`study-147-250.png`). It is replaced by a validated sun-view shadow map; the march
remains behind `TacticalLight.shadow_mode = 0` for back-to-back comparison only.

- **Caster pass** (`pc_tactical_sun.gdshader`). Two 2048² RGBA8 cascades redraw the
  same-frame ownership mesh orthographically along the fixed sun, depth-tested, and
  store a 24-bit sun-ward depth with the Compatibility transfer pre-inverted, like
  `light_output`. The cascades are fitted from the camera frame alone (clip, focal,
  eye height, yaw), never from the object list, cover the visible ground sector to
  2,200 and 24,000 raw units, use a world-fixed sun basis, and snap their centres to
  whole texels (texels 2.05 and 20.7 raw units in the cupola view).
- **Admissibility rule.** Before the depth test, each caster fragment is projected
  back through the source camera. It is kept only if it lies in front of the near
  plane, inside the clip rectangle, on a pixel whose ownership ID equals the
  fragment's own owner ID. Sprites and round commands (class 2, false depths) never
  cast; flat terrain (below 6 raw units) only receives. The ID mask is a same-frame
  copy rendered by a viewport nested below the cascades, so the order is guaranteed
  rather than left to sibling viewport order. Consequences: a wholly concealed or
  off-screen object writes nothing; a partly concealed one casts only from the parts
  whose screen projection it owns; and since rejection precedes the depth test, a
  rejected fragment can never hide a visible caster behind it.
- **Lookup** (`pc_tactical_light.gdshader`). A 9-tap blocker search sets a penumbra
  of 0.022 × caster distance (capped at 9 texels), then a fixed 12-tap disk of
  bilinear comparisons filters it. The kernel has no per-pixel rotation, so it
  leaves no stipple. The two cascades blend over the outer 4% of the near one.
  Receivers, the attached, contact, relief and cloud terms, never brightening, and the
  daylight gate are unchanged.
- **Tree pixels.** Ownership gives every pixel of a Tactical-art tree's source polygon
  (shape 103, root 10523) to the tree, including the terrain seen through gaps in the
  crown art. Those pixels used to receive no shade, which drew pale straight-edged
  wedges around crowns and a light rectangle beside each trunk. A `TREE` light class
  (depth class bits 0 with a non-zero code) now casts like scenery. Its pixels take the
  inverse-distance blend of the nearest visible terrain cells to the left and right
  on the same half-resolution row, so the gaps match the ground around the tree and a
  tree in cloud or cast shadow darkens with it.

Evidence (local, Apple M1 Max, gl_compatibility, under heavy machine load):

- `artifacts/nuts-20261208/shadows/proto-9/`: `*-m0.png` is the march and `*-m1.png`
  the sun view, from the same packets. The tank in `study-125-254` loses the false
  wedge on its sun side, and the house in `study-147-250` casts a solid block with a
  soft far edge instead of a fin.
- `test_pc_tactical_light.gd --case scenario-4-gunner` (`shadows/test-s4g-2/`):
  `PC_TACTICAL_LIGHT: 105 checks, 1 cases, 1 active, 0 errors`. Both concealed cases
  stay byte-identical, and so does the actor whose second polygon is wholly behind a
  later occluder, against the same actor without that polygon. Scenery outside the
  clip rectangle, placed sun-ward so that its shadow would fall into view, also stays
  byte-identical. Both of the last two fixtures change the frame when validation is
  switched off, so the tests are not vacuous. The cascades read the same-frame mask.
  The sun-map mapping contract shows a worst depth error of 3.2 raw units at a
  1.86-unit texel. A visible card shades 1,192 terrain pixels, 1,191 of them darker.
- Timing (synchronised whole-frame redraws, not GPU-isolated): ABBA × 8 inside the
  test measured 4.64 vs 4.47 ms and 6.05 vs 5.63 ms (sun vs march) at 1024×388. The
  moving `cupola-ff` render medians were 9.27 and 9.40 ms for the sun view against
  9.40, 9.06 and 8.74 ms for the march, all at 1600×900.

Limits of the sun view:

- Casters are the original painter geometry, so shadows have the original's coarse
  shape (hull, turret and barrel as the original draws them), not the refined model's.
  The original culls polygons facing away from the camera, so the hidden far side of
  an object never casts. Where the top face is visible (the usual case) the lost area
  lies under the object.
- Validation erodes or extends a caster by up to one ownership pixel at its
  silhouette, through rasterisation rounding. Tops cut off by the clip rectangle
  cast nothing, as with the march.
- Bitmap-drawn vehicles and round commands still cast nothing.
- Tree pixels borrow their row neighbours' shade. A crown beside its own ground shadow,
  or in front of a darker hill foot, takes that shade too.
- Receivers stop at the source ownership silhouette, because actors do not receive.
  Where a refined vehicle is smaller than its source silhouette, the ground in between
  belongs to the actor, so it stays lit, and the shade boundary there is the aliased
  edge of the ownership polygon. In `study-125-254` this is the strip under the tank's
  track, about 9 pixels deep at 1600×900, with stair steps about 4 pixels long. A
  penumbra floor of 1.35 or 3 texels, a depth-soft comparison and a wider upsample
  fallback were each tried and left that edge unchanged pixel for pixel
  (`shadows/s2-steps-2` to `-6`). The edge is the silhouette, not the shadow map
  (`shadows/s2-steps-7/ownership-edge-x4.png`). Fixing it needs either the refined
  vehicle to cover its source silhouette, or that strip to be shaded as ground where
  no refined mesh is drawn. The second option means shading pixels an actor owns.

Startup prewarm (9 December): `_prewarm_modern()` compiles `pc_tactical_sun.gdshader`
through its own validation (the warm triangle's ID matches its 1×1 mask) and draws the
trace twice. The second draw takes the sun branch with a 2×2 sun map whose caster
lies a full range sun-ward, and the trace is admitted only if that draw is darker
than the first. Result: `PC_MODERN_STARTUP: PASS; entered_before_load=false; native=true; prewarmed=true`
(`shadows/startup-2/log.txt`, where `tactical-sun` took 340 ms).

Moving frames (9 December, `shadows/motion-*`, frames in `shadows/motion-strips/`):

- Consecutive frames with an identical camera are byte-identical with the sun view:
  19 pairs across `terrain` 0 to 23 and `horizon` 0 to 15, 0 pixels changed. No
  popping or noise without motion.
- The residual is the change in shade (lit frame ÷ light-off frame) that block-matched
  motion does not explain. On `cupola-ff` 40 to 45 the mean is 0.0018 to 0.0025 for
  the sun view against 0.0013 to 0.0015 for the march, and p95 is 0.010 to 0.014
  against 0.007 to 0.009. On the `terrain` rotations the mean is 0.009 to 0.026
  against 0.010 to 0.016. At most this is about one 8-bit level. Integer-pixel
  matching leaves sub-pixel error at every shade edge, and the sun view has more
  edges, so the residual includes that error. The frames show no crawl.
- `horizon` has almost no casters in view: the sun view changes 21 pixels or fewer
  against the march.

Working if: `test_pc_tactical_light.gd` reports 0 errors, including the byte-identical
concealed, partly concealed and off-screen casters and their unvalidated negative
controls, and the `proto-9` sun-view captures show whole-object shadows with no
wedges, fins or stipple.

## Vehicle silhouettes, shade colour and cloud field (9 December 2026)

Lit strip under refined vehicles. A refined vehicle's model is smaller than its source
silhouette, so the meadow shows through along its edges. The light pass shaded only
receiver kinds (terrain, ground plane), so those pixels stayed fully lit. The result was
a lit band under the track and around the hull, with stair-steps that are the source
silhouette (`shadows/s2-steps-7`). The surface shader does not sample the light buffer;
the full-screen upsample quad is its only consumer. Shading actor cells there would
also darken the refined vehicle, so a separate pass is used:

- `TacticalLight.refined_owners()` lists owners whose every filled source polygon
  the refined model replaces: an admitted pose; a model group covering every
  polygon; or per-face shapes admitted whole with no protected surface. A vehicle with
  any source polygon left to the surface pass is excluded.
- `prepare_pass()` sends that list as a 256-wide R8 table. Inside those
  silhouettes (polygon coverage, owner in the table), the light pass lights the cell
  as ground, in this order:
  1. Terrain just above the silhouette, if it is nearer than the ground plane along the
     ray, or the ray is above the horizon (a hillside behind). The cell takes that
     terrain pixel's own light.
  2. Visible ground within 24 pixels on the same row, taking its cast and cloud shade
     but not its contact term (see the hangar base row below).
  3. The ground plane within 9,000 raw units, with no contact term (the object in front
     is not beside that ground).
  4. Otherwise nothing, so the gap pass takes the nearest lit cell. A farther plane point
     can lie under a hill and read as full shade: a dark line at the hill foot beside the
     house in `study-147-250`, fixed in `study-147-250-houseedge-x4-v9.png`.
- `pc_tactical_light_gap.gdshader` is a multiply quad at the far plane with the
  depth test on. Refined models and foliage write depth, so their pixels fail the
  test and receive nothing. It takes a bilinear sample over lit half-res cells.

Same-process A/B, gap pass off then on (`shadows/s3-ab-7`; final rules
`shadows/s4-house-7`: 10,998, 11,839, 1,177 and 212 pixels for the first four rows,
none brighter):

| view | refined owners | pixels changed | brighter |
|---|---|---|---|
| `study-125-254` | tank, hangar | 12,305 | 0 |
| `study-147-250` | tank, house | 10,888 | 0 |
| `s6-commander` | 4 trucks | 1,255 | 0 |
| `s4-cupola` | hangar | 614 | 0 |
| `s5-gunner` | 1 | 26 | 0 |
| `s3-cupola` | 1 | 9 | 0 |
| `s0-cupola`, `s1-gunner` | 2, 1 | 3, 2 | 0 |

The x4 crops `shadows/s3-crops/study-125-254-gap-x4-v3.png`,
`study-147-250-houseedge-x4-v3.png` and `s6-commander-trucks-x4-v3.png` show the strip
and the stair-steps gone. They also show the trucks' boxes against the hillside
continuing the hill's shade, and no dark rim. Changed pixels lie outside the refined
meshes (`study-125-254-turret-mask-x4.png`). The darkest change is 0.43 of the light-off
frame, the same floor ordinary receivers reach in that frame. The full suite counts
these pixels as `shade_gap` (s6 commander 736, s4 cupola 127 after the base-row fix below). `prepare_pass` takes a
median 17 to 22 µs. (The still-frame cost ratios first recorded here, 0.97 to 1.04, are
withdrawn: that harness redrew only the composite, not the world viewport. Corrected
figures are in the next section.)

Shade colour. (0.52, 0.62, 0.81) had saturation 0.36: shaded roads read blue and the
s3 meadow teal. The shade is now (0.612, 0.621, 0.632), with luminance 0.62 (unchanged)
and saturation 0.03. It is measured in deep shade against the light-off frame of the
same run (`shadows/s3-ab-6`):

- s3 meadow hue shift: median 7.5°, p90 9.5°. With the old shade it was 47°;
  with (0.59, 0.625, 0.66) it was 14°.
- s7 meadow: median 8.5°, p90 12.5°.
- s7 road: saturation 0.036 lit and 0.041 in shade (0.247 with the old shade), hue
  210°.
- No pixel that the new shade leaves untouched was changed by the old shade except
  rounding (117 of 998,914 on s3).

Cloud field. The sky draws cumulus in view-direction space
(`tactical_polish_sky_clouds_palette`, `q = d.xy / (h + 0.09) × scale`). Those clouds never
parallax, so a shadow tied to them would slide with the camera (about 90 raw units a
frame on `cupola-ff`). The ground layer now uses the sky's broad density and first
billow octave, with the same hash, rotations and palette threshold and scale (0.19 and
2.4, or 0.29 and 3.1 in the deeper sky, set from the pass's horizon colour). It is
world-anchored at 9,000 raw units. `cloud_copies()` in the light test fails if the two
copies drift. Measured:

- Over the whole layer, 13% of the area is cloud (density above threshold + 0.045,
  where the sky's base sample reaches half opacity); 5% in the deeper sky.
- The visible sky shows far more cloud near the horizon: 69% of sky rows on s7 and s0,
  40% on s4, 10% on s3 (cobalt). Perspective crowds the layer there and the sky
  stacks three samples through a slab.
- In the frames, cloud > 0.5 covers 0.1% of s7 ground and 1.7% of s3. A sweep of 12
  world origins on `study-103-040` put near ground under cloud at 1 of them.
  An earlier note here guessed, from a CPU port, that the world x axis and the sun's x
  disagree in sign. They do not: the sky (`daylight_sky`) and the light pass both build
  world directions as (x, -y, z) of the camera-local frame and use the same sun, so the
  field is projected down the sun the sky draws. The port was wrong.
- The s3 foreground is now sunlit; before, it was wholly in shade.
- In the normal palette the sky draws a thick cloud across the sun's own direction
  (density 0.42 against 0.19). In the deeper sky the sun is clear (0.195 against
  0.29).
- Byte-stable: 33 camera-identical frame pairs of the `terrain` sequence change 0
  pixels (`shadows/motion-terrain-m3`).
- Shimmer: mean motion-compensated shade residual 0.0029 against 0.0021 for the
  previous field on `cupola-ff` (5 matched pairs), and 0.0095 against 0.0085 on
  `terrain` (23 pairs). Both are well under one 8-bit level.

Tree receivers. Tactical trees draw their crown art inside the source tree polygon,
which is wider than the crown, so sky, hill and trunk also show through it. Stage 1
gave every tree-owned pixel the shade of the nearest terrain on its row. In cloud,
crowns above the horizon stayed pale, and the trunk picked up the tree's own ground
shadow as a seam. Now:

- The light pass lights a tree cell whose footprint holds no terrain with its own cloud
  and cast shadow, and no attached, contact or relief terms (the crown art has its own
  form shading). The receiver is moved 420 raw units toward the sun, so the 320 × 480
  source solid never shadows itself.
- In the upsample, each tree pixel reads the opaque world drawn so far
  (`hint_screen_texture`); the rule as revised on 10 December is in the next section.
- Under forced cloud (world origin 0, 100000, same process), the crown takes the cloud
  like the ground, with the sky and hill inside the polygon unchanged
  (`shadows/s3-crops/study-103-tree-v3.png`). Sunlit, the trunk seam is gone and the
  sky in the polygon changes in 10 of 2,048 pixels (`shadows/s4-trees-4`).
- The interleaved screen-texture cost first recorded here (1.006 to 1.04) is withdrawn
  for the same harness fault; the read costs 0.3 to 0.6 ms a frame (next section).

Prewarm. `cloud_strength` is a uniform, and the trace prewarm sets it to 0. Its cast-shadow
admission therefore never depends on the cloud pattern under the warm texel; the
`tactical-light-gap` program is admitted by its own two-draw check. Result: `PC_MODERN_STARTUP:
PASS; entered_before_load=false; native=true; prewarmed=true` (`shadows/startup-9`).
Full suite: `PC_TACTICAL_LIGHT: 303 checks, 32 cases, 31 active, 0 errors`
(`shadows/test-full-5`), `PC_DRAW_PASS: 141 checks, 0 errors`; the inactive case is the s6 gunner flash frame.

Working if: in Tactical daylight the ground inside a wholly refined vehicle's source
silhouette carries the shade of the ground around it, and the vehicle's own pixels are
identical with the gap pass on or off. Full shade keeps a meadow's hue within 10° and a
grey road below saturation 0.20. The ground cloud field matches the sky's threshold and
scale (`cloud_copies`), and the startup prewarm admits `tactical-light-trace` and
`tactical-light-gap`. A tree crown in cloud darkens with the ground while the sky inside
its polygon stays untouched.

## Cloud placement, tree pixels, hangar base and cost (10 December 2026)

Cloud placement. A shadow placed where the fixed sun would cast each visible sky cloud
was built and measured, then withdrawn. The sky has no cloud distance, so the field was
put on a layer 9,000 raw units above the eye, and each ground point was sent up the sun
ray into the sky's direction mapping. Every recorded still view faces source north, with
the sun behind and to the left. With the eye 40 to 70 units up, a cloud low enough to be
in frame (elevation 24 degrees or less) is 12,000 to 111,000 units away. Its shadow falls
beyond it, 0.4 to 3.7 screen pixels under a flat horizon (from the camera geometry of
`shadows/round2/cloud-1`). The shadows a player sees on near ground or the s4 hill come
from clouds above the frame. A layer low
enough to make pairs visible (about 1,500) shrinks cloud shadows to tree size. A field
tied to view directions also slides over the ground as the tank drives. The
world-anchored field above is therefore kept: same density, threshold, scale and
`cloud_copies()` check, projected down the same sun the sky draws.

Tree pixels. Inside the polygon the colour of the opaque world decides the term:

- Sky (blue-dominant or bright neutral): untouched.
- Cool non-green (a building or vehicle behind a gap): untouched, as outside the
  polygon.
- Tree art, meaning a green crown or the trunk's bark (saturation below 0.26, never
  cool): the tree cells' own cloud and cast shadow.
- Saturated non-green (a hillside or field behind a gap): the visible ground beside it
  on the row.

The lighter-of-the-two rule is gone. The shader reads the world before the final grade,
which raises saturation by about a third. The thresholds are set on that pre-grade
image: the `s4-cupola` hill has saturation 0.30 at p10 there, against 0.39 after the
grade, and bark is about 0.13 at the median and 0.23 at p90. A first cut at 0.35 (fitted
on graded frames) put the whole hill inside the polygon on the tree's terms: under forced
cloud it showed as a dark trapezoid. Green meadow seen through the trunk box cannot be
told from crown highlights by colour (crown hue p5 0.245, meadow median 0.245), so it
keeps the tree's terms. Under forced cloud on `study-103-040` (world origin 0, 100000;
`shadows/round2/final-3`, `tree-cloud-sheet.png`), the crown and trunk take the tree's
0.73. Non-green pixels inside the polygon differ from the terrain beside them on the same
row by a median of -0.009 (p10 -0.084, p90 0.10) over 132 rows. The hill is
continuous, apart from a few dark hill flecks at the crown's edge that read as bark.

Hangar base row. The darkening in `s4-cupola` was 145 pixels in rows 306 and 307 of
the world image, at columns 704 to 727 and 862 to 885. Gap cells there took the
same-row terrain beside the silhouette, including that terrain's contact occlusion at
the wall's foot (0.953). Same-row cells now skip the contact term. Gap pass on against
off now changes 2 pixels on the hangar (`shadows/round2/hangar-base-sheet.png`), with
9,342 on `study-147-250`, 8,864 on `study-125-254` and 975 on `s6-commander`, none
brighter (`shadows/round2/final-2`; crops `gap-study-125-254.png`, `gap-study-147-250.png`).

Cost. Each frame of the harness redraws the light pass and the world viewport, and
compares the A and B world images. Median of 60 interleaved frames per arm, one
exclusive GPU slot per run, two runs (`shadows/tools/cost_versions.gd`,
`shadows/round2/cost-final-*`):

- The screen-texture read costs a copy of the screen: 0.3 to 0.6 ms of a 4 to 5 ms
  frame on `s2-cupola` and `s6-cupola`. The tree branch and its uniform now compile
  only into a variant (`TacticalLight.upsample_trees_shader()`, the file plus one
  define). `prepare_pass` binds it when the pass holds a tree object and binds the
  default upsample otherwise.
- The gap quad costs 0.01 to 0.09 ms. The light pass costs 0.10 to 0.27 ms.
- Against the same tree before this change, pixels are identical in every view. On
  views without a tree, frame time is 0.86 to 0.96 of before (s2, s3, s5 and s6 cupola
  and gunner views). On views with a tree, which still read the screen, it is 1.007 to
  1.009.
- Against HEAD's light shaders, frame time is 0.99 to 1.01 on views without a tree and
  1.04 to 1.06 on views with one.
- The tree variant is not in `pc_draw_pass`'s prewarm. Binding a fresh copy of either
  upsample costs 136 to 159 ms on the first draw (`shadows/round2/cost-first`), so the
  first frame with a tree compiles it once unless the prewarm adds a row for
  `TacticalLight.upsample_trees_shader()`.

Receipts:

- `PC_TACTICAL_LIGHT: 323 checks, 32 cases, 31 active, 0 errors`
  (`shadows/round2/test-light-2`). Every case with tree pixels binds the tree upsample,
  and no other case does.
- `PC_MODERN_STARTUP: PASS; entered_before_load=false; native=true; prewarmed=true`.
- `PC_DRAW_PASS: 141 checks, 0 errors`.
- `gate-crossing.sh s6`: tactical and modern both report `differing=0 unexplained=0`.

Working if: cloud shadows stay fixed to the ground while the tank drives. A trunk takes
the tree's light, and a hillside seen through the crown matches the hill beside the
tree. The gap pass leaves the hangar base row in `s4-cupola` within 2 pixels of
gap-off. On a pass with no tree, the upsample reads no screen texture and its pixels
match the tree variant's.

## Limits

- Screen-space shadows cannot see off-screen or concealed casters. That is the intended
  fidelity property, not a defect, but it means shadows from scenery behind the camera
  never appear.
- At typical engagement ranges (thousands of raw units), a 96-unit contact radius is
  below one ground pixel, so distant contact shading is physically absent. The visible
  gains are the near-field plants, near hills and buildings, hill relief and the grade.
- Actors cast but are never darkened, so a tank under a building's shadow or a cloud
  patch stays sunlit. Making actors receivers is the next step if wanted.
- Vehicle shadows are screen-space, so they need the ground just beyond the vehicle
  (toward the sun) to be visible. Their reach is limited by the assumed thickness behind
  the visible surface (140 + t/2 raw units). Bitmap-drawn distant vehicles cast nothing.
  A flat test card's shadow shows faint per-pixel stipple from the jittered march.
- The Web edition and standalone builds were not rebuilt; nothing was published. The
  new shaders use `inverse(mat3)`, flat varyings and 22-bit float arithmetic, all valid
  GLSL ES 3.00, but they have not been compiled on WebGL 2.

Working if: the 32-case `test_pc_tactical_light.gd` replay reports 0 errors, including
terrain-only shade, no brightening, the byte-identical concealed actor and scenery, a
visible vehicle shading the terrain beside it, the grade-ramp bounds and composition
retention.
Modern and `--no-tactical-light` scenario captures are pixel-identical to their pre-change
baselines, and Tactical daylight frames show sun-leaning plant shadows and settled hill
feet.
