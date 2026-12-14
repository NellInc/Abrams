# Original PC to Godot bridge research

The original PC executable is the intended gameplay authority. Godot consumes
read-only snapshots and supplies presentation. Ordinary Play opens a tank-cover
main menu with Scenario, Campaign, M1-Info, Settings, Extras and Quit. Extras
holds Compare Artwork and the Mission Guide, in an isolated viewport.
The original guest remains frozen while the cover or an Extras screen is open.

Scenario, Campaign and M1-Info send a bounded sequence of normal original keys,
verifying source-paired menu text before selecting a destination. Campaign stops
at the original dropdown before any name entry or campaign-save decision; M1-Info
stops at the original CREW, AMMO and ARMAMENT dropdown, where the original owns
every information page. A route
that cannot be verified stops and offers the original game directly. Cancelling
an original submenu back to its stable root restores the cover. Capture and
diagnostic entry points retain their direct original-game routes.

Settings uses the existing graphics and audio controller. A slider drag applies
its gain live and saves the mix once on release; clicks and keys save at once.
The artwork comparison offers its original/remaster toggle only where the
original Genesis captures exist; the Web edition, which publishes none, shows the
remasters alone. Quit drains both presentation audio paths and closes the
original host. Working if: guest frames
and checkpoints remain blocked in Extras, held menu keys do not reach gameplay,
and Scenario/Campaign keep their original setup and save behaviour. M1-Info:
`test_pc_frontdoor_live.gd` (1 November 2026) opens the original dropdown, the
crew page and returns to the cover; 85 checks, 0 errors.

## What runs locally

`PC Bridge.command` now cold-boots the original game in the pinned source-built
tracing core. `--boot` also selects this explicitly. START owns menus, BRIEF owns
briefings, SIM owns the motor pool and battle, and END owns debriefing. All input
still goes to the original. Mission quit, debrief, return to menus and reentry
have been exercised without restarting the helper.

The native view places the original framebuffer beside scanout-paired Godot
solid geometry, EGA materials, live vehicles and bitmap effects under the
original cockpit/HUD. The original framebuffer remains the fallback for menus
and briefings. Default `Play.command` adds the supported Genesis-derived artwork
and original-style outline typefaces described in `graphics-coverage.md`.
The joystick prompt, menu selections, entered names, mission titles and summary
text now receive the same refined lettering. The moving menu backdrop and
unverified areas retain original pixels. Add `--wire` for the wireframe
diagnostic. See [UI research](pc-ui-research.md),
[scanout research](pc-render-sync-research.md) and
[surface research](pc-surfaces-research.md) for presentation evidence and limits.

Default audio maps verified original sound requests to authored samples and
generated firing/smoke calls. `--no-audio` explicitly disables this presentation. Original F5 and pause control the sound gate;
[PC audio research](pc-audio-research.md) records coverage and remaining sounds.

