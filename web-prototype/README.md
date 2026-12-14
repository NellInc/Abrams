# Abrams Web remaster

This is the desktop Godot Play viewer running in a browser with the pinned,
patched DOSBox Pure core. The original PC game remains the gameplay authority.
The visitor must choose the supported 68-file PC game folder before Play starts.
A supported Genesis ROM is optional. It is an ownership check that unlocks the
Genesis remaster artwork and frontend score, which the site hosts, and the
browser decodes the Genesis effect graphics from it. The browser verifies both
inputs locally. Original PC files and the ROM are absent from the site bundle
and are never sent to the server.

The site never serves decodes of original data. `derived_art.mjs` decodes the
station plates, portrait pixels, clipboard/motor-pool indices and Modern's
SHAPE.TBL registry (`source-shapes.json`) from the visitor's verified PC files,
and the effects from a verified ROM, and copies
them to the same paths the desktop build reads. Asset parts hold only the exact
reviewed paths and bytes in `tools/package/web-publication.json`; after
reviewing a changed authored file, re-pin it with
`python3 web-prototype/build_remaster_assets.py --update-publication`. Genesis
screen-capture donors cannot be derived in the browser, so Genesis-native mode
and the capture-based Genesis restorations fall back to original PC pixels on
the Web. PC-only sessions download only the `common` parts; `genesis` parts
load after the ROM verifies.

The Web edition is packaged under `website/dist/play/` and linked from the
project site. GitHub Pages deployment status must be confirmed from served
bytes; see `docs/release-rights.md` for the publication boundary.

## Build and verify

The pinned DOSBox Pure source and native trace receipt must already exist under
ignored `.runtime/`, with Emscripten 6.0.10, Pyodide 0.29.5, Pillow and the
Godot 4.7.2 Web export templates installed there. The builder rejects source
hash drift. The Godot export stages only presentation resources and launches
`pc_bridge_viewer.gd` as a Web `MainLoop`; the development range is never the
Web entry point.

The pinned Web compiler writes its own scratch files outside the shared
generated directory. Run the output preflight and compiler together as
shown below. Stop on a refusal and inspect the paths before retrying.

```sh
source .runtime/emsdk/emsdk_env.sh
python3 tools/source_guard.py --output-files .runtime/web-core/build.log \
  .runtime/web-core/core.js .runtime/web-core/core.wasm && \
python3 web-prototype/build_core.py   # --source <tree>: the receipt's `make -C` tree when it is not .runtime/dosbox-pure-source
python3 web-prototype/build_observer.py
python3 web-prototype/build_remaster.py
python3 web-prototype/build_web_source.py
node web-prototype/test_core.mjs
node web-prototype/test_mission.mjs
npm --prefix web-prototype test
node web-prototype/test_bridge.mjs
python3 web-prototype/package_site.py
python3 website/verify.py
python3 web-prototype/serve.py
```

Open `http://127.0.0.1:4174/remaster.html` for the build output, or serve
`website/dist` and open `/play/remaster.html` to check the actual site bundle.
The Godot export and authored asset archives are prepared in unique private staging. Export status, parse/script diagnostics, six required runtime outputs, audio-patch anchors, asset inventory and archive hashes must pass before replacement. A cooperative generated-output lock prevents the combined builder, assets-only builder and site packager from reading or writing a partial replacement. Concurrent target changes are refused. Handled installation failures restore the prior managed files; if restoration fails, an explicit recovery path retains the journal and old files. Other generated core/Pyodide files are preserved. This is handled-failure recovery, not a claim of multi-file atomic visibility or power-loss durability.

The presentation builder captures `project.godot`, `export_presets.cfg` and files under `scripts`, `assets`, `data` and `scenes`. Selected links are rejected; `.DS_Store`, `__pycache__` and `*.pyc` remain excluded. Raw staged bytes and inventory must match that capture before Web-specific entry-point changes. The root source is checked before export, after export and again after authored-asset staging using the original private source receipt. Edited, added or removed inputs refuse the candidate and leave the prior normal build intact. These are sampled consistency checks, not an atomic filesystem snapshot or an editor lock.

The private `.generated/godot/abrams-export.json` binds the builder, selected
source bytes and six runtime outputs. It stays outside the site bundle.
After editing a presentation input, run `python3 web-prototype/build_remaster.py`
before packaging. Rebuilding only the observer cannot refresh a stale Godot
pack. After editing observer inputs (including top-level Python files under
`tools/`), also run `python3 web-prototype/build_observer.py`. The packager
compares the staged observer with current sources and checks the accepted
site again before replacement. Unknown entries, including empty directories
and pipes, prevent replacement.

Working if: mixed or stale presentation candidates cannot reach normal replacement, ignored cache activity remains harmless, and export failure preserves the previously playable outputs.

The build emits no original game data and no decodes of it. The site bundle
includes corresponding source for its modified GPL Web core and has a manifest
of exact file hashes. Every file stays below Git's 100 MB object limit, and
asset parts stay near 48 MB so the browser holds a bounded archive in memory.
Parts group by asset family with fixed ZIP metadata, so an unchanged family
rebuilds to identical bytes. Text members are deflated. The service worker
serves each file at the bytes `BUNDLE.json` names and keeps verified files by
SHA-256, so a deploy re-downloads only what changed. The packager refuses a
`python-source.zip` whose observer differs from the working tree. Its
`THIRD_PARTY.txt` links the version-matched Godot, Pyodide, CPython, Pillow and
font notices.

