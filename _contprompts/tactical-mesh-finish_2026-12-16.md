# Finish every installed Tactical mesh, December 16

## Assignment and definition of done

Nell asked for individual mesh refinements across every model, a detailed goal and its execution. Base: Abrams 60b6171, clean at start. Use the production schema 3 roster in local-art/pc-tactical-roster-v1. The manifest enumerates 57 IDs. Count each state separately even when another ID shares its art. This pass owns the geometry fed to the game, the verification of that geometry and this record. Keep the authored sources, texture bakes, original guest, control scheme, placement data and existing validation gates intact. Work locally. No release, site publication or replacement of any private archive is part of the assignment.

The goal is to make the construction of each object read more clearly from the actual game cameras. At close range, material changes should coincide with a deliberate change of plane: a wheel shoulder turns under its rim, laid courses overlap, loose cloth compresses into a fold and broken material no longer lies in the same regular plane as an intact surface. Farther out, the model should retain its identity when individual details merge. Judge the result at the native view scale. A pleasing isolated close-up cannot excuse a hole, a crawling edge, a detached part, a lost source line or a change to an animation state.

## Preflight and constraints

* The installed catalogue contains full and partial models, flat face-bound surfaces, independent rigid groups, shared wreck geometry and posed crew. Build the enhancement once on the parsed presentation vertices before face, group and pose compilation. Avoid a second version of the scene or a frame-by-frame deformation. A material-only change earns no credit here.
* The largest inspected mesh already has 8,190 triangles under a hard limit of 8,192. Preserve every triangle, its winding, component, material, UV corners and primitive assignment. Preserve exact source bounds and avoid expanding the authored envelope. Keep all geometry finite. Do not remap the atlas or use new triangles to hide a seam.
* Restrict the pass to the precise audited catalogue. Unrecognised inputs, the smaller legacy banks and fallback art must retain the ordinary path. Run the existing file and schema checks. A wrong or absent texture, altered source, or broken manifest must still fail its existing gate.
* A boundary shared by several triangles is one seam. Use the same displacement for each occurrence. Avoid forcing a faceted metal edge through a whole-model smoothing operation. Reserve organic curvature for fabric, tyres and body lofts. Test thin and grazing triangles explicitly. Avoid movement at sensitive attachments.
* Sources are reference inputs. The installed catalogue is cc8abcae5a61373674ab612ba3d1b8bc8b9ee0ab04fdad433e5fa8065beb04d5 (SHA-256). Recheck it against the manifest before accepting evidence. Preserve the pre-pass native renders from 60b6171. Measure both branches at the same yaw and focal length. Compare Modern control frames too, to detect drift in the capture or an accidental change to the fallback.

## Geometry work order

### Panelled structures and crossings

0 and 1: resolve the broad seal bands on the two narrow approaches. Give more face area back to the concrete. Keep the diagonal intersections continuous, the ends exactly placed and the two orientations coherent.

45 and 46: refine the joint proportions at the larger deck scale. Keep the meeting courses continuous through the central span and keep the bearing and line contacts in their original plane. A change to the concrete grid must never close a source gap.

108 and 114: carry the joint treatment onto the elevated long spans. Look at the small projected courses in oblique views as well as the long axis. Preserve the original height and exposed broken edges. Do not introduce a continuous slab across separated fragments.

47: distinguish folded sheet cladding from a grid of heavy concrete. Fine down the meeting ribs on the broad panels without moving the flag, door perimeter, gable profile or roof crest. The cladding and its seam share vertices and must agree.

### Rolling stock

115, 117, 119, 121, 123, 125, 127: work from the actual ring coordinates in each mesh. Increase the separation of the different planes on the visible wheel faces. Keep each wheel concentric and respect the existing direction of the dish, including the recessed exception. The sidewall needs a readable shoulder at three quarters. Preserve the contact radius and hub fit. Keep both sides symmetric.

129, 131, 133, 135, 139: carry the same construction logic onto the smaller wheel sets using their own proportions. Keep the visible differences in diameter, spacing and number. Check narrow returns closely because a distance that looks right on a large wheel can consume most of a small one. Leave the rest of the body and its source bindings intact.

137, 141, 143: distinguish the inflated tyre crown from the outer shoulder and metal rim. Keep the sidewall seated on its bead and keep the lowest point fixed. Leave the paired body variants consistent.

