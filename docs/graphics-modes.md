# Live graphics modes

The original PC executable owns every frame, input, transition, value and rule.
The graphics selector never requests an emulator frame or changes game state.
Without a saved preference, Play opens in Tactical with the Tactical HUD (Nell, 15 October 2026: "make Tactical the default view"); Genesis Upscaled stands in when the Modern catalogue is unavailable. A successful explicit mode selection is remembered with HUD style and quality. Startup and command-line overrides never overwrite that preference. An unavailable saved mode falls back to that default with a visible warning and retains its intent for the next compatible import.

Working if: a fresh profile with the Modern catalogue derived starts in Tactical with the Tactical HUD, and the same profile without it starts in Genesis Upscaled.

Assets are validated and loaded at startup. Switching uses the currently cached
source framebuffer, presentation metadata and paired world texture synchronously.

* **EGA** displays the exact original 320×200 RGB framebuffer, including source
  glyphs and colours. The display scales those pixels with nearest sampling.
  Every presentation overlay and world-compositing shader is bypassed.
  HUD Style Tactical does not restyle, replace plates in, letterbox or reflow
  EGA, EGA Upscaled or Genesis frames; the Tactical HUD applies only in Genesis
  Upscaled, Modern and Tactical.
* **EGA Upscaled** enlarges the current original PC frame with palette-preserving
  [Scale3x](https://www.scale2x.it/algorithm) neighbourhood rules. Edge contours
  gain subpixel steps; every displayed colour is selected from the original
  frame, with no interpolation, generated replacement artwork or skin-colour
  substitution. Original dark brown skin tones, clothing, text and scenery
  retain their source colours. This option requires only the player's PC game,
  works on frontend screens as well as in missions, and is available through
  `--graphics ega_upscaled`, the Graphics menu and the browser selector.
* **Genesis** uses extracted original-resolution Genesis images, with nearest
  sampling to the PC-owned layout. It does not downsample generated artwork.
  Unmatched and dynamic regions retain the current original PC pixels. This is
  a partial-donor presentation, not emulation of the Genesis version. A missing
  or invalid complete native pack rejects the switch and preserves the prior mode.
  The pack is built from captured Genesis screens, so only an equipped checkout
  carries it: native apps built after 15 October 2026 and the Web edition do not,
  and there the menu shows Genesis as unavailable.
* **Genesis Upscaled** (`upscaled`) restores the existing high-resolution artwork, typography and
  scanout-paired world. Its existing provenance and visibility gates still apply.
* **Modern** uses refined source-bound low-poly geometry, illustrated foliage
  and a restrained daylight palette, composed with the restored Upscaled UI.
  Buildings have fine plaster grain and muted clay roofs; hills and grass have
  broad colour variation, and water has subdued, distance-filtered ripples.
  It requires the local Modern asset catalogue and supported PC files.
  Unsupported sensor palettes retain source rendering. See [renderer boundaries](modern-renderer.md).
* **Tactical** uses the same source-bound Modern geometry and restored UI with
  Calibration Range-inspired meadow colour, directional surface shading, a
  pale blue-grey sky, fuller clustered hedgerows and a distant illustrated treeline.
  Low, leafy shrub clusters and bent grass tufts now add real near-field
  geometry, using the Calibration Range's primitive style. Their placement is
  deterministic in original world coordinates. Two instanced batches limit
  draw calls, and distant plants shrink smoothly into the meadow. They add no
  collision or gameplay cover. Roots and visible fragments are both restricted
  to verified flat grass by the same-frame original ownership mask; roads,
  water, slopes, vehicles, trees and effects remain unobscured. Raised or
  uncertain ground receives no decorative plants. Fine surface grass shading
  remains underneath the geometry.
  Horizon vegetation is grounded on the observed PC sky/ground boundary;
  original terrain and actors always appear in front of this underpaint.
  Tactical shades a tapered stem within each source tree's trunk plane to
  prevent filtered texture alpha from erasing it. Crown facets retain visible
  greens, and a distance-aware alpha threshold preserves filtered leaves. The
  original ownership mask still clips every recovered leaf and stem fragment.
  It requires the same Modern assets. This is a separate
  graphics mode: choosing Modern restores its existing palette exactly. The
  source camera, terrain silhouette, actor visibility and gameplay remain PC-owned.
  No decorative Range hills or trees are added to the battlefield geometry.

Working if: Tactical shows rooted near-field shrub and grass meshes on verified
flat grass, original roads and vehicles remain clear, and matched Modernized
views remain pixel-identical when switching back.

Tactical also has a presentation-only dynamics pass. The original accepted
player-cannon dispatch supplies a brief recoil kick, including when sound is
muted. Original player travel and speed changes supply a restrained spring-damped
suspension response within the verified Gunner upper housing, Cupola and Driver
armour artwork.
The response moves donor material by at most 0.30 horizontal and 1.25 vertical
original pixels. The aperture, hull silhouette, instruments, sights, camera,
original framebuffer and world geometry stay fixed. This is a cosmetic weight
response; it does not simulate suspension travel or change vehicle handling.
The armour artwork is visible with Restored HUD. The panoramic Tactical HUD
keeps its existing fixed optics and covers that artwork; impact sparks remain
visible with either HUD style.

The two registered impact donors receive short ballistic spark colour paths
inside their existing puff alpha and original ownership coverage. Other hot
effects and guided-missile motor glows do not acquire impact sparks. Effects
vanish with their original source footprint, with no persistent debris or new
collision.

Kill debris (2 November 2026, Nell's agreement: "All of it please"; made
bigger at Nell's request, "A bigger, meatier explosion please") sets off a
blast and throws fourteen tumbling fragments from a vehicle the original
destroys on screen. The
trigger is the original's own swap. On a kill the vehicle keeps its pool slot
and changes to its class's replacement (wreck) shape. Recorded campaign and
bridge combat shows this for BRDM-2 141→142, M60 127→128, T-64 117→118 and
M113 129→130. Debris starts only when a drawn pointer shows its class's
wreck and was last drawn intact at most 8 original passes earlier, about
half a second at SIM's measured 0.25 passes per guest frame. The window
allows for the original leaving a dying vehicle undrawn for a pass or two.
That gap has not been seen, because no recorded trace has consecutive passes
across a kill. A burst whose wreck goes undrawn for a pass keeps its birth
and resumes. Debris never starts for a wreck first seen already destroyed, a
vehicle last drawn intact more than 8 passes earlier, a slot reused by
another class, an allocated vehicle the original is not drawing, a pointer
drawn twice, or across a pass the presentation cannot show (an unsupported
palette, or a night, thermal, smoke or flash pass), a rewound pass sequence,
or a save, load or graphics switch. Buildings, aircraft and bridges are excluded.

The burst covers the wreck's own painted pixels, original impact sprites
(shapes 168 to 185), and terrain and background the original painted before
the wreck: open ground and sky behind it. Actors, trees, guided-missile
flares and nearer terrain always cover it, so a live vehicle beside or
behind the kill is never hidden. Fragments cross that open ground only when
the wreck is drawn at least 6 source pixels across; otherwise they stay on
the wreck and impact sprites. A burst also needs a visible source:
some pixel in the wreck's drawn rectangle must be painted by the wreck or an
impact sprite. A wreck wholly hidden by a crest or actor throws nothing. The
rectangle is probed on a grid, because a small wreck's centre is often a gap
or under the fireball. The fragments' flight comes from the
wreck's pointer seed and the explicit dynamics clock, never from guest
state. The fragments rise to between a third and four fifths of the burst
radius (raised on 2 November at Nell's request), land on the wreck's own
footprint between mid-hull and its drawn base, settle out of sight within a
third of a second, and are gone 1.6 seconds after the kill. Landing them all
on the drawn base laid a line of debris along a close wreck's nearest edge,
which read as debris in front of the tank (Nell, 3 November).
The blast stands on the wreck's ground line, centred across it. A white
flash comes first, then a turbulent, billowing fireball dome that swells to
about half the burst radius in a quarter second. It cools from the rim to
soot and rolls up into a dark smoke column, with a narrow, faint dust skirt
at the wreck's base that is gone by 0.9 s. Nothing else reaches below the wreck's base. In the
first version the blast was centred on the wreck's middle, so half of it
hung over the ground in front and read as an explosion near the player's
tank (Nell, 3 November). The burst radius is 1.4 times the wreck's drawn
size, never below 6 source pixels. A kill at 3 km then shows a blast in
scale with the tank; the first floor of 10 px made it about three tank
widths and read as near. The wreck itself also burns: patchy flames on the wreck's own
pixels only run white-yellow to orange to red embers and are out by about
0.9 s.

The original spawns its explosion exactly at the wreck's position. In the
recorded close T-64 kill the explosion object and the wreck share world
position [111205, 68515, 31], and the M60 kill is the same. The original's
sprite is centred on the tank. The redrawn fireball (`effects-v2`)
concentrates its flames in the bottom of the sprite's box, so on screen the
fire sat below the wreck's base, in front of the tank.

While a kill's blast is showing, Tactical replaces that kill's own impact
sprite with the ground (Nell, 3 November: "It's still showing fire/smoke in
front of the actual tank?"). The sprite is an impact shape (168 to 185) whose
original actor sits at exactly the wreck's world position. Its authored
art, Tactical ash and sparks are not drawn, and the terrain underpaint shows
through. Ownership is unchanged, so anything the original's sprite hid stays
hidden and no actor is revealed. Ordinary shell hits, guided-missile flares
and every other effect keep their sprites. So does every frame without the
explicit clock: captures, fast forward, reduced motion,
`--no-tactical-dynamics`, lost focus or an open menu, and the original
pause. While Play's clock runs, the viewer sets `clock_enabled`, so the kill
frame itself already shows the blast's first flash and no impact sprite
(Nell, 3 November: "Yes please if you can"). The draw pass
observes the kill before drawing objects, and the replaced set is part of
its mesh-cache key, so the sprite returns as soon as the blast ends. This is
a presentation departure from the original's drawn sprite, made at Nell's
request. Tactical grass and shrubs grow over a replaced sprite's footprint
as on the open ground around it. At first they did not, because the sprite
still owns those pixels, and a bald, flat patch showed in front of the wreck
(Nell: "a little distortion between the M1 and the target tank").

Nothing persists, collides
or changes the original frame. Captures never run the clock, so nothing is
drawn. The original pause, menus and lost focus freeze a burst mid-flight.
Fast forward, reduced motion and `--no-tactical-dynamics` advance the guest
without the clock, so they spend any burst instead of showing it frozen and
replaying it late. This adds visible content the original does not have. The blast
marks only a kill the original already marks with its own impact sprite.
The short life, the fade and the 6-pixel limit on fragments crossing open
ground keep stray specks from reading as a distant target.

Menus, lost focus and the original pause freeze the explicit clocks;
checkpoint timeline resets, station changes and graphics re-entry discard stale
armour impulses. Captures remain deterministic unless explicitly advanced.
The browser's and macOS's reduced-motion preferences are honoured at Play
startup, for this motion and the ending animation alike (31 October 2026; before
then macOS stilled only the ending). Native Play also accepts
`--no-tactical-dynamics`. Other graphics modes, gameplay and save formats are
unchanged.

Working if: accepted muted shots animate once, rejected/duplicate/stale requests
cannot kick the armour, the neutral and non-Tactical compositor matches its
predecessor, protected pixels and effect alpha are exact, and the same focused
dynamics checks pass on native OpenGL and actual Godot Web. For kill debris:
an observed intact-to-wreck swap queues exactly one burst and every refusal
case above queues none (`test_pc_tactical_effects.gd`). Fast forward,
reduced motion and `--no-tactical-dynamics` spend a live burst through the
real viewer gate, and the original pause holds it
(`test_pc_tactical_dynamics.gd`). On native OpenGL the
frame is exact before the clock runs and after the burst ends. The burst is
visible at 0.15 to 0.9 s and never changes a pixel of an actor painted before
or after the wreck, and a wholly hidden wreck throws nothing. A kill under
6 pixels stays inside its 6-pixel minimum envelope
(`test_pc_effect_art.gd -- --tactical-particles`). Through the real draw
pass, a distant M113 kill (probe pass 124, a 4×1-pixel wreck) changes
123 to 565 screen pixels from 0.05 to 1.2 s, and the close T-64 kill
5,219 to 26,978. Every pixel is on the wreck, an impact sprite, or terrain and
background painted before the wreck, and none changes at 1.7 s. Of 15
distinct recorded kills, 3 are drawn at 6 pixels or more, where fragments
also cross open ground (T-64 31 px, M60 18 px, BRDM-2 17 px). Live Play
recordings of a kill are in `play-record-05` to `-07`. Evidence:
`artifacts/kill-debris-20261102/`. Not yet checked on actual Godot Web
(waits for the Web rebuild).

Graphics mode and **HUD Style** are independent. Choose Tactical in both menus
for the complete Range-inspired scene and station-specific widescreen interfaces, or combine
either graphics treatment with the Restored HUD.

Tactical HUD provides expanded Gunner optics, a panoramic Commander sight with
separate map/navigation/system panels, a larger Cupola view, and a larger Driver
view with the original instrument strip. Systems Status uses the same olive
housing and typography, with stores, vehicle schematic and every damage indicator
retained. Each arrangement copies complete source rectangles from the finished
paired frame. Source ownership must prove that every discarded pixel belongs to
static cockpit artwork; an unknown live overlay immediately restores the complete
4:3 arrangement. Camera projection, zoom, thermal semantics and controls are unchanged.
All five layouts also work with PC-only imports, without an optional Genesis ROM.
These layouts, the olive restyle and the Tactical letterbox apply only while the
graphics mode is Genesis Upscaled, Modern or Tactical. The gate follows the
selected graphics mode, not whether the paired world composited that frame, so a
frame that falls back to original pixels does not flicker between HUD styles.
Working if: test_pc_graphics_modes shows EGA, EGA Upscaled and Genesis frames
unchanged by HUD Style Tactical.

Tactical instrument faces use output-resolution vector gauges, ammunition and
status readouts, orientation diagrams, and an authored M1A1 plan-view schematic.
The original visible lamp colours, bar segments, selected ammunition, quantities,
and all 32 visible diagram-damage combinations remain authoritative. Unrecognised
ink keeps its original panel. These faces also work with PC-only imports and do
not change Modernized graphics or the Restored HUD.

The Tactical commander map has a larger cartographic display, a distinct muted
palette, a quiet unnumbered plotting grid and an original-state LOCAL/OVERVIEW
indicator. Its full source raster remains authoritative, including small features
and the exact current player-marker colour. Roads, rivers and terrain now use
continuous contours with rounded bends, fine road casings and bank highlights. Ambiguous
junctions and small or unknown ink keep their original shapes. Complete matching
local checker patterns become clean earth materials, while unmatched detail
stays intact. No roads, waterways, contacts or terrain features are invented.
Tactical menus, aligned instrument fields, registration corners and
crew-station keycaps share the same olive/cream presentation. Condensed section
headings and lamp labels separate hierarchy from monospaced measurements;
subtle inset panel edges and lit segment tops provide material definition. Restored retains
its original theme and map rendering.

The 2026-10-11 foliage/HUD refinement was checked locally in Godot Web using
paired original-game frame captures: all five stations, zoom, thermal, scan,
both map modes and compact layouts. Four matched Modernized station captures
were pixel-identical before and after the change. This pass did not run the
native renderer or a moving-performance benchmark.

The subsequent real-mesh foliage pass was verified in twelve Godot Web views:
four Modernized baselines, four Tactical stations, gunner zoom, a 90-degree
commander scan, compact driver and a return to Modernized. All four matched
Modernized station screenshots remained pixel-identical. Tactical changes were
confined to the 3D view; the checked gunner road, sight and far-vehicle regions
were unchanged. Raised and uncertain terrain deliberately omit the decoration.
The two batches use bounded far-to-near painter ordering; they do not introduce
a separate foliage depth viewport. Moving-performance and native-renderer
acceptance remain outside this local browser pass.

The additional Tactical finish replaces rounded shrub lobes with smaller,
irregular leafy crowns and forked stems. Bent, tapered grass ribbons and
world-seeded patches leave open spaces between clumps. Both foliage batches
share the terrain's fixed light direction and restrained distance separation.
Soft contact footprints are clipped to the same verified flat-grass ownership
as the plants; they introduce no depth viewport or gameplay cover.

Cupola and driver paint is finished on the verified artwork before the existing
hull-edge/world blend. Metal coverage retains the illustrated caps and fittings,
and the original silhouette and source visibility predicates are unchanged.
The extra paint uniforms are false in Modern. Tactical labels use a brighter
muted colour, with red/yellow emphasis derived exclusively from current source
readings and lamps. Dark/off lamps do not become warnings.

Only the source-proven player point receives a rounded output-resolution map
symbol, inside its exact original footprint and in its current source colour.
Black/blinking and differently coloured source rows retain their exact writes.
Unidentified small map marks remain intact; the renderer does not infer enemy
or friendly identities from colour or hidden world allocations.

This finish was checked in the actual Godot Web renderer across seventeen
matched station, sensor, map and compact-layout views. The foliage regression
and all 65 Tactical HUD checks passed. A captured original-game driving,
turning, zoom and scan sequence supplied 138 matched frames, with 108 distinct
camera positions and 58 rotations, for before/after renderer timing and six
moving-state inspections. On the local M1 Max browser, median presentation-to-two-
animation-frame latency was 87.1 ms, between the two baseline runs at 79.7 and
97.3 ms. These are matched browser measurements under variable host load,
not a native-renderer or full-mission frame-rate guarantee. Modernized station
and switchback pixel comparisons are retained with the local verification
artifacts. The native runtime was left untouched.

The subsequent optics/readability pass adds a cream-core, dark-edged daylight
sight wholly inside the verified original graticule. Its aiming gap, endpoints,
clipping and white thermal ink are unchanged. Tactical bearing digits use
monospaced lettering with a subtle contrasting outline inside the original
text boxes. Crew notices use olive framing and cream text only after both
original text parts, every background pixel and the complete border match.
Unknown content keeps the source panel. Spare fallback gutters show the
original station keys and action hints when there is sufficient room; they
never overlap or crop the retained 4:3 frame. Water colours and bank accents
are clearer, using the existing exact contours and protected map marks.

Two bounded foliage-grid caches reuse deterministic planting seeds and
rotations. Each frame still computes its own projection, distance fade,
source ownership and eligible ground. In an alternating-order Godot Web
microbenchmark, cached preparation took a median 1.16 ms against 3.765 ms
with the grids rebuilt (40 measured samples each). This compares warm and
cold caches, not whole-game frame rates. Twenty-one matched browser cases
covered stations, sensors, maps, compact layouts, crew notices and fallback
views. Modernized's four stations and switchback were pixel-identical; the
checked Driver/Cupola foliage, crew-notice scene and thermal sight were also
unchanged. All 334 sight and 72 Tactical HUD assertions, foliage cache/ownership
regressions and the source-only safeguard passed (125 tests, 10 skipped).
The same 138-frame original movement trace passed. Median presentation-to-two-
animation-frame latency was 68.3 ms, between baseline runs of 63.6 and 104.9 ms;
host variability prevents a whole-frame performance claim. This remains a
local browser/source verification, with no native run or publication.

The fallback-continuity pass keeps individually verified Tactical instruments
when an unknown overlay requires the complete 4:3 game frame. Gunner, Commander,
Driver and Status gauges, measurements and diagrams stay in their original
source rectangles. Each panel has a bounded clipping control, with whole output
pixels contained inside its proven footprint after resizing. One failed panel
leaves the other verified panels active; stale frame metadata, mismatched plate
masks, malformed UI masks, non-SIM screens and Restored clear the treatment.
Neither the wider-layout proof nor the original camera changes.

UI-owned OVERVIEW maps receive the existing Tactical cartography inside the
exact original 144 by 96 crop, without an added caption or surround. Fallback
LOCAL terrain remains source-rendered because the recorded mask owns only its
player marker, not the terrain. Wide LOCAL maps keep their existing treatment.
Verified crew-message parts become one readable line, with their exact words
and original timing. Measured gutter text accommodates compact windows without
overlapping the game; fallback instrument fonts use an undistorted 4:3 drawing
scale and enlarge within their existing fields.

The actual Godot Web renderer passed 219 HUD assertions, including recorded
PC-only station fixtures, three window sizes, corrupted glyphs, unknown panels,
unpaired metadata, missing map ownership and mode transitions. Thirty-five
matched browser cases covered sensors, both map modes, compact layouts, forced
fallbacks, an unknown panel, six original moving states and Modernized return.
Modernized's four stations and switchback were pixel-identical. Fallback changes
were confined to accepted instrument/map footprints and spare gutters; the
rejected panel and fallback LOCAL map were pixel-identical. Checked camera
regions were unchanged outside the exact original crew banner. The source-only
safeguard passed 125 tests (10 skipped). This is local browser/source evidence;
native rendering and whole-mission performance were not measured in this pass.

Working if: a source-forced 4:3 fallback retains verified Tactical instruments
at their original coordinates, every unknown panel stays visible and unchanged,
and Restored removes all retained overlay children immediately.

### Gunner crew-message line in the wide layout (2 November 2026)

The original draws its crew-message bar at source (40,110) to (280,120) on the
first message and keeps it for the rest of the mission. The wide Gunner layout
had no region for it, so after the first message every frame failed the
coverage proof and Gunner stayed in the 4:3 fallback. In the 2 November combat
trace that was frames 39 to 134 of 135. Across all 1,181 recorded plate masks, 488
gunner frames failed for this reason alone; no other in-mission cause appeared.

The strip is now the eighth mapped region (the shader's limit). It sits inside
the same optic aperture, directly under the sight. The sight gives up about
10% of its height, so sight and message share one vertical source scale. The
bezel and housing art are unchanged. Plate pixels in the strip, before any
message, draw as a dark empty readout. Message pixels keep their existing
treatment.

Evidence: the live `test_pc_radio_bridge.gd` run passed (22,725 checks,
3,716 frames, 0 errors). Its message, alert, empty-bar and portrait frames all
report `tactical_station: 1`, with the strip readable under the sight.
`PC_TACTICAL_HUD` passed (967 checks), and its new cases fail if one pixel
outside the strip is not plate. `PC_GRAPHICS_MODES` also passed (18,629
checks). Commander, Cupola, Driver and Status have only mission-start plate
samples (32 each; none for Status), so whether their message lines are covered
is unverified. The Web bundle's `index.pck` was rebuilt with this shader change for Alpha 9 and Alpha 10 (live Godot Web verification of the strip remains separate).

Working if: after a crew message, Gunner keeps the 16:9 housing with the
message under the sight, and a non-plate pixel outside every mapped region
still restores 4:3.

The instrument-legibility pass gives speed and fuel scales contained endpoint
labels and ticks registered to their segment rails. Readout columns measure the
exact verified value before fitting their labels, giving long words such as
READY more space. Commander miniature lamps use tighter housing and spacing so
their system names can remain larger. An inset marker repeats the original
ammunition selection, and navigation footers separate heading readouts from
their diagrams. All changes remain inside the existing verified panels.

Lamp shapes repeat the original source-selected states without adding a new
diagnosis: green uses a filled well, yellow a dash, and red temperature/system
lamps a cross. Black inactive wells have a visible outline. The original target
lock uses red for active; it receives target brackets and no fault-style row
background. Its original visibility and colour remain authoritative.

The actual Godot Web renderer passed 273 assertions, covering column separation,
scale containment, the colour/lock distinction and the existing station/fallback
proofs. Thirty-five matched first-pass browser cases were followed by twelve
final-candidate confirmations, including an explicitly synthetic active-lock
well exercising the original pixel predicates. Pixel comparisons confined
changes to accepted instrument rectangles. Modernized's four stations and
switchback, map and camera regions, crew messages, gutters and the rejected
panel remained unchanged. Only the Tactical instrument script changed in the
production pack. This pass remains local; native rendering and whole-mission
performance were not measured.

Working if: compact speed/fuel endpoints stay fully readable, verified long
readings do not overlap their labels, and an active red lock uses target brackets
while a red system/temperature lamp uses a cross.

Tactical's Audio, Session, Graphics and Help popups share the HUD's olive
surfaces, cream action text and amber focus. Their nested menus inherit the same
spacing, quiet separators and readable olive-tinted secondary text. Existing
engine radio/check indicators and submenu arrows are recoloured while keeping
their tonal detail, dimensions and antialiased alpha. Text contrast is 13.32:1
for actions, 8.44:1 for focus and 7.64:1 for secondary information.

The menu bar retains its original 32-pixel Tactical allocation, preserving the
game viewport. Tactical separators are non-selectable, including in an empty
Load submenu. Restored resets the popup theme and returns the incumbent
separator flags on reopening. Menu contents, command IDs, settings, original
key identities and the existing gameplay-input quarantine remain unchanged.
The styling uses the existing [Godot PopupMenu theme properties](https://docs.godotengine.org/en/stable/classes/class_popupmenu.html#theme-property-descriptions).

The actual Godot Web menu regression passed 243 checks. Final browser captures
covered both 1440- and 960-pixel widths, keyboard focus, all four top-level menus,
audio/quality/load submenus and return to Modernized. Paired comparisons found
zero changed rendered pixels in the checked Modernized scene and Audio popup,
including switchback, or in the closed-menu Tactical canvas at either size.
Only the menu script changed in this pass's production pack. This remains local
browser/source evidence; native rendering was not exercised.

Working if: pointer and keyboard focus use the same olive row, selected settings
remain distinguishable, empty Load menus have no selectable divider, and
Restored removes Tactical styling without changing the game viewport.

## Tactical navigation and schematic clarity

Navigation diagrams fit their complete verified grid centrally above the heading
row. The fit preserves the original 320×200 display's 4:3 pixel aspect, preventing
wide instrument wells from stretching the hull and turret. Four restrained olive
fills distinguish the existing source quadrilaterals. Their vertices, fill flags,
edge state colours and heading readings retain their original authority.

Vehicle schematics use clearer hull, track, turret and engine layering. Their
structural edges, hatch rings, grille lines and damage hatching retain at least
one output pixel in both expanded and source-footprint layouts. The five damage
zones keep their existing registration and bit order. STATUS retains its genuine
any-key return hint and omits station-switch hints, in the footer and spare gutter.

The actual Godot Web HUD regression passed 322 checks. Twenty-three paired browser
cases covered normal and compact windows, source-forced 4:3 fallbacks, rejected
navigation and combined damage. Damage previews used an existing CPU-oracle crop
composition; its fingerprints and all five individual-bit crops match the pinned
catalogue. Modernized's four vehicle views and switchback remained pixel-identical.
Changes stayed inside navigation, schematics and the removed STATUS key hints;
maps, cameras, other instruments and unknown navigation remained unchanged.
Only the two Tactical rendering scripts changed in this pass's production pack.
These checks were local; native rendering was not exercised.

Working if: navigation retains its original proportions at every checked size,
compact schematics keep readable structural and damage linework, unknown source
ink stays original, and STATUS advertises only its actual return action.

Working if: every verified station uses its own 16:9 layout, all live source cells
remain visible, unknown overlays return to full 4:3, and Restored removes the reflow.

The dedication to David "Ming" Kenny remains on the final credit card in Genesis
and Upscaled, and is inherited by Modern and Tactical. EGA is deliberately untouched, so its framebuffer contains the
original credits. EGA, Genesis and Upscaled keep their existing vehicle rendering. Modern and Tactical share the same source-bound vehicle geometry; Tactical alone adds the masked decorative plants.

## Tactical station and control readability

1. Compact headers place the station name and its role on a shared baseline,
   with measured separation. Campaign and HUD labels remain in their existing
   right-hand column. Larger windows retain the established two-line header.
2. The active F1-F4 station keycap has an amber outline as well as its existing
   fill, making the current position easier to identify across vehicle views.
3. Current-station commands use individual keycaps, separating each original
   key from its action. These are keyboard legends, not new clickable controls
   or additional bindings.
4. Footer groups use actual font measurements and a clear gap between station
   switching and station actions. Compact labels grow within the existing
   footer. STATUS keeps only its genuine any-key return action.
5. The map's verified LOCAL or OVERVIEW label has a matching Z keycap. It remains
   above the map; terrain, source cells, markers, projection and proof are unchanged.
6. Keycap outlines and registration corners retain at least one output pixel,
   preserving their definition at smaller browser sizes.

The actual Godot Web HUD regression passed 527 checks. Twenty-nine paired
browser cases covered five Tactical stations, compact windows, genuine crew
messages, source-forced fallbacks and rejected navigation. Seven Modernized
views, including switchback, were pixel-identical. Map contents, instruments
and complete fallback source frames also remained unchanged. Fifteen crew-strip
captures exactly matched an independent original-render reference with only the
incumbent footer legends omitted. This distinguishes removal of the old compact
keycap antialiasing fringe from any change to source content. Only the Tactical
chrome and map-label scripts changed in this pass's production pack. Verification
and delivery remain local; native rendering was not exercised.

Working if: all five stations retain readable identities and original commands,
active keycaps remain distinct, crew reports stay unobscured, map labels remain
outside map content, and Modernized keeps its existing pixels.

## Tactical compact instrument detail

1. Ammunition, stores, heading, fuel and other verified readings increase their
   font size in compact windows. Readings target 13 output-pixel font sizes,
   with exact width and height fitting where their source-owned cells are tighter.
2. Instrument labels target 12 output-pixel font sizes. Complete system names
   remain intact; labels fit their actual cells without new abbreviations.
3. Label/value columns allocate space using the larger reading's measured width.
   READY and other long source readings remain right-aligned and separated from
   their labels. All values and foreground state meanings remain source-authoritative.
4. System and temperature lamps retain readable silhouettes and output-pixel
   outlines. Filled, fault-cross, caution-dash, inactive-outline and target-lock
   bracket meanings are unchanged. Labels retain a measured gap before the lamp.
5. Gauge ticks are clearer and segments retain at least one output-pixel gap.
   Original scale labels, segment counts, lit counts and segment colours are unchanged.
6. Row separators, selection borders and ammunition-selection pointers remain
   distinct at smaller sizes, using the existing olive and amber visual language.

The actual Godot Web HUD regression passed 679 checks. Thirty paired browser
cases covered compact and normal stations, source-footprint fallbacks, genuine
crew messages and rejected panels. Seven Modernized views and both Cupola sizes
were pixel-identical. Every changed pixel remained inside an individually accepted
instrument rectangle; maps, cameras, crew messages, chrome and unknown panels were
unchanged. STATUS tank geometry was also pixel-identical. Source verification,
panel registration, navigation geometry and damage interpretation retain their
existing code. Only the Tactical instrument script changed in the production pack.
Verification and delivery remain local; native rendering was not exercised.

Working if: compact readings and labels stay fitted and separated, all original
indicator meanings and gauge segments remain visible, unknown ink stays original,
and Modernized retains its existing pixels.

## Tactical cartographic material finish

1. Accepted grass and earth regions gain a subtle, static print texture. It is
   anchored to source-map coordinates and communicates material only, with no
   invented elevation, vegetation, objects or tactical information.
2. Water gains restrained teal material variation and a clearer bank finish.
   Bank shading uses the existing contour distance; the Hermite arcs, original
   cell cores and one-cell corridors retain their existing geometry.
3. Existing cream and grey routes gain cleaner, more distinct material colours
   and edge separation. Road widths, crossings, connectivity and original
   palette-class distinctions remain unchanged.
4. The existing map grid is easier to read over accepted materials, at its
   original spacing and coordinates. The wide-map surround retains at least
   one output-pixel stroke at compact sizes, without shifting the map or labels.

The player point's radius derivative is evaluated before varying shader
branches, keeping compact edge smoothing independent of neighbouring material
shading. Its source-proven footprint, selected colour and point geometry remain
unchanged. Black and asymmetric marker rows retain their exact source writes.
Protected source patches outside that proven point retain their previous pixels.
Fallback LOCAL terrain remains original when its UI mask does not own the map.

The actual Godot Web HUD regression passed 729 checks. Twenty-two paired browser
cases covered both map modes, three viewport sizes, source-footprint fallbacks,
stale proof, marker colours and Modernized switchback. All three Modernized
views, both stale-proof views, Gunner, Status and both fallback LOCAL views were
pixel-identical. No changes occurred outside the Tactical map and its surround.
Exact GPU source-coordinate readbacks checked every protected patch; thirteen
incumbent-material reference views confirmed that new shading does not change
the stabilized player marker. Black, colour and asymmetric marker probes use
synthetic source-write variants of recorded frames, rather than additional
recorded gameplay events. Source proof, terrain classification, cache identity,
contour geometry and map registration retain their existing code. The shader
uses the same two textures and no time-based effects or extra rendering pass.
Only the map script and shader changed in this pass's production pack.
Verification and delivery remain local; native rendering was not exercised.

Working if: accepted materials have a coherent field-map finish, source routes
and water retain their geometry, protected marks remain intact, source-selected
player colours stay inside their exact footprints, compact borders stay visible,
and Modernized retains its existing pixels.

## Tactical section hierarchy and fallback navigation

1. Gunner, Commander and Status section headings target a 12 output-pixel font
   size at compact widths, while retaining the established normal-size lettering.
   Complete titles fit their measured columns, at their original baselines.
2. Restrained trailing rules align each title with its instrument group. Rules
   start after the measured text and retain one output-pixel thickness. The map
   heading reserves the existing LOCAL/OVERVIEW badge's space; no rule enters a
   live panel, camera or map.
3. Source-footprint fallback views now use the same amber-key, olive-surround
   action keycaps as the wide HUD. Each complete key and action label is fitted
   to its available gutter width. Exact existing keys, command meanings, row
   positions and the fallback Status return label remain intact.
4. Fallback role labels retain the complete existing station description,
   including COMMAND & NAVIGATION and VEHICLE SYSTEMS. Narrow gutters wrap the
   original words into at most two fitted lines, keeping both campaign metadata
   and the lower action group separated from the original game frame.

The actual Godot Web HUD regression passed 1,070 checks. Thirty-three paired
browser cases covered all five stations, normal and compact widths, three small
wide layouts, ten source-forced fallback views, rejected navigation, crew messages
and Modernized switchback. All seven Modernized views were pixel-identical.
All live camera, map and instrument rectangles, complete fallback source frames,
map-mode keycaps and crew messages were unchanged. Wide Driver and Cupola views
were also pixel-identical. Every changed pixel stayed in an incumbent section-
heading band or spare fallback gutter. Forced fallback fixtures use the established
test-only unknown source-cell/plate-ownership rejection; they are variants of
recorded frames, rather than additional recorded gameplay events.
Only the Tactical chrome script changed in this pass's production pack.
Verification and delivery remain local; native rendering was not exercised.

Working if: compact section titles are legible and complete, measured rules stop
before live content and the map-mode badge, fallback keycaps and full role labels
fit their spare gutters, all original game pixels remain visible, and Modernized
retains its existing pixels.

## Tactical diagnostic schematics

1. Vehicle diagrams separate the recessed tracks, turret deck faces, hatch rings,
   gun sleeves and engine louvers using the existing olive and cream palette.
   The outer hull, gun and turret silhouettes retain their existing coordinates.
2. Repeated mechanical details retain at least four output pixels between lines.
   Secondary track rails, hatch rings and deck engraving appear only when the
   schematic is at least 300 output pixels wide, keeping Commander miniatures
   cleaner without removing their primary structure.
3. Proven damage uses a translucent warning wash, preserving the underlying
   vehicle anatomy instead of obscuring it with an opaque rectangle.
4. Each existing damage zone has clear corner marks and clipped diagonal
   hatching. Hatch spacing retains at least seven output pixels. The five zones,
   bit order, source fingerprints and unknown-pixel rejection remain unchanged.

This pass changes only the Tactical schematic renderer. It introduces no new
readings, labels, animation, damage inference or gameplay state.

The actual Godot Web HUD regression passed 1,184 checks. Twenty-six paired
browser views covered Commander and Status diagrams, normal and compact sizes,
source-forced fallbacks, combined damage and rejected source ink. All seven
Modernized views were pixel-identical. Every changed pixel stayed inside a
Commander or Status schematic; cameras, maps, readings, lamps, headings,
controls and crew pixels were unchanged. The rejected diagram also remained
pixel-identical. All 32 original damage RGB/tag fingerprints match the unchanged
catalogue. Combined-damage captures use the existing CPU-oracle composition,
whose crop matches the all-five-zones entry, rather than a newly recorded combat
event. Only the Tactical instrument script changed in the production pack.
Verification and delivery remain local; native rendering was not exercised.

Working if: Commander miniatures retain distinct mechanical layers, Status damage
remains readable over the tank anatomy, every warning stays registered to its
original zone, unknown diagrams retain source pixels, and Modernized is unchanged.

## Tactical retained instrument drawing

1. Unchanged accepted instrument panels retain their existing Godot drawing
   commands, avoiding repeated text layout, diagram construction, clipping setup
   and hide/show operations.
2. Source verification still runs on every frame. Reuse happens after the current
   accepted panel list is built; ownership, source pixels and previous acceptance
   decisions are never cached by this optimization.
3. The retained state includes all readings, gauge data, orientation geometry,
   damage, panel rectangles, station, layout mode, dimensions and font resources.
   Nested changes invalidate a detached copy; resizing and font-resource changes
   also refresh the drawings. Advancing draw sequences and framebuffer-page
   metadata still receive normal verification without unnecessarily redrawing
   identical instruments.
4. Only one current drawing-state snapshot is retained. Clearing the HUD releases
   it and hides all panels immediately. Rejected panels disappear while other
   accepted panels remain available, and valid source data restores them.

The rendering functions and source-verification body are unchanged. This is a
Tactical-only drawing optimization with no reduction in visual detail or update
frequency. The actual Web HUD regression passed 1,228 checks, including nested
reading changes, gauge/orientation/damage changes, font updates, resizing,
advancing provenance, rejection, recovery and explicit clearing. Across six
identical updates at each of four stations, instrument draw callbacks fell from
78 to zero. This measures avoided drawing work, not an end-to-end FPS gain.
Twenty-nine paired browser views were pixel-identical, including all seven
Modernized comparisons, compact and fallback layouts, combined damage, rejected
and recovered diagrams, crew updates and station switchback. Only the Tactical
instrument script changed in this pass's production pack. Both browser bundles
were updated locally; native rendering was not exercised.

Working if: repeated identical verified frames cause no instrument draw callbacks,
changed readings and geometry redraw promptly, rejection hides stale panels in the
same update, the retained state stays bounded, and Tactical and Modernized retain
their existing pixels.

## Tactical player reference

The in-game Help reader follows **HUD Style**, independently of Graphics.
Tactical uses the cockpit's olive surfaces, cream body text, amber section and
shortcut emphasis, and Barlow Condensed controls. Search focus, selection,
clear button and the scrollbar use the same palette. The existing five sections,
manual text, numerical specifications, illustrations and creator credits remain
unchanged.

Tactical sizes and recentres the reader when its host viewport changes, leaving
space for the embedded title bar even on the 640 × 360 canvas. Section changes
and searches return to the beginning of the scrollable content. Restored retains
its original theme and layout, including when the retained reader is reopened.
The menu's existing held-key quarantine still protects gameplay while reading.

The browser asset selector also includes the guide's three source-reviewed JSON
indices. Previously, its private-art-only selection shipped the illustrations
without the text or index, so Help opened empty in every graphics mode. This
packaging repair restores the same guide for both styles; it does not change
Modernized's rendering or theme. No original game files are added.

## Tactical 3D daylight and materials

Tactical's source-bound vehicle and building facets now share the fixed world
sun used by its meadow and foliage. Warm light and a restrained cool fill retain
the authored paint colours. Hull facets receive a broad paint highlight;
tracks, wheels and masonry stay matte. The original courtyard and source-ordered
crew planes keep their separate treatments.

Grass slopes use the reconstructed facet normal beneath their small material
relief instead of assuming a horizontal surface. Earth hills retain their
existing palette with directional light. Tactical roads sample the pinned road
texture for their middle/fine aggregate and relief, keeping the exact original
road shape. Rivers receive a restrained blue-green body and broad filtered
highlights inside the same opaque source polygons.

The normal is reconstructed before ownership rejection, in the original world
coordinate frame. No mesh positions, ownership masks, source input packets,
collision, gameplay state, texture assets, shadow/reflection passes or animation
clocks are added or altered. Modern's shader path remains unchanged.

Local Web verification on 2026-10-12 passed 105 focused material checks across
12 terrain, vehicle, structure, tree and crew studies. Eighteen matched browser
views include every station, zoom, sensor view, scan, compact driver and a
recorded camera turn. All seven Modernized comparisons are pixel-identical;
Tactical differences are confined to the 3D view. In the recorded thermal view,
already-rendered vehicle/building facets receive the new light while the sky,
sight, road, ground and black-pixel coverage remain identical. An unsupported
palette still preserves the source fallback. Native rendering and performance
delta were not measured. Evidence is in
`artifacts/tactical-daylight-20261012/`; this pass remains local only.

Working if: matched Modernized and switchback frames are pixel-identical,
Tactical's new material pixels stay within the existing source coverage, and
vehicle/terrain studies retain geometry and stable same-frame rendering.

## Tactical shrub and meadow forms

1. Five overlapping shrub lobes now have two shoulder rings and gently rounded
   leaf normals. They retain the low-poly style with fuller crowns, using 147
   triangles per shrub, below the existing 200-triangle ceiling.
2. Each existing plant seed supplies stable width, height and depth proportions.
   The scale is applied in plant-local axes before the captured camera transform;
   turning the optic cannot stretch a plant. Lighting uses inverse-scale normal
   transformation for these non-uniform proportions.
3. Grass keeps its five blades and 32-triangle mesh, with narrower stems, bent
   upper sections and varied tip lean. Its planting locations and distance fade
   are unchanged.
4. Broad root-to-tip leaf colour separates shaded interiors from exposed tips.
   Grass tips gain restrained straw colour, and stems retain their separate bark
   treatment. These gradients require no extra textures or animation clock.
5. The original two instanced batches, source ownership rejection, flat-ground
   eligibility, deterministic grid cache and ordering remain in place. Plants
   still cannot paint over original roads, riverbanks, slopes, actors or trees.
   Modernized never enables this decorative foliage.

Local Godot Web draw-pass checks passed, including mesh bounds, unit normals,
stationary instance-buffer identity, camera-relative proportions, grid reuse,
source immutability and rejection. Eighteen paired browser views confirmed
pixel-identical results for all seven Modernized comparisons, Tactical thermal
and Status. Changed pixels stay inside the 3D camera; the sampled gunner road,
sky and distant actor regions and opaque reticle interiors remain identical.
The reticle's antialias fringe may composite different decorative grass behind
it; its drawing code and source geometry are unchanged.

The shrub increases from 107 to 147 triangles; grass remains at 32. No rendering
batch or texture is added. Native rendering and an end-to-end performance delta
were not measured. Evidence is in `artifacts/tactical-botanical-20261012/`.

Working if: crowns look fuller in the close driver view, grass blades retain
their shape without rigid broad fans, unchanged source frames reproduce exactly,
the protected world and HUD remain untouched, and Modernized comparisons remain
pixel-identical. This pass is local only.

## Tactical mechanical and architectural finish

1. Source-tagged moving track bands receive filtered link grooves and restrained
   raised-edge highlights. The existing source-position phase remains unchanged;
   this adds no clock, odometer or new motion inference.
2. Source-tagged road wheels separate rubber sidewalls, painted centres, rim
   edges and recessed spokes. Radial detail filters against the projected pixel
   footprint, using the existing wheel coordinates and silhouettes.
3. Verified pitched roofs gain shallow courses and staggered joints. The authored
   clay, slate and ridge colours remain intact. Flat roofs use quieter, widely
   spaced sheet joints instead of the pitched-roof pattern.
4. Verified wall faces receive broad plaster variation and a restrained tint at
   their base. Existing doors, windows, geometry and source-visible markings
   remain unchanged; no damage or additional architectural features are inferred.
5. Fine seams fade before their period drops below two output pixels. UV
   footprints are evaluated before source-ownership discard. Patterns stay in
   object-local coordinates, with no new images, mesh triangles or render passes.

This shader treatment is confined to Tactical. Modernized follows the original
branches. Turning surface variation off restores the incumbent material finish.

Verification: 111 Web material checks passed, including eight unaffected model
studies and detail-off comparisons. Eighteen paired browser views include seven
pixel-identical Modernized views. Tactical changes remain inside the 3D viewport;
status, zoom and the sampled near terrain/foliage remain identical. Thermal model
surfaces receive the finish while sky, sight, road, ground and black coverage
remain fixed. Close studies and receipts are under
`artifacts/tactical-finish-20261012/`. Native rendering and performance deltas were
not measured in this pass.

Working if: close vehicle and building studies show the separate material
finishes, their geometry and black-background coverage remain fixed, stationary
frames and world rebases preserve the pattern, and matched Modernized frames
remain pixel-identical. This pass is local only.

## Tactical canopy and bark refinement

1. The illustrated tree's existing leaf facets receive deeper evergreen interior
   colours and warmer upper foliage. Leaf alpha, crossed source planes, trunk
   widths and planting positions are unchanged.
2. The existing source-placement colour seed blends restrained evergreen and
   olive variants. Neither the clock nor the camera supplies a new random seed.
3. Trunks receive longitudinal bark grain, a restrained root tint and a shaded
   collar below the crown. Grain filters out before its period drops below two
   pixels; its derivatives are evaluated before source-ownership rejection.
4. Distant horizon trees share the same crown palette with a cool distance tint.
   Their alpha, positions and the existing hedgerow profile remain unchanged.
5. The finish requires Tactical and surface variation. Detail-off restores the
   previous material finish. Modernized's shader branches remain unchanged, and
   this pass adds no assets, geometry, texture samples or rendering batches.

Local Web verification passed 151 checks across 16 material studies, including
near/distant trees, both palette extremes, eleven unchanged control models and a
horizon scene with a protected source actor. Detail-off, rebase, stable-frame,
geometry, source-packet, coverage and Modernized switchback checks passed.
Eighteen paired browser views include seven pixel-identical Modernized views;
every Tactical change stays inside the 3D camera. Status, sampled near-ground
foliage and protected thermal sky/sight/road/ground pixels remain identical.
Native rendering and end-to-end performance deltas were not measured. Evidence
is in `artifacts/tactical-canopy-20261012/`.

Working if: nearby and distant trees retain their original coverage while gaining
coherent material depth, stable source frames and restores reproduce exactly,
sky/ground/actors remain protected, and Modernized comparisons are pixel-identical.
This pass is local only.

## Tactical road and water finish

1. Source-tagged road faces receive fine mineral grain and pores over their
   existing texture. Grain is world-anchored and fades before its period falls
   below two output pixels. No stones, damage, tracks or lane markings are added.
2. Roads use a more neutral gravel palette and a separate distance tint, reducing
   the previous meadow-green cast. Geometry, edges and silhouettes are unchanged.
3. Water uses two oblique, gently warped ripple fields to break up parallel bands.
   Their gradients affect material normals only, without moving the opaque plane.
4. A blue-green body colour blends towards a sky tint at grazing angles, with
   restrained fixed-sun highlights. No scene reflection, hidden actor, depth
   texture, new rendering pass or independent animation clock is introduced.
5. Detail footprints are evaluated before source-ownership rejection. Surface
   variation off restores the prior road and water finish. All changes are
   Tactical-only; Modernized retains its previous branches.

Local Web verification passed 147 checks across 15 material studies, including
near/distant roads and rivers, grazing-angle water and ten unchanged control
models. Source packets, geometry and coverage remain fixed; detail-off,
world-coordinate restoration and Modernized switchback checks passed.
Eighteen paired browser views include seven pixel-identical Modernized views,
and fully unchanged Thermal and Status captures. Every Tactical change stays
inside the 3D camera. In the gunner capture, differences are confined to the
projected source road polygons with a two-pixel filter margin. Native rendering
and end-to-end performance deltas were not measured. Evidence is in
`artifacts/tactical-terrain-20261012/`.

Working if: road grain resolves near the viewer and filters at distance, rivers
retain opaque coverage with varied surface light, original road/river boundaries
and source state stay fixed, and Modernized comparisons remain pixel-identical.
This pass is local only.

## Tactical hillside material finish

1. The prefiltered field atlas now uses each verified hill face's original
   source-fixed UV plane, including x/z and y/z faces. This removes the
   stretched vertical streaks caused by projecting that detail onto x/y.
2. Grass slopes gain broad, restrained pasture-colour variation. Decorative
   blade shading fades on steep faces; source grass/earth classification is
   unchanged, and no foliage is planted on unsupported slopes.
3. Earth slopes receive warmer soil and mineral colour variation, reusing the
   existing hill atlas at broad, middle and fine scales.
4. Material gradients are projected into each source face's tangent plane.
   Fine relief changes surface light only, leaving every vertex and boundary
   fixed. The slope uses the same fixed sun as Tactical foliage and vehicles.
5. Fine relief is footprint-filtered and distance-faded. Surface variation off
   retains the preceding finish. No textures, rendering batches, shadow passes,
   simulation clocks, terrain features or gameplay cover are introduced.

Local Godot Web verification passed 158 checks across sixteen material
studies, including six slope cases and ten unchanged controls. Source packets,
geometry and coverage are unchanged; static-frame, world-coordinate restore,
detail-off and Modernized switchback checks passed. Eighteen paired browser
views include seven pixel-identical Modernized controls and unchanged Tactical
Thermal and Status. Changes in the turned Driver frame stay within the
projected original hill faces, with a two-pixel filtering margin. Sampled gunner
road, sky, foliage and far-actor regions are unchanged. Native rendering and
end-to-end frame-rate impact were not measured. Evidence:
`artifacts/tactical-slopes-20261012/`.

Working if: steep hills lose projected texture streaks, grass and soil have
coherent surface depth, stationary and restored source frames remain stable,
terrain silhouettes and actor visibility remain fixed, and Modernized retains
its previous pixels exactly. This pass is local only.

## Tactical canopy and window finish

1. Existing `glass` and `cockpit` facets on ten intact building, truck and
   helicopter models receive an explicit material tag. This classification
   uses authored semantics and model identity, never a blue-colour match.
   Wrecks, vents, canvas, rubber, paint, window frames and unknown models retain
   their preceding treatments.
2. Tactical glazing retains its authored tint with a deeper body colour and
   restrained angle-dependent sky fill. The sky colour uses Tactical's fixed
   daylight palette; it contains no reflected scene objects or hidden actors.
3. Broad fixed-sun highlights fade with distance. There is no independent
   animation clock, high-frequency sparkle, transparency, reflection viewport,
   added geometry, texture or rendering batch.
4. The new tag retains the original points and adds no UV coordinates.
   Modernized and surface-variation-off continue through their existing
   material paths. Original painter ordering and ownership still determine
   every visible opaque pane.

Working if: close canopies and windows read separately from painted surfaces,
new colour stays within tagged glazing, source coverage and geometry remain
fixed, and matched Modernized views reproduce their previous pixels exactly.
This pass is local only.

Verification: 444 checks passed in the Godot Web renderer across 16 material
studies and explicit model/material classification checks. Seven studies show
the new glazing, including opposite-angle truck and helicopter panes and a
distant building; nine non-glazing controls retain their previous pixels. A
production-shader semantic mask confirms every changed pixel remains inside
tagged glass. Detail-off, Modernized, source packets, geometry, opaque coverage
and static-frame restoration are checked. All 18 paired recorded station views
are pixel-identical, including seven Modernized controls. These particular
station frames contain no eligible glazing models, so they provide preservation
evidence; the material studies provide visible-change evidence. Native rendering
and a performance delta were not measured.

## Grounded Tactical scrub and original-PC presentation choices

1. Tactical shrub crowns now reach at most 12.3 source units before the existing
   deterministic instance scaling, compared with 24 previously. The horizontal
   cluster pattern is retained, with shorter forked stems and a lower canopy.
   Leaves stay above the ground and stems still end at ground level. The shader's
   root-to-tip colour gradient follows the new 12.5-unit height envelope.
2. Plant placement, grass geometry, contact footprints, source ownership and the
   existing two instanced batches remain unchanged. This lowers decorative
   obstruction without changing original scenery, actors or gameplay cover.
   Modernized has no decorative shrub layer and retains its preceding 3D output.
3. The Restored HUD's three main-round icons now enlarge the original PC glyphs,
   preserving their thinner bodies, fins, tips, proportions and well colours.
   The shared palette-preserving Scale3x shader refines their contours. Each
   crop is explicitly bound to its shader source sampler, including reloaded
   icon controls. Exact source-cell matching and current UI/plate ownership still authorize each
   icon; changed or unowned cells remain original. Tactical HUD keeps its
   preceding instrument treatment. Ammunition values and selection stay PC-owned.
4. EGA Upscaled is an additional choice beside plain EGA and the existing
   generated-art Upscaled mode. It enlarges the entire current original frame,
   including portraits and frontend scenes, without replacing or recolouring
   people. The selector and graphics-cycle shortcuts include this PC-only mode.
   Switching back clears its shader flag and restores the preceding render path.

Working if: Tactical scrub reads as low rooted foliage, original actors and
roads remain clear, Restored rounds retain the thinner PC silhouettes, EGA
Upscaled selects only original colours, and Modernized changes are confined to
the three requested ammunition cells. This pass stays local.

Verification: five focused Godot Web suites passed. The draw-pass, menu,
shortcut and quality suites report 931 checks combined; the compositor reports
329,342 exact RGB comparisons, including the Scale3x oracle, thin-round source
contours, dark-brown colour, borders, guards and switchback. Eighteen paired
station views confine every Modernized change to the three requested ammunition
cells; five other Modernized captures are pixel-identical. Tactical changes stay
inside the 3D view, with its HUD, Status, thermal, sampled roads, sky, sight ink
and actor region unchanged. Four additional browser captures exercise plain EGA,
EGA Upscaled, the existing Upscaled choice and return to Modernized. Both EGA
choices retain the 11 original frame colours in the captured mission, excluding
the existing temporary remaster feedback label. Returning to Modernized is
pixel-identical outside that same label; a label-free compositor test verifies
exact restoration. Native rendering and a performance delta were not measured.

## Native donor boundaries

`tools/build_pc_graphics_catalog.py` produces the local-only pinned native pack.
Every donor is a hash-checked extraction under `local-art/genesis/source`.
The catalogue pins the recognition catalogs, donor dimensions, image hashes and
original plate identities. The production renderer loads no remastered image in
its Genesis path. Generated atlas pixels copy native donor colours directly.

Cockpit and motor-pool material pixels require an original plate tag, opaque UI
ownership, the correct original resource identity, and an exact original RGB
pixel match. Known instrument wells and captured-world regions are excluded.
The STATUS diagram requires the entire original schematic to remain pristine;
a single changed pixel rejects the complete native schematic. Moving driver
roof parts, maps, numbers, gauge values and unsupported states remain PC pixels.

Title, four flash states and eight credits require complete original-frame
recognition. Original credit rectangles are copied intact before the dedication
is added. Office neutral and speaking poses require the complete original region
above an observed dialogue border. Facepalm remains original because no native
Genesis pose has been verified. Known information illustrations and all four
crew-information portraits use native crops; HEAT uses a pinned complete PC
baseline frame. The crew diagram uses its original 200×61 crop. Live crew faces
require all original opaque face pixels and UI ownership to match.

The three ending papers and two aftermath scenes now use their exact decoded
Genesis donors. Upscaled uses the corresponding authored versions. Later PC
newspaper prose remains original-authoritative and is handled separately from
the full-paper artwork. The publisher card preserves PC Dynamix identity.
Additional authored Wilson performances have no proven native-pose counterpart,
so Genesis retains conservative original-PC pose fallbacks.

Unknown transitions, menus without matched illustrations,
world geometry and effects retain PC pixels in Genesis. Existing native source
availability does not imply that every variant has a verified live binding.

## Tactical near-field foliage lighting

Shrub crowns and grass now use per-fragment rounded-normal shading, cool sky
fill and warmer earth-facing fill. Broad leaf highlights and restrained
backlighting pick out the upper growth; these accents fade with distance.
The original planted positions, plant silhouettes, stems and soft contact
footprints are retained. There are still two instanced batches, with no added
textures, triangles, animation clock or shadow pass. Modernized does not use
this shader. Original ownership still rejects decoration over roads, water,
actors and unsupported ground.

Local Godot Web verification passed 60 draw-pass/material assertions and
18 paired station views, including six close-up foliage studies, zoom, thermal,
scan, compact Driver and a source-recorded turn. Seven Modernized captures,
Tactical Thermal and Status were pixel-identical. All changed station pixels
were inside the 3D viewport; sampled road, sky, actor and opaque reticle regions
were unchanged. Native rendering and end-to-end frame-rate impact were not
measured. Evidence: `artifacts/tactical-leaflight-20261012/`.

Working if: near-field leaves read as rounded, softly lit volumes, stationary
views remain stable, protected source features stay visible, and switching
back to Modernized reproduces its previous pixels exactly.

## Tactical vehicle-material finish

Tactical now distinguishes authored engine vents, truck canvas and rubber tyres
from painted armour. Vents and grilles have cooler, deeper recess colours and
restrained edge light. Existing mesh louvres supply their shape; the shader adds
no slots, tread patterns or new parts. Barrel bores, which share the dark vent
palette, are explicitly excluded.

The truck canopy has broad, soft fabric variation and a subtle woven finish.
Tyres have darker, matte rubber shading. Fine fabric and rubber detail fades
with its screen-space footprint. Coordinates use each authored face's dominant
local plane, including horizontal canopy tops, so camera translation and world
rebasing cannot slide the finish. These materials share Tactical's established
sun and sky lighting. Turning surface variation off preserves the preceding
material appearance. Modernized keeps its existing rendering.

Both **EGA Upscaled** and **Genesis Upscaled** remain independent choices in
the native Graphics menu and browser selector. The generated-art choice is
now explicitly labelled Genesis Upscaled; its saved identifier remains
`upscaled`. EGA Upscaled retains `ega_upscaled`, original PC colours and the
existing palette-preserving filter. Original-resolution Genesis remains a
separate option. No graphics mode or donor artwork has been removed.

Local Godot Web verification passed 263 material assertions and 270 menu
assertions. Seventeen material studies include six visible positive cases:
elevated T-62 and M113 engine decks, truck front/rear and distant views, and
Hind vents. Their changed pixels remain inside the exact semantic material
mask, with unchanged coverage, geometry, source packets, rebasing and restores.
Eleven controls, including flat-on tank/APC views, remain unchanged. All 22
paired mission/selection captures are pixel-identical, including eight
Modernized comparisons and both upscale modes; these recorded mission views
do not expose the new finish. Native rendering and frame-rate impact were not
measured. Evidence: `artifacts/tactical-equipment-20261012/`.

Working if: eligible materials have distinct finishes only in Tactical,
original silhouettes and visibility remain exact, barrel bores and other
untagged surfaces are unchanged, Modernized switches back to identical pixels,
and both upscale choices remain independently selectable.

## Upscaled donor filtering

Crew popup faces, information-page illustrations and Wilson office poses are
uploaded with mipmaps and drawn with linear-mipmap filtering (Wilson
premultiplied), so minified donors are filtered rather than aliased. The
frontend shader samples the portrait in uniform control flow, so mip selection is
defined at the `portrait_rect` and `restored_height` edges. Original-coverage
masks remain nearest. Native `--native` captures have not yet been rerun for this
change, so shader compilation and pixels are not yet verified natively.

Working if: the `--native` portrait, information, frontend and Wilson tests pass
their adjacent-mip-level probes (`godot/tests/pc_mip_reference.gd`).

## Integration

`pc_tandem_frame.gd` provides:

* `load_graphics_sources(root)` once at startup.
* `set_frame(source, presentation, world, program)` for a newly paired frame.
* `present_frontend(program)` for program-aware frontend routing.
* `set_graphics_mode("ega" | "ega_upscaled" | "genesis" | "upscaled" | "modern" | "tactical")` for immediate switching.

`graphics_mode` reports the selection. `native_graphics.loaded`, `load_count`
and `active` expose source-pack readiness and actual donor/fallback coverage.
The mode transaction completes in one synchronous call. EGA and Genesis hide
all scalable text, reticle, portrait, instrument and frontend remaster layers.

## Reproduction

```sh
python3 -m tools.build_pc_graphics_catalog
./tools/godot.sh --headless --script res://tests/test_pc_graphics_modes.gd
./tools/godot.sh --disable-render-loop \
  --script res://tests/test_pc_graphics_modes.gd -- --native
```

The native gate replays 158 existing transition fixtures across the lifecycle,
information pages, title and credits, all four stations and STATUS. It checks
exact EGA output, native donor samples and fallback pixels, same-frame Upscaled
restoration, missing-asset rejection, Modern UI reuse, immutable inputs and one-time asset loading.
Results and selected rendered frames are retained under
`artifacts/graphics-modes-work/final-native`. This is machine preservation evidence and
implementer visual review, not independent aesthetic or full-mission acceptance.

## Gunner donor-margin correction

The first native atlas excluded the PC instrument wells but still sampled the
captured Genesis instrument margins. Those wells have different extents, so
baked letters and widget edges leaked beside the live PC instruments. The first
native sampling gate was insufficient: it faithfully checked the chosen atlas
without independently checking its material-only eligibility.

Both complete gunner lower side consoles now retain PC pixels, including their
outer margins. Native donors remain on eligible surrounding and central framing.
Independent tests require zero donor alpha throughout those side consoles and
compare every surviving gunner-tagged pixel there directly with the source
frame. This intentionally conservative fallback avoids invented clean material
and preserves every current field and selection. The repair evidence is under
`artifacts/graphics-modes-work/side-console-native`.

### Tactical source effects

Tactical adds source-bound smoke and particles in one transparent mesh batch:

* Smoke deployment uses SIM's original active flag, timer and streamed canister
  position. Rounded billows expand and dissipate with that timer. When the
  original smoke background places the optic inside the cloud, the original
  paints every surface that one colour, so immersed billows soften the whole
  view and hide exactly what the original hides (see "Original light states").
* Guided missiles receive a compact motor glow confined to the observed flare's
  registered sprite rectangle. The original AX and enemy guided-launch routines
  allocate shape-base + 71 with header 100 and movement speed 250, then
  alternate shapes 186/187 in the pinned game. Both flare phases retain the glow.
  Only the actually observed, matching projectile is eligible. A launcher crew
  model alone never produces a flare. No wake is laid along the RAM travel
  direction, so the glow never points back at a launcher before the flare's own
  motion shows it.
* Every visible, identity-matched vehicle with admitted engine geometry receives
  the same restrained idle fumes from its original observed vent face. They
  shade only pixels the original painted as that vehicle, inside the rectangle it
  was drawn into, so they never extend a silhouette over sky, a crest or a tree
  line. A vent outside the drawn on-screen hull emits nothing. RAM speed, heading
  and position select and shape nothing, so moving, reversing and parked vehicles
  look identical. There is no ground dust, because it could only signal motion
  the original screen does not show. This retracts the earlier rule that
  stationary engines are not assumed to be running: Nell approved idle fumes on
  parked vehicles on 15 October 2026 ("yes") under the docs/GOAL.md fidelity
  clause.
* Every admitted original effect phase receives shaded smoke, warm fire cores
  and sparse hot fragments. The original bitmap selects its phase and footprint.
  The existing cutout and painter coverage remain authoritative.
* Soft particles sample the same-frame ownership mask. An exhaust root must
  belong to its visible vehicle; hidden or unmatched actors emit nothing.
  Vehicle fumes, missile glow and burst embellishment shade only their own
  object's final painter coverage, so terrain, trees, actors and fallback
  geometry painted over them in the original frame cover them too. Burst
  embellishment and missile glow are also confined to their original registered
  sprite rectangle. Smoke deployment may tint only observed terrain and
  background.
* Particle placement and lifetimes reconstruct from the current source snapshot.
  Interior colour uses a bounded explicit presentation phase, advanced only by
  the existing Tactical dynamics caller. Original pause, focus loss, open menus,
  reduced motion and capture hold that phase; timeline resets clear it. There
  is no emitter simulation or replay of an old launch. Repeated packets at the
  same phase reproduce the same image. Switching
  away clears the particle batch. A finite 512-puff ceiling, one batch and
  derivative-filtered detail bound the additional work. A smoke-timer change
  updates only the small particle batch; actor speed, heading and position never
  dirty it. When the original geometry is unchanged, the terrain and actor mesh
  cache is retained.

Smoke uses rounded colour shading with darker folds, pale lifted crowns
and restrained warm edges. Diesel soot keeps a darker, brown-grey body. Launch
bursts and missile motors use warm-white, gold, orange and cooled-red transitions;
the source-selected sprites retain their authored highlights and cutouts. Shared
colour-only finishes use existing source-seeded noise, with fine detail filtered
before ownership and cutout discard. Opacity, placement and source timing remain
unchanged. These are shaped colour cues, without volumetric simulation or scene
lighting. Modernized, EGA Upscaled and Genesis Upscaled retain their preceding
rendering.

Working if: popping smoke shows a source-timed cloud, an observed guided
projectile has a motor glow inside its flare, a visible vehicle shows the same
fumes inside its own silhouette whether moving, reversing or parked, terrain or
actors painted over a vent hide its fumes, covered emitters stay silent, and
matching Modernized views remain exact.

### Tactical lighting and plume motion, 25 October 2026

Smoke and diesel interiors have slow periodic billow flow and rising colour
detail. Their density noise, opacity, geometry, source ownership and lifetime
expressions are unchanged. The colour phase wraps continuously and does not
extend the separate short impact-spark clock. Only admitted plume geometry
requests animation; an empty source frame stops it.

Plume hemispheres receive the same fixed world-space sun as terrain and armour,
transformed through the observed camera basis. Shaded folds have a restrained
cool fill, with warm sunward shoulders and thin backlit rims. No scene light,
shadow, depth sample or additional draw pass is introduced.

The two registered impact donors select a warm-white initial core followed by
orange cooling edges and subdued soot. The original bitmap selects each phase
and its duration, including the repeated original indices that use those same
donors. Other source-effect phases retain their preceding colour treatment.

Existing baked material occlusion now also damps roughness-dependent specular
inside recesses. Lower-body and building-footing shade varies with the observed
face normal. Aircraft and independently observed flat pieces retain neutral
footing shade. Material changes stay inside existing coverage.

Native Compatibility verification, performance measurements and actual
four-station captures are retained in
`artifacts/tactical-light-particles-20261025/`. This is a local source change,
available through the repository's `Play.command`; standalone release packages
and the hosted browser edition are unchanged.

Working if: smoke interiors roll only while the existing dynamics caller permits
motion, rotating the optic keeps the sun world-fixed, the original impact phases
select their own colour progression, and paired predecessor diagnostics retain
exact particle opacity and material visibility masks.

### Tactical first-use warm-up and source-root plume flow

Startup now draws the daylight and smoke-fallback surface programs with their
production Tactical controls. It also draws ownership, vehicle and particle
programs. Each draw uses an isolated transparent 64-square target and must
produce admitted fragments. Temporary resources are released without advancing
the guest, live effect clocks or live ownership masks. This closes the previous
warm-up gap: submitting a program with `modern_active=false` did not exercise
its Tactical use when the original smoke background removed the blue horizon.

Rising plume detail follows world-up projected at its observed source root,
including perspective in pitched and off-centre views. Deployed smoke uses
each puff's root, exhaust uses the visible vent, and source-smoke embellishment
uses its registered sprite centre. Flow fades before world-up becomes
unprojectable, keeping zenith crossings continuous. Original silhouette noise
and opacity remain in their preceding coordinates.

The moving billow field supplies analytic slopes from its existing four noise
hashes. Its warp Jacobian and source-root tangent frame orient a bounded lighting
normal perturbation. All moving colour and fold contributions share the same
footprint and zenith fade. There are no extra noise samples, post-discard screen
derivatives, displaced vertices or changed alpha expressions.

Working if: startup admits every required program before play, the first smoke
surface transition avoids the previous large first-use stall, projected flow
matches the original camera at pitched/off-centre roots, and moving-fold colour
retains exact predecessor opacity and ownership.

### Tactical screen-space light (local, 2 November 2026)

In daylight, Tactical Play now shades the ground with the same fixed sun as
its materials. The literature review and the choices behind this are in
[tactical-light-research.md](tactical-light-research.md).

* **Sun shadow and contact shading on terrain.** A second viewport redraws the
  original ownership mesh in its own painter order. It keeps the forward depth
  of the original surface visible at each pixel. A single multiplicative pass
  then darkens and cools source terrain and the original ground background:
  where visible scenery or a visible vehicle blocks the sun, where a face turns
  from the sun, close to a building, tree, hill or vehicle, and toward the foot
  of sloped terrain. Only what the original shows can shade: an actor it
  concealed contributes nothing. Vehicles and wrecks drawn as polygons cast
  shadows (Nell, 2 November 2026: "Add these please"), which extends their
  visible footprint beyond the original silhouette. They are never darkened
  themselves. Bitmap-drawn vehicles cast nothing. The pass runs before smoke,
  exhaust and debris, so those stay unshaded.
* **Cloud shadows.** Static, soft cloud patches lie across the terrain out to
  the horizon (approved the same day). They are anchored to the world and
  projected down the sun, so they stay put as the tank moves and have no
  clock. They darken only terrain: a vehicle in a patch stays sunlit, which
  changes how much it stands out from the ground behind it.
* **Sun-leaning plant shadows.** Each decorative shrub and grass footprint now
  leans away from the sun by its height, slightly darker than before. It stays
  inside the same verified grass pixels.
* **Grade.** Inside the 3D view, a filmic contrast curve is applied while the
  light is active. It was strengthened at Nell's request: luminance slope is
  0.78 to 1.22, so the darkest and brightest tones lose up to 22% of their local
  contrast while mid-tones gain it. No channel reverses. Muted colours get a
  lift of up to 30%, sunlit tones are warmer and shade cooler, without pushing
  whites into clipping. HUD, reticle, cockpit art and text are outside it.

The light uses no clock, so pause, menus and captures behave as before.
Night, thermal, smoke and flash passes, EGA, EGA Upscaled, Genesis, Genesis
Upscaled and Modern carry no screen light. `--no-tactical-light` restores the
preceding Tactical pixels exactly. Startup prewarms the depth and shade
programs, and the shade program is admitted only when it visibly darkens a
target. Together they add about 0.39 s to the Modern catalogue's startup
warm-up (165 ms and 220 ms, against about 1.73 s for the existing programs).

Local verification replayed all 32 recorded scenario and station packets through
the production viewer: 252 checks with 0 errors and 27 daylight cases. Shade
changed only terrain or ground-background pixels and never brightened one.
Depth coverage matched ownership exactly, and the depth encoding round-tripped
with zero error. Inserting a wholly concealed actor, or concealed static
scenery, left the lit scenery byte-identical. Toggling the light on an
identical packet recomposes the retained frame, and toggling it back restores
the frame byte for byte. A visible vehicle-sized card on open ground darkens
only terrain beside it. The grade has no channel reversals on rendered
ramps. Modern captures and Tactical with
`--no-tactical-light` are pixel-identical to their pre-change baselines. With
the light on, exactly the 27 daylight views differ, and only inside the 3D
view at all four stations. Before vehicle and cloud shadows, whole-frame redraw
timing with the pass on or off was within this machine's noise (four runs, 1.6 to 2.3 ms
at 1280×485). With 32-step marching and horizon-wide cloud shadow it costs about
1 ms more: 5.25 vs 4.31, 5.91 vs 4.58 and 5.54 vs 4.72 ms, measured while two other
Godot processes were running. That is not a GPU-isolated or moving-gameplay
measurement. Evidence:
`artifacts/gorgeous-20261102/`. Local source only: the standalone apps and the
Web edition are unchanged and nothing is published. The shaders have not yet
been compiled on WebGL 2.

Working if: `test_pc_tactical_light.gd` reports 32 cases with 0 errors, Modern
and `--no-tactical-light` captures match their baselines, and daylight
Tactical frames show sun-leaning plant shadows, vehicle shadows, soft cloud
patches, cool shade on sun-averted slopes and hill feet settled into the
ground.

## Tactical doors, timber and stone trim

1. Existing doors on the seven admitted intact building shapes gain subtle
   vertical paint/wood fibres while keeping their authored colours. The hangar,
   vehicles, destroyed buildings and unrecognised components are excluded.
2. The farm's existing timber panels receive a distinct, quieter painted-wood
   finish. The source-local face projection follows their horizontal/height
   axes; there is no camera-dependent texture phase or invented board layout.
3. Authored window/door surrounds and plinth pieces receive fine mineral
   variation. Only the existing base trim receives restrained weathering.
   Roofs, glass, plaster fields, markings and silhouettes remain unchanged.
4. Material tags decode to their exact incumbent dispatch before depth, roof,
   lighting and Modernized branches. Turning surface variation off restores the
   preceding finish. Detail is derivative-filtered before ownership rejection.
5. No assets, textures, mesh triangles, render passes, clocks or gameplay state
   are added. Near and distant finishes retain the existing Tactical daylight.

Working if: close doors, timber and stone trim have distinct subtle finishes,
untagged faces and coverage remain exact, detail stays fixed under camera/world
rebasing and filters at distance, and matching Modernized renders are identical.
This pass remains local only.

### Tactical authored material textures (local, 12 October 2026)

Tactical uses three neutral authored bitmap details on explicitly admitted vehicle
paint, intact-building plaster, and masonry trims/plinths. The current painted
colours, faction accents, glass, canvas, roofs, crew, foliage and terrain keep
their own existing treatments. The bitmap luminance modulates the authored
colour rather than replacing it. Modernized never samples the new material maps.

The loader pins each PNG's SHA-256, prepares 512-square single-channel mipmapped
textures once, and accepts the set only when all three files validate. Missing or
modified maps retain the preceding Tactical materials. Source-local UVs,
mirrored repeat and explicit pre-discard gradients keep the material attached to
its owning face. Restrained contrast and footprint/distance fading suppress
unresolved detail. No additional geometry, draw pass, animation or game state is
introduced. Both EGA Upscaled and Genesis Upscaled remain available.

Working if: close source-bound paint/plaster/masonry studies show the new detail,
untagged facets and coverage remain identical, missing-map captures retain the
preceding Tactical materials, and paired Modernized captures remain exact.

Local verification: 346 WebGL material checks; 25 studies (18 positive and seven
unchanged controls); 13 exact Modernized comparisons and exact EGA/both upscale
captures. Thirty of 32 full-game paired captures were identical. Two Tactical
views had small horizon-colour differences (171 pixels in compact Driver, 24 in
the turned Driver view; maximum channel difference 7/255), with cause unconfirmed.
These differences are not positive texture evidence. Native rendering and FPS
were not measured. Evidence: `artifacts/tactical-textures-20261012/completion.md`.


### Tactical full-scene material finish (local, 12 October 2026)

Tactical now gives every recognised scene surface its own photographic material
finish. Ten original authored grayscale scans extend the existing steel,
plaster and masonry maps. They modulate the existing paint and light rather than
replacing source colours, faction markings or crew skin tones:

* **Vehicles and equipment:** fine painted-metal grain on hulls, turrets,
  tracks, fittings, wrecks and markings; distinct rubber tyres and leather;
  woven canvas on truck covers, clothing, webbing and flags.
* **Buildings and ruins:** plaster, exposed brick and stone, timber grain on
  doors and structural wood, and distinct tiled/slate roof grain. Empty ruin
  openings stay empty.
* **Ground and transport surfaces:** meadow texture, earthen slope detail,
  asphalt aggregate and appropriate material detail on bridges and hangars.
  The observed world position anchors ground textures.
* **Vegetation:** leaf detail on original tree crowns and low shrub clusters,
  bark on trunks and stems, and grass detail on the existing instanced tufts.
  Dominant-face projection keeps leaf detail proportionate on both the tops
  and sides of shrub clusters. Their existing low canopy height is retained.
* **Water and glazing:** subdued water-surface detail and a faint glass finish,
  retaining the established ripples, highlights and original opacity.
* **Crew:** distinct fabric, webbing, leather and very restrained skin detail,
  with the original pose, palette and painter order preserved.

The existing illustrated cockpit textures are retained unchanged. Unrecognised
surfaces, sky, instrument ink, source effects and thermal rendering retain their
existing treatments. The smoke/particle pass remains intact.

All thirteen material tiles share one 1152-square, single-channel mipmapped atlas
with padded borders. Every authored map is hash-checked and prepared once at
startup. Missing or altered extended maps retain the preceding Tactical finish.
Source-local UVs, mirrored repeat, explicit gradients and footprint/distance
filtering keep grain attached to its face and suppress unresolved detail. The
existing source ownership, silhouette, cover rules and geometry remain intact.
Modernized never applies the atlas finish. EGA Upscaled and Genesis Upscaled
remain separate, available options.

Working if: close eligible surfaces show their distinct material textures,
shrub tops have proportionate leaf detail, original coverage and source-owned
HUD/reticle pixels remain exact, and paired Modernized and both upscale renders
are identical. This pass remains local only.

Local verification: 640 material and 65 foliage WebGL checks passed. Thirty-two
paired playable views confirmed 13 exact Modernized comparisons, exact EGA and
both upscale renders, and Tactical-only changes inside the 3D destination.
Both local browser build copies and all 45 BUNDLE records verify. Native
rendering and FPS were not measured. Evidence:
`artifacts/tactical-realism-20261012/completion.md`.


### Continuous Tactical terrain colour

Prefiltered ground colour uses a gradual footprint and distance tail. Fine
colour hands over to the existing filtered middle texture instead of a flat
mean, retaining road and field definition through the transition. Colour uses
the 16x-bounded footprint ellipse; relief normals keep their preceding
conservative fade. Original terrain ownership, geometry and world anchoring
remain unchanged. Non-ground material responses and Modernized retain their
preceding rendering.

Working if: Tactical roads and fields retain a gradual detail handoff, fine
relief stays filtered, the three Restored ammunition cells show their original
PC glyphs with the current shared sampler shader, and Modernized and both
upscale options remain pixel-identical in the paired browser views.

### Tactical grazing-road filtering (local, 12 October 2026)

The default scenery viewport already uses 16x anisotropic filtering, and the
material atlas requests linear anisotropic mip sampling. The road material's
extra contrast fade previously used the longest pixel footprint, suppressing
resolvable detail at grazing angles. It now uses the footprint ellipse's minor
axis, bounded below by the major axis divided by 16. Rotation and shear therefore
retain the same filtering budget; extremely elongated footprints still fade.
The existing texture gradients, mipmaps, distance fade and sample count are
unchanged. Other material families retain the previous fade calculation.

WebGL confirmed a maximum anisotropy of 16 and actual sampler requests of 1/16.
Seven GPU footprint checks and 32 paired playable views passed. All 13 Modernized
comparisons, EGA, EGA Upscaled and Genesis Upscaled stayed pixel-identical. HUD
outside the 3D, protected sky and opaque reticle ink remained exact. The two local
build copies and all 45 BUNDLE records verify. Only the shared Tactical material
shader payload changed; no original files, observer, HUD or authored assets
changed. Native rendering and FPS delta were not measured.

Evidence: `artifacts/tactical-anisotropy-20261012/completion.md`.

Working if: shallow-angle road detail extends into the middle distance without
removing mip/distance filtering, Modernized and both upscale comparisons remain
exact, and this pass stays local only.

### Tactical material naturalism (local, 12 October 2026)

This pass refines the existing authored textures rather than adding another
rendering layer:

1. **Quieter asphalt:** lower aggregate contrast and height relief reduce the
   large mottled appearance. The existing road texture, source road boundaries,
   anisotropic mip sampling and distance fade remain in use.
2. **Material-specific response:** painted steel, plaster, roofing, cloth,
   rubber and leather have individual contrast/relief weights. Masonry retains
   its stronger grain; timber retains a more pronounced response than fabric.
   Water, glazing and original-colour skin retain their preceding weights.
3. **Less obvious terrain repetition:** a small, continuous coordinate warp
   varies mirrored meadow, soil and asphalt tiles. It stays anchored to the
   observed world position, with no screen-space or wall-clock seed. It changes
   texture coordinates only, preserving source geometry and road/river edges.
4. **Consistent grazing-ground filtering:** meadow and soil now use the same
   16x-bounded footprint ellipse as asphalt. The exact coordinate-warp Jacobian
   is passed to textureGrad, preserving appropriate mip selection. Unresolved
   and distant detail still fades; non-ground materials keep the conservative
   footprint calculation.
5. **Softer vegetation detail:** leaf and grass texture relief is gentler, with
   restrained bark grain. Low shrub canopies, visible stems, source-owned cover,
   instance placement, mesh budgets and the two existing foliage batches stay
   unchanged. Contact shadows retain their preceding material branch.

The shared atlas, thirteen authored maps and three texture samples per eligible
fragment are unchanged. There are no new assets, samplers or rendering passes.
Cockpit art, HUD, gameplay, observer and original files are untouched. Modernized
skips this Tactical finish. EGA Upscaled and Genesis Upscaled remain separate
options. This pass stays local only.

Working if: actual close material studies show the quieter and differentiated
finish, ground detail stays attached to source coordinates, foliage coverage is
exact, and paired Modernized and both upscale renders remain pixel-identical.

Local verification: 36 GPU coordinate/filter/profile checks, 58 production
material checks and 65 foliage checks passed. Thirty-two paired playable views
confirmed 13 pixel-identical Modernized comparisons, exact EGA and both upscale
renders, and Tactical changes confined to the original 3D destination. Source
sky, opaque reticle ink and HUD outside the 3D remain exact. Both local browser
build copies and all 45 BUNDLE records verify. Only the shared Tactical material
include changed in the normal playable package. Native rendering and FPS delta
were not measured. Evidence:
`artifacts/tactical-naturalism-20261012/completion.md`.

### Tactical coherent light and sky (local, 12 October 2026)

1. **Material-specific highlights:** explicit painted-metal, timber, canvas,
   rubber and roofing families now choose their own restrained highlight
   strength and width. Mineral surfaces stay matte. Sun-facing facets receive
   a warm lobe, preserving authored paint colours. Unclassified surfaces retain
   the preceding response; crew planes keep their separate treatment.
2. **Filtered glints:** paint, glazing and water highlights fade with source
   distance and the view-direction pixel footprint. The footprint is evaluated
   before source-ownership discard. The bounded half vector stays finite when
   looking directly away from the sun. Diffuse light and broad reflections remain.
3. **Coherent opaque reflections:** water and glass now share Tactical's sky
   palette and world-angular cloud field. Reflections are analytic sky colour,
   with no reflection of unseen actors, scene/depth sampling, transparency or
   extra rendering passes. Original painter order and source coverage still
   govern the surfaces.
4. **Cloud depth:** the existing broad cloud field receives softer dense-bank
   undersides, brighter thin edges and a subdued warm upper fill. Its placement,
   threshold and world-view coordinates are retained. No independent animation,
   additional cloud noise layer or new weather/simulation state is introduced.

The new finish requires the existing verified daylight horizon marker. A normal
palette alone does not establish daylight: thermal views use that same palette
with different sky/ground colours. Thermal and other non-daylight frames are
drawn in the original's own colours (see "Original light states").

The preceding atlas, material textures, anisotropic ground filtering, foliage,
particles, cockpit, HUD and gameplay are unchanged. The normal playable package
changes only the source surface shader. Modernized retains its original sky and
material branches; EGA Upscaled and Genesis Upscaled remain available separately.
This pass stays local only.

Working if: actual vehicle/water/glass/sky studies show the intended light,
filtered highlight checks remain finite and bounded, original coverage and source
actors remain exact, and Modernized and both upscale comparisons are identical.

Local verification: 19 WebGL lighting checks and 124 production material checks
passed across 14 studies. Nine studies show positive changes; ground, tree and
crew controls remain exact. Each isolated non-sky study also verifies exact
preceding materials without the daylight marker and exact daylight restoration.
Thirty-two paired playable views passed, including 13 exact Modernized
comparisons, exact EGA/both upscale renders and exact Tactical thermal rendering.
Tactical changes stay inside the source 3D destination; opaque reticle ink and
HUD outside the 3D remain exact. Both local browser build copies and all 45 BUNDLE
records verify. Only the source surface shader changed in the normal package.
Native rendering and FPS delta were not measured. Evidence:
`artifacts/tactical-lighting-20261012/completion.md`.

### Tactical particle material depth (local, 12 October 2026)

1. **Screening smoke:** cool dense-bank shading, softer sunward crowns and a
   restrained warm rim give the existing billows a less flat finish. Density
   drives colour only; the preceding opacity and feathering remain exact.
2. **Diesel exhaust:** darker dense soot cores and cooler dispersing edges
   distinguish engine exhaust from screening smoke. Original visible-engine
   anchors, movement requirements, seven-puff queues and heading remain intact.
3. **Low dust:** a subdued earth-colour response gives dust warmer thin edges
   than soot. Its existing low placement, four-puff queue and original source
   visibility are unchanged; no new obstruction is introduced.
4. **Flame and missile cores:** the existing amber burst embellishments and
   guided-motor cores now grade from brighter hot centres to subdued orange
   edges. Source sprites, flight state, original bitmap phase and plume geometry
   remain in use. No independent animation or invented launch events are added.
5. **Boundary filtering:** colour-grain derivatives are evaluated before
   source-ownership discard diverges. The preceding bounded footprint filter
   remains; opacity still uses the original density calculation.

Superseded 15 October 2026 for items 2 and 3: the movement requirement, heading
drift and low dust were removed under the fidelity boundary, and vehicle fumes
are now identical idle plumes confined to each vehicle's painted pixels (see
"Tactical source effects" above). The soot colour treatment still applies.

This is a colour-only refinement of the existing Tactical particle shader. The
same two procedural noise layers, three ownership/anchor samplers, puff budgets
and single particle mesh remain. There are no new textures, scene lights,
reflection/depth reads, rendering passes or simulation state. Surface materials,
foliage, sky, HUD, cockpit, observer and original files are untouched. Modernized
never uses this shader; EGA Upscaled and Genesis Upscaled remain distinct options.
This pass stays local only.

Working if: actual smoke, exhaust/dust and burst/motor studies show the revised
finish, their composited opacity and source coverage stay pixel-identical,
repeated packets and pause/switchback controls remain exact, and Modernized and
both upscale comparisons remain identical.

Local verification: 239 WebGL particle checks passed. Four visible material
studies changed positively; the hollow source-smoke ring remains an exact
negative control. All five production-shader white-output comparisons retain
pixel-identical composited opacity and coverage. Original timers, pause,
repeated-packet, engine/missile admission and painter-occlusion controls pass.
Thirty-two paired playable views pass, including 13 exact Modernized comparisons,
exact EGA/both upscale renders and exact Tactical thermal rendering. Smoke and
missile material changes stay inside the original 3D destination; opaque reticle
ink and surrounding HUD remain exact.

One Tactical turn-view comparison differed by three RGB1 sky pixels. Explicit
fresh redraws reproduce those same two quantization states in both the preceding
and updated builds, with zero puffs and effects invisible. The updated capture
matches a measured preceding-build redraw exactly. The underlying GPU cause was
not established; this is measured baseline variation, not a relaxed Modernized
comparison or a new particle leak.

Both local playable build copies and all 45 BUNDLE records verify. Only the
particle shader changed in the normal package; the other 1,113 payloads are
identical. Native rendering and FPS delta were not measured. Evidence:
`artifacts/tactical-billow-20261012/completion.md`.

### Tactical distant woodland filtering (local, 12 October 2026)

1. **Pre-clipping footprints:** angular and elevation derivatives are evaluated
   before original source-ownership discard and the per-pixel hedge/crown
   branches. Antialiasing receives defined helper-lane values at those edges.
2. **Explicit crown mip gradients:** distant trees sample the existing authored
   mipmapped image with cell-local textureGrad coordinates. Crown/cutout branches
   no longer choose texture detail from implicit derivatives inside the branch.
3. **Continuous angular wrap:** gradients come from the unit world direction,
   avoiding the atan discontinuity at positive/negative pi. A bounded horizontal
   denominator also keeps the calculation finite near the zenith.
4. **Unresolved-detail fade:** tiny hedge leaf clusters converge towards their
   mean when their angular footprint becomes too large. Fine canopy shading
   likewise fades to its mean, retaining the broad irregular bank field.
5. **Distant colour depth:** a restrained cool atmospheric fill softens the
   dark hedge band and relates it to the existing distant-tree palette. Close
   trees, low shrubs, grass and their contact footprints keep their preceding
   materials and placements.

The same 96-cell world-angular layout, broad bank noise, tree artwork, crown
heights, stem placement and original horizon band remain in use. Filtering may
change resolved distant cutout pixels and fine hedge edges. These are decorative
underpaint within the verified daylight sky; original terrain/actors and painter
ownership still govern visibility. Clouds, reflections, surface materials,
particles, cockpit, HUD, observer and original files are unchanged. There are no
new assets, samplers, noise layers, geometry, rendering passes or independent
animation. Modernized retains its preceding sky branch. EGA Upscaled and Genesis
Upscaled remain separate options. This pass stays local only.

Working if: actual forward, angular-wrap and compact horizon studies show the
filtered woodland, source actors/ground and upper clouds stay exact, gradients
remain finite and continuous across the wrap, and Modernized/both upscale
comparisons remain pixel-identical.

Local verification: 12 WebGL gradient/filter checks, 121 production-material
checks and 16 targeted source-actor occlusion checks passed. Forward, angular-wrap
and compact horizon studies show positive changes. Thirteen surface/near-tree/
crew controls are exact. Upper clouds and original ground remain exact in the
horizon studies; an opaque source actor crossing the changed woodland band keeps
its entire tested interior exact. Fresh captures and angular restores pass.

Thirty-two paired normal playable views pass, including 13 exact Modernized
comparisons, exact EGA/both upscale renders and exact Tactical thermal rendering.
Tactical changes remain inside the source 3D destination; surrounding HUD and
opaque reticle ink stay exact. Both local browser builds and all 45 BUNDLE records
verify. The normal package changes only the surface shader; the other 1,113
payloads are identical. Native rendering and FPS delta were not measured.
Evidence: `artifacts/tactical-horizon-20261012/completion.md`.


### Tactical terrain footprint and light coherence (local, 12 October 2026)

1. **Explicit grazing-angle sampling:** the existing field, road and hill
   textures use textureGrad for middle/fine colour and relief, with their
   source-world plane derivatives supplied before painter-ownership discard.
   Existing anisotropic mip samplers remain in place.
2. **Resolution-aware broad colour:** broad terrain colour keeps its preceding
   minimum mip level of three, then chooses coarser mips when the observed pixel
   footprint requires them. Unresolved fine grass/asphalt colour converges to
   the existing texture means; unresolved relief fades to the source face normal.
3. **Slope-coherent relief:** grass, asphalt and soil reuse the source face's
   XY, YZ or XZ material plane. Relief is projected into its tangent plane,
   including oblique faces, rather than tipping tilted ground with a flat-plane
   perturbation. No vertices or terrain classification change.
4. **Lit fine grass:** the painted fine blades receive the same bounded sun
   multiplier as the underlying grass before the existing distance tint.
   Their footprint comes from the supplied source-plane derivatives, rather
   than implicit derivatives inside a clipped material branch.
5. **Background-plane footprints:** original background ground uses the same
   observed-camera ray projection onto z=0 for its pre-discard derivatives. A
   bounded denominator keeps helper lanes finite at the horizon; the existing
   usable-ray condition still decides whether the ground material is drawn.

This changes colour and material light only within original terrain ownership.
Source silhouettes, geometry, occlusion, camera, physics, HUD, sky, nearby
foliage, particles and authored assets retain their preceding code/data. No new
textures, samplers, sample layers, geometry, render passes or clocks are added.
Modernized keeps its preceding material branch. EGA Upscaled and Genesis
Upscaled remain separate options. This pass stays local only.

Working if: near and angled ground studies show resolved material changes,
large footprints produce finite coarser mips and flat relief, original source
coverage/actor interiors and all sky remain exact, source-coordinate restores
are exact, and Modernized/both upscale comparisons stay pixel-identical.

Local verification: 13 production-function WebGL checks and 84 material checks
passed. Seven near/angled/background terrain studies show positive changes;
four vehicle, river, tree and crew controls remain exact. All studies retain
original coverage, immutable geometry/packets and stable fresh redraws. The
background study protects the entire sky/woodland half and an opaque original
actor overlapping the changed ground. Ground source-coordinate restores are
exact. These new studies use captured PC terrain material words; the initial
synthetic bank did not represent grass colours accurately.

Thirty-two normal playable comparisons pass, including 13 exact Modernized
views, exact EGA/both upscale renders and exact Tactical thermal rendering. Ten
Tactical views show changes confined to the source 3D destination; surrounding
HUD and opaque reticle ink remain exact. Both local browser build copies and
all 45 BUNDLE records verify. Only the surface shader changes in the normal
package; the other 1,113 payloads are identical and original game files are
absent. The runtime requested 16x anisotropy on this WebGL implementation.
Native rendering and FPS delta were not measured. Evidence:
`artifacts/tactical-grounding-20261012/completion.md`.


### Tactical near-vegetation light and filtering (local, 12 October 2026)

1. **Implied crown volume:** a broad camera-facing canopy hemisphere shades
   the existing source-tree artwork. Its normal is transformed through the
   captured camera basis into the source world, sharing the real shrub sun.
   Authored leaf facets and palette remain the colour foundation.
2. **Restrained transmission:** a warm upper-canopy response appears towards
   the observed sun. The volume/transmission treatment converges to the
   preceding crown colour with distance or an unresolved UV footprint. It is
   enabled only for verified daylight and the existing Tactical detail mode.
3. **Pre-clipping tree gradients:** explicit textureGrad sampling reuses the
   existing mipmapped tree artwork. UV gradients are supplied before source
   ownership discard, rather than derived in the clipped tree material branch.
4. **Consistent cutout/stem footprints:** the existing leaf threshold and
   tapered-trunk rules now receive those same supplied derivatives. Their
   constants, artwork, UV extent, geometry and source-owner bounds stay put.
   Filtering can change resolved leaf-cutout pixels inside those bounds.
5. **Resolution-aware shrub/grass sheen:** the existing leaf highlights fade
   according to local material, normal and view-direction footprints evaluated
   before grass ownership discard. Broad leaf fill/transmission, stems, alpha
   and contact-footprint code retain their preceding expressions.

This adds no assets, texture samplers, mesh instances, geometry, passes or
independent animation. The crown normal is a presentation approximation inside
an existing sprite; it does not imply a new volumetric tree model. Original
actors and gameplay ownership still govern visibility. Modernized retains its
preceding texture and material branch. EGA Upscaled and Genesis Upscaled remain
separate options. This pass stays local only.

Working if: actual lit/backlit/compact tree studies show bounded colour changes
confined to original tree ownership, an overlapping source actor stays exact,
compact shrub/grass studies retain exact alpha/stems/contact branches, distant
or unresolved crown-light functions return the preceding colour, and Modernized
and both upscale comparisons stay pixel-identical.

The explicit-gradient API follows the official Godot shader function reference:
https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shader_functions.html#shader-func-texturegrad

Verified locally in WebGL: 136 focused checks passed (12 helper, 58 material,
66 draw-pass/foliage), including four positive tree studies, an opaque overlapping
source actor, and six compact shrub/grass studies with identical alpha. All 32
normal playable-view comparisons passed against the preceding pinned build:
13 Modernized views, EGA, EGA Upscaled, Genesis Upscaled, Tactical thermal and
status were pixel-identical. Ten eligible Tactical views changed only inside
the existing 3D destination; opaque reticle ink and HUD remained exact.

The first compact-foliage check failed its new >100 changed-pixel threshold for
grass. Inspection found only 13 changed highlight pixels across three views,
with 165 to 185 covered pixels per view and identical alpha. The corrected
check requires an observable change in every compact orientation, rather than
an inappropriate shrub-sized count. Its original failed log is preserved.

The verified normal package is installed in both local browser copies, SHA-256
c3da68ff148e73b58a76f110f1b36975a1188b4d7e3bfb66fcbd4af9b2ef4e92.
Only its two shader payloads changed; the other 1112 package payloads remain
identical. All 45 BUNDLE records and the existing website verifier passed.
Original game fixtures remain absent from the playable package. Native rendering
and frame-rate changes were not measured. Nothing was pushed or published.
Evidence: artifacts/tactical-arbor-20261012/completion.md.


### Tactical source-face material relief (local, 12 October 2026)

1. **Painted-metal microrelief:** the existing authored steel atlas height field
   now affects diffuse and restrained highlight normals on eligible vehicle,
   aircraft and equipment faces. The preceding texture colour gain is reused.
2. **Mineral depth:** plaster and masonry receive distinct source-unit height
   amplitudes and slope limits. Stone has the stronger response, while plaster
   retains its smoother painted finish.
3. **Soft-material restraint:** timber, canvas, rubber and roofing have their
   own bounded relief profiles. Cloth and rubber stay substantially flatter
   than masonry; authored colours and structural detail are preserved.
4. **Source-face coherence:** a tangent-plane conversion uses the observed
   source-position and UV gradients supplied before owner clipping. Relief
   follows horizontal, vertical and oblique faces; degenerate frames retain
   their preceding normals. Original vertices, silhouettes and ownership stay.
5. **Filtered reuse:** the preceding three atlas reads return their existing
   colour gain plus a signed height gradient. Mirrored folds and unresolved or
   distant relief fade; the model branch caches the sample for the final colour
   multiplier, avoiding another atlas lookup.

This is a bounded shading approximation from the existing grayscale height
textures. It adds no maps, samplers, geometry, draw passes, clocks or game state.
Only recognised model material families 1 to 7 receive the new normal, and only
with verified daylight and the existing texture/detail settings. Crew planes,
glass, terrain, water, sky, foliage, particles, cockpit and HUD retain their
preceding treatments. Modernized remains unchanged; EGA Upscaled and Genesis
Upscaled remain separate options. This pass is local only.

Working if: actual eligible vehicles/buildings show source-owned colour changes,
preceding atlas colour gain is retained, coverage and fresh redraws are exact,
unverified daylight returns the preceding image, tangent/mirror/degenerate
controls pass, and all Modernized/both upscale comparisons stay exact.

The derivative and explicit-gradient APIs follow the official Godot reference:
https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shader_functions.html

Local verification: 33 GPU checks and 138 production-material checks passed.
Eight vehicle/building studies show positive changes, including an oblique
building and an opaque source-actor overlap. All 13 studies retain identical
coverage and source ownership; river, asphalt, tree, crew and sky controls are
exact. Missing-atlas and correctly paired no-daylight renders are exact.
Horizontal/vertical/oblique tangent, mirror, degenerate, distance/footprint and
family slope-limit checks pass. The preceding atlas colour gain is retained.

Two new test issues were repaired without changing production code: the GPU
entry point continued into unavailable fixtures after completing its checks,
and the first no-daylight control compared against a daylight baseline. The
corrected entry point returns, and baseline/current renders now share the same
no-daylight conditions. Initial failed logs are retained alongside passing logs.

All 32 normal playable comparisons are pixel-identical, including 13 Modernized,
EGA and both separate upscale options. These fixed mission views do not show
eligible close relief; the eight positive model studies establish its actual
admission. HUD, opaque reticles, foliage, ground and effects in these captures
remain exact. Both local browser builds are installed with SHA-256
fcb0faa2bde155ae0d6295e58566c00a7142db5b2d7db5af3fca706dcff0f45e.
Only the surface shader and shared material include changed; the other 1112
normal package payloads remain identical. All 45 BUNDLE records and the standard
website verifier pass. Original game fixtures are absent from the playable pack.
No native rendering or FPS delta was measured. Nothing was pushed or published.
Evidence: artifacts/tactical-microfinish-20261012/completion.md.


### Tactical bounded atmospheric depth (local, 12 October 2026)

1. **Distance-based colour depth:** original terrain, river, vehicle, building
   and tree surfaces receive restrained daylight air colour using their observed
   source-world camera-to-surface distance. No new fog volume or depth buffer.
2. **Near-field protection:** surfaces within 600 raw source units retain their
   preceding colour. Model/tree/foliage blending is capped at 10%; terrain at
   16%. Under an identical air path and surface class, colour differences retain
   at least 90% or 84%.
   Original target silhouettes, labels, ownership and occlusion remain intact.
3. **Low-ground density:** an analytic exponential-height path uses the actual
   eye height and surface height. Its bounded density avoids haze inversions at
   nearly equal heights, and keeps elevated surfaces clearer than low ground.
4. **Coherent foliage:** shrubs/grass use that same source-unit function and
   observed eye height. Their renderer units convert back to raw units by 64;
   leaves/stems receive colour depth, while contact material/opacity, instances,
   placement and low canopy height keep their preceding code/data.
5. **World-fixed tint:** a restrained warm sunward/cool opposite palette follows
   the existing Tactical sun. It adds no cloud/texture samples, glow or clocks.

This colour-only pass requires verified daylight, positive observed eye height
and the preceding Tactical presentation switches. Thermal/unverified-light
views, sky/clouds, crew planes, original effects, cockpit, reticle and HUD are
excluded. The existing source ownership still determines visibility. No maps,
samplers, texture reads, geometry, passes, independent weather or game state are
added. Modernized is unchanged. EGA Upscaled and Genesis Upscaled remain separate
options. This pass stays local only.

The change spans the existing surface shader, shared material include and
foliage shader/script so all surfaces use one calculation and the foliage shader
receives real source eye height rather than a guessed constant.

Working if: actual far ground/model/foliage studies show bounded colour depth,
near and unverified-light controls are exact, source coverage and opaque actor
interiors stay exact, height/distance/contrast bounds pass, and Modernized and
both upscale renders remain pixel-identical.

Local verification: 19 GPU path/height/contrast/direction checks, 141 actual
material checks and 67 draw-pass/foliage checks passed (227 total). Ten positive
far material studies and six foliage orientations show bounded atmospheric
colour. Near T-62 and shrub/grass controls are exact; the near model's 2931
admitted vertices have maximum raw distance 458.605. Crew/unclassified-source
controls, no-daylight comparisons, source ownership/coverage, contact material,
instance buffers and fresh redraws pass. The background-ground study protects
all upper sky/woodland and an original opaque actor interior.

The initial near T-62 test extended beyond the 600-unit boundary and showed 32
changed pixels. It was moved entirely inside that boundary. A follow-up distance
assertion also counted the mesh's far background triangles; it now checks only
source-owned eligible model vertices. The distance and image-equality gates were
retained, and both initial failure logs are preserved.

All 32 normal playable comparisons pass. Thirteen Modernized renders, EGA,
EGA Upscaled, Genesis Upscaled, Tactical thermal/status and four source-effect
captures are exact (22 exact overall). Ten eligible Tactical captures change
only within the existing 3D destination; opaque reticle ink, upper sky and HUD
remain exact. Both local browser builds are installed with SHA-256
6e8d6efcf8b5bfa87ca4f9537b11b98106e271e8e44eeb56c68871e7871822e3.
The four named presentation payloads changed; the other 1110 normal package
payloads are identical. All 45 BUNDLE records and the standard website verifier
pass. Original game inputs remain absent from the normal package. No native
rendering or FPS delta was measured. Nothing was pushed or published.
Evidence: artifacts/tactical-aerial-20261012/completion.md.


### Tactical running-gear and roof bevel light (local, 13 October 2026)

1. **Track-link depth:** the existing repeating dark grooves and light link
   edges now receive shallow bevel normals. Existing world-position-linked UVs
   still supply their phase; source geometry and marks stay in place.
2. **Rounded wheel faces:** shallow dish/rim response and the existing spoke
   pattern receive source-face-aligned relief. The polar centre and wrap remain
   finite. The existing wheel footprint/shape/colour and motion coordinates stay.
3. **Pitched-roof courses:** existing tile courses and staggered joints gain a
   restrained bevel light response. Joint relief fades at course boundaries;
   roofing family admission keeps stone trim/plinths out of the roof treatment.
4. **Flat-roof seams:** the preceding seams receive a shallow normal bevel,
   preserving painted colours, source silhouettes and existing roof detail.
5. **Filtered, combined finish:** supplied pre-ownership UV derivatives filter
   each bevel, with distance/unresolved detail fade. Macro and texture height
   derivatives combine before the existing material slope cap once, preventing
   stacked normal limits. No additional texture lookup, clock or moving phase.

This is normal/light refinement inside existing graphical marks, not displaced
geometry or new hardware. Verified daylight and the existing Tactical detail
switches are required. Thermal/unverified-light frames, glass, walls, stone trim,
ground, water, foliage, sky, effects, crew, cockpit and HUD retain their preceding
treatments. Only the surface shader changes in the normal playable package.
Modernized is unchanged; EGA Upscaled and Genesis Upscaled remain separate.
This pass is local only.

Working if: actual admitted wheel/track/roof studies show bounded bevel lighting,
phase changes/restores follow original world-position inputs, coverage/opaque
source ownership and fresh redraws remain exact, distant/unsupported-material
controls converge to the preceding finish, and Modernized/both upscales retain
pixel identity.

Local verification: 22 GPU derivative/profile/polar/slope-cap checks and 153
actual source-model checks passed (175 total). Seven positive studies cover
T-62/M113 running gear, BTR-70 tyres/hubs, flat/pitched/farm roofs and roof overlap.
Seven exact controls cover the untagged truck, distant roof, river, road, tree,
crew and sky. Coverage, source ownership, overlapping actor interiors,
unverified daylight, source-position phase restoration and Modernized switchback
checks pass.

The initial truck-positive fixture was wrong: that authored asset has no
moving-wheel metadata. It now remains an exact control; the catalog-tagged
BTR-70 verifies wheeled-vehicle relief instead. The three failed assertions
are retained in the evidence log. No production change was needed.

All 32 normal playable comparisons pass. Thirteen Modernized views, EGA,
EGA Upscaled, Genesis Upscaled and Tactical thermal/status are pixel-identical.
Thirty captures are exact overall; gunner and effects-gunner each differ by one
pixel inside the 3D destination. Close-up material studies establish the visible
positive bevel treatment. Opaque reticle ink, HUD and upper sky remain exact.
Both local browser builds are installed with SHA-256
00f2fd6992d60185a481af1c5776136bebf70d55e35b2587d768ae113df9f1be.
Only the surface-shader payload changes; the other 1113 payloads are identical.
All 45 BUNDLE records and the standard website verifier pass. Original game
inputs remain absent from the normal package. Native rendering and FPS delta
were not measured. No shared runtime or other-task browser was controlled.
Nothing was pushed or published.
Evidence: artifacts/tactical-bevel-20261013/completion.md.


### Tactical textured sheen (local, 13 October 2026)

1. **Painted armour:** existing paint texture modulates highlight width, giving
   painted steel a restrained uneven finish while keeping authored colours.
2. **Roofing:** the same filtered signal gives roof material local sheen
   variation. Existing clay, slate and ridge colours and bevel normals remain.
3. **Rubber, timber and canvas:** their separate, subdued family responses stay
   distinct; stone and plaster retain their exact matte response.
4. **Filtered detail:** the cached atlas gain already contains mip, footprint and
   source-distance fading. Neutral/unresolved gain restores the preceding lobe.
   Existing eye-angle/distance glint filtering remains in place.
5. **Bounded cost and brightness:** peak strength never exceeds the preceding
   family peak; broadening lowers the peak. No new texture reads, maps, samplers,
   geometry, passes, clocks or source game state. Some shader arithmetic is added.

The atlas gain is a decorative roughness cue, rather than a measured roughness
map or a physical reflectance simulation. Diffuse light, colour gain, source
ownership, geometry and the preceding surface relief are unchanged. Only
already-admitted cached daylight samples affect the new response; unavailable
atlas, reduced detail and thermal/unverified daylight keep the preceding finish.
Modernized is unchanged. EGA Upscaled (original colours) and Genesis Upscaled
remain separate options. This pass is local only.

Working if: actual vehicle/roof/architecture studies show source-owned sheen
changes, material width/peak and neutral/matte GPU controls pass, coverage and
opaque actor occlusion stay exact, missing-atlas and unverified-light captures
return the preceding finish, and Modernized/both upscale renders stay exact.

Local verification: 58 GPU material-width/peak/neutral/matte/filter checks and
154 actual material assertions passed (212 total). Eight source-model studies
show positive changes; five representative paint/roof studies exceed 100 changed
pixels. Six distant/river/road/tree/crew/sky controls are exact. An isolated
truck-canvas comparison changes 53 pixels, all inside 23348 visible canvas pixels;
atlas colour, normals and other material families are held identical. Source
coverage, opaque occlusion, packet/geometry, no-daylight and missing-atlas checks
pass.

Initial diagnostic views poorly exposed reflected light. The sunward fixture
also needed the shader's source-Y inversion. Its corrected orthonormal basis is
checked directly. A generic 100-pixel minimum was unsuitable for small/low-peak
probes; admission now requires a positive difference, with a separate 100-pixel
visibility gate on five representative studies. All preservation assertions
remain exact. The three initial failed logs/reports are retained. Production
brightness was never increased to satisfy those fixtures.

All 32 normal playable comparisons are pixel-identical, including 13 Modernized
views, EGA and both separate upscale options. These frozen mission views do not
expose resolved close sheen; the actual model studies establish positive
integration. Both local browser builds are installed with SHA-256
8c4688276de45482f5f8b46467f7c277caf31c43904f9345a2985f66fd71be55.
Only the surface shader changed in the normal package; the other 1113 payloads
are identical. All 45 BUNDLE records and the standard website verifier pass.
No original game inputs were added to the normal package. Native rendering and
FPS impact were not measured. Other-task browsers and the shared native runtime
were left untouched. Nothing was pushed or published.
Evidence: artifacts/tactical-sheen-20261013/completion.md.


### Tactical daylight environment and foliage depth (local, 13 October 2026)

This broader pass implements 22 visual refinements and six preservation/cost
boundaries across the existing sky, reflections, terrain, source models and
vegetation. Its full 28-item implementation list is in
artifacts/tactical-radiance-20261013/completion.md.

The shared material include supplies bounded hemisphere fill, a directional
horizon palette, broad solar aureole and cloud colour response. Sky sampling
retains the preceding cloud field; its lighting direction explicitly undoes the
source camera's y sign. Existing water/glass reflection rays already use
source-world coordinates, so their wrapper shares the same sky. Existing air
colour uses that horizon palette without changing near protection, density,
blend ceilings or contrast-weight calculation.

Known vehicle/architecture families, grass/road relief and classified earth
slopes receive restrained ambient ratios. Nearby shrub/grass leaves and stems
use their existing normals, height gradient and distance fade. Existing tree
canopies, trunk spans, distant hedges and distant crown underpaint receive
filtered directional fill. The display-space environment ratio is bounded to
0.94 through 1.06 before material-strength blending and colour-space conversion.
This is colour/light refinement, with no physical shadow or weather simulation.

Vertices, source ownership, foliage ground admission, instance generation,
contact alpha, cutouts, cloud/noise sampling, atlas filtering, surface relief and
preceding sheen calculations remain exact. No new textures, sampler reads,
noise octaves, geometry, passes, clocks or game state are added. Shader arithmetic
is added; native rendering and FPS impact remain unmeasured. Modernized and both
separate upscale choices remain unchanged. Nothing was published in this pass.

Working if: actual sky/model/terrain/tree and near/far foliage studies show the
bounded treatment, source coverage and opaque occlusion stay exact, unsupported
and unverified-light controls retain their preceding renders, and playable
Modernized/upscale/thermal/HUD/sight preservation checks pass.

Local verification: 60 GPU checks, 195 actual material assertions and 69
near/far draw-pass/foliage assertions pass (324 total). Seventeen material/sky
studies show positive changes, with two exact controls and zero coverage or
ownership escapes. Near/far foliage, buffers, contact opacity, fresh redraws,
opaque blockers and unverified-light checks pass. All checks passed first run.

All 32 playable comparisons pass. Thirteen Modernized views, EGA and both
separate upscale choices, Tactical thermal/status and four source-effect views
are exact (22 exact overall). Ten Tactical views change within the existing 3D
camera destination only. HUD outside the camera and opaque sight ink stay exact.
Both local browser builds are installed with SHA-256
137c97cc684117c6d8c19ffa8c4a1b5565111cdb611cd43e835f8bdd4a875dca.
The three shader/include payloads change; the other 1111 payloads are identical.
All 45 BUNDLE records and the standard website verifier pass. Original game
inputs remain absent from the normal package. Nothing was pushed or published.
Native rendering and FPS impact remain unmeasured.

### Tactical water and glazing optics (local, 13 October 2026)

The existing opaque water and glazing facets gain a bounded, texture-sensitive
optical colour response. Water retains more body colour head-on and a stronger
sky response at grazing angles. Its existing world-anchored crossing waves now
separate subdued crests and troughs, with a continuous colour tail after fine
normal relief fades. The existing material fields supply green/blue/sediment
variation; no river or bank geometry is changed.

Eligible truck, helicopter and building glazing retains its authored dark pane
colour head-on and gains a stronger oblique reflection. Both water and glass
blend the existing sky palette into an analytic earth/grass lower hemisphere.
This is a broad colour tint without reflected objects, banks or hidden actors.
Their existing atlas gain supplies a decorative roughness cue, with broader,
lower-peak highlights on rougher patches and screen-footprint-aware filtering.
Glint peaks are capped at 0.055 for water and 0.075 for glazing before their
existing visibility/distance gates. The fixed Tactical sun direction is shared.

Only Tactical, verified daylight, a ready atlas and enabled surface detail admit
this refinement. Preceding fallback functions remain byte-identical. Modernized,
original EGA, EGA Upscaled (original colours) and Genesis Upscaled are retained.
Coverage, source geometry/ownership, depth, thermal paths, HUD and sights stay
under their existing authority. No texture, sampler, atlas read, geometry, clock
or drawing pass is added: the preceding final colour sample is cached for both
roughness and colour. Shader arithmetic is added; no FPS improvement is claimed.

Working if: actual water and eligible glazing studies show the treatment only
inside their original admitted facets, opaque blockers and mode switchbacks are
exact, unsupported-light/atlas controls match the preceding build, and normal
playable Modernized/upscale/HUD/thermal comparisons pass. Verification and local
installation are recorded in artifacts/tactical-optics-20261013/completion.md.

Local optics acceptance is complete: 34 GPU checks and 231 actual material
assertions pass. Seventeen source-model studies include eleven positive cases
and six exact controls, with zero coverage/ownership/occluder changes and an
explicit eligible-facet mask. All 32 normal playable comparisons pass; thirteen
Modernized views, EGA and both separate upscales are pixel-identical. Thirty-one
views are exact overall; 229 Tactical commander-scan pixels change inside 3D
only. HUD, map, thermal/status, source effects and opaque sight ink remain exact.
Both local normal PCK copies now match SHA256
6c835fcaec4606ed83cffd446d4f290c21cffab5cb5d6c5a4705abe491c4588f.
Only the surface shader payload changes; the other 1115 payloads are identical.
All 45 BUNDLE records and the static website verifier pass. No original game
inputs/private diagnostic hooks were added. Native rendering and FPS remain
unmeasured by this chat. No publication occurred. Evidence:
artifacts/tactical-optics-20261013/completion.md.


### Tactical terrain atlas lighting (local, 13 October 2026)

The existing meadow, soil and asphalt height samples contribute to source-face
lighting as well as colour. Each family has a separate shallow slope budget.
Broad and microscopic relief combine into one bounded normal. Meadow remains
soft, soil deeper and asphalt flatter. The existing terrain warp Jacobian,
source-world XY/YZ/XZ planes, mirrored orientation and filtered slopes remain.
The ambient height gradient projects directly onto the original face. The
incumbent pre-clipping coordinate-derivative block is unchanged.

Dry asphalt gains a low, broad, texture-sensitive sun response, capped at0.018
before facing, footprint and distance attenuation. It adds no wet reflection,
puddles, stones, ruts or markings. Current grass/earth/road colours, meadow
blades, continuous distant colour tail and anisotropic mip sampling remain.

Modernized and admission-off states use the original compiled surface program.
A separately cached Tactical variant is selected only with active Tactical
geometry, bound/ready atlas, enabled detail/variation/polish and finite verified
daylight. The existing material and bindings remain; no mesh rebuild or game
tick is requested. The variant extends the original source using checked exact
anchors and one helper include, rather than duplicating the whole shader. It
shares the exact existing painter/depth injection. The existing small cold-start
prewarm also compiles it; there is no new per-frame pass or scene geometry.
Owner-controlled uniform changes refresh selection, including retained cached
frames and mode-only switching. Exact fallback comparisons are not weakened.

The existing three atlas reads are reused for material light and final colour.
No new texture, sampler, clock, simulation or tactical information is added.
EGA Upscaled (original colours) and Genesis Upscaled remain distinct.

The local build passed46GPU and265material checks,32strict paired-playable
comparisons, and seven map-repeat controls. All13Modernized comparisons and
both upscales retain exact pixels. Both local browser packages contain the
accepted terrain/brown-hill candidate. Original geometry, ownership and actor
coverage are preserved; all45website BUNDLE records verify. Nothing is published.
Evidence and the completed finite40-item plan remain in
artifacts/tactical-groundlight-20261013/.

Working if: admitted Tactical terrain shows bounded material light on original
facets; admission-off transitions select the exact incumbent program and pixels;
mode/cached transitions preserve geometry and bindings; Modernized and both
upscales retain their pixels; both local packages contain the tested candidate.

The headless gate (test_pc_draw_pass) compile-checks the base, Modern and
patched groundlight surface programs through the dummy renderer's parser; backend
GLSL for the groundlight variant is verified only by the native-GPU
test_pc_modern_environment_polish.
Working if: test_pc_draw_pass reports the groundlight variant with all four
includes and a non-empty uniform list.

Tactical and Modern world-anchored shading binds the observed camera basis even
without terrain detail art (for example `--flat-world`); `camera_basis_ready`
gates tree, trunk, horizon and sky lighting when no basis was observed.
Working if: test_pc_draw_pass shows a flat-world Tactical pass with
`modern_active`, `tactical_landscape`, `modern_environment_polish` and
`camera_basis_ready` all true and a finite basis.

### Tactical brown hills, local refinement

The pending terrain-lighting variant now rebases only verified brown hill
materials17 and26 onto continuous dry-loam colour, with muted mineral grains,
soft world-height strata and slope-sensitive exposure. It reuses the existing
filtered hill samples and soil-atlas gain. Original hill silhouettes, positions,
ownership, cover and collisions remain unchanged. Green hill recipes,
Modernized, unavailable-atlas and admission-off rendering keep their incumbent
paths. No texture, sampler, simulation clock or geometry is added.

This extension is verified and installed in both local browser packages.
The source-bound brown-hill and oblique studies have exact geometry, ownership
and actor coverage. Modernized and both upscales remain unchanged. See the
terrain-lighting acceptance record above; nothing is published.

Working if: brown slopes show continuous earth/mineral colour on their existing
faces; strict fallback and Modernized controls pass; no other objects receive
hill paint; both local packages contain the accepted candidate.

### Tactical rough-surface diffusion (local pass)

A separately compiled Tactical variant adds bounded rough diffuse response to
paint, plaster, masonry, timber, fabric, rubber, roofing, meadow, soil and
asphalt. The correction is inspired by Oren-Nayar angular scattering, blended
conservatively into the established sun/sky fill. The existing filtered atlas
gain supplies a shallow decorative cavity cue. It is not a measured ambient
occlusion map or a new shadow system. Accepted specular lobes remain separate.

No texture/sample, geometry, derivative, clock or per-frame pass is added.
Brightness is bounded and the correction attenuates continuously with distance
and pixel footprint. Water, glass, foliage, sky, skin, effects, original source
ownership and thermal paths are outside the treatment. Original Surface and
the accepted brown-hill helper remain byte-identical. Modernized/admission-off
use their exact original compiled program.

Verified and installed in both local browser packages. Actual WebGL checks
passed: 101 mathematical cases, 370 material checks, 20 source-model studies
and 32 paired playable views. All 13 Modernized comparisons, EGA and both
upscales are pixel-identical. Tactical differences stay inside the original
3D camera; map, HUD and opaque reticle ink remain exact. Four full-frame
map-station repeats and three cross-build map/HUD comparisons are exact.

The source studies use isolated cameras around original game models. Native
rendering and an FPS delta were not measured by this pass. Nothing is
published. Evidence and the detailed 60-point plan:
artifacts/tactical-diffusion-20261013/.

Working if: only admitted source-owned material facets change; positive source
studies and mathematical cases pass, masks/actors/mode/fallback controls remain
exact, both local browser packages contain the tested candidate and Modernized
plus both upscales retain their pixels.

### Tactical material grain (local pass)

The source implementation adds smooth, material-specific coordinate variation
to the existing detail atlas on classified paint, plaster, stone, timber,
fabric, rubber and roofing. The exact Jacobian carries the transformed texture
footprint into the existing filtered sampler and pulls its relief slopes back
into the original source-model UV plane. Semantic markings, model shapes,
terrain, foliage, skin and the original Surface programme remain untouched.

No new atlas reads, sampler, geometry, clock, GPU derivative reads or render
passes are added. The accepted diffusion and ground-light helpers remain
byte-identical. Modernized retains its original compiled programme.

Source and private packages are prepared. Runtime acceptance and local browser
installation are pending a separately admitted QA window after the other
tasks' owed resource slots. Installed local packages retain the preceding
verified pass. Nothing is published. Detailed plan and evidence:
artifacts/tactical-finishgrain-20261013/.

Working if: the admitted model materials show stable grain and coherent relief
in the real rendered checks, protected material/mode pixels remain exact, and
both local browser packages contain the tested candidate after verification.

### Local Tactical refinement, 14 October 2026

Tactical now adds filtered material-grain colour separation, subtle finishing along verified straight road faces, consistent near/distant tree colours, grounded shrub shading and broad particle volume. These treatments preserve source geometry, cover, event timing and ownership; road edges remain inside the observed road polygons, with junction and ambiguous geometry rejected. Modernized uses its unchanged shader and shared helpers.

Priority instrument values have more visual emphasis; gauge ticks follow the original cells. Tactical map corners retain source-edge midpoints and tangents while joining straight segments with zero endpoint curvature. Small components, narrow corridors, diagonal/multi-class junctions and unknown LOCAL stencils remain protected. Menus explain the six existing graphics choices: EGA Upscaled keeps the original palette and skin colours; Genesis Upscaled is the existing generated high-resolution artwork option.

This pass is verified and installed locally, with the original simulation and accepted HUD performance improvement retained. The separate experimental mask cache was rejected by its measured performance gate. Evidence and per-item dispositions are recorded in `artifacts/tactical-complete-polish-20261014/`.

### Full-quality reset, 14 October 2026

Graphics now offers **Restore full-quality defaults (4× / 16×)**, also available in the browser's extended controls. This explicit action restores 4× MSAA and 16× anisotropic filtering together. The selected graphics mode, HUD style, retained unavailable-mode preference and audio mix remain unchanged. Failed preference writes retain the live full-quality settings and show a settings warning. No automatic quality reduction is introduced.

### Tactical map rebuild stays on the main thread, 15 October 2026

The Tactical LOCAL map surface is rebuilt on the main thread in the same frame as the
original map step (about 7-9 ms per scroll step; `TACTICAL_MAP_SURFACE usec=8703` in the
15 October gate). Threading it would free that time but would draw the map one frame behind
the original on scroll steps. Nell left the call to Claude's judgement on 15 October 2026
("Fix everything according to your best judgment"), and the frame-paired fidelity rule
decides it: presentation never lags the original frame it accompanies, so the rebuild stays
synchronous.

Working if: on a scroll step, the Tactical map and the original map show the same position
in the same displayed frame, and `test_pc_tactical_hud.gd` reports `TACTICAL_MAP_SURFACE`.


### Tactical architecture and crew finishing, 17 October 2026 (revisions 7 and 8)

The local optional Tactical pack now includes rebuilt civilian/military
buildings and their collapsed states, matching the accepted cottage's joinery,
roofing and masonry. Original landmark flags, stars and farm courtyard identity
remain. Crews have richer clothing and equipment materials while retaining the
original flat poses and source-rendered heads. A restrained lower-body/footing
shade affects already-admitted model pixels only; it adds no projected shadow
or new visibility. Aircraft, flat bridges and crews are excluded from that tint.
Original gameplay, hit regions and Modern rendering are unchanged. This pass
is local only; installed/browser PCKs have not been updated by this chat.

### Tactical complete roster refinement, 17 October 2026 (revision 9)

All 57 authored Tactical states have further geometry and freshly baked
materials. The farm adds a static piebald cow, trough and braced gate inside its
original yard ownership. Buildings have more complete roof/chimney construction;
vehicles, wrecks and helicopters have additional source-owned fittings and
mechanical structure. Bridge/hangar surface joints retain exact source coverage.

Sagger and Spigot crews now use closed shallow volumes for bodies, limbs and
equipment, with cloth folds, webbing and pockets. Original poses, source-rendered
heads, strict silhouette masks and source hit regions are unchanged. Opaque
depth handles crew self-occlusion; flat bridges retain painter ordering. The
lower-body tint remains neutral for crews. No new actor, animation, collision,
weapon behaviour or gameplay rule is introduced. Existing texture banks and
runtime limits are retained. Modern uses its unchanged rendering path.

Working if: the farm animal and crew volume are visible in native Tactical
captures, protected original commands and ownership remain intact, and switching
back to Modern restores the exact original pixels. Validation evidence is in
`artifacts/tactical-roster-refinement-20261017/acceptance.json`. Status: local only;
this pass does not update installed/browser PCKs.


### Tactical cow and crew refinement, 17 October 2026 (revision 10)

A focused local update reshapes the cow's body, face, legs and hooves, and
refines both Sagger/Spigot operators' joint profiles and equipment controls,
carrying grips and optics. All three models have freshly baked materials and
editable Blender/GLB masters. The cow remains static yard decoration. Original
crew poses, independent source heads, strict silhouette masks, hit regions and
gameplay remain unchanged. The other 54 authored states retain exact entries.

Four focused Python tests and 224 native checks pass. Eighteen Modern captures
remain byte-exact; all changed Tactical captures stay inside source coverage.
Both corrected crew depth-order witnesses and original-head/fallback checks
pass. The full revision-9 timeout remains a separate historical result.
Evidence: `artifacts/tactical-cow-crews-refinement-20261017/acceptance.json`.
Status: local only; this pass does not update installed/browser PCKs.

Working if: the cow and crew details improve in native views while source
coverage, independent heads, fallback and Modern pixels stay unchanged.


### Tactical modelled crew heads, 17 October 2026 (revision 11)

Sagger and Spigot now have real textured head meshes in Blender/GLB exports and
Tactical rendering, replacing the earlier headless exports plus separate 2D
preview overlay. Helmets, faces, ears, noses and chinstraps are modelled geometry.
The original head command still controls visibility. Natural head silhouettes
stay within original head ownership; their cutouts reveal no concealed actors.
Missing or unsupported head packets retain incumbent rendering. Modern, original
simulation and hit regions remain unchanged. Existing texture banks and runtime
limits are retained. Both complete crews use 5,128 triangles.

Four focused Python tests and 267 native checks pass, including the 159-check
scene phase. Six original/Modern comparison images remain byte-exact. Evidence:
`artifacts/tactical-modelled-heads-20261017/acceptance.json`. Status: local only;
this pass does not update installed/browser PCKs. Working if: actual exported
heads and native Tactical heads are visible, original command/ownership gates
remain effective, and Modern/fallback restore identical images.


### Tactical truck and destroyed farmyard (revision 12)

The optional Tactical pack now replaces the truck's floating lamps and shallow
front shell with a connected engine bay, radiator apron, seated lamps and front
wings. The destroyed farmyard contains source-owned masonry, roof fragments and
snapped timber. Original gameplay, hit regions, groups and visibility boundaries
are unchanged; intact farm/cow, Sagger/Spigot and the other 55 entries stay exact.
Eight Python tests and 109 focused native checks pass, with zero forbidden pixels
and twelve byte-exact Modern baseline PNGs. Fresh local Blender/GLB assets and
bakes are installed. This pass does not rebuild or publish the web PCK.


### Truck and ruined farm finishing (revision 13, 2026-10-18)

Tactical truck has a recessed grille, bevelled apron, smoother tyres with rubber
chevron tread and matched wheel-nut geometry. Ruined farm has varied rubble,
fractured roof edges and low-contrast dust around collapse zones. Wear is localized
to physical edges and lower contact areas. Fresh Blender/GLB assets and bakes are
installed locally. Original gameplay, registry, hit regions and visibility remain
unchanged. Eight Python tests and 109 native checks pass, with zero forbidden
pixels and twelve byte-exact Modern baseline PNGs. No web PCK rebuild or publication.


### Remaining Tactical roster finishing (revision 14, 2026-10-18)

All 55 remaining authored Tactical states have fresh finishes, with matched
track-shoe bakes, smoother wheeled running gear, corrected BTR/BRDM glass,
quieter paint and cloth, localized wreck wear, fractured ruined roofs, grounded
building debris, broader hangar panels and muted farm grass with worn paths.
The previously finished truck and ruined farm stay exact. Original gameplay,
source ownership, hit regions, linework, flags and command-bound crew heads
remain unchanged. Existing triangle, catalogue, bank and sampler caps are retained.

21 Python tests and 3,093 native checks pass. The 332 multiview studies have zero
forbidden pixels. All 334 Modern captures, including both complete crews, remain
byte-exact. The implementing lead reviewed its own exported GLBs and native
before/after studies. Evidence:
`artifacts/tactical-roster-polish-20261018/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: the refined models render within original source visibility,
concealed actors stay hidden, and Modern restores exact baseline pixels.


### Tactical family and collapse quality pass (revision 15, 2026-10-18)

A full 57-state export review led to refinements in 24 states. Wrecks have more
recognisable vehicle-family silhouettes, smoother damaged running gear and
matched track-shoe bakes. Five carrier models have fitted vision blocks and rear
access hardware. Three collapsed buildings have irregular broken slabs, varied
masonry, timber and tile debris. The other 33 entries and all pixels outside the
edited atlas slots remain exact, including the crew heads and polished truck/farm.
Original gameplay, hit regions, commands and visibility boundaries are retained.
Existing texture-bank, sampler, catalogue and triangle caps remain unchanged.

23 Python tests and 1,304 native after-checks pass. The 144 changed-state native
views have zero forbidden pixels and byte-exact Modern baselines. The implementing
lead reviewed its own exported models and native comparisons. Evidence:
`artifacts/tactical-model-quality-pass-20261018/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: vehicle families remain readable in destroyed states, fragments and
fittings remain source-owned, and Modern restores identical baseline pixels.


### Tactical launcher and attachment polish (revision 16, 2026-10-18)

A complete 57-state GLB review led to seven refined states, using six fresh
masters and the proven Hind alias. BMP-1 has a channel rail, supported pivot,
shaped missile and four swept fins. BMP-2 has a separate pedestal, cradle,
clamped canister, collars and end seals. BTR/BRDM wipers follow their actual
finished glass; Hind cabin windows face outward and retracted gear doors follow
the fuselage. The other 50 states and outside-slot atlas pixels remain exact.

Original gameplay, hit regions, source groups, commands, line-only rotor/antenna
programs and visibility boundaries are unchanged. All existing texture, sampler,
catalogue and triangle caps remain unchanged. 25 Python tests and 381 native
after-checks pass; 42 selected-state views have zero forbidden pixels and exact
Modern baselines. The implementing lead reviewed its own exports and native
comparisons. Evidence:
`artifacts/tactical-attachment-polish-20261018/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: BMP launchers read as distinct mounted assemblies, fittings stay
attached to their finished surfaces, and Modern restores identical pixels.


### Tactical service and construction polish (revision 17, 2026-10-18)

All 55 remaining model states were re-reviewed. Eighteen states have refreshed
masters/maps: nine armoured vehicles receive fitted service hardware and recessed
grilles; nine building/farm states have corrected exterior/reveal orientation,
complete gable ends and matched game/master construction stations. The other 39
entries and outside-slot atlas pixels remain exact, including the recent BMPs.
All original gameplay, hit regions, source groups, commands, linework and
visibility boundaries remain unchanged. Existing geometry/texture/sampler caps
are retained, including the 8,192-triangle model limit.

28 Python tests and 996 native after-checks pass. The 110 selected-state views
have zero forbidden pixels and exact Modern baselines. The implementing lead
reviewed its own exports and native comparisons. Evidence:
`artifacts/tactical-roster-service-polish-20261018/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: service hardware remains attached, construction surfaces shade
outward with coherent baked joints, and Modern restores identical pixels.


### Tactical fitting quality pass (revision 18, 2026-10-19)

A full 57-state export review led to ten refreshed masters/maps. Five tank
families have exposed, skin-seated searchlight/sight assemblies; three also have
connected snorkel stays and retaining bands. M113, Bradley and ACRV pedestals now
meet their supporting surfaces, and the M60 mount has its missing foot. Cottage
147/149 window reveals face into their recesses. Game/master fitting seats match.
The other 47 model entries, asset files and outside-slot atlas pixels remain exact.

31 Python tests and 553 native after-checks pass; all 61 selected-state views have
zero forbidden pixels and exact Modern baselines. The implementing lead reviewed
its own final exports and native comparisons. All 197 Godot source hashes,
original gameplay, hit regions, commands, linework and visibility boundaries are
unchanged. Existing geometry, catalogue, texture and sampler caps remain intact.
Evidence: `artifacts/tactical-fitting-quality-pass-20261018/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: optical apertures remain exposed, fittings meet their finished skin,
window reveals shade into their openings, and Modern restores identical pixels.


### Tactical running-gear polish (revision 19, 2026-10-19)

A full 57-state export review led to twelve refreshed tracked-vehicle masters
and PBR map sets. T-62 road-wheel spacing now leaves room for separate smooth
front idlers; all twelve tracked models have distinct dished idlers and toothed
drive rims, recessed hubs and end wheels fitted to their actual track shoulders.
Both sides clear adjacent road wheels. Original source envelopes, pose ownership and
front/rear drivetrain handedness remain authoritative. The other 45 states,
recorded asset files and outside-slot atlas pixels remain exact.

34 Python tests and 670 native after-checks pass; all 74 selected-state views
have zero forbidden pixels and exact Modern baselines. The implementing lead
reviewed its own final exports/native comparisons and T-62 side views. All 197
Godot source hashes, gameplay, hit regions, commands, linework and visibility
boundaries are unchanged. Existing geometry, catalogue, texture and sampler caps
remain intact. Evidence:
`artifacts/tactical-running-gear-polish-20261019/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: idlers read as separate smooth wheels, drives retain toothed rims,
end wheels follow the track shoulders without intersecting road wheels, and
Modern restores identical pixels.


### Tactical remaining-surface polish (revision 20, 2026-10-19)

Review of the remaining 45 states led to six refreshed states through five unique
Blender/GLB/PBR masters and the existing Hind alias. BTR/BRDM headlamps sit above
the bow on short feet; both-side doors, periscopes and truck vents face outward
and follow their actual body skin. Hind fin paint is outward-facing and wing
camouflage partitions the original upper facets. The other 51 states, including
all twelve tracked vehicles, retain exact entries, model files and atlas pixels.

80 Python tests and 326 native after-checks pass. All 36 selected-state views have
zero forbidden pixels and exact Modern baselines. The corrected truck vent fit
also passes complete panel/skin overlap checks against both supporting shells.
All 197 Godot source hashes, original gameplay, hit regions, commands, head bindings,
linework and visibility boundaries remain unchanged. The implementing lead reviewed
its own final exports and native comparisons. Existing geometry, catalogue, texture
and sampler caps remain intact. Evidence:
`artifacts/tactical-remaining-surface-polish-20261019/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: lamp apertures remain exposed, both-side fittings remain visible
against their finished skin, wing paint has no floating layer, and Modern restores
identical pixels.


### Tactical façade and slate polish (revision 21, 2026-10-19)

All 57 states were reviewed. Six building/farm states have refreshed masters and
PBR maps. Existing gutters and downpipes now sit outside a slightly recessed
façade while remaining inside the source footprint; brackets seat into the wall,
and window/door reveals retain their construction depth. Existing insignia support
planes are unchanged. Five quiet slate tones distinguish roof pieces, with
courses parallel to the eaves and lapping downslope on both pitches, including
the corrected reverse roof on shape 151.
The other 51 entries, asset files and outside-slot atlas pixels remain exact.

83 asset tests and 326 native after-checks pass. All 36 selected-state views have
zero forbidden pixels and byte-exact Modern baselines. All 197 Godot source hashes,
gameplay, hit regions, commands, heads, linework and visibility boundaries remain
unchanged. Own final exports and native comparisons were reviewed. Existing triangle,
catalogue, texture and sampler limits remain. Evidence:
`artifacts/tactical-roster-detail-polish-20261019/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: downpipes remain visibly outside the plaster, brackets reach the wall,
slate courses read as individual pieces, and Modern restores identical pixels.


### Tactical wreck-wheel polish (revision 22, 2026-10-19)

A full 57-state review led to sixteen refreshed wreck states through fifteen
unique masters and the existing BRDM wreck alias. New dished rims and fitted
hubs follow the existing flattened wheel profiles; loose-wheel hub caps sit
beyond both wheel faces to remove coplanar shading. Tyres, wheel/bolt stations,
suspension, tracks, other wreck parts and all 41 other states remain exact.
Fresh PBR maps use the existing wreck-bank slots without increasing texture cost.

86 asset tests and 868 native after-checks pass. All 96 selected-state views have
zero forbidden pixels and byte-exact Modern baselines. All 197 Godot source hashes,
original gameplay, hit regions, commands, heads, linework and visibility boundaries
remain unchanged. Own final exports, native comparisons and detail highlights were
reviewed. Existing geometry, catalogue, texture and sampler caps remain intact.
Evidence: `artifacts/tactical-wreck-fit-polish-20261019/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: rims/hubs fit the crushed wheel silhouettes, rim wells read as recessed,
loose-wheel caps shade cleanly, and Modern restores identical pixels.

### Blender crew, roster materials, world and cover (2026-10-19)

Revision 23 rebuilds the Sagger/Spigot operators with joined Blender-sculpted bodies,
fitted hands and boots, and modelled heads. The round-command projection covers the
original inclusive pixel cells, closing the neck gap without relaxing ownership.
Both composed head fixtures have zero missing neck pixels at 2x and 4x and no
concealed-actor leaks. The original side-on body silhouette remains authoritative.

All 57 roster GLBs now export their baked normal-map tangent frames and contact
occlusion correctly. All 55 editable Blender masters were updated; the two aliases
remain exact. This is an export repair, with geometry, UVs and existing bake receipts
preserved. Tactical daylight/contact shading was adjusted across the roster. The
runtime catalogue and all five atlas banks are unchanged since the crew installation.

The world uses optional Blender-authored shrubs and curved grass blades inside the
existing footprint and ownership contract. Plant placement, caches and two-batch
rendering remain unchanged. The separate calibration-menu tank and both crew use
Blender-refined surface batches with their existing materials and pivots. Two smoke
plumes rise and drift behind its flanks, alongside sky advection. Reduced Motion
freezes the rendered frame; entering the range suspends the menu effects.

Native roster verification covers 344 views and 3,106 checks, with zero forbidden
pixels, exact Modern restoration and unchanged source packets. Separate head,
foliage and menu fixtures cover their respective ownership and animation contracts.
90 asset tests and 12 gate/package tests pass, alongside the focused Godot checks.
The implementing lead reviewed its own final renders, including both menu crew.
The result remains stylized; native fixtures do not establish full-mission or
packaged-build acceptance. Evidence:
`artifacts/tactical-complete-blender-20261019/acceptance.json`.
Status: local only; no installed/browser PCK rebuild or publication.

Working if: all exports retain tangent frames and baked occlusion, composed heads
remain joined, plants never cover actor-owned pixels, Modern restores identical
pixels, and smoke animates only while the visible menu permits motion.

### Continual Blender goal: connected crew anatomy (revision 24, 2026-10-19)

The first finite pass of the active refinement goal replaces the Sagger/Spigot
operators' assembled facial features and capped neck with one connected skin
surface. A rear-view neck ledge found in the first export was repaired before
acceptance. Fresh head-only Blender bakes leave the body meshes, UVs, maps, other
55 states and all atlas pixels outside the two head rectangles exact. The original
round-command binding, source ellipse and ownership logic are unchanged.

Both menu crew have fitted upper sleeves, with lining and stitching following the
same deformation. Hands and pose anchors remain unchanged, and all 42 authored
batches pass the existing 1cm displacement limit. Native checks confirm smoke
motion, exact Reduced Motion freezing and suspension when entering the range.

103 Python tests, 80 native head checks and 1,265 simulation checks pass. There are
no neck gaps at 2x/4x, outside-head changes or concealed-actor leaks. Original
inputs and runtime source pins remain exact. The implementing lead reviewed its
own final Blender/GLB and native results. The art remains stylized; broader rotating
review continues under the active goal. Evidence:
`artifacts/tactical-continuous-blender-20261019/acceptance.json`.
Status: local only; no packaged-build rebuild or publication.

Working if: facial landmarks and neck share a closed mesh, both observed head
commands remain visible without leaking concealed actors, and the menu retains
its hand contacts, original batch selectors and motion/accessibility behaviour.

### Connected shrub canopy and final rotating review (2026-10-19)

Tactical shrubs now use 120 slender folded leaves in 60 attached pairs, supported
by ten connected twigs and the existing rooted branch scaffold. Native review
rejected sparse horizontal sprays and overly broad blades before accepting the
final geometry at close and normal-size studies from three angles. The editable
Blender master and exported resources agree with the current author pin.

The shrub uses 682 triangles within the existing 700-triangle cap. Grass remains
122 triangles with exact vertex attributes and nine pixel-identical native images.
Footprints, two batches, planting grids/caches, shader and original source ownership
are unchanged. Only the author's SHA pin changes in the runtime script.

12 Python tests and 152 focused Godot checks pass, including zero painted actor
pixels and deterministic multi-size studies. All 68 original inputs and the 57
accepted Tactical GLBs remain exact. The implementing lead reviewed its own work.
The rotating model/world/menu sweep found no additional material worthwhile
refinement after the accepted anatomy/menu and canopy fixes. The art remains
stylized and source-bounded; fine hangar seams can alias at subpixel sizes.

Evidence: `artifacts/tactical-leaf-canopy-20261019/acceptance.json`, with per-state
review dispositions in `review.json`. Status: local only. This is fixture/asset-study
acceptance, without a new live-mission or packaged-build acceptance claim.

Working if: leaves remain readable from the reviewed angles at gameplay-size
studies, grass and planting stay exact, and original actor ownership always wins.

### Fresh all-roster Blender refinement (revision 25, 2026-10-20)

A new low-angle review covers all 57 Tactical states, with component closeups.
Twelve intact tracked vehicles now have formed roadwheel shoulders and joined
tyre/rim shells. Their 20-sided circumference, wheel centres, overall bounds and
runtime triangle counts remain unchanged. Removing the buried facing caps and
simplifying the small hubs pays for the shoulder geometry. All other vehicle
geometry remains exact.

Seven bridge/structure states use continuous, padded UV charts per original
source plane. The hangar's previously dotted wall joints now read continuously.
Original planes, surface area, ownership and linework remain exact. Very fine
roof seams can still alias at subpixel sizes.

All 19 changed states have fresh five-channel Blender bakes, editable masters
and GLBs with normal-map tangents and baked occlusion. The scoped installation
preserves the other 38 catalogue entries and exports exactly, together with all
atlas pixels outside the replaced slots. Foliage and calibration-menu assets
remain unchanged from the accepted prior pass.

105 Python tests pass. Headless admission passes 1,217,582 checks; 116 native
views pass 1,049 checks with zero forbidden pixels, exact Modern restoration
and unchanged source packets. All 68 original inputs and 160 runtime source
pins remain exact. The implementing lead reviewed its own final exports and
production renders. Evidence:
`artifacts/tactical-all-model-refinement-20261019-r2/acceptance.json`.
Status: local only; no full-mission, aggregate-gate or packaged-build acceptance,
PCK rebuild or publication.

Working if: wheel shoulders shade as formed surfaces without increasing runtime
budgets, panel joints remain continuous, retained states and outside-slot pixels
stay exact, and Modern restores identical pixels without changing source packets.

### Flags and building insignia (revision 26, 2026-10-20)

The hangar flag remains white, matching the original face's palette colour 1.
Its former lamp material and cladding border are replaced by matte woven cloth
and a hem on the exact original plane. Flag construction drops from 152 facets
to 10; the hangar body, bounds, source ownership and original pole line remain
unchanged. The source flag stays flat.

Eight star-bearing surfaces on buildings 153, 155 and 156 had inward-facing
authored facets, producing black baked occlusion and a visibly black Army star.
The Tactical authoring path now reverses those 224 facets before unwrapping and
baking. Every facet retains its vertices, paint, component and source owner.
Game and master agree; support clearances and original flags are unchanged.
Fresh bakes restore the white/red markings with correct outward-facing normals.

The new elevated review covers all 57 states. Four models are updated and the
other 53 remain exact. 107 Python tests, 1,217,038 headless admission checks and
24 native views with 218 checks pass. Forbidden pixels are zero, Modern restores
identically, and source packets remain unchanged. The implementing lead reviewed
its own finished exports and production renders. Evidence:
`artifacts/tactical-thin-part-refinement-20261020-r3/acceptance.json`.
Status: local only; no PCK rebuild, publication, full-mission or aggregate-gate
acceptance claimed.

Working if: the hangar flag reads as matte white cloth, all star facets face
outward without black occlusion interiors, unchanged models and outside-slot
pixels stay exact, and original visibility and Modern restoration remain intact.


### Original-facing decks and isolated owner baking (revision 27, 2026-10-20)

A fresh Blender review covers all 57 Tactical states, using the editable masters,
baked materials and separate original bridge visibility sets. Six bridge states
(0, 1, 45, 46, 108, 114) now align their finished facet winding with the original
prefix normals. Upper and underside owners keep their distinct directions.
Building 151's ten red roof-cap facets also face outward, retaining the original
red paint, vertex membership and source identity.

Bridges 108 and 114 carry coincident top and underside representations that the
original selects separately. Their five-channel Blender bakes now use temporary,
owner-matched game/master subsets with the existing UVs. Each channel clears once,
then accumulates both sides' islands. The complete original-owner mesh is exported;
no temporary subset survives in the editable master. The other models keep their
existing bake path. Source wirework, bridge gaps, per-facet vertices, material roles,
surface area and runtime triangle budgets are unchanged.

Seven masters, GLBs and their affected atlas slots are updated. The other 50 entries
and exports remain exact, together with every atlas pixel outside those slots.
Evidence: `artifacts/tactical-blender-roster-20261020-r4/`.

Working if: upper and underside facets follow their original prefix normals,
coincident alternatives produce clear occlusion and outward tangent maps when
baked separately, bridge gaps stay open, and source ownership and Modern restoration
remain intact in the production renderer.


### Molot, Bradley, BRDM and crew feet (revision 28, 2026-10-20)

The F-ST artwork now follows Nell's Object 477A Molot identification: a low, broad
protected turret, one heavy main gun, side skirts and seven road wheels. Its wreck
retains the matching collapsed turret and running gear. The M2 has a more compact,
faceted Bradley turret, fitted mantlet, raised twin TOW enclosure, engine intake
and folded trim vane. Original source names, group poses and ownership remain intact.

Both BRDM variants follow the supplied [9P148 photograph](https://commons.wikimedia.org/wiki/File:BRDM-2_Anti-tank_vehicle.jpg):
five enclosed launch canisters on a central pedestal, with saddles and end caps.
The exposed rail rack and protruding auxiliary wheels are removed. The road-going
pose shows smooth stowed-wheel side panels and four main wheels. Both wreck states
retain the corresponding damaged launcher; 144 remains an exact alias of 142.

Sagger and Spigot have Blender-sculpted boot lasts with distinct toes, heels,
arches, rising insteps and fitted ankles. The complete body-plus-head budgets are
7,776 and 7,868 triangles. Original per-primitive footprints, shallow relief and
independently commanded heads are preserved.

Eight editable masters and nine states are updated through the scoped packer.
The remaining 48 entries and every atlas pixel outside the edited slots across
all 15 maps stay exact. No runtime implementation or original game input changes.
Evidence: `artifacts/tactical-blender-roster-20261020-r5/acceptance.json`.
Status: local only, without a package/PCK rebuild or publication.

Working if: the BRDM has five canisters and stowed auxiliary-wheel side panels,
Molot and Bradley silhouettes match their specified families, both crews have
formed feet, and source ownership, head-command isolation and Modern restoration
remain intact in native checks.


### Military vehicle camouflage (revision 29, 2026-10-20)

All 34 military vehicle states now carry family-authored woodland camouflage,
including tanks, tracked and wheeled carriers, BRDM launchers, the truck, both
Hind states and matching wrecks. NATO-style green/brown/charcoal covers Abrams,
M60, M113 and Bradley. Eastern-style olive/khaki/dark-green covers the other ground
vehicles; the Hind keeps its blue underside and a separate upper-body palette.
Broad patches use shared physical object coordinates, with stable family seeds.
Surviving wreck plates retain scorched camouflage, while torn edges, exposed
engines, collapsed tyres and other damaged hardware keep their previous finish.

Only albedo is rebaked. Existing normal, ambient-occlusion, roughness and metallic
maps remain exact, retaining the earlier grain, weld detail, wear and material
response. Rubber, tracks, glazing, lenses, bare metal, true signals and the truck's
woven cover retain their material identities. All 57 catalogue model entries,
geometry, UVs and source semantics are identical to the previous accepted pack.
The other 23 states and every pixel outside vehicle slots across all 15 bank maps
are exact. Bank sizes, samplers and runtime implementation remain unchanged.

The implementing lead reviewed its own 64 textured Blender master views, the
2-view Cycles pilot and all 34 native game-scale views. Native verification passes
315 checks with zero forbidden pixels, exact Modern restoration and unchanged
source packets. Evidence: `artifacts/tactical-camouflage-20261020-r6/acceptance.json`.
Status: local only, without a package/PCK rebuild or publication.

Working if: every military vehicle shows its family camouflage, wreck plates
retain the corresponding palette, excluded materials remain distinct, and source
ownership, unchanged geometry and Modern restoration pass the texture-only checks.

### Tactical Field Instrument concept implementation (23 October 2026)

The Tactical HUD now uses the approved gunner, driver and cupola concepts as
production material references. Empty, text-free ImageGen extractions retain the
olive equipment housings, deep rubber seals, machined fasteners and recessed
instrument wells, with substantially quieter wear. The commander and status
views use the same equipment components. Cupola keeps its open view and padded
hatch lip; the driver has an integrated dashboard with a larger speed reading.

The three pinned RGB sheets and their prompts are in
`local-art/pc-tactical-interior-v1/provenance.json`. They are independent of the
optional Genesis bank. `pc_tactical_panel.gd` slices only static housing and
accepted instrument panels. `pc_tactical_field.gdshaderinc` registers the driver
and cupola materials to the existing source-owned surfaces. Both the primary
compositor and edge pass select the same current donor and signed driver offset.
The bitmap sheets contain no live values, scenery or display symbols.

Every camera and source-region rectangle remains unchanged. Destination layout,
materials and typography change; original visibility, map topology, reticle
meaning, live readings, crew reports and controls do not. Unknown source UI
retains the complete 4:3 fallback. Original EGA/Genesis modes bypass the Tactical
HUD, and the Restored/Modern output remains separate. Missing or corrupt material
banks fall back without enabling optional source profiles. The original 84 grey
gunner-corner pixels receive dark rubber in PC-only mode only after their complete
RGB, UI mask and plate-tag proof; any unknown write cancels that finish.

Working if: gunner, commander, cupola, driver and status share the concept's
physical equipment language at both tested window sizes, live data remains
source-derived, and ownership, unknown-UI fallback and mode-restoration checks
continue to pass. Evidence and verification limits are recorded in
`artifacts/tactical-field-instrument-20261023/acceptance.json`.

## PC-only frontend completeness (23 October 2026)

The authored office, crew portraits, intro, information illustrations, arming
clipboard, FRAME surround, newspapers and destroyed-tank illustrations load from
their pinned PC sources in PC-only sessions. Optional original-resolution Genesis
reference images no longer gate these authored replacements. EGA, EGA Upscaled
and native Genesis keep their existing presentation. Unknown pixels still fall
back to the original framebuffer.

Tactical HUD style also selects Barlow Condensed for frontend text and IBM Plex
Mono for numeric fields. Fragmented mission headings join only after every
original glyph, intervening blue panel cell and complete surround verifies.
FRAME contents receive source-colour contour reconstruction on large connected
surfaces; small marks, text, cursor pixels, checker patterns and multi-colour
junctions retain their original footprints. The START/ANIM world preview is never
covered by this map overlay.

The two fully matched destroyed-tank slides have authored ambient smoke motion.
Their hulls, ground, scene selection, input and duration stay unchanged. Motion
stops when the ending is absent, a menu opens or the window loses focus. System
reduced-motion preferences (macOS and Web), `--no-ending-motion` and capture mode
keep the smoke static. This is presentation motion, not a claim about the
original smoke cadence.

Working if: PC-only lifecycle fixtures restore the mission title, briefing,
summary and motor pool, ending motion changes only smoke, overwritten source
pixels reject the applicable restoration, and original graphics modes bypass it.

### Forward barrel registration repair (28 October 2026)

The cupola's upper barrel cap and the driver's underside sampled black space
beside the authored metal. Their material registration now fits the pinned
original barrel spans to smooth interior donor contours. The driver collar
joins continuously, and the upper cap avoids the donor's ragged outer ink.
Dark collar seams are retained as physical detail rather than mistaken for a
silhouette boundary. No bitmap was repainted or regenerated.

This changes only Tactical UV sampling inside the already-owned barrel regions.
Both compositor and existing edge pass share the registration. Original camera,
source silhouette, plate/UI masks, signed driver offsets, opacity and timing
are unchanged. Legacy/Modern donor selection remains separate. No gameplay,
audio, source data, new texture, animation clock or visibility rule was added.

The implementing lead reviewed its own native driver/cupola replays at 960×540
and 1600×900. Same-run baseline comparisons show zero changed pixels outside the
barrel regions. Existing ownership checks report zero forbidden pixels across
the cupola and three signed-offset driver fixtures; 36 interior-bank and 88
cockpit checks pass. These include retained genuine forward states plus
controlled offset fixtures, with no fresh guest-playthrough or performance claim.
Evidence: `artifacts/visual-fixes-20261028/acceptance.json`. Source/local only;
the running game needs a new launch to reload the shader.

Working if: neither barrel shows a cut-out cap or severed collar, pixels outside
the barrel regions stay exact, and original source/mask and mode gates still pass.

### Forward barrel material polish (29 October 2026)

The second pass smooths only the material-width registration across the pinned
source barrel spans. It removes stepped highlight pinching, keeps samples inside
the painted metal, joins the cupola shoulder continuously to the deck and avoids
the driver's black cutout just past its end rim. Original barrel silhouettes,
signed assembly offsets, cameras, masks and timing remain unchanged. The existing
interior donor bitmaps are unchanged.

The implementing lead reviewed its own native forward replays at 960x540 and
1600x900. Both views pass the source-ownership checks, including three controlled
signed driver offsets, with zero forbidden pixels. Same-process comparisons have
zero changed pixels outside the barrel regions. The 88 cockpit checks pass.
These are retained original states rendered natively, with no new guest-motion
or performance claim. Evidence: `artifacts/visual-polish-20261029/acceptance.json`.

Working if: barrel highlights and collars join smoothly within the original
silhouette, the original mask/offset tests pass and unrelated screen pixels stay
exact. Local source only; no application/browser rebuild or publication.

### Rounded forward barrel finish (29 October 2026)

The next pass replaces the barrel's faceted material gradients with a continuous
cylindrical normal field, satin olive paint and curved collar/rim shading. The
finish is RGB-only, shared by the compositor and edge pass, and follows the
existing signed driver coordinates and presentation shift. No bitmap, guest
state, source geometry, clock, camera, mask or audio asset is changed.

The two small end-cap profiles now use a guarded continuous curve in Tactical.
The curve must match every native column within the incumbent 0.98-source-pixel
fit limit or the old linear fit remains. Quarter-pixel samples join the old
profile smoothly. The existing 1.65-pixel edge band, source-visible world-sample
selection and UI/plate/assembly ownership gates are unchanged. Edge antialias
coverage changes within that existing reconstruction band; byte-identical final
coverage is not claimed. Other graphics modes keep their original linear fit.
The geometry-cache identity now includes this Tactical-only choice.

The implementing lead reviewed its own native cupola and driver replays at
960x540 and 1600x900. Both actual source caps activate; maximum full-profile
source error is 0.955 pixels for cupola and 0.934 for driver. Same-process
pre-pass comparisons show zero changes outside barrel regions. Source-ownership
checks, including controlled driver offsets -16, 0 and +16, report zero forbidden
pixels. The focused mask/cache suite passes 3,011 checks, including qualifying-cap
mode switches, exact restoration, stable-cache reuse, unknown-cap rejection,
source-byte preservation and the original error bound. The cockpit suite passes
88 checks. Bounded read-only advice was reconciled with these root-run checks.

Evidence: `artifacts/barrel-roundness-20261029/acceptance.json`. These are retained
original states rendered natively, with no fresh guest playthrough or performance
claim. The earlier material-only captures are diagnostics; the `curved/` captures
are the accepted result. Local source only, with no app/Web build or publication.

Working if: both caps and their surface highlights are continuous and rounded,
curves fail closed outside the original fit tolerance, non-Tactical geometry
restores exactly, and ownership and unrelated-screen-pixel checks stay clean.

### Forward barrel collar and paint finish (29 October 2026)

A further RGB-only pass extends the continuous driver finish through the two
existing upper mounting collars. Smooth elliptical seams and narrow light-facing
bevels replace their ragged donor ink. Both views receive restrained rim lighting,
soft collar-seat shadows and curved satin-paint grain, with grain scale bounded
by the source-profile radius. The accepted cap contours, mesh/cache code, source
masks, opacity, UV registration, clocks and both caller shaders are unchanged.
No new hardware, texture asset, camera data or audio change is introduced.

The lead reviewed its own native retained-source replays at 960x540 and 1600x900.
Same-process comparisons against the accepted 9511ec4 materials show zero changed
pixels outside barrel regions. Source-ownership checks, including controlled
driver offsets -16, 0 and +16, report zero forbidden pixels. The 88 cockpit checks
pass; touched-file lint is clean. This is local visual replay evidence, with no
fresh guest playthrough, performance or publication claim. Evidence:
`artifacts/barrel-finish-20261029/acceptance.json`.

Working if: the upper underside collars join cleanly into the rounded barrel,
rim highlights stay restrained, accepted contours remain exact and unrelated
screen pixels, source timing and ownership masks are unchanged.

### Rounder barrel shoulders (29 October 2026)

The guarded Tactical outline now rounds both shoulders as well as the small
end caps. Bounded five-tap source-column filtering and monotone Hermite intervals
replace the remaining straight shoulder facets. Cap admission, the 0.98-pixel
native-column fit limit, the 1.65-pixel edge band and every ownership/world-sample
gate remain unchanged. The guarantee is at native column centres; a global
subpixel error or monotonicity guarantee after spatial blending is not claimed.
Materials, source masks, camera, guest timing, audio and non-Tactical fits are
unchanged.

The first candidate split long outer deck segments, causing small unrelated
colour differences through changed GPU interpolation. It was rejected. Curve
joins now use existing original vertices and preserve outside segment topology
exactly. The regression covers those boundary-crossing quads in addition to
source error, input bytes, shoulder activation, mode restoration and cache reuse.

The lead reviewed its own final native replays at 960x540 and 1600x900. Both
actual source profiles activate; maximum full-profile native-column error is
0.955 pixels for cupola and 0.934 for driver. Final same-process comparisons
against 2b7ecaf show zero changes outside barrel regions. Ownership checks,
including three controlled driver offsets, report zero forbidden pixels.
The mask/cache suite passes 3,017 checks and cockpit refinement passes 88.
Bounded read-only advice was reconciled with the root-run native results.
Evidence: `artifacts/barrel-shoulders-20261029/acceptance.json`. These are retained
source frames rendered natively, with no fresh guest playthrough, performance,
app/Web rebuild or publication claim.

Working if: both shoulder transitions are smoothly rounded inside the existing
source fit limits, outside outline quads stay exact, and original timing and
ownership gates remain unchanged.

### Flush barrel ends (29 October 2026)

The preceding finish introduced a false lip: its shading radius narrowed faster
than the registered source barrel, exposing the donor's old bevel at the edges.
The shared material now uses the same native width profile for both UV
registration and cylindrical shading. The end surfaces fully replace donor RGB,
including the existing antialias fringe, and the artificial end-rim band is
removed. Existing mounting collars remain. Accepted contour geometry, source
masks, coverage, clocks, caller shaders and audio assets are unchanged.

The implementing lead inspected its own native retained-source cupola and driver
renders at 960x540 and 1600x900. Same-process comparisons show zero changes outside
the barrel regions; all four source-ownership fixtures have zero forbidden
pixels. Native cockpit refinement passes 100 checks, including a contrast-donor
regression: substituting magenta artwork cannot change the corrected driver tip,
the surrounding hardware does change, and restoring the donor restores the
entire frame exactly. Touched-file lint is clean; existing project diagnostics
are unchanged. Evidence: `artifacts/barrel-flush-20261029/acceptance.json`.
These are native replays of retained source frames, with no fresh guest
playthrough, performance, app/Web rebuild or publication claim.

Working if: the end reads as one continuous rounded surface, no donor bevel or
false rim reappears, and source ownership and unrelated screen pixels stay exact.

### Forward barrels during original-game movement (29 October 2026)

The shared finish is wired into both production Tactical compositor paths and
the cockpit edge pass. A fresh original-core movement route exercised the driver
and cupola views, including forward driving, reversing and turns. The lead
inspected all 55 native frame details plus full-frame samples; the false lip
stays absent wherever the original source admits the barrel. Original station
transition/fallback timing is retained.

All 427 sampled boundaries match an independent original-core replay exactly
for paired RAM, video, UI, plate and driver masks. The 256 driver samples include
234 moving samples; all 171 cupola samples are moving. The native cockpit suite
passes 124 checks, extending the contrast-donor regression to both forward ends
at zero and opposite maximum cosmetic displacements. No production renderer,
guest, source-mask or audio changes were needed after the flush-end fix.

Evidence: `artifacts/barrel-motion-20261029/acceptance.json`. This is background
functional capture through the production Play renderer, with explicit held-frame
draws where macOS occlusion suppresses redraw. Focus-dependent cosmetic animation
is tested separately with controlled material displacements; no foreground
interactive pacing or performance result is claimed. The rejected foreground
attempt and private capture-tool failures are retained separately. This two-view
route does not replace the four-station acceptance gate. Local source only;
standalone/Web editions were neither rebuilt nor published.

Working if: both forward ends stay flush during source-owned motion and the
bounded material displacement checks, with exact original frame counts and masks.

### Hairline barrel contours (29 October 2026)

Both Tactical forward barrels now have a thin black contour in the existing
cockpit edge pass. The first version used an inward fade bounded by one
edge-render pixel, measured from derivatives of the accepted contour distance.
It changes RGB only and
tapers into the mounting shoulders. Source geometry, antialias coverage, masks,
guest timing, cosmetic-motion authority and the flush-end finish are unchanged.

The implementing lead inspected native renders at 960x540 and 1600x900. Only
barrel-region pixels darken; unrelated pixels are exact. All four ownership
fixtures have zero forbidden pixels, and the native both-view displacement/donor
regression passes 124 checks. Evidence:
`artifacts/barrel-outline-20261029/acceptance.json`. Local source only, with no
new live route, performance claim, standalone/Web rebuild or publication.

Working if: both silhouettes carry a restrained black hairline, the false lip
stays absent, and existing contours, visibility masks and timing stay unchanged.

### Antialiased barrel hairlines (29 October 2026)

The black stroke now uses integrated pixel area rather than a steep point-sampled
fade. A two-render-pixel filter footprint smooths the 0.7-pixel ink stroke before
the wide HUD's nearest resampling. Its slight inward inset and the original
coverage clamp retain the accepted silhouette. Global texture filtering, source
masks, geometry, timing and the flush-end material remain unchanged.

The implementing lead compared its own before/after renders at native size and
with nearest-neighbour diagnostic magnification, at 960x540 and 1600x900. The
single-pixel filter candidate was insufficient and was rejected. The accepted
prefilter softens the hard dark steps while retaining a thin contour. Changes
remain inside barrel regions; all four ownership fixtures have zero forbidden
pixels. The final native suite passes 124 checks, including both-view displacement
and donor isolation. The half-plane area function also matches 56 independent
grid-integration cases. Evidence: `artifacts/barrel-aa-20261029/acceptance.json`.
These are native retained-source checks, with no new live route, performance,
standalone/Web rebuild or publication claim.

Working if: the hairlines blend smoothly across raster-pixel boundaries without
changing the barrel contours, original visibility masks or timing.

### Original light states in Modern and Tactical (9 December 2026)

The original draws night, the thermal sight, its own smoke and the hit and
cannon flashes by remapping colours through 32-entry tables in `SIM.EXE`; the
RGB palette never changes. Each pass's background record carries the sky and
ground colours after that remap, and those are what Modern and Tactical now
read. Observed pairs (`artifacts/pc-all-scenarios-trace-01`,
`artifacts/pc-combat-loss-trace-01` and two live sessions recorded with
ordinary keys, `artifacts/nuts-20261208/research/live-*-replay-*`):

| Sky, ground | Original state | Modern and Tactical |
| --- | --- | --- |
| 5, 8 | daylight (seven scenarios) | refined |
| 4, 8 | daylight, MASS DESTRUCTION | refined; Tactical sky takes the deeper blue |
| 0, 0 | night | source polygons and colours |
| 0, 3 and 6, 3 | thermal sight | source polygons and colours |
| 2, 2 | inside own smoke | source colours; Tactical adds immersed billows |
| 6, 6 and 10, 10 | hit and cannon flash | source polygons and colours |

`ModernAssets.daylight_table()` admits only the two daylight pairs on a
horizon background. Every other horizon pair keeps the original polygons and
their remapped colours, with no screen light, plants, fumes or debris. The
ownership mask is still painted in every state, so sound beds and HUD
ownership are unchanged. Passes without a horizon record, and frontend
passes, keep their preceding path. The pair is read from the pass itself,
never from RAM flags, which lead it by a frame.

Before this change both modes drew refined daylight colours in every state.
Two faults followed. Inside smoke the original paints every surface colour 2,
so nothing is visible; Tactical showed a tree, a water strip and an object
through it (`artifacts/nuts-20261208/gate/smoke-silhouette-check.jpg`). Hit and
cannon flashes drew as dull red-brown and khaki instead of the original's
full-screen flash (`gate/light-states-before-after.jpg`).

Evidence, all replayed from recorded passes: 9 night frames and 50 smoke and
flash frames per mode render with `shader=source`, no light and no warnings.
Crossing receipts replay each session in order and compare every daylight
frame with the same frame rendered alone: seven sets (Tactical and Modern),
137 daylight frames and 16 returns to daylight, none differing. The immersed
billows cover the whole 3D window and a contrast-stretched copy shows no
silhouette (`gate/smoke-immersed-tactical.jpg`); Modern's smoke frames are
byte-identical with and without the billows change.

Limits: source colours here are the exact PC palette, where Genesis Upscaled
applies its own styling, so the two modes agree in coverage and differ in
colour. The player's own hull in the cupola and driver views is 2D cockpit
art and stays lit at night, as it does in the original. A colour table that
no recorded session has shown would be drawn in source colours. No live
route, performance, standalone or Web claim is made.

Working if: outside the two daylight pairs Modern and Tactical show nothing
the original frame does not, and a daylight frame after any other state is
identical to that frame rendered alone.

### Tactical world refresh (9 December 2026)

One pass over the Tactical daylight world, all source-bound: no geometry,
coverage, ownership or gameplay input changed, and other modes read none of it.

* **Sky.** Deeper blue with formed cumulus; MASS DESTRUCTION's own sky colour 4
  selects a deeper variant. Cloud thins within 14 degrees of the sun.
* **Ground.** Meadow graded toward a natural green at 72% chroma; neutral
  sun-bleached asphalt with a pale shoulder inside the road polygon; upland
  hills in olive-tan with fall-line detail and a height ramp. Grazing-angle
  meadow samples use an isotropic gradient, which removes diagonal threads.
* **Plants and trees.** Plants match the meadow palette, skirt bushes and line
  road shoulders, never on a road owner. Conifers use the authored atlas
  (`docs/modern-renderer.md`).
* **Models.** A near and a combat light rig chosen by texel footprint: stronger
  key and cooler fill near the camera, darker actors against the meadow at
  range. Several corrections stand in for a re-bake and are marked so in
  `pc_tactical_vehicles.gdshader`.
* **Light.** Neutral shade colour, cloud shadows drawn from the sky's own
  cover statistics, ground lit inside wholly refined vehicle silhouettes, and
  tree receivers (`docs/tactical-light-research.md`).

Three faults that predate this pass were found by the gate and fixed in code,
with the tests unchanged:

* The river's drifting noise was not periodic, so the water jumped each time
  the presentation clock wrapped (about every 75 seconds). The last tenth
  of each turn now dissolves into the start of the next; the other nine
  tenths are unchanged and cost one evaluation, the dissolve two on water
  pixels.
* World audio cached its ownership proof by mesh identity, but `prepare()`
  now rewrites one mesh in place, so a new occluder could leave a hidden
  Hind audible. The proof key carries the mask revision, as cow visibility does.
* The Modern catalogue's inline copy of the triangle helper had fallen behind
  the helper's fast path and emitted the same triangles from a different
  first vertex. It mirrors the helper again.

Evidence: before and after sheets for all eight scenarios under
`artifacts/nuts-20261208/` (`final-before-after-*.jpg`), each area's own
pictures and receipts in its folder there, and the gate logs in
`gate-final-native/` and `gate-final-default/`. Frame cost against the
previous commit, interleaved on two replay fixtures on a loaded machine:
median render time about 1.14 and 1.18 times, median apply time about 1.20
and 1.31 times. No absolute timing, live route, standalone or Web claim is
made. Modern, Genesis Upscaled and EGA Upscaled frames were compared with the
previous commit over 16 station views: all identical except Modern's three
MASS DESTRUCTION and flash frames, which changed as the light-state section
describes. The browser edition does not carry
the conifer atlas and keeps the pinned illustration.

Working if: Tactical daylight frames show the refreshed world with every
changed pixel inside its original owner, the river loops without a jump, and
every other mode's frames are unchanged apart from the original light states
above.

### Tactical refresh, second pass (10 December 2026)

* **Hills.** One fixed sun factor per original hill face now spans 0.98 to
  1.04 instead of 0.84 to 1.04; hill against meadow luminance runs 0.75 to
  1.19 over four scenarios (was 0.52 to 1.31).
* **Plants.** Road shoulders and bush skirts carry a continuous grass margin.
  Road vertices snap to 8 units before placement, which removed every pop on
  the horizon and terrain replays at a one-frame step. Far tufts still grow
  in during fast-forward.
* **Conifers.** Near crowns lit to slightly above the previous commit on lit
  sides; the atlas stem is a wider shaded core. One mid-distance tree keeps a
  faint centre line.
* **Structures.** Baked occlusion below 0.05 is treated as a bake hole and
  filled, so light grey panels no longer read navy or black.
* **Light.** The screen read for tree pixels is compiled only into a tree
  variant bound on passes with a tree, with its own warm-up row. Cloud shadows
  stay fixed to the ground (`docs/tactical-light-research.md` records why
  pairing them with visible clouds is not perceivable).
* **Reticle.** On a single-colour backdrop (own smoke, a hit or cannon flash)
  the Tactical reticle is drawn in the original ink.
* **Checks without focus.** `ABRAMS_GODOT_BACKGROUND=1` makes `tools/godot.sh`
  start a windowed run without activating it; `tools/validate.sh` sets it.
  On macOS, use `VALIDATE_LIVE=1 VALIDATE_LIVE_FOCUS=1 ./tools/validate.sh`
  only when the shortcut, mixer replay, endurance and soak checks can take
  real keyboard focus on an isolated display. Background checks set the Mac
  window to zero opacity, disable its shadow and ignore mouse events before
  ordering it behind other apps. The viewport still renders. Without focus
  the viewer deliberately suppresses game shortcuts.
  `ABRAMS_GODOT_PROJECT` overrides the project folder. Play never sets either.

Measured cost against the previous commit: terrain shaders within noise;
light pass level without trees and 1.04 to 1.06 times with trees; plant
placement 1.4 to 1.6 times per uncached frame (about half a millisecond).

Working if: the second-pass sheets under `artifacts/nuts-20261208/` show
each item above, and the gate logs there pass on the final tree.

### Tactical model surfaces (12 December 2026)

All 57 admitted scene states share the same daylight shader. The transition
between close and distant lighting now uses the shorter principal axis of
the projected surface footprint. This keeps a diagonal grazing face in the
same light as that face turned upright on screen. Texel footprint still
controls mip detail. The upper light curve rolls off the brightest channel
and scales all three channels together, preserving hue on pale paint and
sunlit tile. Fabric catches a soft grazing light. Rubber and char have a
quieter reflection and slightly more fill on the shaded side.

These are material changes only. The five texture banks, geometry, source
ownership, draw order, original light states and Modern catalogue stay in
place. The optional conifer loader also requires exact numeric metadata and
bounded input reads before it accepts the pinned atlas.

Road and shore shading, HUD reflections, radial effects and the cover sky
use a squared offset on either side of each highlight. This keeps negative
distances out of shader `pow`. The shared angle helper defines the vertical
axis and centre explicitly. Foliage clamps the grazing term before squaring
it so a rounded dot product just above one cannot spoil a highlight.

Working if: every native view shard reports zero forbidden pixels, Modern
restores exactly, and fewer than one in a hundred visible pixels clip in the
two bright material fixtures (147 and 163). The native surface check samples
the shared shader at five offsets, including both axes and the centre.

### Tactical crossings

The daylight finish places the truss highlights, fittings, foot contacts
and shade from the observed span. A two-colour deck retains its original
perimeter strokes, including the outside half of the lip. Missing or broken
members do not cast an invented shadow. In play, the source outlines,
visible openings, painter order and ownership limits stay in force.

Only the [non-playable START preview](pc-frontend-scene.md#tactical-preview-finishes)
gives those same truss axes a built-up profile and seats the steel on masonry.
At each entrance the deck lies flush with the original road. Modern and
Tactical use the START camera's own coordinate convention to keep the
ground fixed as the preview moves. This does not affect gameplay cameras.

Working if: all six source states preserve gaps and occlusion in play,
the close preview leaves the approach lane intact, and the selector and
other graphics modes keep their original pixels.
