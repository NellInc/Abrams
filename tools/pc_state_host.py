"""Save-state supervisor: one native lifetime per subprocess, one overlay lock.

The worker is closed before taking a disk snapshot. Candidate restores are
validated before any active disk replacement; failed restores roll back to the
freshly captured recovery image. No guest frames are spent priming a restore.
"""
from __future__ import annotations
import contextlib
import errno
import json
import os
from pathlib import Path
import queue
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import time
try:
    from tools.pc_state_store import StateStore, atomic_write, is_link, read_bounded, validate_disk, MAX_DISK
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from pc_state_store import StateStore, atomic_write, is_link, read_bounded, validate_disk, MAX_DISK

WORKER = Path(__file__).with_name('pc_bridge_host.py')
# After the client's stdin closes, an outstanding reply gets this long before the
# owned worker is killed; a reply in time keeps the graceful quit and final flush.
ORPHAN_GRACE = 5.0


def _closed_pipe(error):
    # Windows reports a write to an exited child's pipe as EINVAL, as
    # subprocess.Popen._stdin_write also tolerates.
    return isinstance(error, BrokenPipeError) or (isinstance(error, OSError) and error.errno == errno.EINVAL)


class _ClientGone(Exception):
    """The bridge client's stdout pipe closed; nobody is left to tell."""


RAW_MAGIC = b'\x00ABR'
# Internal worker and diagnostic clients can carry full resume data; Play
# has its own smaller, aggregate on-wire budget. JSON is ASCII on this pipe.
MAX_FRAME_JSON = 40 * 1024 * 1024


def encode_reply(message):
    text = json.dumps(message, separators=(',', ':'), allow_nan=False)
    if len(text) > MAX_FRAME_JSON:
        raise ValueError('Oversized original-game worker response')
    return text


def _read_line(stream, first=''):
    newline = b'\n' if isinstance(first, bytes) else '\n'
    line = first + stream.readline(MAX_FRAME_JSON + 2 - len(first))
    if not line:
        return line
    if not line.endswith(newline):
        raise RuntimeError('Oversized or incomplete original-game worker response')
    if len(line) - (2 if line.endswith(b'\r\n' if isinstance(first, bytes) else '\r\n') else 1) > MAX_FRAME_JSON:
        raise RuntimeError('Oversized original-game worker response')
    return line


def _read_exact(stream, count):
    chunks = []
    remaining = count
    while remaining > 0:
        chunk = stream.read(remaining)
        if not chunk:
            return b''
        chunks.append(chunk)
        remaining -= len(chunk)
    return b''.join(chunks)


def _replace_retry(src, dst):
    src, dst = Path(src), Path(dst)
    if is_link(src) or is_link(dst):
        raise ValueError(f'Refusing to replace symlink path: {dst if is_link(dst) else src}')
    for attempt in range(10 if sys.platform == 'win32' else 1):
        try:
            os.replace(src, dst)
            return
        except PermissionError:
            if sys.platform != 'win32' or attempt == 9:
                raise
            time.sleep(0.02 * (attempt + 1))


def _read_binary_frame(stream):
    first = stream.read(1)
    if not first:
        return b''
    if first == b'\n':
        return first
    if first == b'\x00':
        hdr = _read_exact(stream, 11)
        if len(hdr) != 11 or first + hdr[:3] != RAW_MAGIC:
            raise RuntimeError('Malformed binary frame header from original-game worker')
        json_len, rgb_len = struct.unpack('<II', hdr[3:11])
        if not 0 < json_len <= MAX_FRAME_JSON or rgb_len not in (0, 320 * 200 * 3):
            raise RuntimeError('Invalid binary frame length from original-game worker')
        payload = _read_exact(stream, json_len + rgb_len)
        if len(payload) != json_len + rgb_len:
            raise RuntimeError('Original-game worker ended mid-frame')
        return first + hdr + payload
    return _read_line(stream, first)


def _parse_reply(reply):
    if isinstance(reply, bytes):
        if reply.startswith(RAW_MAGIC):
            json_len = struct.unpack_from('<I', reply, 4)[0]
            return json.loads(reply[12:12 + json_len].decode('utf-8'))
        return json.loads(reply.decode('utf-8'))
    return json.loads(reply)


def _pump(read, lines):
    # EOF ('') and read errors are queued too, so the consumer always wakes.
    while True:
        try: line = read()
        except Exception as error:
            lines.put(error)
            return
        lines.put(line)
        if not line: return


