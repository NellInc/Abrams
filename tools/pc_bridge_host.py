#!/usr/bin/env python3
"""Local stdin/stdout research bridge. PC code owns all gameplay decisions.

Bounded keyboard steps, local checkpoints and graceful shutdown are accepted. No sockets,
original memory writes, replacement combat simulation or mixed audio capture.
"""
from __future__ import annotations

import argparse
import base64
import contextlib
import errno
import hashlib
import os
if os.name == "nt":
    import msvcrt
else:
    import fcntl
import io
import json
from pathlib import Path
import sys
import struct

try:
    from tools.pc_reference_core import PcReferenceCore, ObserverCaptureRefused, CORE_SHA256, KEYS, core_suffix
    from tools.pc_live_state import SimStateReader
    from tools.inspect_scenarios import decode_resource
    from tools.inspect_shapes import inspect_shapes, primitive_vertices
    from tools.pc_render_state import static_faces_for_state
    from tools.pc_session import PresentationSession, slim_sample
    from tools.pc_render_trace import prewarm
    from tools.source_guard import guard_output_files, inside_source
    from tools.pc_trace_windows import window_bundle_schemas
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from pc_reference_core import PcReferenceCore, ObserverCaptureRefused, CORE_SHA256, KEYS, core_suffix
    from pc_live_state import SimStateReader
    from inspect_scenarios import decode_resource
    from inspect_shapes import inspect_shapes, primitive_vertices
    from pc_render_state import static_faces_for_state
    from pc_session import PresentationSession, slim_sample
    from pc_render_trace import prewarm
    from source_guard import guard_output_files, inside_source
    from pc_trace_windows import window_bundle_schemas

ROOT = Path(__file__).resolve().parents[1]


def _closed_pipe(error):
    # Windows reports a write to a departed reader's pipe as EINVAL.
    return isinstance(error, BrokenPipeError) or (isinstance(error, OSError) and error.errno == errno.EINVAL)


class _ParentGone(Exception):
    """The supervisor closed this worker's output pipe."""


RAW_MAGIC = b"\x00ABR"


class FramePng:
    """One immutable framebuffer encoding, without caching any live metadata."""
    def __init__(self):
        self.video = None
        self.encoded = None

    def encode(self, core):
        if core.last_video is not None and core.last_video == self.video:
            return self.encoded
        image = io.BytesIO()
        # Level 1: the host's per-frame critical path is CPU, not a local pipe's bytes.
        core.screenshot().save(image, format='PNG', compress_level=1)
        self.encoded = base64.b64encode(image.getvalue()).decode('ascii')
        self.video = core.last_video
        return self.encoded


class FrameRgb:
    """Raw 320x200 RGB8 extraction for local Play IPC (no PNG or Base64 overhead)."""
    def __init__(self):
        self.video = None
        self.rgb = None
        self.sent_video = None

    def encode(self, core, force=False):
        video = core.last_video
        if video is None:
            self.sent_video = None
            return None, False
        _, width, height, _ = video
        if (width, height) != (320, 200):
            self.sent_video = None
            return None, False
        if not force and self.sent_video is not None and video == self.sent_video and self.rgb is not None:
            return b"", True
        if video != self.video or self.rgb is None:
            self.rgb = core.screenshot().tobytes()
            self.video = video
        self.sent_video = video
        return self.rgb, False


def _is_link(path):
    try:
        from tools.pc_state_store import is_link
    except ModuleNotFoundError as error:
        if error.name != 'tools': raise
        from pc_state_store import is_link
    return is_link(path)