## Browser architecture

`bridge_worker.mjs` keeps the original DOS game, source observer and checkpoints
in a worker. It executes 238 hidden boot frames without Python observation,
then observes the final three frames before presenting the first image. The
source callback and Python observer verify frontend text, RAM, video, audio
metadata, drawing ownership and SIM overlays before Godot receives a packet.
A normal mission frame can emit more than 16 MiB of source trace, so the Web
bound is 64 MiB per frame; overflow still stops the game. The Web bridge
retains the desktop viewer's graphics, sound and menu code. Its HTML controls
provide browser-accessible graphics mode, Restored or Tactical HUD style, slot,
speed and help actions. Tactical graphics adds the Calibration Range-inspired
olive and overcast treatment, clustered hedgerows and rooted trees without changing Modern, original geometry or
source visibility. Graphics and HUD Style can be selected independently.
Tactical provides source-paired widescreen layouts for Gunner, Commander, Cupola, Driver and Systems Status, including PC-only imports. The original plate and every live instrument cell must verify; any unsupported overlay returns to the complete source layout. The browser canvas follows the chosen layout rather than filling the whole window.

Checkpoint slots 1 to 5 and the before-last-load recovery slot are stored in
origin-local IndexedDB. Reloading the page requires choosing the original PC
folder again. A checkpoint is accepted only with its exact WebAssembly build
identity; a row another version wrote stops being offered. If the recovery
capture of the live game fails, a load still proceeds and says the recovery slot
was not updated. One tab at a time owns checkpoints (Web Locks); another tab
plays without saving or loading. A static host without isolation headers is supported by the local
`remaster.service.worker.js`; the page waits for an isolated reload before it
enables the game picker. No original files are cached by that worker.

## Verified locally

* The WebAssembly mission fixture reaches original scenario 6, gunner station,
  with the expected position and ammunition. Fresh-core restore and continued
  RAM parity pass. The source draw packet replays through the desktop observer.
* Chromium loaded the visitor PC folder, presented the actual Godot Play
  joystick prompt and intro, entered the original mission and rendered the
  gunner cockpit and battlefield. EGA, Upscaled, Genesis, Modern and Tactical modes were
  selected in mission; Genesis required the matching optional ROM.
* Browser save, page reload, reselect-originals and load succeeded through
  IndexedDB. A source trace overflow discovered during mission Play was fixed,
  then the previously failing frame and 300 further original frames passed.
* The packaged `/play/` page booted on a static local server without COOP or
  COEP response headers after its service worker established isolation.

These checks establish working browser gameplay, not exhaustive 1:1 acceptance
for all eight campaigns, every audio path, every browser or human listening.
This local test does not establish a live deployment. `index.html` in this
folder is the older EGA diagnostic;
`remaster.html` is the Godot Web edition.

## Browser reliability pass, 14 October 2026

The web shell provides visible original-file selection, prerequisite checks, staged progress, bounded startup failure and a clean Reload page route after engine initialization. Game keyboard returns focus explicitly; browser-native fullscreen keeps controls accessible. Checkpoints expose programme/date and busy state. EGA Upscaled and Genesis Upscaled remain separate choices.

Restore prepares the new core, observer and presentation before durable undo and active-session commit. Pre-commit failures retain the current session. A post-commit transport failure stops the inconsistent bridge rather than reporting a recoverable failed load. When IndexedDB is unavailable, gameplay remains available with an explicit persistent warning and disabled browser checkpoint controls; no volatile save is advertised as durable.

`npm --prefix web-prototype test` runs dependency-free Node regressions and Python local-bundle rollback checks. Exact original ZIP and full authored-part integration require the existing ignored developer inputs; absent inputs are explicitly reported as skipped. `test_bridge.mjs` uses an explicit Node test-only transaction adapter; actual IndexedDB persistence is a real-browser check.

The site packager stages a complete replacement first, rechecks the accepted bundle hashes before swapping, and restores the previous bundle on rename failure. This pass remains local; publication requires a shipping instruction.

Working if: the real entry point boots through normal original frames, failed startup/restore remains recoverable, durable slot metadata survives page reload, all art modes retain their identity, and the installed BUNDLE hashes match the candidate.

## Full-experience controls

The optional More controls disclosure exposes the browser's 13-channel mixer (five core groups plus eight combat and cockpit channels), shared default reset, MSAA and anisotropic filtering. Saved graphics mode, HUD, quality and gains are independent. A missing optional import falls back without forgetting the saved graphics choice. The Tactical offline guide wraps at narrow widths, searches displayed text by all query words, reports result counts and handles Escape without sending it to the original game. Restored styling is preserved.

**Save & load** groups each slot with its action, including **Undo last load**
and **Restore overwritten** where available. The slot dates stay out of the
collapsed toolbar. Escape closes either panel and returns the keyboard to
the game. An accepted save or load does the same; a refused request leaves
the panel available for correction.

Working if: populated slots and undo leave the whole picture visible during
play, both HUD styles keep their aspect ratio, and closing either panel
returns focus without passing Escape to the original game.

A running bridge error exposes clean reload and retains its actual cause through engine exit. The packager checks authored-part identities and core build hash, rejects inputs changed during copying and retains the accepted bundle on failure. This programme remains local only.
