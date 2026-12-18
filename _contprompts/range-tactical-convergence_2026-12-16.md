# Practice Range and Tactical Play: one presentation, two simulations

Nell's 16 December 2026 instruction authorises implementation and local verification in Abrams, starting at 2eec890. The earlier standalone-only decision is superseded. Preserve the underlying range exercise and the original PC game. No publication, guest modification, replacement campaign, save migration, new asset download or change to the installed import is part of this goal.

## Player experience

From a cold launch a player can choose Scenario, Campaign, Practice Range, M1-Info, Settings, Extras or Quit, in that order. Practice is a first-class destination. A player should be able to enter it, pause, resume, restart, save, restore and return without knowing about a second executable or a developer flag. The standalone launcher remains useful offline. Keep existing shortcuts, artwork, guide and settings accessible. Check text clearance and the last action at compact and wide sizes. Preserve the cover composition, including its bespoke moving foreground vehicle. Build the practice landscape once, on demand. Do not pay for another copy of the large roster on the main menu.

Moving between exercise and campaign should feel like changing activities within one game. Recognisable vehicles, materials, instrument housings, lettering, colours, recesses, light and field motion should survive the transition. Where a player sees a difference it should have a reason: the station, weather, view, activity, source data or installed assets. Keep the practice identity and its own readings explicit. Retain a developer comparison path to isolate regressions in appearance without adding a graphics choice or a second set of user settings.

## Ownership and failure cases

1. A cancelled cover destination can leave a guest request in flight. Practice may start only at a quiet boundary. It must never become a guest route, send a guest key, request a frame, invoke a guest save command or resume a cancelled destination. Keep the cover active during practice, pause and debrief. Returning to the cover preserves the guest's last frame and existing route cancellation bookkeeping. Confirm that the next legitimate original destination can still start.
2. Keyboard focus alone cannot isolate held keys polled by physics. Flush queued input at boundaries, require release of held controls, pause for focus loss and readers, and keep the existing guest input quarantine on handoff. No accumulating time debt during a pause. Restoring an exercise uses the transactional range save path. Test writes go to an isolated output directory. A missing or rejected save must leave the current exercise intact.
3. A shared asset must never imply shared mutable actors. No synthetic PC packets, guessed telemetry, unverified mask, extra sight line, invented source object or new camera transform in the original game. Its verified coverage, depth, clipping, station, visibility, time, audio events and save slots remain authoritative. The range knows its own camera, station numbering, positions, presentation clock and events. Use narrow resource bindings and local instances. Verify that disposing a range instance leaves the PC renderer usable. Missing optional content should degrade to existing local art without creating invisible objects.

## From Tactical to Practice

* Reuse the validated, finished roster. Select a coherent authored root for each display model, retain its mesh groups and texture banks, map model axes once and place the base on the existing ground. Use distinct silhouettes across the four exercise actors. Preserve their indices, original locations, visibility and thermal transition. Keep the exercise collision and scoring rules unchanged. Inspect a close view in addition to the normal long view. Check the model bounds and material response; a small distant silhouette alone cannot establish the correct asset is in use.
* Use the same panel painter, station art where the openings permit, instrument palette and fonts. Retain the range camera's projected centre, the commander map and the existing input and caption surfaces. Give the top rail, aperture and lower readings a coherent hierarchy. No original-game icons implying unavailable data. Check all four stations and overlays, with special attention to text crossing a seam, decorative pixels in a viewing aperture and controls obscured by bottom trim.
* Share available sound resources through separate voices and playback instances. Preserve the meaning of every spoken cue and the player's mix and motion preferences. Keep fallback recordings for unmatched lines. Stop range loops on pause, blur, return and shutdown. Do not let cover music or the original world's ambience carry into the exercise. Borrow verified effect artwork where compatible, with independent local animation, fade and cleanup.
* Match ground colour variation, close material detail, canopy movement, contact shading and distance haze where the two renderers can support equivalent treatment. Never substitute the practice height field for original terrain. Keep fallback imports and reduced motion legible.

## From Practice to Tactical

Bring the range's depth and living field into the original presentation. Use a shared spatial wind function with fixed roots, varied phase and height-weighted displacement. Keep motion small, distance limited, reversible and subordinate to source ownership. Exclude contact shadows. Advance only during active presentation; hold when paused, hidden or reduced. Reuse lighting and surface variation where the original renderer supports them. Preserve the camera freedom of the original game's own views and the range's independent continuous camera. Any extra free camera that would reveal unobserved content is outside the simulation boundary. Preserve original and upscaled display modes.