Arrows, numeric keypad, alphabetic keys, digits, F1 through F12, Enter, Escape,
Space, Backspace and Shift/Ctrl/Alt retain their original key identities. Tab is
reserved for the remaster's 8x fast-forward toggle in Play, together with the
Cmd (macOS) or Ctrl+Alt S/L/G checkpoint chords (`pc_play_menu.gd`
`game_keys()`; see [play controls](play-controls.md)). Only non-Play diagnostic
runs (`PC Bridge.command` without `--play`, or with `--compare`), which create no
Play menu, forward Tab to the original. In particular,
top-row 5 is distinct from keypad 5, so name entry does not become tank braking.
Use keypad 5 to stop/brake, C for control mode, Space to fire, F1 through F4 for
stations, Q for the original mission-quit dialog and Enter to select. Original
up/right and keypad 8/6 produced identical decoded states and framebuffers in a
bounded driver probe. This is not a complete keyboard-layout test.
Shift+3 reaches the original system-speed command. A 530-frame baseline/trace
comparison cycles its original speed index through 0, 1 and 2. The original
also selects AX when its scancode-3 poll sees that chord; this behavior is retained.
At most 16 held keys are sent per frame (the helper's limit), modifiers and arrows first.
A save captures the observer attachment a resumed worker will choose from the
same RAM, so a save on the frame that enters or leaves SIM loads like any other.
A frame step must answer within 30 seconds; a save or load (capture or restore
plus a disk write, measured at 3 to 8 seconds) within 120 seconds, before Play
reports the helper as stopped. The browser build allows 300 seconds.

Closing the window asks only its own helper to exit and waits for its exit. It
does not signal the separately running DOSBox-X app. If the helper has not exited
5 seconds after a failure (30 seconds otherwise), the window closes anyway without
signalling it; a helper that recovers finishes its own shutdown on end-of-input.
The authored range remains separate and is never instantiated by this bridge. The native Play window and
supported high-resolution layers are live. Sustained pacing and remaining
presentation families remain open; see [pacing measurements](pc-pacing-research.md).

`--trace` retains the original mission-snapshot probe. `--reference` explicitly
selects the historical nightly/static-wire backend. These are diagnostics.
Their RAM-only snapshots must not be used to establish end-to-end disk-dependent
mission or campaign fidelity; see the filesystem finding below.

Working if: menus, battle and debriefing remain original executable states,
Godot geometry is discarded on program changes, a second SIM entry receives a
fresh rendering epoch, and no authored simulation participates.

## Program lifecycle and protocol 4

`tools/pc_session.py` reads the pinned core's DOS SDA current PSP at physical
`0xb30`, validates its allocated MCB and PSP signature, and reads the MCB program
name. The source basis is `dos_inc.h` (`DOS_SDA_SEG=0xb2`, current PSP offset
`0x10`) and `dos_execute.cpp` (`DOS_UpdatePSPName`). An executable byte search
alone is insufficient: freed SIM code can remain in conventional RAM.

Only active SIM with the correct executable anchors and load address can attach
the geometry/audio drawing observer. Leaving SIM detaches that collector; reentry
creates a new one and increments `render_epoch`. Outside SIM, a separate text-only
observer is armed before original EXEC/unpacking, so it can see the first joystick
prompt. Its START/BRIEF/END profiles require an active PSP, original wrapper and
driver anchors, known original caller, loaded font and matching presented glyphs.
Program changes reset its derived candidates at the next verified text entry;
frame-paired program identity prevents stale labels from being used meanwhile.
Detach passes a null callback, clearing both instruction and VGA observation.

The trace-core manifest requires `frontend_text_schema: 1`. Rebuild an older local
core with `python3 -m tools.build_pc_trace_core`. Snapshot restoration clears prior
text history: already-drawn labels stay original until observed again. The normal
launcher cold-boots with observation enabled. Source cursor pixels are independently
verified and composited above refined menu letters. See `pc-text-research.md`.

Bounded actual-launcher diagnostics:

```sh
./Play.command --capture --capture-menu joystick --output artifacts/menu-joystick
./Play.command --capture --capture-menu scenario --output artifacts/menu-scenario
./Play.command --capture --capture-menu name --output artifacts/menu-name
```

Relative `--output` and `--saves` paths resolve against the repository root.
`main` is also supported. These routes send ordinary original keys and exit their
own helper after capture. `--original-text` disables all refined lettering.

Protocol 4 adds `program`, nullable `state`, `render_epoch` and startup identity.
Program/state are read from the same `last_video_ram` boundary as the submitted
framebuffer. No supported draw or initialized SIM state means full original
framebuffer fallback. Loaded SHAPE.TBL bytes must match the source before a SIM
state can be reported; a mismatch during an observed draw is an error. Resource
identity (SHAPE.TBL, EFFECTS.BMP, plate and strut bytes) and native-contract
violations stay fatal. Decoder gaps are not (since 2 November 2026): an unknown
drawn object, a composition, primitive or vertex disagreement, a polygon or
round form outside the decoder's limits, and a pass whose camera the reader
declines are recorded as `unsupported` (or the pass is skipped). The frame then
shows its original pixels instead of ending Play. Unmatched text entries and
returns, and a reload completion outside the loading state, are dropped and
counted. Original
modal writes remain protected by the scanline UI mask, including the fully
opaque 64,000-pixel Q dialog.

`--slim-samples` (trace backend only) is set by desktop Play
(`pc_bridge_viewer.gd`: Play and not `--capture`). Captures and diagnostics keep
the default, complete packet. A slim sample omits `state.world`, and reduces
`draw_pass.world` to `window_origin`, `presentation_effects` and the `dynamic`
actors whose pointers appear in `draw_pass.objects` with `dynamic_instance`
true (`tools/pc_session.py` `slim_sample()`). Only the wire copy is slimmed:
the checkpoint `resume.json` keeps the complete packet. The Web edition always
sends slim samples (`web-prototype/browser_observer.py`).

Working if: a Play or Web sample carries no `state.world`, and every
`draw_pass.world.dynamic` pointer appears in `draw_pass.objects` with
`dynamic_instance` true.

The original root menu's EXIT returns the emulated PC to a DOS prompt. A trace
sample then carries `original_exited: true` when no program owns the active PSP
and the paired display has left the game's 320x200 mode (the prompt is 640x350
text). The first sample after EXIT is still 320x200 and carries no flag. The host
keeps executing and sending the DOS framebuffer; the flag is informational.
Ordinary Play keeps the last game frame and closes normally after 60 consecutive
flagged source frames, so the campaign disk flushes as on Quit. Captures and the
comparison view keep showing DOS. A real cold-boot host run (31 October 2026)
flagged only the post-EXIT 640x350 samples, never the root menu. The Web sources
flag it the same way (`browser_observer.py`), and `bridge_worker.mjs` resends the
last game frame; the current packaged Web bundle under `website/dist/play/`
carries this support (see `WORK_LEDGER.md`, 31 October).