def lock_saves(directory):
    """One host owns an overlay until its final original-game flush completes."""
    raw_dir = Path(directory)
    if _is_link(raw_dir):
        raise ValueError('Save directory cannot be a symlink or junction')
    directory=raw_dir.resolve()
    if inside_source(directory,ROOT,('GAME','GENESIS')):
        raise ValueError('Save overlays must remain outside original source directories')
    directory.mkdir(parents=True,exist_ok=True)
    lock_path = directory/'.abrams-session.lock'
    if _is_link(lock_path):
        raise ValueError('Save session lock cannot be a symlink or junction')
    guard_output_files([lock_path], ROOT)
    handle=lock_path.open('a+b')
    try:
        if os.name == "nt":
            handle.seek(0, os.SEEK_END)
            if handle.tell() == 0:
                handle.write(b"\0"); handle.flush()
            handle.seek(0)
            try:
                msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
            except OSError:
                raise ValueError('This save directory is already open in another Abrams window. Close that window before reopening it.') from None
        else:
            try:
                fcntl.flock(handle,fcntl.LOCK_EX|fcntl.LOCK_NB)
            except OSError:
                raise ValueError('This save directory is already open in another Abrams window. Close that window before reopening it.') from None
    except BaseException:
        handle.close()
        raise
    return handle


def capture_observer(core, sequence):
    """Keep the worker on this exact frame if a display update is in flight."""
    try:
        return core.observer_checkpoint()
    except ObserverCaptureRefused as error:
        # No slot has been replaced. Only the player may advance the original.
        print(f"Checkpoint at sequence {sequence}: {error}", file=sys.stderr, flush=True)
        raise ValueError("Checkpoint unavailable this frame. Saves unchanged. Play briefly, then try again.") from error


def frame_audit(core):
    """Fingerprint the already paired boundary, without another guest read/run."""
    if core.last_video is None or core.last_video_ram is None:
        raise ValueError('frame audit requires a paired original boundary')
    raw, width, height, pitch = core.last_video
    if len(core.last_video_ram) != 640*1024 or len(raw) != pitch*height:
        raise ValueError('incomplete paired original audit bytes')
    return {'ram_sha256': hashlib.sha256(core.last_video_ram).hexdigest(),
            'video_sha256': hashlib.sha256(raw).hexdigest(),
            'ram_bytes': len(core.last_video_ram), 'video_bytes': len(raw),
            'width': width, 'height': height, 'pitch': pitch}


def original_exited(program, video):
    """True once the original's own EXIT has returned the emulated PC to DOS.

    No original program owns the active PSP and the display has left the
    game's 320x200 mode (the DOS prompt is 640x350 text). The first frame
    after EXIT is still 320x200, so a missing program alone is not an exit.
    Informational only: the host keeps executing and sampling every frame.
    """
    return program is None and video is not None and (video[1], video[2]) != (320, 200)