159: respect the doubled rear tyres. Shape the canvas between its supporting bows, with less displacement at the edges and a deliberate rhythm along the top. Preserve the cab, tail and lower cloth attachment. Keep the heavy tyre section distinct from the smaller wheeled vehicles.

116, 118, 120, 122, 124, 126, 128, 130, 132, 134, 136, 138, 140, 142, 144, 160: inspect each damaged counterpart independently. The exposed wheel faces need a buckled lip and a small irregular change in depth. Retain their own settlements, ground contacts and differences in axle layout. Preserve equal geometry where components are shared. Do not re-inflate collapsed tyres or restore missing panels. Verify each wreck can be distinguished from its intact partner at the existing test distances.

### Settlements and yards

145 and 146: separate long roof courses on the intact station and give surviving roof edges and broken standing timber their own treatment on the damaged station. Keep foundations planted.

147 and 149: bring out the difference between the higher and lower edges of the overlapping clay courses, keeping their cut sides joined. Preserve chimney, sill and frame alignment. Compare the paired houses under matching light.

148, 150 and 152: give the fallen slabs a shallow uneven settlement following the debris field. Move each exposed side with its upper face. Keep the lowest points embedded and avoid floating chips.

151 and 153: use the narrower relief appropriate to slate. Preserve the openings and all protected flag surfaces. Watch for tiny triangle reversals at the far end of a long course.

154 and 158: leave the remaining load-bearing outlines recognisable. Vary the rake of fractured upper timbers from a fixed base. Keep yard stones, surviving walls and source-only details in place.

155 and 156: respect the difference between flat and sloped roofs. Retain the straight datum of each wall and the base of the coping. Keep the flag and its overlapping artwork independent of the finishing pass.

157: carry the clay treatment through the farm roof while leaving livestock, yard and the separate visibility proof untouched. Compare the live and diagnostic mesh streams through the existing proof.

### Characters and aircraft

161 and 162: follow the authored posture of each figure. Put broad fabric compression in the torso and gathered cloth rather than changing the head, hands, carried objects or foot placement. Keep the pose origin, command head, and projected anchor checks exact. Inspect seams at the bent elbow and waist. Respect the different proportions of the two sculpts.

163 and 164: tune the body loft as a pair. Give the lower transition from flank to belly a more deliberate turn while keeping the centreline, canopy and rotor animation unchanged. Confirm identical treatment for identical body points across both states. Protect the nose, tail and upper connections.

## Evidence and closeout

1. Enumerate the manifest and compare it with the loader's accepted roster. Record a census of moved triangles and vertices per ID. Reject zero-change entries, new degenerate triangles, flips, invalid coordinates, unexpected changes to UVs or expansion outside the original model envelope. Leave the installer inputs untouched.
2. Exercise the production path on the hidden native renderer with audio disabled. Run the scene contracts and all six view partitions. Count every model ID and every camera tuple. Check protected pixels, exact restoration, repeated-packet identity, source data immutability and animation-specific contracts. A missing or aborted partition is incomplete evidence.
3. Match before and after images by ID and camera, verify dimensions, count changed pixels and confirm every model has a visible difference in at least one view. Review close and oblique examples from each family. If the census changes but the image does not, investigate occlusion or a bypassed compilation path. Do not claim a visual improvement from vertex counts alone.
4. Record the evidence and limitations below. Preserve a compact review sheet and machine-readable results locally. Check the integrated diff and commit only relevant files. Name skipped checks, held work and any remaining issue. The existing shader work is the baseline, so keep its light, colour and camera settings stable throughout comparison.

## Execution record

Implemented in the production mesh loader. The finish runs once per load, after the original manifest and vertex gates, before the original mesh compiler. The catalogue SHA remains unchanged. This is a reversible runtime mesh pass. No baked map, source Blender scene, export GLB, guest binary or gameplay rule was edited. If a future art revision changes the catalogue digest, reassess the ring and panel stations against that geometry before admitting it to this pass.

The first geometry census found 132 split positions in each of three debris fields, 103 in each crew, and six corners outside the damaged farm envelope. The exposed cores, lintel fractures and belt now follow the adjacent faces. The cloth gathers end above the boot seam. The farm edge relief now tapers at both limits. The final census checked every ID, including repeated geometry, against shared-point continuity, winding, position bounds and all non-position triangle fields. All 57 passed. The triangle count stayed at 333,009. A total of 40,368 distinct positions across the roster moved, affecting 70,088 triangles. Position counts are unique within each model, then summed.

