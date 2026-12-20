"""Bounded, fingerprinted local checkpoints. No pickle or archive extraction."""
from __future__ import annotations
from contextlib import contextmanager
import hashlib
import io
import json
import math
import os
from pathlib import Path
import platform
import re
import stat
import struct
import sys
import tempfile
import time
import zipfile
import zlib

try:
    from tools.source_guard import guard_output_leaf, inside_source
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from source_guard import guard_output_leaf, inside_source


def _guard(path, *, directory=False):
    if inside_source(path):
        raise ValueError('checkpoint must be outside original sources and pinned inputs')
    if not directory:
        guard_output_leaf(path)


def _finite_number(token):
    value = float(token)
    if not math.isfinite(value):
        raise ValueError('non-finite checkpoint number')
    return value


def _metadata(raw):
    try:
        return json.loads(raw, parse_float=_finite_number, parse_constant=_finite_number)
    except RecursionError as error:
        raise ValueError('checkpoint metadata nested too deeply') from error


def _check_presentation(packet, sequence):
    # A saved native packet may be the startup or held frame. The supervisor
    # still owns the slot listing, and the stored image is never a pipe delta.
    reserved = ('slots', 'storage_warning', 'restored', 'rgb_raw', 'rgb_same',
                'rgb_bytes', 'static_wire_geometry')
    program = packet.get('program')
    rate = packet.get('fps', 1)
    if (any(key in packet for key in reserved)
            or any(key in packet and not isinstance(packet[key], dict) for key in ('presentation', 'audio'))
            or (packet.get('state') is not None and not isinstance(packet['state'], dict))
            or (program is not None and (not isinstance(program, dict) or not isinstance(program.get('name', ''), str)))
            or any(key in packet and not isinstance(packet[key], bool)
                   for key in ('held_frame', 'timeline_reset', 'original_exited'))
            or ('sequence' in packet and (type(packet['sequence']) is not int or packet['sequence'] != sequence))
            or type(rate) not in (float, int) or not 0 < rate <= sys.float_info.max or not math.isfinite(1.0 / rate)):
        raise ValueError('invalid checkpoint presentation')


MAX_STATE = 128 * 1024 * 1024
MAX_DISK = 64 * 1024 * 1024
MAX_RESUME = 32 * 1024 * 1024
OPTIONAL_LIMITS = {'observer.bin': 2 * 1024 * 1024}
LIMITS = {'state.bin': MAX_STATE, 'resume.json': MAX_RESUME, 'campaign.zip': MAX_DISK}
# zipfile passes decompression faults through unwrapped; report them as invalid data.
DAMAGED = (zlib.error, NotImplementedError, EOFError, RuntimeError, zipfile.BadZipFile, zipfile.LargeZipFile)

# Name-surrogate reparse tags; the stat module defines them only on Windows.
LINK_REPARSE_TAGS = (getattr(stat, 'IO_REPARSE_TAG_SYMLINK', 0xA000000C),
                     getattr(stat, 'IO_REPARSE_TAG_MOUNT_POINT', 0xA0000003))