Working if: no game frame carries the flag, and Play closes only after a
sustained original exit.

### Observer events changed in the 15 October 2026 core

The following source changed on 15 October 2026 in `tools/pc_core/` and
`tools/build_pc_trace_core.py`. The core rebuilt and installed that day carries
all of it: `trace_sha256`
`37bff08762031c40fe5843e2be8dc98e6d5d777497284797590f7e6ec4fdc55e`,
`trace_header_sha256` `ae4ab78203c2bb9b…`, `observer_checkpoint_header_sha256`
`57b419c7dc3c964a…`, save format 9, text/message/strut event schemas 3/2/2. It
replaces `b859afb1…`, which is retained under
`.runtime/pc-core/previous/b859afb1…/` (see WORK_LEDGER, 15 October 2026):

* SIM events 26 (text entry), 28 (message assignment) and 29 (strut draw) carry
  AWB1 RAM window bundles (`tools/pc_trace_windows.py`) instead of a full
  640 KiB snapshot: the 64 KiB DS window and the stack always, plus the loaded
  font glyphs for 26 and the strut descriptor and planes for 29. Measured live,
  the bundles are 10.1% of the full-snapshot bytes. Frontend event 26 keeps the
  full 640 KiB, because frontend program identity reads outside DS. The host
  expands each bundle to a zero-filled 640 KiB image, so a reader that strays
  outside the sent windows fails closed and the original pixels show through.

* Event 12 (VideoPresent) is delivered at the `retro_run` frame fence, before
  the emulation thread is woken. Before this change it ran beside `video_cb`,
  after the worker had been woken.
* In frontend text mode (START/BRIEF/END) the core emits no 19, 24 or 31 masks,
  only 10/11/12 plus 26/27/49-55. SIM event 31 is
  empty (length 0) when no driver pixel was rasterised that frame; hosts already
  treat an empty mask as all-zero.
* Event 57: the original `0b4d:340b` background routine was called by a
  non-world caller, for example the destroyed-GPS black panel at `0000:0c75`.
  It carries no payload. The host (`tools/pc_render_trace.py`) leaves completed
  passes, drawing pages and world backgrounds untouched. Events 15/16 are sent
  only while world drawing is active.
* Strut-table bitmap draws are armed only on display pages 0 and 8192. Off-page
  draws used to reach `StrutDraws.finish` and raise `invalid completed strut
  pixels`. They now emit no 29/30, keep ordinary bitmap ownership, and are not
  counted in `source_draws` or `unsupported_layout`.
* Observer checkpoint capture refuses a state that load would reject, and a
  checkpoint load clears the driver-seen flag.