def validate_command(command):
    if not isinstance(command, dict) or command.get("op") not in ("step", "quit", "save_state", "load_state", "load_previous"):
        raise ValueError("expected step, save_state, load_state, load_previous or quit")
    if command["op"] == "quit":
        if set(command) != {"op"}:
            raise ValueError("unexpected quit fields")
        return
    # load_previous reads a numbered slot's overwritten archive (slots 1-5).
    if command["op"] in ("save_state", "load_state", "load_previous"):
        if set(command) != {"op", "id", "slot"}:
            raise ValueError("unexpected checkpoint fields")
        if type(command["id"]) is not int or command["id"] < 0:
            raise ValueError("nonnegative request id required")
        minimum = 0 if command["op"] == "load_state" else 1
        if type(command["slot"]) is not int or not minimum <= command["slot"] <= 5:
            raise ValueError("invalid checkpoint slot")
        return
    if set(command) != {"op", "id", "frames", "keys"}:
        raise ValueError("unexpected step fields")
    if type(command["id"]) is not int or command["id"] < 0:
        raise ValueError("nonnegative request id required")
    if type(command["frames"]) is not int or not 1 <= command["frames"] <= 600:
        raise ValueError("step must contain 1 to 600 frames")
    keys = command["keys"]
    if (not isinstance(keys, list) or len(keys) > 16
            or any(not isinstance(k, str) or k not in KEYS for k in keys)
            or len(keys) != len(set(keys))):
        raise ValueError("invalid keyboard set")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--state", type=Path, help="omit for original cold boot with trace backend")
    p.add_argument("--saves", type=Path, required=True)
    p.add_argument("--core", type=Path, default=ROOT / (".runtime/pc-core/dosbox_pure_libretro" + core_suffix()))
    p.add_argument("--backend", choices=["reference", "trace"], default="reference")
    p.add_argument("--content", type=Path, default=ROOT / ".runtime/pc-core/abrams-ref.zip")
    p.add_argument("--frame-audit", action="store_true", help="diagnostic hashes of paired original RAM and framebuffer; no memory dumps")
    p.add_argument("--loop-diagnostics", action="store_true", help="read-only 0000:0e85 samples, separate from framebuffer-paired presentation")
    p.add_argument("--slim-samples", action="store_true", help="Play: omit allocated-object pools the presentation never draws")
    p.add_argument("--raw-video", action="store_true", help="Play: send 320x200 sample framebuffers as framed raw RGB8 bytes")
    p.add_argument("--state-worker", action="store_true", help=argparse.SUPPRESS)
    p.add_argument("--local-resume", type=Path, help=argparse.SUPPRESS)
    args = p.parse_args()
    if args.state is None and args.backend != 'trace': p.error('cold boot requires the trace backend')
    if args.loop_diagnostics and args.backend != 'trace': p.error('loop diagnostics require the trace backend')
    if args.slim_samples and args.backend != 'trace': p.error('slim samples require the trace backend')
    if args.raw_video and args.backend != 'trace': p.error('raw video requires the trace backend')
    try:
        from tools.pc_state_host import encode_reply, supervise
    except ModuleNotFoundError as error:
        if error.name != 'tools': raise
        from pc_state_host import encode_reply, supervise
    if not args.state_worker:
        return supervise(args, sys.argv[1:], lock_saves, validate_command)
    # Core printf/log output must never corrupt the IPC channel.
    output_fd = os.dup(sys.stdout.fileno())
    output = os.fdopen(output_fd, "wb") if args.raw_video else os.fdopen(output_fd, "w", buffering=1)
    os.dup2(sys.stderr.fileno(), sys.stdout.fileno())
    core = None
    session = None

    def send(message, rgb=None):
        # Slimmed only on the wire: checkpoints keep the complete packet.
        if args.slim_samples: message = slim_sample(message)
        try:
            if args.raw_video:
                payload = encode_reply(message).encode("utf-8")
                if rgb is not None:
                    header = struct.pack("<4sII", RAW_MAGIC, len(payload), len(rgb))
                    output.write(header)
                    output.write(payload)
                    if rgb: output.write(rgb)
                else:
                    output.write(payload)
                    output.write(b"\n")
                output.flush()
            else:
                output.write(encode_reply(message) + "\n")
        except OSError as error:
            if _closed_pipe(error): raise _ParentGone from error
            raise

    try:
        # The supervisor retains the inherited exclusive save lock. Original-file
        # faults are inside this try so their real cause reaches the player.
        game_dir = ROOT / "GAME"
        try:
            reader = SimStateReader(game_dir / "SIM.EXE")
            shape_bytes = decode_resource((game_dir / "SHAPE.TBL").read_bytes())
            # Decode the pinned SIM sources now, before the core starts, so the
            # first SIM bridge step never pays it. Reads files only, never the guest.
            if args.backend == "trace": prewarm(game_dir)
        except FileNotFoundError as error:
            name = Path(error.filename).name if error.filename else "file"
            raise ValueError(f"Original game {name} is missing; import the original PC game again") from error
        shapes = inspect_shapes(shape_bytes)["shapes"]

        pin, source_pin = CORE_SHA256, CORE_SHA256
        if args.backend == "trace":
            manifest = json.loads((ROOT / ".runtime/pc-core/abrams-trace.json").read_text(encoding="utf-8"))
            if not isinstance(manifest, dict):
                raise ValueError("Invalid local trace core manifest")
            if args.loop_diagnostics and (type(manifest.get('loop_diagnostic_schema')) is not int or manifest.get('loop_diagnostic_schema') != 1):
                raise ValueError('Rebuild the local trace core for loop diagnostics')
            if type(manifest.get("frontend_scene_schema")) is not int or manifest.get("frontend_scene_schema") != 1:
                raise ValueError("Rebuild the local trace core for the opening scenario preview")
            if type(manifest.get("schema")) is not int or manifest.get("schema") != 2:
                raise ValueError("trace backend requires the scanout-aware source build")
            if type(manifest.get("audio_event_schema")) is not int or manifest.get("audio_event_schema") != 1:
                raise ValueError("Rebuild the local trace core for original audio-event support")
            # Visible-text, message identity and strut events: full-RAM (2/1/1)
            # or AWB1 window-bundle (3/2/2) schemas, never a mixed build. The
            # attached collector reads the same receipt by core hash.
            window_bundle_schemas(manifest)
            if type(manifest.get("frontend_text_schema")) is not int or manifest.get("frontend_text_schema") != 1:
                raise ValueError("Rebuild the local trace core for original menu-text support")
            if type(manifest.get("driver_overlay_schema")) is not int or manifest.get("driver_overlay_schema") != 1:
                raise ValueError("Rebuild the local trace core for original moving-driver overlay")
            if type(manifest.get("state_overlay_schema")) is not int or manifest.get("state_overlay_schema") != 1:
                raise ValueError("Rebuild the local trace core for complete disk checkpoints")
            if type(manifest.get("round_form_event_schema")) is not int or manifest.get("round_form_event_schema") != 1:
                raise ValueError("Rebuild the local trace core for original round-form raster support")
            pin, source_pin = manifest["trace_sha256"], manifest["baseline_sha256"]
            args.core = ROOT / (".runtime/pc-core/abrams-trace" + core_suffix())
        core = PcReferenceCore(args.core, args.content, args.saves, expected_sha256=pin)
        if args.backend == 'trace':
            session = PresentationSession(core,reader,shape_bytes, loop_diagnostics=args.loop_diagnostics, game_dir=game_dir)
            session.step(240)
        else: core.run(240)
        if args.state and not args.local_resume:
            if session:session.close();session=None
            core.restore(args.state, expected_source_sha256=source_pin)
            core.run(1)  # documented stale-native-framebuffer priming step
        if args.local_resume:
            if session: session.close(); session = None
            resume = json.loads((args.local_resume / 'resume.json').read_text(encoding="utf-8"))
            try:
                from tools.pc_state_store import atomic_write, unlink_retry
            except ModuleNotFoundError as error:
                if error.name != 'tools': raise
                from pc_state_store import atomic_write, unlink_retry
            disk_path = args.saves / (args.content.stem + '.pure.zip')
            if _is_link(disk_path):
                raise ValueError('campaign overlay must not be a symlink or junction')
            # A rollback whose overlay copy could not be written keeps the
            # untouched overlay the previous worker flushed.
            if (args.local_resume / 'campaign.zip').exists():
                disk = (args.local_resume / 'campaign.zip').read_bytes()
                if disk: atomic_write(disk_path, disk)
                elif disk_path.exists(): unlink_retry(disk_path)
            # Cold initialization can delete SIM.OUT. Reload the full selected
            # overlay into native memory before unserialize recreates handles.
            core.local_overlay('reload')
            core.restore_local((args.local_resume / 'state.bin').read_bytes(), resume['keys'], resume['frame'], resume['ram_sha256'])
            if args.backend == 'trace':
                session = PresentationSession(core, reader, shape_bytes, loop_diagnostics=args.loop_diagnostics, game_dir=game_dir)
                session.before_frame()  # Attach before restoring host-only ownership.
                observer = args.local_resume / 'observer.bin'
                if observer.exists(): core.observer_checkpoint(observer.read_bytes())
        elif args.backend == "trace":
            if session is None:session = PresentationSession(core,reader,shape_bytes, loop_diagnostics=args.loop_diagnostics, game_dir=game_dir)
            session.step(1)
        else:
            core.run(1)
        sequence = resume['sequence'] if args.local_resume else 0
        restored_frames = 0 if args.local_resume else 2
        frame_png = FramePng()
        frame_rgb = FrameRgb()

        def packet(kind, request_id, raw_frame=False):
            sample = session.sample(include_world=not args.slim_samples) if session else {}
            state = sample.get('state') if session else reader.read(core.last_video_ram)
            if state is not None and session is None:
                state["render_static_faces"] = static_faces_for_state(state, shapes)
            result = {"type": kind, "id": request_id, "sequence": sequence,
                    "state": state, "fps": core.last_fps}
            if not raw_frame:
                result["png"] = frame_png.encode(core)
            if session:
                result.update(sample)
                result["audio"] = session.drain_audio()
                if original_exited(sample.get('program'), core.last_video):
                    result["original_exited"] = True
            if args.frame_audit:
                result["frame_audit"] = frame_audit(core)
            return result

        ready = (resume['packet'] | {'type': 'ready', 'id': -1, 'timeline_reset': True,
                 'held_frame': True}) if args.local_resume else packet("ready", -1)
        if args.local_resume:
            ready.pop('loop_diagnostic', None)
            if args.loop_diagnostics: ready['loop_diagnostic'] = None  # reacquire after reset
        # No pending audio is replayed from a checkpoint. Observer counters
        # restart. EGA ownership resumes separately; raster masks and drawing
        # candidates are reacquired from freshly observed original execution.
        if args.local_resume and 'audio' in ready:
            ready['audio'] = {'schema': 3, 'frame': core.frame, 'epoch': 0,
                              'last_id': 0, 'events': [], 'active': False, 'enabled': False}
        last_packet = ready
        ready.update({"protocol": 4 if session else 2, "backend": args.backend, "core_sha256": pin,
                      "startup_frames_after_restore": 0 if args.local_resume else (2 if args.state else 0),
                      "startup": "local-checkpoint" if args.local_resume else ("snapshot" if args.state else "original-cold-boot"),
                      "sampling": "paired completed VGA boundary; original drawing may lag simulation"})
        if ready["state"] is None and not session:
            raise ValueError("SIM not initialized for original shape extraction")
        # Geometry remains local. The per-frame mask selects original roots and
        # static faces; unresolved dynamic/opaque drawing is not substituted.
        if session is None and not args.local_resume:
            ds = ready["state"]["load_segment"]*16+0x19E00
            offset,segment = struct.unpack_from('<HH',core.last_video_ram,ds+0x6D50)
            if core.last_video_ram[segment*16+offset:segment*16+offset+len(shape_bytes)] != shape_bytes:
                raise ValueError('supplied SHAPE.TBL does not match the running original')
            ready["static_wire_geometry"] = {
                str(shape["index"]): {str(p["offset"]): primitive_vertices(shape, p) for p in shape["primitives"]}
                for shape in shapes[:127]}
        send(ready)
        while True:
            line = sys.stdin.readline(8193)
            if not line:
                break
            if len(line) > 8192:
                raise ValueError("oversized bridge command")
            command = json.loads(line)
            if command.get('op') == '_capture':
                saved_pending = None
                try:
                    destination = Path(command['directory'])
                    # Attach as the resumed worker will, from this same RAM.
                    if session: session.prepare_checkpoint()
                    core.local_overlay('flush')
                    # The overlay copy pairs with this RAM. Taken here, a failed
                    # copy refuses the capture while this worker is still live,
                    # instead of a resume against an overlay a cold boot changed.
                    try:
                        from tools.pc_state_store import atomic_write, read_bounded, MAX_DISK
                    except ModuleNotFoundError as error:
                        if error.name != 'tools': raise
                        from pc_state_store import atomic_write, read_bounded, MAX_DISK
                    if not command.get('skip_overlay'):
                        disk_path = args.saves / (args.content.stem + '.pure.zip')
                        if _is_link(disk_path):
                            raise ValueError('campaign overlay must not be a symlink or junction')
                        atomic_write(destination / 'campaign.zip', read_bounded(disk_path, MAX_DISK) if disk_path.exists() else b'')
                    raw = core.serialize_local()
                    atomic_write(destination / 'state.bin', raw)
                    if session:
                        atomic_write(destination / 'observer.bin', capture_observer(core, sequence))
                    inverse_keys = {value: key for key, value in KEYS.items()}
                    saved_packet = last_packet
                    # Preserve any audio/guided events queued during a held first post-resume frame.
                    if session and (session.audio_pending or session.guided_pending):
                        saved_pending = (list(session.audio_pending), list(session.guided_pending))
                        drained = session.drain_audio()
                        prior_audio = saved_packet.get('audio') if isinstance(saved_packet.get('audio'), dict) else {}
                        merged_events = list(prior_audio.get('events') or []) + list(drained.get('events') or [])
                        merged_guided = list(prior_audio.get('guided_launches') or []) + list(drained.get('guided_launches') or [])
                        merged_audio = {**drained, 'events': merged_events}
                        if merged_guided: merged_audio['guided_launches'] = merged_guided
                        saved_packet = saved_packet | {'audio': merged_audio}
                    # Slimmed only on the wire: the checkpoint keeps the complete
                    # state, so any viewer (slim or not) can resume from it.
                    if (session and args.slim_samples and restored_frames >= 2
                            and core.last_video_ram is not None
                            and isinstance(saved_packet.get('state'), dict)
                            and 'world' not in saved_packet['state']):
                        full_state = session.sample(include_world=True).get('state')
                        if isinstance(full_state, dict): saved_packet = saved_packet | {'state': full_state}
                    if not saved_packet.get("png"):
                        saved_packet = {k: v for k, v in saved_packet.items() if k not in ("rgb_raw", "rgb_same")} | {"png": frame_png.encode(core)}
                    snapshot = {'frame': core.frame, 'sequence': sequence,
                                'keys': [inverse_keys[key] for key in sorted(core.pressed)],
                                'ram_sha256': hashlib.sha256(core.conventional_memory()).hexdigest(),
                                'packet': saved_packet}
                    atomic_write(destination / 'resume.json', json.dumps(snapshot).encode('utf-8'))
                except Exception as error:
                    if session and saved_pending is not None:
                        session.audio_pending[:0] = saved_pending[0]
                        session.guided_pending[:0] = saved_pending[1]
                    frame_rgb.sent_video = None
                    send({'type': 'capture_error', 'message': str(error)})
                    continue
                # The capture is durable: a shutdown fault after this reply takes
                # the supervisor's close-fault recovery instead of losing it.
                send({'type': 'captured'})
                if session: session.close(); session = None
                core.close(); core = None
                break
            validate_command(command)
            if command["op"] == "quit":
                break
            if session: session.step(command["frames"],command["keys"])
            else: core.run(command["frames"], command["keys"])
            sequence += command["frames"]
            restored_frames += command['frames']
            if restored_frames < 2:
                frame_rgb.sent_video = None
                last_packet = last_packet | {'type': 'sample', 'id': command['id'],
                                             'sequence': sequence, 'held_frame': True, 'timeline_reset': False}
                send(last_packet)
            elif args.raw_video:
                rgb_bytes, rgb_same = frame_rgb.encode(core)
                if rgb_bytes is not None:
                    last_packet = packet("sample", command["id"], raw_frame=True)
                    if rgb_same:
                        last_packet["rgb_same"] = True
                    else:
                        last_packet["rgb_raw"] = True
                    send(last_packet, rgb=rgb_bytes)
                else:
                    last_packet = packet("sample", command["id"])
                    send(last_packet)
            else:
                last_packet = packet("sample", command["id"])
                send(last_packet)
    except _ParentGone:
        pass  # parent closed its pipe; shut down only our own core
    except Exception as error:
        with contextlib.suppress(_ParentGone):
            send({"type": "error", "message": str(error)})
        raise
    finally:
        # A session that fails to detach must not leave the core or pipe open.
        try:
            if core and session: session.close()
        finally:
            try:
                if core: core.close()
            finally:
                try: output.close()
                except OSError as error:
                    if not _closed_pipe(error): raise


if __name__ == "__main__":
    main()