The first native comparison exposed the difference between geometry coverage and visible improvement: at the best sampled angle for 114, no pixel changed by eight or more channel levels. Narrowing just the welded corners also left the intermediate course cuts behind. The revised profile moves full stations and honours the slope of the narrow approach. At the same angle on 114, 4,070 pixels now differ, 25 by at least eight levels. The joint treatment is intentionally subtle on the longest spans. An independent area calculation on the seven panelled models found no reversed triangles and less than 0.000001 square source unit of total area change per model.

The native scene and six view partitions returned 4,118 checks with zero errors. The common headless format, mapping and pair checks returned 1,323,705 checks with zero errors. The farm diagnostic reported eight groups, 1,266 livestock triangles and zero ambiguous triangles. Both protected flags retained identical pixels at both tested focal lengths. All 344 native views reported zero forbidden pixels. The Modern controls matched the pre-pass images exactly. Tactical changed in 326 views. The other 18 were all views of the tracked vehicles, whose changed surfaces are confined to the wheel sets.

These are controlled model studies. The synthetic default-root packet submits selected polygon faces without the complete game draw order or source wirework. In particular, the far gable of 47 appears over the roof in the same oblique study before and after this pass. The study cannot establish whether this occurs in a live mission. No source ownership or painter rules were changed to hide it.

The additional crew schema and admission run passed 48 checks. Both crew IDs changed in six of six native roster views each. The separate native crew occlusion harness could not launch within the guard windows: compressed memory remained above the 20 GB heavy-job gate at the last check (24.73 GB). Once the guard reports heavy=OK, no GPU cooldown and an available Godot slot, the remaining check is:

```sh
ABRAMS_GODOT_BACKGROUND=1 ./tools/godot.sh --rendering-method gl_compatibility --audio-driver Dummy --script res://tests/test_pc_ground_crews.gd -- --output artifacts/mesh-pass-20261216/final/crew-native
```

### Repeatable evidence

Run the existing silent Godot launcher with `--headless --script res://tests/test_pc_tactical_mesh_finish.gd` for the geometry census. Use the native scene and view-shard commands from `tools/validate.sh` for the image checks. The local evidence root is `artifacts/mesh-pass-20261216/final/`. Open `review.html` for the 57 matched pairs, `matched.csv` for the metrics, and the six view reports for ownership and timing. The parent folder holds the pre-pass reference paths and SHA-256 values. Review files are local and outside version control.

### Per-model ledger

The chosen view maximises the number of pixels where at least one RGB channel moved by eight or more 8-bit levels. The last column counts those pixels, not total changed pixels. Yaw is in degrees, focal length in source pixels. Counts describe geometry and image differences, not a subjective quality score.