## Proof and release criteria

Exercise the actual menu button inside the viewer. Record guest request identity before, during and after practice. Exercise paused and restored state, station changes, re-entry, release quarantine, return and original routing. Use native background rendering, dummy audio and local outputs. Review representative screenshots and inspect logs for shader failure, missing resources and runtime errors. Run the independent simulation tests and frontdoor checks. Record stale assertions separately, preserving the test as supplied. Compare the reference and shared renderers with the same input state. Verify fallback without renaming installed assets. Inspect changes for accidental simulation, input mapping, source ownership, persistence or generated asset changes. Keep evidence local and state exactly which comparisons were made. A successful build alone is insufficient.

## Execution ledger

Implementation and evidence follow below.

### Implementation in this checkout

The cover now offers the seven destinations in order. Its Practice Range button enters the isolated stage directly. The viewer requires the guest route to be idle with no pending transport or state operation. The range emits an activity transition for cover music and clock management. It never receives a bridge handle. Pause, restore, restart and entry discard queued actions and suppress previously held continuous controls until release. The reference reader and application focus loss pause the exercise. The motion preference uses the existing settings controller.

The shared surface shader contains the original texture sampling, material family response, grounding, lighting and distance filtering. The original shader retains its complete projection and source coverage rules. The practice shader receives metre-space positions from the isolated camera. The adapter selects one assembly of persistent mesh groups for each of the four exercise actors and the visible player model. It shares the matching three texture maps, keeps contact shading separate from thermal overlays and uses the procedural model if an assembly is unavailable. Standalone builds load optional resources on first entry. The active viewer lends already loaded resources. The original moving title scene retains its existing vehicle and crew.

The four exercise stations use Tactical's optic, plate, recess, bezel and footer primitives, driver and cupola crops, instrument colours, LED segment painter and keycap painter. Readings remain local. No PC cell, mask, ownership or camera record is synthesised. The range uses its original game rules and camera projection. The landscape borrows the Tactical ground atlas, key direction and summer haze palette. Tactical draws on the range's two-frequency wind field, reconstructed in world coordinates for admitted near grass only. Roots and shadow footprints remain in place. The extra retained-view refresh is limited to 24 Hz. The two clocks are independent.

The viewer supplies validated sound recordings with the same approved overrides as Play, optional field air and the effect atlas. Range playback, volume, timing and particles remain local. The existing matching voice resources continue through the common audio base. The previous visual treatment remains reachable with the developer argument `--range-reference`.

### Evidence and remaining gates

* The 17 Python runtime packaging tests passed. Source dependency closure passed on 639 allowlisted files. This check caught two omitted inputs, the existing cover finish include and Tactical mesh finishing script. Both are now included.
* All 16 installed roster manifest files matched their checksums. The five selected catalogue entries have four groups each, with 8,138, 8,142, 8,146, 8,166 and 8,082 authored triangles respectively. These are catalogue counts, separate from runtime visibility.
* After expanding the new shared include, the production PC vehicle shader has the same nonblank source lines as the baseline, including byte-identical deck, vertex, fragment and ownership logic. The original bridge, menu routing state machine, PC display, exercise JSON, deterministic simulation and pre-existing live test are byte-identical to the baseline.
* The old live test expects six menu items at line 70. Nell's latest direction explicitly adds a seventh. Leave that assertion intact under the supplied test policy; the new test has an independent seven-action assertion and uses the existing harness.
* Pending runtime proof: run the new live harness in the background with Dummy audio, once normally and once with the reference switch and a separate output. Check native screenshots, group identities, guest counters, pause/restore, focus, reader and both original routes. Run the existing simulation, frontdoor, live scheduling, Tactical world and standalone smoke checks. Recheck the host guard before each launch. Keep outputs in separate directories under artifacts/convergence-20261216. Do not touch the user's range save, original profile, active jobs or browser.

Two bounded admission windows expired with exit 73 before Godot could launch. The final sample showed 26.70 GB compressed against a 20 GB guard threshold, even with a vacant Godot slot. No runtime success is claimed. First native check once the guard admits automated Godot:

```sh
ABRAMS_GODOT_BACKGROUND=1 ./tools/godot.sh --audio-driver Dummy --rendering-method gl_compatibility --script res://tests/test_range_convergence.gd -- --play --boot --output "$PWD/artifacts/convergence-20261216/play"
```
