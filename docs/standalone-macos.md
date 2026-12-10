# Install Abrams on macOS

The ARM64 `.app` bundles Godot and its Python/Pillow bridge runtime. Players
need no separately installed interpreter or engine. It targets macOS 14 or newer;
other OS versions and Intel Macs have not been validated. Windows and Linux use the separate [portable setup](standalone-portable.md). Modern and Tactical graphics are included as experimental modes; retain the preceding alpha for rollback.

## Install and play

**PC files are required. The Genesis ROM is optional. Neither is bundled.**

1. Download the macOS ZIP from [GitHub Releases](https://github.com/NellInc/Abrams/releases),
   extract it and move `M1 Abrams Battle Tank Fan Remaster.app` to Applications. Keep your previous app until
   you have tested the new one.
2. Open `M1 Abrams Battle Tank Fan Remaster.app`. Click **Choose PC folder…** and select your extracted PC
   game folder containing `ABRAMS.COM`, `SIM.EXE` and the remaining data files.
3. Optionally click **Add Genesis ROM…** and select the supported raw ROM.
   You can add it later through the same launcher.
4. Once the launcher reports **Ready to play**, click **Play Abrams**.

From Alpha 6 the launcher and its About panel scale with your display, to
about 85% of the usable height (between 1x and 2x of the 760x610-point layout).
The About panel grows to show its whole credits text without a scrollbar. On
this Mac's 1728x1117-point display the launcher opens at 1064x886 points.

You do not need to install Godot, Python or Pillow. The importer leaves your
source files unchanged. Genesis alone cannot run the game.

| Available content | Presentation |
| --- | --- |
| PC only | EGA, EGA Upscaled, Genesis Upscaled (with PC graphics for Genesis-only cockpit, effect, newspaper, and hill surfaces), Modern and Tactical when included, source-verified high-resolution frontend artwork, crew portraits, animated ending smoke, high-resolution lettering/world rendering, generated speech, synthesized gameplay sounds, and the independent soundtrack. |
| PC and Genesis | The import derives the Genesis palette, effects, ending newspapers and destroyed-tank plates from your verified ROM into the profile (the ROM is not copied) and enables the Genesis-based remastered artwork. The authored map FRAME surround and motor-pool arming clipboard require only the verified PC sources. App builds made after 15 October 2026 exclude Genesis graphics mode (which needs captured Genesis screens) and the legacy Genesis-sampled frontend music (`local-audio/frontend-music-v1/`, whose Genesis percussion samples lack established redistribution rights), while shipping the independent soundtrack (`local-audio/suno-score-v1/`); Alpha 5 (15 October 2026) is the first release built this way, and Alpha 4 predates it. |

Use **Cmd+S** to save (press again within four seconds to overwrite an occupied slot 1), **Cmd+L** to load, **Cmd+Shift+L** to undo a load and
**Cmd+G** to cycle the available graphics modes. The **Session** menu contains all
five slots and normal/8x fast forward; **Audio** controls the mix.
Choose **Graphics → Tactical** for the Calibration Range-inspired 3D scene, or
**Modern** for its original refined low-poly palette. Choose **Graphics → HUD Style → Tactical** for the modern olive interface, or **Restored** for the original cockpit treatment. HUD Style is independent of graphics mode.
On verified Gunner, Commander, Cupola, Driver and Systems Status frames, Tactical HUD uses a reflowed 16:9 layout (an enlarged optic or view, with live instruments and panels rearranged). Any frame or overlay that cannot be verified keeps the complete original 4:3 framing. Tactical HUD applies in Genesis Upscaled, Modern and Tactical only; EGA, EGA Upscaled and Genesis frames are never restyled. See [graphics modes](graphics-modes.md) for the per-station details. Both 3D graphics profiles keep the source camera and gameplay unchanged.

### If installation stops

* **PC import rejected:** select the complete extracted game folder, rather than
  a ZIP or a folder containing only the executables. The importer checks all 68
  files against the supported edition in `tools/package/game-inputs.json`.
  Changed files, conflicting filename spellings and other editions are rejected.
* **Genesis import rejected:** use the supported raw ROM, rather than a ZIP.
  Its SHA-256 is `ff83dc53b33252d42ac624e11a2ce717428b75f48f2e56a20b3d38f78e6ca4ea`.
  You can continue with PC-only play. The importer stores a revision receipt,
  without copying the ROM into the profile.
* **macOS blocks the app:** Alpha 10 is Developer ID signed and notarized by Apple, with its ticket stapled, so Gatekeeper should open it normally. If a warning appears, compare the download with the release `SHA256SUMS.txt` and report the message; do not disable system security. See [the notarization workflow](macos-notarization.md).
* **Startup error:** keep the displayed message and the profile's `logs/` folder.
  Do not delete the profile or alter integrity receipts to work around an error.
* **Imported game files changed:** choosing the PC folder again will not repair
  them. Restore the profile from a backup, or use a fresh data home
  (`ABRAMS_DATA_HOME` or `--data-home`); the changed profile is kept for diagnosis.

The application excludes the original PC game files, reconstructed PC content
archive and Genesis ROM. Original and third-party rights remain intact; see [the notice](../NOTICE.md).
 Releases are public on [GitHub](https://github.com/NellInc/Abrams/releases).
The launcher includes **About** and **GitHub** buttons, licence information and
the dedication to David “Ming” Kenny.

## Profiles, upgrades and rollback

Mutable files are outside the app, in
`~/Library/Application Support/Abrams/`:

* `content/` contains the verified PC import and optional Genesis revision receipt.
* `versions/<build-id>/` contains a verified runnable copy of that app's payload.
* `saves/` holds campaign disk changes, five save-state slots and load recovery.
* `logs/` holds startup/bridge diagnostics, explicitly requested captures and `game.log`, the game's complete console output per session (appended by the launcher from the output it already drains; a symlinked `logs/` or `game.log` is refused).

An upgrade stages a new version without replacing older versions, imported
content or saves. Older apps remain usable for rollback with the same data home,
subject to the tracing core's existing save-state compatibility checks. Back up
profiles before upgrades. No automatic cleanup, profile migration or save repair
runs. Changed payload/content is refused and preserved for diagnosis. The app
bundle itself is never used for saves, caches or Godot imports.

For an independent profile, set `ABRAMS_DATA_HOME` to an absolute directory, or
run `"M1 Abrams Battle Tank Fan Remaster.app/Contents/MacOS/Abrams" --data-home /absolute/profile/path`
(or `--data-home=/absolute/profile/path`). An import that takes longer than five
minutes (a stalled network or cloud folder) is stopped and reported; the launcher
then rechecks what is installed.
The path must be absolute and outside the application (miscased paths into the app
are refused too), and every setup request inherits it.
Do not run two game instances against one profile. Close the game window before
quitting the launcher, so the original simulation can close its campaign disk.
Godot audio preferences retain the existing separate `user://` location.

## Build locally

Use the existing pinned trace core, reviewed assets and supported original inputs
in the checkout. The originals are validated during assembly, then excluded.
Create an isolated build environment with PyInstaller 6.22.3 and Pillow 12.0.0.
No dependency installer runs in the app or builder.

```sh
python3 tools/standalone/build.py \
  --python /absolute/build-venv/bin/python \
  --godot /absolute/Godot.app/Contents/MacOS/Godot \
  --output "/absolute/new/M1 Abrams Battle Tank Fan Remaster.app"
python3 tools/standalone/build.py --verify "/absolute/new/M1 Abrams Battle Tank Fan Remaster.app"
```

Outputs must be new paths. The builder copies and thins Godot to ARM64, freezes
the bridge runtime, compiles the AppKit importer, records every payload hash,
checks original-file fingerprints and non-system Mach-O dependencies, and seals
the app with an ad-hoc signature for local validation. Release builds are then signed with Developer ID using the [signing helper](macos-notarization.md). Third-party notices accompany the bundle.
This Modern build updates the trace core. Earlier snapshot saves remain on disk but require their matching older app; original campaign saves are separate. Keep the preceding alpha for those snapshots.

Changes to frozen-runtime inputs require a fresh `--cache` directory. Compiler
bit-reproducibility is separate work.

## App icon

Observed on macOS 27.2.1 (8 December 2026): the installed alpha's icon
(`/Applications/M1 Abrams Battle Tank Fan Remaster.app`, and its
`AbramsRenderer.app` helper) is shown shrunk onto a grey plate. Its `Abrams.icns`
is byte-identical to the earlier recipe, which downscaled the full
`branding/abrams-icon.png` with `sips`. macOS draws that plate behind any icon
whose alpha does not match the system icon outline. Throwaway bundles showed that
art fitted inside the outline, a full-bleed square, and analytic superellipse
masks all get the plate.

The builder now makes `Abrams.icns` with `tools/app_icon.py`, run under the
`--python` build environment for Pillow, for both the app and the renderer
helper. The script crops the approved art to its opaque area and scales it so its
shorter side is 838 px on a 1024 canvas. It then multiplies the alpha by
`tools/app_icon_outline.png`, the system outline that macOS 27.2.1 drew as the
plate, so the alpha equals the outline exactly. Covers from 834 to 846 px were
all presented without the plate. Below 834, the art's own corners leave gaps.
The icon cache key covers the source art, the script and the outline, so an older
cache never reuses the plated icon. `python3 tools/app_icon.py check <app or
icns>` reports how macOS presents a bundle without launching it (needs pyobjc;
it exits 3 when pyobjc is missing). `python3 tools/app_icon.py outline <png>`
recaptures the outline on a newer macOS. Before and after images are kept locally
under `artifacts/nuts-20261208/icon/final/`.

[Inference] On macOS before 26, the same image reads as an icon on Apple's
standard 824-in-1024 grid. No app has been rebuilt with it yet.

Working if: `python3 tools/app_icon.py check "<new app>"` prints "without a
plate" for both the app and `Contents/Helpers/AbramsRenderer.app`.

## Verification boundaries

Importer contracts use tiny synthetic fixtures in source-only CI. Native checks
must additionally exercise real supported imports, a sanitized environment with
no package-manager Python/Godot, PC-only and Genesis-enabled playback, actual
window focus/fullscreen/menu transitions, and the Modern two-hour paced production soak.
A build or a short smoke alone does not satisfy those native gates. The bounded
soak cycles the four original stations, all available graphics modes, quick saves/restores
and fast forward; it makes no mission-victory or human-listening claim.

See [build status](playability-status.md) for the current runtime checks and
remaining performance, mission and platform testing.