class _ExitUnconfirmed(RuntimeError):
    """Keep the capture and stop before a second worker can share its overlay."""


def _close_before_recovery(worker):
    try:
        worker.close()
    except Exception as error:
        print(f'Checkpoint worker close: {error}', file=sys.stderr, flush=True)
        if worker.process.returncode is None:
            raise _ExitUnconfirmed('Cannot confirm worker exit before rollback') from error


class Worker:
    client_closed = None  # supervise() binds its stdin-EOF event on a subclass
    killed = False

    def __init__(self, argv, lock, resume=None):
        self.binary = '--raw-video' in argv
        argv0 = Path(sys.argv[0]).resolve() if sys.argv and sys.argv[0] else None
        worker = argv0 if (argv0 and argv0.name == 'pc_bridge_host.py' and argv0.is_file()) else WORKER
        command = [sys.executable, str(worker), *argv, '--state-worker']
        if resume: command += ['--local-resume', str(resume)]
        if self.binary:
            self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                **({"pass_fds": (lock.fileno(),)} if os.name != "nt" else {}))
            reader = lambda: _read_binary_frame(self.process.stdout)
        else:
            self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                text=True, bufsize=1, **({"pass_fds": (lock.fileno(),)} if os.name != "nt" else {}))
            reader = lambda: _read_line(self.process.stdout)
        # A thread, not select(): a worker wedged mid-line must still be observable.
        self.lines = queue.Queue()
        # A rejected length can leave the child blocked writing the body.
        # Release the read end when the pump stops, before close() waits.
        def pump():
            with self.process.stdout:
                _pump(reader, self.lines)
        self._pump_thread = threading.Thread(target=pump, daemon=True)
        try:
            self._pump_thread.start()
            self.ready = self.read()
        except BaseException:
            # Closing stdin lets the owned worker finish its own shutdown. Never
            # reinitialize its dylib or signal unrelated native processes.
            _close_before_recovery(self)
            raise

    def read_raw(self):
        deadline = None
        while True:
            try:
                line = self.lines.get(timeout=0.25)
                break
            except queue.Empty:
                if self.client_closed is None or not self.client_closed.is_set(): continue
                if deadline is None: deadline = time.monotonic() + ORPHAN_GRACE
                if time.monotonic() < deadline: continue
                # The client is gone and the owned worker is unresponsive: kill only
                # this child, which also drops its inherited save-lock descriptor.
                self.killed = True
                self.process.kill()
                self.process.wait()
                self._pump_thread.join(timeout=1.0)
                try: self.process.stdin.close()
                except OSError: pass
                if not self._pump_thread.is_alive():
                    try: self.process.stdout.close()
                    except OSError: pass
                raise RuntimeError('Bridge client closed while the original-game worker was unresponsive; worker stopped')
        if isinstance(line, Exception): raise line
        if isinstance(line, bytes):
            if not line or (not line.startswith(RAW_MAGIC) and not line.endswith(b'\n')):
                raise RuntimeError('Original-game worker ended before replying')
        elif not line or not line.endswith('\n'):
            raise RuntimeError('Original-game worker ended before replying')
        return line

    def read(self):
        line = self.read_raw()
        message = _parse_reply(line)
        if message.get('type') == 'error': raise RuntimeError(message.get('message', 'Original-game worker failed'))
        return message

    def request_raw(self, raw_line):
        try:
            payload = raw_line.encode('utf-8') if getattr(self, 'binary', False) else raw_line
            self.process.stdin.write(payload)
            self.process.stdin.flush()
        except OSError as error:
            # The worker's own pipe, never the client's: report it, not a quiet exit.
            if _closed_pipe(error): raise RuntimeError('Original-game worker ended before accepting a command') from error
            raise
        return self.read_raw()

    def request(self, message):
        raw_line = json.dumps(message, separators=(',', ':')) + '\n'
        reply = self.request_raw(raw_line)
        parsed = _parse_reply(reply)
        if parsed.get('type') == 'error': raise RuntimeError(parsed.get('message', 'Original-game worker failed'))
        return parsed

    def close(self):
        if self.killed: return
        try:
            if self.process.poll() is None:
                try:
                    quit_msg = b'{"op":"quit"}\n' if getattr(self, 'binary', False) else '{"op":"quit"}\n'
                    self.process.stdin.write(quit_msg)
                    self.process.stdin.flush()
                except OSError as error:
                    if not _closed_pipe(error): raise
            # A worker that exits on its own (after 'captured') can leave unflushed
            # buffered bytes; close() then hits the same broken pipe.
            try: self.process.stdin.close()
            except OSError as error:
                if not _closed_pipe(error): raise
        finally:
            # Always reap the owned child and its pipe, whatever the quit write did.
            # No limit while the client is connected; once it has gone, a worker
            # wedged in shutdown must not keep holding the inherited save lock.
            deadline = None
            while True:
                try:
                    code = self.process.wait(timeout=0.25)
                    break
                except subprocess.TimeoutExpired:
                    if self.client_closed is None or not self.client_closed.is_set(): continue
                    if deadline is None: deadline = time.monotonic() + ORPHAN_GRACE
                    if time.monotonic() < deadline: continue
                    self.killed = True
                    self.process.kill()
                    self.process.wait()
                    pump = getattr(self, '_pump_thread', None)
                    if pump is not None and pump.ident is not None: pump.join(timeout=1.0)
                    if pump is None or not pump.is_alive():
                        try: self.process.stdout.close()
                        except OSError: pass
                    raise RuntimeError('Bridge client closed while the original-game worker hung in shutdown; worker stopped')
            pump = getattr(self, '_pump_thread', None)
            if pump is not None and pump.ident is not None: pump.join(timeout=1.0)
            if pump is None or not pump.is_alive():
                self.process.stdout.close()
        if code: raise RuntimeError(f'Original-game worker failed with exit {code}')