[Inference] Changing these event contracts changed `trace_header_sha256`, so
trace-half evidence captured with `b859afb1…` must be recaptured. Nell waived
save-state compatibility for this rebuild ("No need for compatibility, it's not
proliferated yet.", relayed by the lead on 15 October 2026), so slots saved with
the previous core are not migrated.

Working if: the manifest pins `37bff087…` with schemas 3/2/2; every live SIM
26/28/29 packet equals the bundle cut from full guest RAM at that instant, and a
collector fed bundles presents exactly what one fed full snapshots presents; a
START frame carries no 19/24/31 payloads; and a destroyed-GPS frame keeps its
completed world pass (not yet observed on this core).

## Filesystem finding and comparison boundary

The old mission snapshot contains SIM for scenario resource 6, but the unchanged
content ZIP contains a SHELL file starting with 1. The source boot's disk overlay
contains SHELL starting with 6. Restoring only RAM into an empty overlay caused
END to summarize Mass Destruction and omit the expected Wilson debrief. Repeating
the same quit inputs with the source snapshot's disk overlay restored the Wilson
debrief (`artifacts/pc-quit-overlay-probe-01`). A snapshot's disk state is part of
its fidelity contract. No original game rule was patched to compensate.

The default cold-boot path keeps the game's own disk writes in the same overlay
through START, BRIEF, SIM and END. Full saved-session packaging must pair RAM and
filesystem snapshots before it is offered as a remaster feature. Historical
within-mission control receipts remain bounded to their documented scope.

Independent cold boots are not byte-identical starting states: the first
comparison differed in all 6,664 RAM records and 85 video records, although all
sampled SIM states matched. The pinned core reads host time in `cmos.cpp`.
No particular byte difference was masked or excused. The definitive comparison
instead restores one neutral START snapshot before user input, with no disk
overlay files, then executes the original menu/mission path on both cores.
This establishes observer non-interference from that shared boundary; it does
not establish historical-machine timing or power-on determinism.

## Local dependency and file custody

* Historical reference core: DOSBox Pure, downloaded from the official [libretro buildbot](https://buildbot.libretro.com/nightly/apple/osx/arm64/latest/dosbox_pure_libretro.dylib.zip).
  The tested ARM64 dylib SHA-256 is
  `f21c70074c8432a634d82e9daa187a9424c629d9d503270a7a663d0751ebc3d8`.
  The host refuses other binaries. The nightly URL can change; it is not a
  reproducible version identifier. Dependency redistribution/build licensing is
  still a release task. [DOSBox Pure source](https://github.com/schellingb/dosbox-pure).
* Local library: `.runtime/pc-core/dosbox_pure_libretro.dylib`.
* Content: `.runtime/pc-core/abrams-ref.zip`, 68 unchanged GAME files plus an
  authored `dosbox.conf`. Its current SHA-256 is
  `c1821239d91a23883a44c4484ca13091479bf0c75347f01b8cb7b3a089565d05`.
* The conf selects EGA, normal 386 core, 16 MB, fixed 3000 cycles, and launches
  `ABRAMS.COM EGA`. These are probe settings, not a calibrated historical PC.
* Game writes go to a separate DOSBox Pure save overlay, never the source GAME
  directory. The bridge does not record mixed audio.
* Startup state: `reference/pc-live/mission-entry/reference.state`, captured after
  the original briefing and motor pool. Its hash is
  `4b579ff364ce73caaef98166f8d1cdfe15a9fca9b5342d34cec7b73bcb2c4700`.
  It and all memory/framebuffer dumps remain ignored local proprietary material.

The input path to that state was NO joystick, original credits, Scenario,
The Mossel Defense, day, novice, Begin, briefing and the motor pool's existing
10 HEAT / 6 SABOT / 18 AX / governor-off loadout. START wrote `SHELL` first byte
6 to the overlay; SIM loaded `snario6`. This verifies that single correspondence,
not every scenario title/index or campaign transition.

## Snapshot and input contract

`tools/pc_reference_core.py` hosts the libretro ABI. Ordinary memory-size/data
calls are unavailable in this core, so it consumes the core's memory descriptors.
The descriptors reorder DOS OS and game RAM; the host verifies contiguous
pointers and reconstructs physical conventional RAM in the correct order.

The emulation thread is running when `retro_run` returns. For this fingerprinted
core, `retro_get_system_av_info` finishes the outstanding VGA frame and leaves
the worker paused. Every RAM read is fenced. The bridge snapshots RAM immediately
before the final `retro_run` in a requested batch, pairing it with that call's
already-completed framebuffer. The core's frame-stepping throttle mode disables
its frontend-rate frame skipping. These details come from inspection of
[the core's threading implementation](https://github.com/schellingb/dosbox-pure/blob/main/dosbox_pure_libretro.cpp).

This is a VGA boundary, not proof of an atomic game-logic tick. Original drawing
can lag updates to simulation variables. The bridge preserves this distinction.
The older research `dump()` files deliberately record *current* RAM, one VGA
frame ahead of their screenshot. Their receipts say so. The live protocol uses
the paired `last_video_ram` instead.

The native framebuffer cache is not restored by the tested state load. One
explicit neutral priming frame is advanced after restore, then the first paired
sample is taken. The live host therefore reports two startup frames after its
restore; the replay test primes once before collecting its first sample.

Keyboard callbacks and keyboard polling must both reflect held keys. The first
probe incorrectly returned zero for every polled key; that was repaired and a
120-poll hold regression test was added. Neutral-key snapshots are the current
restore contract. A `receipt.json` beside the state is required; a state without
one is refused (`tools/pc_reference_core.py`). Restoring a recorded held-key
snapshot is rejected.

A `--state` (snapshot) run pairs the RAM image with a fresh temporary overlay,
`.snapshot-overlay-*`, created inside the locked saves directory and removed on
exit. A snapshot pins RAM, not disk, so it never inherits disk writes from
earlier runs. Checkpoint slots still persist in `saves/states`.

Working if: two consecutive `--trace` runs start from identical disk state,
whatever earlier runs wrote.

`tools/pc_bridge_host.py` accepts five operations over inherited stdin/stdout
pipes, each checked by `validate_command()` before the supervisor in
`tools/pc_state_host.py` acts on it:

* `step` (`id`, 1 to 600 `frames`, at most 16 distinct known `keys`), answered
  by `sample` or `error`;
* `save_state` (slot 1 to 5);
* `load_state` (slot 0 to 5; slot 0 is the recovery slot and load-only);
* `load_previous` (slot 1 to 5), which loads that slot's overwritten archive;
* `quit` (no other fields).

The player sees **Undo last load** for recovery slot 0 and **Restored
previous session** when it succeeds. The numeric slot stays on the wire.
Any warning that recovery could not be updated still accompanies the result.

The checkpoint operations need the trace backend. Each is answered by one
`state_result` with `id`, `success`, `message`, `slots`, and on success (or
after a rollback) `restored`, the new worker's first sample with
`timeline_reset: true`. `ready` also carries `slots` and `save_states`.
The external pipe exposes no network listener, memory-write operation,
arbitrary file operation or replacement simulation. The internal `_capture`
operation passes only between the supervisor and its own `--state-worker`; the
supervisor picks the capture directory under its slot store, and the external
validator rejects `_capture`.

### Reply and recovery checks (12 December 2026)

The receiver checks both the pending operation and its numeric ID. A restored
sample repeats the ID of the enclosing state result. Native Play admits at
most 2 MiB per wire frame, including the line ending or the 12-byte binary
header and any RGB payload. A raw sample has exactly one true flag:
`rgb_raw` with 192,000 bytes, or `rgb_same` with no bytes and a previous
frame on this timeline. Restore invalidates that cache. The internal Python
worker and diagnostic tools allow 40 MiB of JSON for full samples. The Web
bridge limits its JSON string to 8 Mi characters and transfers RGB separately.

Numbered desktop saves stage a durable copy of an existing previous archive
before rotation. If replacing the current slot fails, the store restores the
previous archive. An interrupted rotation or failed rollback can leave a
hidden `.rollback` file under `states/`. Keep it for manual recovery. A
directory sync failure after replacement leaves the new pair in place.
Checkpoint reads reject special files before waiting for bytes. Saves,
overlays and the session lock require ordinary, single-link destinations.

A desktop checkpoint can land midway through an original display update.
If the observer declines that frame, Play keeps the live session and both
slots. Continue playing briefly, then request the operation again. The host
logs the sequence and the refusal. The native interface gives no specific
cause. Play never advances the original to find a more convenient frame.
This also applies to a load, which must first capture the current session
for recovery.

Working if: the refusal leaves the campaign and slots intact, the next
explicit inputs match a run without the refused request, and the soak counts
only confirmed restores. A refusal still fails the soak.

The Web worker checks the stored checkpoint structure, presentation and
sequence before offering or rotating a slot. A valid previous row survives
an invalid same-build current row. Loading also verifies the restored RAM
in a fresh core and serializes the reply before writing undo. A browser
lock refusal disables checkpoints for that session.

Working if: malformed replies stop delivery, valid rollback samples display,
failed replacements preserve both archives, and invalid Web rows cannot
displace the last usable previous presentation.

Both save stores check the shape of the saved display and audio data before
listing, loading or rotating it. A snapshot cannot supply slot status, a
nested restore or a raw-video delta. Native packets can retain a startup
or held frame. Their sequence, when present, must match the saved sequence.

Working if: a malformed current presentation with valid file hashes is
refused before live capture, a new save preserves the usable previous copy,
and an immediate save of a restored frame remains readable.

All size, integrity and compatibility checks, including validation of the overlay
as last flushed, precede a capture. A worker that dies during capture stops the
session with a visible error unless its capture is complete (`resume.json`
parses and `state.bin` is non-empty); a complete capture is recovered. An overlay
rejected after the capture flush is still recovered by the rollback, which never
revalidates it. A worker whose supervisor has gone (EPIPE, or EINVAL on Windows)
shuts down quietly; any other output fault is reported.

Since 1 November 2026:

* The worker copies the flushed overlay into the capture before it replies, so
  the copy pairs with the captured RAM. A failed copy refuses the capture while
  the old worker is still live.
* A save resumes the new worker from the capture before writing the slot. A
  capture that cannot resume therefore never replaces a slot, or rotates its
  archive away.
* A failed load of recovery slot 0 writes that slot's previous contents back.
* A damaged live overlay still refuses a save. It no longer blocks a load, which
  replaces that overlay: the load proceeds without updating the recovery slot,
  and its message says so.

Working if: `python3 -m unittest tests.test_pc_save_states -v` passes, a `_capture`
or out-of-range slot from the client is rejected, a failed load leaves the
session running from the recovery capture, an unresumable save leaves its slot
unchanged, and a live save, load and slot-0 load through `tools/pc_bridge_host.py`
each report success.

Core logs use stderr. Godot uses [nonblocking process pipes](https://docs.godotengine.org/en/stable/classes/class_os.html#class-os-method-execute-with-pipe)
with one request outstanding. If Godot exits or closes the pipe while a reply
is outstanding, the supervisor waits five seconds, then kills only its own
worker so the save lock is released. A `quit` or EOF with no reply outstanding
shuts down gracefully, flushing the original game's disk writes; a `quit`
queued behind a hung request cannot be honoured and takes the kill path. Interactive pacing retains fractional clock phase
and reuses only exactly matching observer/presentation byte predicates. After
source/audio/PNG validation, the next eligible one-frame request can run while
Godot builds the current picture. Captures retain their explicit batch ordering.
An optional `--frame-audit` diagnostic hashes the existing paired conventional RAM
and framebuffer without another guest read or step; normal Play omits that work.
The 1,020-frame control/audio A/B replay matches every paired RAM/video hash and
packet. Local timing results vary under load; latest stationary probes measured
57.21 fps gunner and 59.91 driver against the core's 59.92 Hz rate. Slow execution
still slows the original instead of creating catch-up input batches.

On macOS, leave ordinary validation and the native GPU tier in the background.
For an uninterrupted keyboard interval, use
`VALIDATE_LIVE=1 VALIDATE_LIVE_FOCUS=1 ./tools/validate.sh`. Only the shortcut,
mixer replay, endurance and soak tests may activate. Each can request real focus
once after setup. Switching apps can invalidate the run. Input filtering and
the original game clock are unchanged.

Resize acceptance uses the full window under the macOS application menu.
With an inline menu, the top 32 pixels belong to the controls. The separate
`pc_play_resize_inline` receipt checks the remaining area at all six
transitions, including fullscreen and the return to a window.

Working if: `--list` shows `--request-profile-focus` only for those four tests
with the explicit opt-in, the shortcut logs show window and menu focus, and
the replay, endurance and soak receipts confirm the original frame comparisons.
Standalone-original and historical-machine wall-clock calibration remain open;
[pacing research](pc-pacing-research.md) records both faster and slower A/B runs,
unchanged-source evidence and limits.

## Optional original loop-end diagnostics

`--loop-diagnostics` enables read-only sampling immediately before the original
SIM main loop's jump at load-relative `0000:0e85`. It requires the trace backend
and a rebuilt native manifest with `loop_diagnostic_schema: 1`. Normal Play leaves
it disabled. No Godot presentation consumer or gameplay rule changes.

```sh
python3 -m tools.pc_bridge_host --backend trace --loop-diagnostics \
  --saves artifacts/loop-diagnostic-saves
```

The host still accepts the existing JSON commands on stdin. Diagnostics become
available only while a fingerprinted, initialized original SIM is executing.
An enabled response adds nullable top-level `loop_diagnostic`, separately from
`state` and `presentation`. It retains only the latest observation:

* `schema: 1`, `boundary: "0000:0e85"`, attachment-local `sequence`, and
  `render_epoch`. A worker restart's `timeline_reset` starts a new timeline.
* Original decoded player/control fields and camera in `state`, plus
  `world_origin`; the full allocated-object pool is omitted.
* The copied conventional-RAM hash and registers in ABI order
  AX/BX/CX/DX/SI/DI/BP/SP/CS/DS/ES/SS.
* Nullable `last_completed_draw` identity: original pass `sequence`,
  `page_offset`, and `start_ram_sha256`. Startup can have no completed pass.
* `video_paired: false`. This observation can be newer than the submitted image.
  The existing draw-pass/page/scanout/framebuffer-slot attribution remains the
  sole presentation source. Allocated objects and the latest pass never replace
  the original participation set or the displayed pass.

Native event 56 uses `offset: 0x0e85`, exactly 655360 copied physical RAM bytes,
and the existing 12-register callback. Python independently validates the active
SIM PSP/MCB, executable anchors, CS/DS, and complete main-loop instruction bytes
(`0e54:0e87`, including both relocated far segments) before accepting a sample.
Unsupported initialized fields yield null; malformed payloads or source
mismatches fail explicitly and invalidate the diagnostic without clearing the
independent original drawing context.

Attachment/detachment resets the native option and latest diagnostic. Program
identity at both the submitted-video boundary and current fenced RAM must agree
with the attachment before publication. Save/load's held packet drops the saved
diagnostic, including when reopening with the option disabled. Fresh execution
reacquires it. The host option is reapplied at attachment; the existing observer
checkpoint ABI and guest save state are unchanged.

Bounded evidence on 12 October 2026: enabled, disabled, and previous-core replays
match all 1920 records for conventional RAM, video-boundary RAM, framebuffer,
existing session packets and audio-event packets. There are 532 native loop-end
observations, 531 attributed to completed original world draws, and 43,592 original
vertex checks per run. The displayed pass is older than the latest completed
pass in 1643 frames, with unchanged attribution. All 17 actual bridge save/load
and enabled/disabled restart checks pass, including clearing held diagnostics and
reacquiring them through fresh execution. Focused and lifecycle tests pass.
This establishes the diagnostic
contract for the tested mission/normal-CPU/EGA route; universal atomic gameplay
state, other modes/backends, wall-clock timing and audible-waveform parity remain
unproven. Evidence is local under `artifacts/rea-loop-diagnostic-20261012/`.

Working if: enabling the option adds only the separate diagnostic, all original
RAM/video/presentation records agree, program changes and held restores expose
no stale diagnostic, and the 68 original game-file hashes remain unchanged.

## Read-only fields with evidence

`tools/pc_live_state.py` accepts only the fingerprinted supplied SIM.EXE. It
derives three nonrelocated code anchors locally, rejects ambiguous images, and
uses the live load segment plus SIM's `19e0` data-segment offset.

| Field | DS-relative source | Evidence and limit |
|---|---|---|
| Player body pointer | `799b` | Allocated at code `1d36..1d84`; changed movement/heading observed live. |
| Turret pointer | `7999` | Allocated from body at `1d78`; relative rotation observed after C and keypad 6. |
| Local position | signed words at body `+4`, `+6`, `+8` | Schema 2 corrects schema 1's unsigned interpretation. These are streaming-local coordinates. |
| Continuous position | local coordinates plus bytes `886a`, `776c` | Original window origin and shift routines verified. See `pc-world-research.md`; physical units remain unverified. |
| Object pools | `7ace` static / `709e` dynamic | Active allocations and their source shape IDs/positions; allocation does not establish visibility. |
| Hull heading | body byte `+1a` | Original driver/gunner display reads it; stable original heading 100 matched raw 185. |
| Relative turret | turret byte `+0b` | Gunner display `5767..5778` adds it to hull byte before the original bearing conversion. |
| Station | byte `799d` | F1..F4 dispatch at `1e4e..1e66`; gunner and driver verified live. |
| Speed | body signed word `+24` | Driver display `67c7..6801` calculates truncation toward zero of `raw * 100 / 76`; raw 66 matched displayed 86. |
| Fuel display | word `79a2` | Driver display at `6810..6831`, initial 100 matched. Consumption formula is not recovered here. |
| Ammo | signed words `79b4..79ba` | COAX, HEAT, SABOT, AX; initial 80/10/6/18 matches instruments. `3376..33bd` decrements selected main ammo; firing consumed one HEAT. |
| Selected weapon | byte `79a9` | Used to index main ammo at `339b`; 0..2 are HEAT/SABOT/AX, transient 255 is COAX. More selection paths need live coverage. |

The bearing conversion is independently checked against all 256 original CPU
outputs. These fields do not establish damage, visibility, enemy actor semantics,
hit probabilities, ballistics, reload timing, score or campaign fidelity.

## Current lifecycle verification

* `artifacts/pc-lifecycle-baseline-02/report.json` and
  `artifacts/pc-lifecycle-trace-02/report.json`: **7,267 identical full 640 KiB RAM,
  framebuffer and input records**, 52 identical stage states and identical
  program boundaries. Both complete START, BRIEF, SIM, END, START, BRIEF, SIM.
  A fresh second rendering epoch, no SIM state in other programs, zero unsupported
  commands at sampled draws and the fully opaque quit dialog are checked.
* Shared neutral START state SHA-256:
  `874330f12864965bbfdb5a57f52759bc8cadc78e2c90dc0a2dace3a840d09f53`.
  It was captured after 240 startup frames. Both comparison runs then restore it,
  prime one native framebuffer frame and collect their first paired frame.
* `artifacts/pc-session-native-02/report.json`: actual cold boot through Godot's
  process pipe, **52 stages, 3,328,000 exact RGB checks, nine paired worlds**, zero
  failures and helper exit zero. Original menu/modal pixels and world-texture
  samples are checked separately. Captures include the correct Mossel summary
  and the second mission. This does not assert world raster parity.
* `artifacts/pc-lifecycle-*-01` and `artifacts/pc-session-native-01.log` preserve
  the initial failures: the RAM-only fixture skipped Wilson's debrief, so the
  first cold-boot input script lacked a screen-advance and never reentered SIM.
  The corrected fixture includes that original screen; no original flow changed.
* `artifacts/pc-arrow-identity-01/report.json`: up/right versus keypad 8/6 decoded
  state and framebuffer equality; original player movement verified.

Reproduce with new output directories, preserving existing evidence and overlays:

```sh
python3 tools/bootstrap_pc_source.py --boot-only --output artifacts/pc-neutral-boot-NEW
python3 tools/capture_pc_session.py --mode baseline \
  --boot-state artifacts/pc-neutral-boot-NEW/neutral-boot/reference.state \
  --output artifacts/pc-lifecycle-baseline-NEW
python3 tools/capture_pc_session.py --mode trace \
  --boot-state artifacts/pc-neutral-boot-NEW/neutral-boot/reference.state \
  --output artifacts/pc-lifecycle-trace-NEW \
  --compare artifacts/pc-lifecycle-baseline-NEW/report.json
./tools/godot.sh --disable-render-loop --script res://tests/test_pc_session_bridge.gd -- \
  --native --output "$PWD/artifacts/pc-session-native-NEW"
./PC\ Bridge.command
```

## Historical snapshot verification receipts

```sh
python3 -m unittest tests.test_pc_bridge -v
python3 tools/verify_pc_bridge.py \
  --state reference/pc-live/mission-entry/reference.state \
  --output artifacts/pc-bridge-replay-NEW
ABRAMS_PYTHON=$(command -v python3) ./tools/godot.sh --headless \
  --script res://tests/test_pc_live_bridge.gd
./PC\ Bridge.command --reference --capture
```

* `artifacts/pc-bridge-replay-01/report.json`: initial check **failed**, one stale
  first-video mismatch and an incorrect expectation of instantaneous braking.
  RAM matched even at that first frame. The failed artifact is retained.
* `artifacts/pc-bridge-replay-02/report.json`: **978 paired samples per take**, two
  original-executable runs, zero differences in full 640 KiB RAM, framebuffer
  bytes, input sets and decoded fields. All eight movement/station/turn/fire
  assertions passed. It proves this bounded same-core replay, not every mission
  or equivalence to a different emulator/historical machine.
* `artifacts/pc-live-godot/report.json`: native Godot process-pipe integration
  passed movement, stations, braking, turret rotation, HEAT consumption, PNG
  decoding and graceful helper exit with code zero.
* `artifacts/pc-bridge-viewer/paired-view.png`: native side-by-side render. It is
  a diagnostic pose view, not finished terrain or cockpit artwork.

Keypad 5 decelerates the hull, while key release alone retains motion. The manual
explicitly calls 5 Stop; live captures and the replay establish the distinction.
Do not change the original's handling to the authored range's assumptions.

## Remaining critical path

Recover logical update boundaries, remaining opaque drawing commands and exact
integer edge coverage. Bounded solid geometry, dynamic actors, materials, bitmap
effects and cockpit composition already have separate evidence. Calibrate
CPU/input timing against the original reference. Cover all station/weapon modes,
AI, damage and outcomes, then every mission and campaign/save transition.
Finish audiovisual event extraction and restored presentation without changing
simulation decisions. Original proprietary files are never included in releases
or published bundles.

## Historical static world bridge (reference backend)

State schema 2 supplies signed `position_raw`, continuous `world_position_raw`,
window origin and read-only static/dynamic pools. The ready packet includes
static wire geometry only after the source SHAPE.TBL matches the running game
RAM exactly. Godot keys static instances by WLD entry offset across streaming
slot reuse. `artifacts/pc-world-live-01/report.json` adds a live window rebase and
zero static-placement mismatches to the two 978-frame matching replays.
The detailed original-instruction oracle and boundaries are in
`pc-world-research.md`.

Protocol 2 carries primitive-ID geometry dictionaries and per-frame static face
masks, plus the cached original camera. The reference backend retains this version; the tandem backend uses protocol 4.