| ID | Model | Points moved | Triangles affected | Views changed | Yaw / focal | Pixels ≥ 8 |
|---:|:---|---:|---:|---:|---:|---:|
| 0 | Bridge | 65 | 122 | 6/6 | 217 / 336 | 2431 |
| 1 | Bridge | 65 | 122 | 6/6 | 37 / 336 | 2060 |
| 45 | Bridge | 204 | 330 | 6/6 | 217 / 336 | 3655 |
| 46 | Bridge | 204 | 330 | 6/6 | 217 / 336 | 3912 |
| 47 | Hangar | 1191 | 2532 | 6/6 | 217 / 336 | 98 |
| 108 | Bridge | 576 | 1740 | 6/6 | 0 / 192 | 34 |
| 114 | Bridge | 408 | 1372 | 6/6 | 217 / 336 | 25 |
| 115 | T-62 | 400 | 1200 | 5/7 | 37 / 336 | 2960 |
| 116 | T-62 · damaged | 240 | 580 | 6/6 | 90 / 192 | 1081 |
| 117 | T-64 | 480 | 1440 | 5/6 | 37 / 336 | 1338 |
| 118 | T-64 · damaged | 288 | 696 | 6/6 | 90 / 192 | 908 |
| 119 | T-72 | 480 | 1440 | 5/6 | 37 / 336 | 2261 |
| 120 | T-72 · damaged | 288 | 696 | 6/6 | 90 / 192 | 1743 |
| 121 | T-80 | 480 | 1440 | 6/6 | 37 / 336 | 2194 |
| 122 | T-80 · damaged | 288 | 696 | 6/6 | 90 / 192 | 1544 |
| 123 | F-ST | 560 | 1680 | 5/6 | 37 / 336 | 1217 |
| 124 | F-ST · damaged | 336 | 812 | 6/6 | 90 / 192 | 1654 |
| 125 | M1-A1 | 560 | 1680 | 5/7 | 37 / 336 | 1124 |
| 126 | M1-A1 · damaged | 336 | 812 | 6/6 | 90 / 192 | 1688 |
| 127 | M60a3 | 480 | 1440 | 5/6 | 37 / 336 | 1684 |
| 128 | M60a3 · damaged | 288 | 696 | 6/6 | 90 / 192 | 1654 |
| 129 | M113 | 400 | 1200 | 4/6 | 217 / 336 | 3246 |
| 130 | M113 · damaged | 240 | 580 | 6/6 | 90 / 192 | 1303 |
| 131 | M2 | 480 | 1440 | 4/6 | 37 / 336 | 2041 |
| 132 | M2 · damaged | 288 | 696 | 6/6 | 90 / 192 | 1520 |
| 133 | BMP-1 | 480 | 1440 | 4/6 | 37 / 336 | 3004 |
| 134 | BMP-1 · damaged | 288 | 696 | 6/6 | 90 / 192 | 1483 |
| 135 | BMP-2 | 480 | 1440 | 4/6 | 37 / 336 | 2518 |
| 136 | BMP-2 · damaged | 288 | 696 | 6/6 | 90 / 192 | 1537 |
| 137 | BTR-70 | 768 | 3072 | 6/6 | 217 / 336 | 1061 |
| 138 | BTR-70 · damaged | 288 | 544 | 6/6 | 90 / 192 | 2315 |
| 139 | ACRV-2 | 560 | 1680 | 4/6 | 37 / 336 | 5446 |
| 140 | ACRV-2 · damaged | 336 | 812 | 6/6 | 90 / 192 | 1710 |
| 141 | BRDM-2 | 384 | 1536 | 6/6 | 217 / 336 | 1320 |
| 142 | BRDM-2 · damaged | 144 | 272 | 6/6 | 90 / 192 | 1084 |
| 143 | BRDM-3 | 384 | 1536 | 6/6 | 217 / 336 | 1336 |
| 144 | BRDM-3 · damaged | 144 | 272 | 6/6 | 90 / 192 | 1084 |
| 145 | COM STAT | 2368 | 1776 | 6/6 | 37 / 336 | 4841 |
| 146 | COM STAT · damaged | 1432 | 1350 | 6/6 | 37 / 336 | 2528 |
| 147 | Building | 3352 | 3168 | 6/6 | 37 / 336 | 30490 |
| 148 | Building · damaged | 1750 | 2547 | 6/6 | 217 / 336 | 19483 |
| 149 | Building | 3352 | 3168 | 6/6 | 37 / 336 | 30293 |
| 150 | Building · damaged | 1750 | 2547 | 6/6 | 217 / 336 | 19304 |
| 151 | Building | 1312 | 984 | 6/6 | 37 / 336 | 6358 |
| 152 | Building · damaged | 1750 | 2547 | 6/6 | 217 / 336 | 19396 |
| 153 | ENEMY HQ | 1368 | 1026 | 6/6 | 217 / 336 | 6473 |
| 154 | ENEMY HQ · damaged | 1650 | 2181 | 6/6 | 37 / 336 | 2394 |
| 155 | Base | 132 | 332 | 6/6 | 37 / 336 | 19079 |
| 156 | Base | 720 | 540 | 6/6 | 217 / 336 | 6393 |
| 157 | Farm | 888 | 666 | 6/6 | 217 / 336 | 2619 |
| 158 | Farm · damaged | 2056 | 1840 | 6/6 | 37 / 336 | 1493 |
| 159 | Truck | 434 | 1661 | 6/6 | 37 / 336 | 7715 |
| 160 | Truck · damaged | 216 | 408 | 6/6 | 90 / 192 | 1667 |
| 161 | SAGGER | 766 | 1605 | 6/6 | 217 / 336 | 3126 |
| 162 | SPIGOT | 767 | 1608 | 6/6 | 37 / 336 | 2116 |
| 163 | HIND · 1 | 68 | 183 | 6/6 | 217 / 336 | 2160 |
| 164 | HIND · 2 | 68 | 183 | 6/6 | 217 / 336 | 2274 |