@contextlib.contextmanager
def capture_workspace(root):
    # Preserve a recoverable native state even if a second restore fails.
    path = Path(tempfile.mkdtemp(prefix='.capture-', dir=root))
    try:
        yield path
    except Exception:
        raise
    else:
        # The capture already served its purpose; a locked leftover (for
        # example Windows antivirus) must not turn a success into an error.
        shutil.rmtree(path, ignore_errors=True)


def complete_capture(path):
    # The worker writes resume.json last, after state.bin and observer.bin.
    try: json.loads((path / 'resume.json').read_text(encoding='utf-8'))
    except (OSError, ValueError): return False
    return (path / 'state.bin').is_file() and (path / 'state.bin').stat().st_size > 0


def supervise(args, argv, lock_saves, validate_command):
    try:
        from tools.pc_reference_core import core_suffix
    except ModuleNotFoundError as error:
        if error.name != 'tools': raise
        from pc_reference_core import core_suffix
    core_path = args.core
    if args.backend == 'trace':
        argv0 = Path(sys.argv[0]).resolve() if sys.argv else None
        bridge_root = argv0.parents[1] if (argv0 and argv0.name == 'pc_bridge_host.py' and argv0.is_file()) else Path(__file__).resolve().parents[1]
        core_path = bridge_root / ('.runtime/pc-core/abrams-trace' + core_suffix())
    lock = worker = snapshot = None
    def send(message):
        try: print(encode_reply(message), flush=True)
        except OSError as error:
            if _closed_pipe(error): raise _ClientGone() from error
            raise
    # stdin is read on a thread so EOF is seen while a worker reply is outstanding.
    commands, client_closed = queue.Queue(), threading.Event()
    def read_stdin():
        try: _pump(lambda: sys.stdin.readline(8193), commands)
        finally: client_closed.set()
    try:
        # Inside the try so 'already open in another window' reaches the player.
        lock = lock_saves(args.saves)
        if getattr(args, 'state', None) is not None:
            # A snapshot pins RAM, not disk. Pair it with a fresh overlay inside
            # the locked directory, never one that earlier runs wrote; checkpoint
            # slots stay in the requested directory. argparse keeps the last --saves.
            snapshot = Path(tempfile.mkdtemp(prefix='.snapshot-overlay-', dir=Path(args.saves).resolve()))
            argv = [*argv, '--saves', str(snapshot)]
        store = StateStore(args.saves, core_path, args.content, args.backend, overlay=snapshot)
        threading.Thread(target=read_stdin, daemon=True).start()
        OwnedWorker = type('Worker', (Worker,), {'client_closed': client_closed})
        worker = OwnedWorker(argv, lock)
        ready = worker.ready
        ready.update(slots=store.slots(), save_states=args.backend == 'trace')
        send(ready)
        while True:
            line = commands.get()
            if isinstance(line, Exception): raise line
            if not line: break
            if len(line) > 8192: raise ValueError('oversized bridge command')
            command = json.loads(line)
            validate_command(command)
            if command['op'] == 'quit': break
            if command['op'] == 'step':
                if hasattr(worker, 'request_raw'):
                    reply = worker.request_raw(json.dumps(command, separators=(',', ':')) + '\n')
                    if isinstance(reply, bytes):
                        is_sample = (reply[12:29] == b'{"type":"sample",') if reply.startswith(RAW_MAGIC) else reply.startswith(b'{"type":"sample",')
                        if not is_sample:
                            parsed = _parse_reply(reply)
                            if parsed.get('type') == 'error':
                                raise RuntimeError(parsed.get('message', 'Original-game worker failed'))
                        try:
                            sys.stdout.flush()
                            sys.stdout.buffer.write(reply)
                            sys.stdout.buffer.flush()
                        except OSError as error:
                            if _closed_pipe(error): raise _ClientGone() from error
                            raise
                    else:
                        if not reply.startswith('{"type":"sample",'):
                            parsed = json.loads(reply)
                            if parsed.get('type') == 'error':
                                raise RuntimeError(parsed.get('message', 'Original-game worker failed'))
                        try:
                            sys.stdout.write(reply)
                            sys.stdout.flush()
                        except OSError as error:
                            if _closed_pipe(error): raise _ClientGone() from error
                            raise
                else:
                    send(worker.request(command))
                continue
            operation, slot = command['op'], command['slot']
            response = {'type': 'state_result', 'id': command['id'], 'success': False}
            try:
                if args.backend != 'trace': raise ValueError('Complete checkpoints require the trace backend')
                # All size, integrity and compatibility checks precede capture,
                # including the live overlay the recovery image will carry.
                selected = store.read(slot, previous=operation == 'load_previous')[1] if operation in ('load_state', 'load_previous') else None
                # A save must carry a valid overlay. A load replaces the live
                # overlay with the slot's, so a damaged one only skips the
                # recovery slot instead of blocking the way back to a good save.
                live_overlay_error = None
                try: validate_disk(read_bounded(store.disk, MAX_DISK) if store.disk.exists() else b'')
                except ValueError as error:
                    if not selected: raise
                    live_overlay_error = str(error)
                with capture_workspace(store.root) as directory:
                    capture = Path(directory)
                    try:
                        result = worker.request({'op': '_capture', 'directory': str(capture),
                                                 'skip_overlay': live_overlay_error is not None})
                    except Exception as error:
                        # No reply: the worker exited (EOF, error line, closed pipe) or
                        # broke the protocol. It is never kept as the live session.
                        failed, worker = worker, None
                        _close_before_recovery(failed)
                        # A worker killed as an unresponsive orphan has no client to resume for.
                        if failed.killed or not complete_capture(capture):
                            raise RuntimeError(f'Original-game worker failed during checkpoint capture: {error}') from error
                        print(f'Checkpoint worker failed after a complete capture; recovering: {error}', file=sys.stderr, flush=True)
                    else:
                        if result.get('type') != 'captured':
                            # The worker replied and is still live: nothing here needs recovery.
                            shutil.rmtree(capture, ignore_errors=True)
                            raise ValueError(result.get('message', 'Checkpoint capture failed'))
                        # The capture is complete once 'captured' arrives; a close fault must
                        # not strand a dead worker or skip recovery.
                        closing, worker = worker, None
                        _close_before_recovery(closing)
                    if client_closed.is_set() and not any(isinstance(item, str) and item.strip() for item in list(commands.queue)):
                        # The client has gone and asked for nothing more. A resume
                        # worker would only be killed mid-boot as an orphan (and the
                        # save lost with it), so keep the requested save and stop.
                        if operation == 'save_state':
                            if not (capture / 'campaign.zip').exists():
                                atomic_write(capture / 'campaign.zip', read_bounded(store.disk, MAX_DISK) if store.disk.exists() else b'')
                            store.write(slot, capture)
                        break
                    # Once the native worker has closed, always recover it even if
                    # the overlay read or a slot write fails (disk full, permissions, etc.).
                    previous_recovery = None
                    resumed_from_capture = False
                    # A damaged live overlay has no copy in the capture. It is
                    # moved aside, never discarded, until the selected slot has
                    # resumed, so a failed load rolls back to the exact pairing.
                    damaged_aside = None
                    try:
                        # The worker copies the overlay paired with its RAM inside
                        # the capture; read it here only from a worker that did not.
                        if live_overlay_error is None and not (capture / 'campaign.zip').exists():
                            disk = read_bounded(store.disk, MAX_DISK) if store.disk.exists() else b''
                            atomic_write(capture / 'campaign.zip', disk)
                        if operation == 'save_state':
                            # Resume first: a slot is written only once its capture
                            # has proven it resumes, so a failed save never replaces
                            # (or rotates away) the archive the player still has.
                            worker = OwnedWorker(argv, lock, capture)
                            resumed_from_capture = True
                            store.write(slot, capture)
                        elif live_overlay_error is None:
                            if slot == 0: previous_recovery = selected
                            store.write(0, capture)
                            store.recovery_current = False
                        if selected:
                            with tempfile.TemporaryDirectory(prefix='.restore-', dir=store.root,
                                                             ignore_cleanup_errors=True) as restore_dir:
                                restore = Path(restore_dir)
                                for name, raw in selected.items(): atomic_write(restore / name, raw)
                                if live_overlay_error is not None and store.disk.exists():
                                    aside_target = store.disk.with_name('.' + store.disk.name + '.damaged')
                                    if is_link(aside_target) or is_link(store.disk):
                                        raise ValueError('Refusing to move symlink overlay path')
                                    _replace_retry(store.disk, aside_target)
                                    damaged_aside = aside_target
                                store.install_disk(selected['campaign.zip'])
                                worker = OwnedWorker(argv, lock, restore)
                            if damaged_aside is not None:
                                aside, damaged_aside = damaged_aside, None
                                try: aside.unlink()
                                except OSError as error: print(f'Damaged overlay copy kept: {error}', file=sys.stderr, flush=True)
                        earlier_load = slot == 0 and store.undo_unavailable
                        if selected:
                            store.recovery_current = live_overlay_error is None
                            store.undo_unavailable = live_overlay_error is not None
                        message = {'save_state': f'Slot {slot} saved',
                                   'load_state': ('Restored previous session' if slot == 0 else
                                                  f'Slot {slot} loaded; previous session kept in recovery slot'),
                                   'load_previous': f'Overwritten slot {slot} loaded; previous session kept in recovery slot'}[operation]
                        if earlier_load:
                            message = 'Restored earlier recovery'
                        if live_overlay_error is not None:
                            message = message.split(';')[0] + f'; recovery slot not updated ({live_overlay_error})'
                        response.update(success=True, message=message,
                                        restored=worker.ready | {'type': 'sample', 'id': command['id'], 'timeline_reset': True})
                    except _ExitUnconfirmed:
                        raise
                    except Exception:
                        # A worker resumed from this capture is already the rollback.
                        if worker is not None and not resumed_from_capture:
                            failed, worker = worker, None
                            _close_before_recovery(failed)
                        if previous_recovery is not None:
                            # A failed load of the recovery slot keeps that undo point.
                            try:
                                with tempfile.TemporaryDirectory(prefix='.recovery-', dir=store.root) as kept:
                                    for name, raw in previous_recovery.items(): atomic_write(Path(kept) / name, raw)
                                    store.write(0, Path(kept))
                            except Exception as keep_error:
                                print(f'Recovery slot could not be kept: {keep_error}', file=sys.stderr, flush=True)
                        # The resume worker reinstalls capture/campaign.zip, which also
                        # undoes a load's overlay replacement. A capture without that
                        # copy (damaged live overlay) gets the moved-aside bytes back.
                        # The live overlay is not revalidated: recovery must not depend on it.
                        if damaged_aside is not None and damaged_aside.exists():
                            if is_link(damaged_aside) or is_link(store.disk):
                                raise ValueError('Refusing to restore symlink overlay path')
                            _replace_retry(damaged_aside, store.disk)
                        if worker is None: worker = OwnedWorker(argv, lock, capture)
                        response['restored'] = worker.ready | {'type': 'sample', 'id': command['id'], 'timeline_reset': True}
                        shutil.rmtree(capture, ignore_errors=True)  # rollback succeeded; slot 0 remains the durable recovery
                        raise
            except Exception as error:
                response['message'] = str(error)
                if worker is None: raise RuntimeError(f'Checkpoint recovery failed: {error}; recovery files remain under states') from error
            response['slots'] = store.slots()
            send(response)
    except _ClientGone:
        pass  # the client closed its pipe; shut down only our own worker
    except Exception as error:
        # The client may already be gone; keep the real error for the host log.
        try: send({'type': 'error', 'message': str(error)})
        except _ClientGone: pass
        raise
    finally:
        try:
            if worker: worker.close()
        finally:
            try:
                if snapshot is not None: shutil.rmtree(snapshot, ignore_errors=True)
            finally:
                if lock is not None: lock.close()