def is_link(path):
    """Symlinks, plus Windows junctions, which Path.is_symlink() misses.

    Other reparse points (OneDrive placeholders, deduplicated files) are
    ordinary files and folders, so only the link tags count."""
    path = Path(path)
    if path.is_symlink(): return True
    try: info = os.lstat(path)
    except OSError: return False
    return (bool(getattr(info, 'st_file_attributes', 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT)
            and getattr(info, 'st_reparse_tag', 0) in LINK_REPARSE_TAGS)


def sha(raw):
    return hashlib.sha256(raw).hexdigest()

def sync_parent(path):
    # Windows' CRT cannot open directories for fsync. The temporary file is
    # still flushed before same-directory replacement on every platform.
    if os.name == 'nt': return
    directory = os.open(path, os.O_RDONLY)
    try: os.fsync(directory)
    finally: os.close(directory)

def _stage(path, raw, *, rollback=False):
    path = Path(path)
    _guard(path)
    fd, name = tempfile.mkstemp(prefix='.' + path.name + '-', dir=path.parent, suffix='.rollback' if rollback else '')
    try:
        with os.fdopen(fd, 'wb') as stream:
            stream.write(raw)
            stream.flush()
            os.fsync(stream.fileno())
        if rollback:
            sync_parent(path.parent)
        return name
    except BaseException:
        try: os.unlink(name)
        except OSError: pass
        raise


@contextmanager
def _staged(path, raw):
    name = _stage(path, raw)
    try:
        yield name
    finally:
        if os.path.exists(name):
            try: os.unlink(name)
            except OSError: pass


def _replace(src, dst):
    for attempt in range(10 if sys.platform == 'win32' else 1):
        try:
            os.replace(src, dst)
            return
        except PermissionError:
            if sys.platform != 'win32' or attempt == 9:
                raise
            time.sleep(0.02 * (attempt + 1))


def atomic_write(path, raw):
    with _staged(path, raw) as name:
        _replace(name, path)
        sync_parent(Path(path).parent)


def unlink_retry(path):
    _guard(path)
    path = Path(path)
    for attempt in range(10 if sys.platform == 'win32' else 1):
        try:
            path.unlink()
            return
        except FileNotFoundError:
            return
        except PermissionError:
            if sys.platform != 'win32' or attempt == 9:
                raise
            time.sleep(0.02 * (attempt + 1))


def read_bounded(path, limit):
    # A FIFO blocks on open before the byte limit can help. Also check the
    # descriptor in case a normal file was exchanged after the first check.
    def open_input(name, flags):
        return os.open(name, flags | getattr(os, 'O_NONBLOCK', 0) | getattr(os, 'O_NOFOLLOW', 0))
    if not stat.S_ISREG(os.lstat(path).st_mode):
        raise OSError('checkpoint input must be a regular file')
    with open(path, 'rb', opener=open_input) as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            raise OSError('checkpoint input must be a regular file')
        raw = stream.read(limit + 1)
    if len(raw) > limit: raise ValueError('checkpoint file exceeds size limit')
    return raw


def _read_member(archive, name, limit):
    with archive.open(name) as stream:
        raw = stream.read(limit + 1)
    if len(raw) > limit:
        raise ValueError('checkpoint member exceeds limit or is encrypted')
    return raw


def validate_disk(raw):
    if not raw: return
    if len(raw) > MAX_DISK: raise ValueError('campaign overlay exceeds size limit')
    try: archive = zipfile.ZipFile(io.BytesIO(raw))
    except DAMAGED as error: raise ValueError(f'damaged campaign overlay: {error}') from error
    with archive:
        infos = archive.infolist()
        if len(infos) > 4096 or sum(i.file_size for i in infos) > MAX_DISK:
            raise ValueError('campaign overlay expands beyond size limit')
        names = [i.filename for i in infos]
        if len(names) != len(set(names)): raise ValueError('duplicate campaign member')
        for item in infos:
            name = item.filename.replace('\\', '/')
            if name.startswith('/') or '..' in name.split('/') or ':' in name or item.flag_bits & 1:
                raise ValueError('unsafe campaign archive member')
        expanded = 0
        for item in infos:
            try:
                with archive.open(item) as stream:
                    while chunk := stream.read(min(65536, MAX_DISK - expanded + 1)):
                        expanded += len(chunk)
                        if expanded > MAX_DISK:
                            raise ValueError('campaign overlay expands beyond size limit')
            except zipfile.BadZipFile as error:
                if 'Bad CRC-32' in str(error):
                    raise ValueError('campaign overlay CRC mismatch') from error
                raise ValueError(f'damaged campaign overlay: {error}') from error
            except DAMAGED as error:
                raise ValueError(f'damaged campaign overlay: {error}') from error


def core_identity(core):
    """Return (checkpoint key, shipped-bytes hash) for a native core.

    Developer ID signing rewrites the core's bytes but not its code, and records
    the pre-signing hash in the adjacent build receipt. That identity is used
    only when the receipt's trace_sha256 pins exactly these shipped bytes (the
    receipt the core loader trusts, itself hash-checked by the signed payload
    manifest); anything else falls back to the bytes themselves."""
    actual = sha(Path(core).read_bytes())
    try: receipt = json.loads(read_bounded(Path(core).with_suffix('.json'), 65536))
    except (OSError, ValueError): return actual, actual
    if not isinstance(receipt, dict) or receipt.get('trace_sha256') != actual: return actual, actual
    unsigned = receipt.get('unsigned_trace_sha256')
    if isinstance(unsigned, str) and re.fullmatch('[0-9a-f]{64}', unsigned): return unsigned, actual
    return actual, actual


class StateStore:
    def __init__(self, saves, core, content, backend, overlay=None):
        # Checked before resolve(), which would follow a link or junction at the
        # saves folder itself. Ancestors are the launcher's to police (system
        # paths such as macOS /var are links), not the store's.
        if is_link(saves) or is_link(Path(saves) / 'states'):
            raise ValueError('state directory must not be a symlink or junction')
        self.root = Path(saves).resolve() / 'states'
        if is_link(self.root): raise ValueError('state directory must not be a symlink or junction')
        _guard(self.root, directory=True)
        _guard(Path(overlay or saves) / (Path(content).stem + '.pure.zip'))
        self.root.mkdir(parents=True, exist_ok=True)
        identity, actual = core_identity(core)
        self.compatibility = {'schema': 1, 'backend': backend,
            'core_sha256': identity, 'content_sha256': sha(Path(content).read_bytes()),
            'platform': sys.platform, 'machine': platform.machine(),
            'byteorder': sys.byteorder, 'pointer_bits': struct.calcsize('P') * 8,
            'options': 'abrams-ega-normal-386-3000-v1'}
        # Slots written before checkpoints used the pre-signing identity were
        # keyed on these exact signed bytes; they remain readable.
        self.accepted = [self.compatibility, self.compatibility | {'core_sha256': actual}]
        # A snapshot session keeps its slots here but its live overlay elsewhere.
        if is_link(overlay or saves): raise ValueError('campaign overlay folder must not be a symlink or junction')
        self.disk = Path(overlay or saves).resolve() / (Path(content).stem + '.pure.zip')
        if is_link(self.disk): raise ValueError('campaign overlay must not be a symlink or junction')
        self._slot_cache = {}
        # A previous run cannot attest which load last updated recovery.
        self.recovery_current = False
        self.undo_unavailable = False

    def path(self, slot):
        if type(slot) is not int or not 0 <= slot <= 5: raise ValueError('slot must be 0 to 5')
        path = self.root / f'slot-{slot}.zip'
        if is_link(path): raise ValueError('slot must not be a symlink or junction')
        return path

    def _parse_archive(self, raw):
        try:
            with zipfile.ZipFile(io.BytesIO(raw)) as archive:
                infos = archive.infolist()
                names = {i.filename for i in infos}
                if (len(infos) != len(names) or not {*LIMITS, 'manifest.json'} <= names
                        or names - {*LIMITS, *OPTIONAL_LIMITS, 'manifest.json'}):
                    raise ValueError('invalid checkpoint members')
                member_limits = LIMITS | OPTIONAL_LIMITS
                for item in infos:
                    if item.file_size > member_limits.get(item.filename, 65536) or item.flag_bits & 1:
                        raise ValueError('checkpoint member exceeds limit or is encrypted')
                manifest = _metadata(_read_member(archive, 'manifest.json', 65536))
                if (not isinstance(manifest, dict) or not isinstance(manifest.get('saved_at'), str)
                        or not isinstance(manifest.get('program'), str)):
                    raise ValueError('invalid checkpoint manifest')
                compat = manifest.get('compatibility')
                if (not isinstance(compat, dict) or type(compat.get('schema')) is not int
                        or type(compat.get('pointer_bits')) is not int or compat not in self.accepted):
                    raise ValueError('Checkpoint belongs to a different core, game, or platform')
                files = {name: _read_member(archive, name, limit) for name, limit in member_limits.items() if name in names}
        except DAMAGED as error: raise ValueError(f'damaged checkpoint: {error}') from error
        if not files['state.bin']: raise ValueError('empty native checkpoint')
        expected_files = {name: {'size': len(data), 'sha256': sha(data)} for name, data in files.items()}
        manifest_files = manifest.get('files')
        if (not isinstance(manifest_files, dict)
                or not all(isinstance(entry, dict) and type(entry.get('size')) is int for entry in manifest_files.values())
                or manifest_files != expected_files):
            raise ValueError('Checkpoint integrity check failed')
        resume = _metadata(files['resume.json'])
        if (not isinstance(resume, dict) or type(resume.get('frame')) is not int or resume['frame'] < 0
                or type(resume.get('sequence')) is not int or resume['sequence'] < 0
                or not isinstance(resume.get('keys'), list) or len(resume['keys']) > 16
                or not isinstance(resume.get('packet'), dict)
                or not isinstance(resume.get('ram_sha256'), str)
                or len(resume['ram_sha256']) != 64
                or any(c not in '0123456789abcdef' for c in resume['ram_sha256'])
                or any(not isinstance(k, str) for k in resume['keys'])
                or len(set(resume['keys'])) != len(resume['keys'])):
            raise ValueError('invalid checkpoint resume metadata')
        _check_presentation(resume['packet'], resume['sequence'])
        validate_disk(files['campaign.zip'])
        return manifest, files

    def read(self, slot, previous=False):
        path = self.path(slot)
        if previous:
            # The archive write() kept when this numbered slot was overwritten.
            if not 1 <= slot <= 5: raise ValueError('Only numbered slots keep an overwritten archive')
            path = path.with_suffix('.previous.zip')
            if is_link(path): raise ValueError('slot must not be a symlink or junction')
        if not path.exists(): raise ValueError(f'Slot {slot} has no overwritten archive' if previous else f'Slot {slot} is empty')
        raw = read_bounded(path, sum(LIMITS.values()) + sum(OPTIONAL_LIMITS.values()) + 65536)
        return self._parse_archive(raw)

    def write(self, slot, capture):
        target = self.path(slot)
        files = {name: read_bounded(Path(capture) / name, limit) for name, limit in LIMITS.items()}
        files.update({name: read_bounded(Path(capture) / name, limit)
                      for name, limit in OPTIONAL_LIMITS.items() if (Path(capture) / name).exists()})
        validate_disk(files['campaign.zip'])
        resume = _metadata(files['resume.json'])
        if not isinstance(resume, dict) or not isinstance(resume.get('packet'), dict):
            raise ValueError('invalid checkpoint resume metadata')
        packet = resume['packet']
        _check_presentation(packet, resume.get('sequence'))
        program = packet.get('program') or {}
        manifest = {'compatibility': self.compatibility, 'saved_at': time.strftime('%Y-%m-%d %H:%M:%S', time.localtime()),
                    'program': program.get('name', 'Original game'), 'sequence': resume.get('sequence'),
                    'files': {name: {'size': len(data), 'sha256': sha(data)} for name, data in files.items()}}
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
            archive.writestr('manifest.json', json.dumps(manifest))
            for name, raw in files.items(): archive.writestr(name, raw)
        payload = buffer.getvalue()
        self._parse_archive(payload)
        # Only numbered slots offer their overwritten archive. Recovery slot 0 is
        # replaced on every load and its predecessor is never listed or read.
        with _staged(target, payload) as staged:
            overwritten = None
            if slot and target.exists():
                try:
                    candidate = read_bounded(target, sum(LIMITS.values()) + sum(OPTIONAL_LIMITS.values()) + 65536)
                    self._parse_archive(candidate)
                    overwritten = candidate
                except ValueError:
                    pass  # Never rotate a damaged slot over a usable previous archive.
            if overwritten is None:
                _replace(staged, target)
                sync_parent(target.parent)
            else:
                self._rotate(target, staged, overwritten)
        self._slot_cache.pop(target, None)
        self._slot_cache.pop(target.with_suffix('.previous.zip'), None)
        self.read(slot)

    def _rotate(self, target, staged, overwritten):
        previous = target.with_suffix('.previous.zip')
        if is_link(previous): raise ValueError('slot must not be a symlink or junction')
        _guard(previous)
        # Keep both old names readable while staging. If rollback itself fails,
        # leave the durable copy in states/ for recovery, even on interruption.
        backup = None
        if previous.exists():
            old = read_bounded(previous, sum(LIMITS.values()) + sum(OPTIONAL_LIMITS.values()) + 65536)
            backup = _stage(previous, old, rollback=True)
            del old
        try:
            atomic_write(previous, overwritten)
            _replace(staged, target)
        except OSError:
            if backup:
                _replace(backup, previous)
            else:
                unlink_retry(previous)
            sync_parent(self.root)
            raise
        # After commit the new pair must stay together, even if fsync fails.
        sync_parent(self.root)
        if backup:
            try: unlink_retry(backup)
            except OSError as error:
                print(f'Slot saved; rollback copy retained at {backup}: {error}', file=sys.stderr)

    def _slot_metadata(self, slot, previous=False):
        path = self.root / (f'slot-{slot}.previous.zip' if previous else f'slot-{slot}.zip')
        if is_link(path):
            self._slot_cache.pop(path, None)
            raise ValueError('slot must not be a symlink or junction')
        try:
            info = os.lstat(path)
        except FileNotFoundError:
            self._slot_cache.pop(path, None)
            return None
        signature = (info.st_mtime_ns, info.st_size, getattr(info, 'st_ino', 0))
        cached = self._slot_cache.get(path)
        if cached is not None and cached[0] == signature:
            status, payload = cached[1], cached[2]
            if status == 'ok': return payload
            raise ValueError(payload)
        try:
            manifest, files = self.read(slot, previous=previous)
        except ValueError as error:
            message = str(error) or type(error).__name__
            self._slot_cache[path] = (signature, 'error', message)
            raise
        packet = _metadata(files['resume.json'])['packet']
        program = (packet.get('program') or {}).get('name', '')
        stage = {'START': 'Menu', 'BRIEF': 'Briefing', 'SIM': 'Simulation', 'END': 'Debrief'}.get(program, '')
        summary = {'saved_at': manifest['saved_at'], 'program': program, 'stage': stage}
        self._slot_cache[path] = (signature, 'ok', summary)
        return summary

    def slots(self):
        result = []
        for slot in range(6):
            row = {'slot': slot, 'exists': False, 'valid': False,
                   'label': 'Before last load' if slot == 0 else f'Slot {slot}'}
            try:
                path = self.root / f'slot-{slot}.zip'
                row['exists'] = path.exists() or is_link(path)
                if row['exists']:
                    summary = self._slot_metadata(slot, previous=False)
                    if summary is not None:
                        row.update(valid=True, **summary)
            # One damaged file must never break the listing (or the host that sends it).
            except Exception as error: row['message'] = str(error) or type(error).__name__
            # Listed only when it reads back whole; a damaged or incompatible
            # overwritten archive is simply absent and never affects the slot row.
            if slot:
                try:
                    summary = self._slot_metadata(slot, previous=True)
                    if summary is not None:
                        row.update({'previous_' + key: value for key, value in summary.items()})
                except Exception: pass
            else:
                earlier = row['valid'] and not self.recovery_current
                row.update(earlier_recovery=earlier, undo_unavailable=self.undo_unavailable)
                if earlier: row['label'] = 'Earlier recovery'
            result.append(row)
        return result

    def install_disk(self, raw):
        validate_disk(raw)
        if is_link(self.disk): raise ValueError('campaign overlay must not be a symlink or junction')
        if raw: atomic_write(self.disk, raw)
        elif self.disk.exists(): unlink_retry(self.disk)
