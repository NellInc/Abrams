import contextlib
import errno
import io
import json
from pathlib import Path
import os
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, patch
import zipfile
from tools.pc_bridge_host import validate_command
from tools.pc_state_store import StateStore, atomic_write, is_link, sha, sync_parent
from tools import pc_state_host


# --- clone-first copies: APFS clones on macOS, plain shutil elsewhere (rule: "Reference inputs; clone, never copy") ---
import shutil as _cc_shutil


def _cc_build():
    import ctypes
    import os
    import sys

    names = ('copyfile', 'copy', 'copy2', 'copytree')
    orig = {n: getattr(_cc_shutil, n) for n in names}
    clonefile = None
    if sys.platform == 'darwin':
        try:
            clonefile = ctypes.CDLL(None, use_errno=True).clonefile
            clonefile.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint32)
            clonefile.restype = ctypes.c_int
        except (OSError, AttributeError):
            clonefile = None
    umask = os.umask(0)
    os.umask(umask)

    def clone(name, src, dst, follow):
        # Clone only when shutil is unpatched, src is a regular file and dst does not exist yet; else plain shutil.
        if clonefile is None or any(getattr(_cc_shutil, n) is not orig[n] for n in names):
            return False  # a test has patched shutil: let the patched function handle it
        if os.path.lexists(dst) or not (os.path.isfile(src) and (follow or not os.path.islink(src))):
            return False
        if clonefile(os.fsencode(src), os.fsencode(dst), 0 if follow else 1) != 0:
            return False
        os.chflags(dst, 0, follow_symlinks=False)  # clones inherit the source's flags (e.g. uchg)
        if name == 'copy2':
            _cc_shutil.copystat(src, dst, follow_symlinks=follow)
        else:
            if name == 'copy':
                _cc_shutil.copymode(src, dst, follow_symlinks=follow)
            else:
                os.chmod(dst, 0o666 & ~umask)
            os.utime(dst, None)
        return True

    def copyfile(src, dst, *, follow_symlinks=True):
        if clone('copyfile', src, dst, follow_symlinks):
            return dst
        return getattr(_cc_shutil, 'copyfile')(src, dst, follow_symlinks=follow_symlinks)

    def make(name):
        def copier(src, dst, *, follow_symlinks=True):
            target = os.path.join(dst, os.path.basename(src)) if os.path.isdir(dst) else dst
            if clone(name, src, target, follow_symlinks):
                return target
            return getattr(_cc_shutil, name)(src, dst, follow_symlinks=follow_symlinks)
        return copier

    copy, copy2 = make('copy'), make('copy2')
    mapped = {orig['copy2']: copy2, orig['copy']: copy, orig['copyfile']: copyfile}

    def copytree(src, dst, *args, **kwargs):
        patched = any(getattr(_cc_shutil, n) is not orig[n] for n in names)
        if len(args) < 3 and not patched:  # copy_function not passed positionally; shutil not patched by a test
            fn = kwargs.get('copy_function', orig['copy2'])
            kwargs['copy_function'] = mapped.get(fn, fn)
        return getattr(_cc_shutil, 'copytree')(src, dst, *args, **kwargs)

    return copyfile, copy, copy2, copytree


_cc_copyfile, _cc_copy, _cc_copy2, _cc_copytree = _cc_build()
# --- end clone-first copies ---



class SaveStateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root/'core').write_bytes(b'core')
        (self.root/'game.zip').write_bytes(b'game')
        self.store = StateStore(self.root/'saves', self.root/'core', self.root/'game.zip', 'trace')
        self.capture = self.root/'capture'; self.capture.mkdir()
        (self.capture/'state.bin').write_bytes(b'native-state')
        (self.capture/'resume.json').write_text(json.dumps({'frame': 42, 'sequence': 1, 'keys': [],
            'packet': {'program': {'name': 'SIM'}}, 'ram_sha256': 'a'*64}))
        self.disk = io.BytesIO()
        with zipfile.ZipFile(self.disk, 'w') as z: z.writestr('ROSTER.DAT', b'campaign-A')
        (self.capture/'campaign.zip').write_bytes(self.disk.getvalue())

    def test_control_commands_are_strict(self):
        for op in ('save_state','load_state'):
            validate_command({'op': op, 'id': 0, 'slot': 1})
            for changes in ({'slot': True},{'slot':6},{'id': True},{'id':-1},{'extra': 1}):
                with self.assertRaises(ValueError): validate_command({'op':op,'id':1,'slot':1}|changes)
        validate_command({'op':'load_state','id':1,'slot':0})
        with self.assertRaises(ValueError): validate_command({'op':'save_state','id':1,'slot':0})
        # An overwritten archive exists only for numbered slots.
        validate_command({'op':'load_previous','id':1,'slot':1})
        validate_command({'op':'load_previous','id':1,'slot':5})
        for changes in ({'slot':0},{'slot':6},{'slot':True},{'id':-1},{'extra':1}):
            with self.assertRaises(ValueError): validate_command({'op':'load_previous','id':1,'slot':1}|changes)

    def test_windows_parent_sync_does_not_open_a_directory(self):
        with patch('tools.pc_state_store.os.name', 'nt'), patch('tools.pc_state_store.os.open') as opened:
            sync_parent(self.root)
        opened.assert_not_called()

    def test_atomic_replace_failure_preserves_previous_and_cleans_temporary(self):
        target = self.root / 'checkpoint'
        target.write_bytes(b'previous')
        with patch('tools.pc_state_store.os.replace', side_effect=PermissionError('busy destination')):
            with self.assertRaisesRegex(PermissionError, 'busy destination'):
                atomic_write(target, b'new')
        self.assertEqual(target.read_bytes(), b'previous')
        self.assertEqual(list(self.root.glob('.checkpoint-*')), [])

    def test_complete_roundtrip_previous_and_fixed_slots(self):
        self.store.write(1,self.capture)
        previous = self.store.path(1).read_bytes()
        _,files = self.store.read(1)
        self.assertEqual(files['campaign.zip'],self.disk.getvalue())
        (self.capture/'state.bin').write_bytes(b'changed')
        self.store.write(1,self.capture)
        self.assertEqual(self.store.path(1).with_suffix('.previous.zip').read_bytes(),previous)
        self.assertEqual(len(self.store.slots()),6)
        self.assertTrue(self.store.slots()[1]['valid'])
        with self.assertRaises(ValueError): self.store.read(2)
        with self.assertRaises(ValueError): self.store.path('../oops')

    def test_slot_listing_retries_transient_io_without_a_file_change(self):
        self.store.write(1, self.capture)
        self.store.write(1, self.capture)
        with patch.object(self.store, 'read', side_effect=OSError('busy')):
            row = self.store.slots()[1]
            self.assertFalse(row['valid'])
            self.assertIn('busy', row['message'])
            self.assertNotIn('previous_saved_at', row)
        row = self.store.slots()[1]
        self.assertTrue(row['valid'])
        self.assertIn('previous_saved_at', row)

    def test_overwritten_archive_is_listed_and_readable(self):
        self.assertNotIn('previous_saved_at', self.store.slots()[1])
        with patch('tools.pc_state_store.time.strftime', return_value='2026-10-15 09:00:00'):
            self.store.write(1, self.capture)
        first = self.store.read(1)
        (self.capture/'state.bin').write_bytes(b'changed')
        with patch('tools.pc_state_store.time.strftime', return_value='2026-10-15 10:00:00'):
            self.store.write(1, self.capture)
        row = self.store.slots()[1]
        self.assertEqual((row['saved_at'], row['previous_saved_at']), ('2026-10-15 10:00:00', first[0]['saved_at']))
        self.assertEqual(self.store.read(1, previous=True)[1], first[1])
        self.assertEqual(self.store.read(1)[1]['state.bin'], b'changed')
        for slot in (0, 2):
            with self.assertRaises(ValueError): self.store.read(slot, previous=True)
        self.assertNotIn('previous_saved_at', self.store.slots()[0])
        # A damaged archive is unlisted; the live slot row and the listing are unaffected.
        self.store.path(1).with_suffix('.previous.zip').write_bytes(b'not an archive')
        rows = self.store.slots()
        self.assertEqual(len(rows), 6)
        self.assertNotIn('previous_saved_at', rows[1])
        self.assertTrue(rows[1]['valid'])
        self.assertNotIn('message', rows[1])
        with self.assertRaises(ValueError): self.store.read(1, previous=True)

    def test_damaged_slot_never_replaces_its_overwritten_archive(self):
        self.store.write(1, self.capture)
        (self.capture/'state.bin').write_bytes(b'second')
        self.store.write(1, self.capture)
        kept = self.store.path(1).with_suffix('.previous.zip').read_bytes()
        self.store.path(1).write_bytes(b'damaged by a partial copy')
        (self.capture/'state.bin').write_bytes(b'third')
        self.store.write(1, self.capture)
        self.assertEqual(self.store.read(1)[1]['state.bin'], b'third')
        self.assertEqual(self.store.path(1).with_suffix('.previous.zip').read_bytes(), kept)
        self.assertIn('previous_saved_at', self.store.slots()[1])

    def test_failed_save_keeps_slot_and_overwritten_archive(self):
        self.store.write(1, self.capture)
        (self.capture/'state.bin').write_bytes(b'second')
        self.store.write(1, self.capture)
        live = self.store.path(1).read_bytes()
        kept = self.store.path(1).with_suffix('.previous.zip').read_bytes()
        (self.capture/'state.bin').write_bytes(b'third')
        real_mkstemp, real_fsync = tempfile.mkstemp, os.fsync
        new_slot = set()
        def staged(*args, **kwargs):
            fd, name = real_mkstemp(*args, **kwargs)
            if Path(name).name.startswith('.slot-1.zip-'): new_slot.add(fd)
            return fd, name
        def full_disk(fd):
            # Only the new save's bytes fail to reach the disk.
            if fd in new_slot: raise OSError(errno.ENOSPC, 'No space left on device')
            return real_fsync(fd)
        with patch('tools.pc_state_store.tempfile.mkstemp', side_effect=staged), \
                patch('tools.pc_state_store.os.fsync', side_effect=full_disk):
            with self.assertRaises(OSError): self.store.write(1, self.capture)
        self.assertEqual(self.store.path(1).read_bytes(), live)
        self.assertEqual(self.store.path(1).with_suffix('.previous.zip').read_bytes(), kept)
        self.assertEqual(list(self.store.root.glob('.slot-1*')), [])

    def test_failed_commit_rolls_back_first_and_later_rotations(self):
        target = self.store.path(1)
        previous = target.with_suffix('.previous.zip')
        replace = os.replace
        def busy(src, dst):
            if dst == target: raise OSError('busy')
            return replace(src, dst)
        for value in (b'first', b'second'):
            (self.capture/'state.bin').write_bytes(value)
            self.store.write(1, self.capture)
            before = {p.name: p.read_bytes() for p in self.store.root.iterdir()}
            (self.capture/'state.bin').write_bytes(b'new')
            with patch('tools.pc_state_store.os.replace', side_effect=busy):
                with self.assertRaisesRegex(OSError, 'busy'): self.store.write(1, self.capture)
            self.assertEqual({p.name: p.read_bytes() for p in self.store.root.iterdir()}, before)

        def busy_rollback(src, dst):
            if str(src).endswith('.rollback'): raise OSError('rollback failed')
            return busy(src, dst)
        with patch('tools.pc_state_store.os.replace', side_effect=busy_rollback):
            with self.assertRaisesRegex(OSError, 'rollback failed'): self.store.write(1, self.capture)
        backup, = self.store.root.glob('*.rollback')
        self.assertEqual(backup.read_bytes(), before[previous.name])
        self.assertEqual(target.read_bytes(), before[target.name])

    def test_unreadable_slot_survives_and_cleanup_fault_does_not_undo_commit(self):
        from tools.pc_state_store import read_bounded
        target = self.store.path(1)
        def unreadable(path, limit):
            if path == target: raise PermissionError('unreadable')
            return read_bounded(path, limit)
        self.store.write(1, self.capture)
        (self.capture/'state.bin').write_bytes(b'second')
        with patch('tools.pc_state_store.read_bounded', side_effect=unreadable):
            with self.assertRaisesRegex(PermissionError, 'unreadable'): self.store.write(1, self.capture)
        self.assertEqual(self.store.read(1)[1]['state.bin'], b'native-state')
        self.store.write(1, self.capture)
        (self.capture/'state.bin').write_bytes(b'third')
        with patch('tools.pc_state_store.unlink_retry', side_effect=OSError('locked')), contextlib.redirect_stderr(io.StringIO()) as log:
            self.store.write(1, self.capture)
        self.assertIn('rollback copy retained', log.getvalue())
        self.assertEqual([self.store.read(1, old)[1]['state.bin'] for old in (False, True)], [b'third', b'second'])

    def test_directory_sync_failure_keeps_the_matching_pair(self):
        for state in (b'first', b'second'):
            (self.capture/'state.bin').write_bytes(state)
            self.store.write(1, self.capture)
        (self.capture/'state.bin').write_bytes(b'third')
        for fail_at, pair in ((1, [b'second', b'first']), (2, [b'second', b'first']), (3, [b'third', b'second'])):
            # Order: sync rollback backup, previous archive, committed target.
            errors = [None] * (fail_at - 1) + [OSError('sync failed'), None]
            with patch('tools.pc_state_store.sync_parent', side_effect=errors):
                with self.assertRaisesRegex(OSError, 'sync failed'): self.store.write(1, self.capture)
            self.assertEqual([self.store.read(1, old)[1]['state.bin'] for old in (False, True)], pair)

    def test_invalid_packet_numbers_cannot_rotate_a_good_slot(self):
        self.store.write(1, self.capture)
        metadata = self.capture/'resume.json'
        original = metadata.read_text()
        for token in ('NaN', '-Infinity', '1e999'):
            metadata.write_text(original.replace('"packet": {', '"packet": {"bad":' + token + ','))
            with self.assertRaisesRegex(ValueError, 'non-finite'): self.store.write(1, self.capture)
        self.assertEqual(self.store.read(1)[1]['resume.json'], original.encode())
        self.assertFalse(self.store.path(1).with_suffix('.previous.zip').exists())

    def test_checkpoint_accepts_held_frame_but_not_invalid_presentation_fields(self):
        path = self.capture/'resume.json'
        resume = json.loads(path.read_bytes())
        held = dict(type='ready', id=-1, program=None, state=None, presentation={}, audio={},
                    sequence=1, fps=59.92, held_frame=True, timeline_reset=True)
        path.write_text(json.dumps(resume | {'packet': held}))
        self.store.write(1, self.capture)
        previous = self.store.path(1).read_bytes()
        for fields in ({'presentation': []}, {'audio': None}, {'state': False}, {'program': {'name': []}},
                       {'sequence': True}, {'sequence': 1.5}, {'sequence': 2}, {'fps': False}, {'fps': 0},
                       {'fps': -1}, {'fps': 5e-324}, {'fps': 10**400}, {'original_exited': 'false'},
                       {'held_frame': 1}, {'timeline_reset': 'no'}, {'slots': []}, {'storage_warning': 'bad'},
                       {'rgb_same': True}, {'rgb_raw': False}, {'rgb_bytes': []}, {'static_wire_geometry': {}},
                       {'restored': {}}):
            with self.subTest(fields=fields):
                path.write_text(json.dumps(resume | {'packet': held | fields}))
                with self.assertRaisesRegex(ValueError, 'checkpoint presentation'):
                    self.store.write(1, self.capture)
                self.assertEqual(self.store.path(1).read_bytes(), previous)
        self.assertFalse(self.store.path(1).with_suffix('.previous.zip').exists())
        self.assertEqual(json.loads(self.store.read(1)[1]['resume.json'])['packet'], held)

    def test_source_guard_before_native_and_checkpoint_writes(self):
        from tools.pc_reference_core import PcReferenceCore
        from tools.source_guard import inside_source
        def guard(path): return inside_source(path, self.root)
        library, game = self.root/'core', self.root/'game.zip'
        output = self.root/'GAME'/'saves'
        with patch('tools.pc_reference_core.inside_source', guard), patch('tools.pc_state_store.inside_source', guard):
            with self.assertRaisesRegex(ValueError, 'original sources'):
                PcReferenceCore(library, game, output, expected_sha256=sha(b'core'))
            with self.assertRaisesRegex(ValueError, 'original sources'):
                PcReferenceCore.__new__(PcReferenceCore).dump(output)
            with self.assertRaisesRegex(ValueError, 'original sources'):
                StateStore(output, library, game, 'trace')
            with self.assertRaisesRegex(ValueError, 'original sources'):
                StateStore(self.root/'other', library, game, 'trace', overlay=output)
            with self.assertRaisesRegex(ValueError, 'original sources'):
                atomic_write(output, b'protected')
        self.assertFalse(output.parent.exists())

    @unittest.skipUnless(hasattr(os, 'mkfifo'), 'requires POSIX file types')
    def test_special_slots_never_block_listing_or_get_replaced(self):
        current = self.store.path(1)
        previous = current.with_suffix('.previous.zip')
        recovery = self.store.path(0)
        for path in (current, previous, recovery):
            os.mkfifo(path)
        # A regression must fail this test rather than block the test runner.
        with patch.object(Path, 'open', side_effect=AssertionError('opened pipe')), \
                patch('tools.pc_state_store.open', create=True, side_effect=AssertionError('opened pipe')):
            rows = self.store.slots()
            for index in (0, 1):
                self.assertFalse(rows[index]['valid'])
                self.assertIn('regular file', rows[index]['message'])
            with self.assertRaisesRegex(OSError, 'regular file'):
                self.store.read(1, previous=True)
        for index in (0, 1):
            with self.assertRaisesRegex(ValueError, 'non-regular'):
                self.store.write(index, self.capture)
        self.assertTrue(all(p.is_fifo() for p in (current, previous, recovery)))
        # Reach rotation with a valid current archive and only the backup blocked.
        self.store.write(2, self.capture)
        latest = self.store.path(2)
        backup = latest.with_suffix('.previous.zip')
        os.mkfifo(backup)
        before = latest.read_bytes()
        with self.assertRaisesRegex(ValueError, 'non-regular'):
            self.store.write(2, self.capture)
        self.assertEqual(latest.read_bytes(), before)
        self.assertTrue(backup.is_fifo())

    def test_overlay_and_session_lock_preserve_linked_files(self):
        from tools.pc_bridge_host import lock_saves
        from tools.pc_reference_core import PcReferenceCore
        keep = self.root/'other'
        keep.write_bytes(b'preserve')
        saves = self.store.disk.parent
        os.link(keep, self.store.disk)
        os.link(keep, saves/'.abrams-session.lock')
        with self.assertRaisesRegex(ValueError, 'linked'):
            lock_saves(saves).close()
        with self.assertRaisesRegex(ValueError, 'linked'):
            PcReferenceCore(self.root/'core', self.root/'game.zip', saves, expected_sha256=sha(b'core'))
        with self.assertRaisesRegex(ValueError, 'linked'):
            StateStore(saves, self.root/'core', self.root/'game.zip', 'trace')
        for data in (b'', self.disk.getvalue()):
            with self.assertRaisesRegex(ValueError, 'linked'):
                self.store.install_disk(data)
            self.assertTrue(self.store.disk.samefile(keep))
        self.assertEqual(keep.read_bytes(), b'preserve')

    def test_recovery_slot_keeps_no_unreachable_archive(self):
        self.store.write(0, self.capture)
        (self.capture/'state.bin').write_bytes(b'changed')
        self.store.write(0, self.capture)
        self.assertEqual(self.store.read(0)[1]['state.bin'], b'changed')
        self.assertFalse(self.store.path(0).with_suffix('.previous.zip').exists())
        self.assertNotIn('previous_saved_at', self.store.slots()[0])

    def test_overwritten_archive_lists_without_a_live_slot(self):
        self.store.write(1, self.capture)
        self.store.write(1, self.capture)
        self.store.path(1).unlink()
        row = self.store.slots()[1]
        self.assertEqual(row['exists'], False)
        self.assertIn('previous_saved_at', row)

    def test_symlinked_overwritten_archive_rejected(self):
        self.store.write(1, self.capture)
        self.store.path(1).with_suffix('.previous.zip').symlink_to(self.store.path(1))
        with self.assertRaisesRegex(ValueError, 'symlink'): self.store.read(1, previous=True)
        self.assertNotIn('previous_saved_at', self.store.slots()[1])

    def rewrite(self, edit):
        with zipfile.ZipFile(self.store.path(1)) as z: files = {name:z.read(name) for name in z.namelist()}
        edit(files)
        with zipfile.ZipFile(self.store.path(1),'w') as z:
            for name,data in files.items(): z.writestr(name,data)

    def test_optional_observer_roundtrip_and_integrity(self):
        # Old schema-1 archives stay readable without an observer companion.
        self.store.write(1, self.capture)
        self.assertNotIn('observer.bin', self.store.read(1)[1])
        (self.capture/'observer.bin').write_bytes(b'host-only-observer')
        self.store.write(1, self.capture)
        self.assertEqual(self.store.read(1)[1]['observer.bin'], b'host-only-observer')
        self.rewrite(lambda files: files.update({'observer.bin': b'changed'}))
        with self.assertRaisesRegex(ValueError, 'integrity'): self.store.read(1)

    def test_observer_is_bounded(self):
        (self.capture/'observer.bin').write_bytes(bytes(2 * 1024 * 1024 + 1))
        with self.assertRaisesRegex(ValueError, 'size limit'): self.store.write(1, self.capture)
        self.assertFalse(self.store.path(1).exists())

    def test_corruption_rejected(self):
        self.store.write(1,self.capture)
        self.rewrite(lambda files: files.update({'state.bin': b'tampered'}))
        with self.assertRaisesRegex(ValueError,'integrity'): self.store.read(1)
        self.assertFalse(self.store.slots()[1]['valid'])

    def damage(self, member, edit):
        # Damage the stored bytes in place (no re-zip), as disk or sync faults do.
        raw = bytearray(self.store.path(1).read_bytes())
        with zipfile.ZipFile(io.BytesIO(bytes(raw))) as z: info = z.getinfo(member)
        edit(raw, info)
        self.store.path(1).write_bytes(bytes(raw))

    def test_damaged_deflate_stream_is_an_invalid_slot_not_a_crash(self):
        (self.capture/'state.bin').write_bytes(b'native-state' * 512)
        def flip(raw, info):
            name, extra = struct.unpack('<HH', raw[info.header_offset+26:info.header_offset+30])
            start = info.header_offset + 30 + name + extra
            for k in range(2): raw[start+k] ^= 0xFF  # zlib.error: invalid code lengths set
        for member in ('state.bin', 'manifest.json'):
            self.store.write(1, self.capture)
            self.damage(member, flip)
            with self.assertRaisesRegex(ValueError, 'damaged checkpoint'): self.store.read(1)
            row = self.store.slots()[1]
            self.assertEqual((row['exists'], row['valid']), (True, False))
            self.assertIn('damaged checkpoint', row['message'])

    def test_unknown_compression_method_is_an_invalid_slot(self):
        self.store.write(1, self.capture)
        def method(raw, info):
            at = raw.find(b'PK\x01\x02')
            while at >= 0:
                if raw[at+46:at+46+struct.unpack('<H', raw[at+28:at+30])[0]] == b'state.bin':
                    raw[at+10:at+12] = struct.pack('<H', 99)
                at = raw.find(b'PK\x01\x02', at + 4)
        self.damage('state.bin', method)
        with self.assertRaisesRegex(ValueError, 'damaged checkpoint'): self.store.read(1)
        self.assertFalse(self.store.slots()[1]['valid'])

    def test_incompatible_rejected(self):
        self.store.write(1,self.capture)
        (self.root/'core').write_bytes(b'new core')
        new = StateStore(self.root/'saves',self.root/'core',self.root/'game.zip','trace')
        with self.assertRaisesRegex(ValueError,'different core'): new.read(1)

    def resign(self, raw, receipt):
        # Re-signing rewrites the core's bytes; the build receipt pins them.
        (self.root/'core').write_bytes(raw)
        (self.root/'core.json').write_text(json.dumps(receipt))
        return StateStore(self.root/'saves',self.root/'core',self.root/'game.zip','trace')

    def test_resigned_unchanged_core_keeps_checkpoints(self):
        signed = self.resign(b'core-signed-1', {'trace_sha256': sha(b'core-signed-1'), 'unsigned_trace_sha256': 'c'*64})
        signed.write(1, self.capture)
        self.assertEqual(signed.read(1)[0]['compatibility']['core_sha256'], 'c'*64)
        again = self.resign(b'core-signed-2', {'trace_sha256': sha(b'core-signed-2'), 'unsigned_trace_sha256': 'c'*64})
        self.assertEqual(again.read(1)[1]['state.bin'], b'native-state')
        self.assertTrue(again.slots()[1]['valid'])
        changed = self.resign(b'core-signed-3', {'trace_sha256': sha(b'core-signed-3'), 'unsigned_trace_sha256': 'd'*64})
        with self.assertRaisesRegex(ValueError, 'different core'): changed.read(1)
        self.assertFalse(changed.slots()[1]['valid'])

    def test_unsigned_build_saves_load_in_its_signed_release(self):
        # The pre-signing identity is the unsigned build's own byte hash.
        self.store.write(1, self.capture)
        signed = self.resign(b'core-signed', {'trace_sha256': sha(b'core-signed'), 'unsigned_trace_sha256': sha(b'core')})
        self.assertTrue(signed.slots()[1]['valid'])

    def test_slots_keyed_on_signed_bytes_stay_readable(self):
        # Written by this same signed core before keys used the pre-signing identity.
        legacy = self.resign(b'core-signed', {'trace_sha256': sha(b'core-signed')})
        legacy.write(1, self.capture)
        self.assertEqual(legacy.read(1)[0]['compatibility']['core_sha256'], sha(b'core-signed'))
        current = self.resign(b'core-signed', {'trace_sha256': sha(b'core-signed'), 'unsigned_trace_sha256': 'c'*64})
        self.assertTrue(current.slots()[1]['valid'])
        other = self.resign(b'core-other', {'trace_sha256': sha(b'core-other'), 'unsigned_trace_sha256': 'c'*64})
        with self.assertRaisesRegex(ValueError, 'different core'): other.read(1)

    def test_unauthenticated_identity_is_ignored(self):
        self.resign(b'core-signed', {'trace_sha256': sha(b'core-signed'), 'unsigned_trace_sha256': 'c'*64}).write(1, self.capture)
        # A receipt that does not pin the shipped bytes, or a malformed identity, earns no compatibility.
        for raw, receipt in ((b'core-forged', {'trace_sha256': sha(b'core-signed'), 'unsigned_trace_sha256': 'c'*64}),
                             (b'core-forged', {'trace_sha256': sha(b'core-forged'), 'unsigned_trace_sha256': 'C'*64}),
                             (b'core-forged', {'trace_sha256': sha(b'core-forged'), 'unsigned_trace_sha256': ['c'*64]}),
                             (b'core-forged', ['not', 'a', 'receipt'])):
            store = self.resign(raw, receipt)
            self.assertEqual(store.compatibility['core_sha256'], sha(b'core-forged'))
            with self.assertRaisesRegex(ValueError, 'different core'): store.read(1)
        (self.root/'core.json').write_text('{damaged')
        store = StateStore(self.root/'saves',self.root/'core',self.root/'game.zip','trace')
        self.assertEqual(store.compatibility['core_sha256'], sha(b'core-forged'))

    def test_duplicate_and_unknown_members_rejected(self):
        self.store.write(1,self.capture)
        with zipfile.ZipFile(self.store.path(1),'a') as z: z.writestr('../bad',b'no')
        with self.assertRaisesRegex(ValueError,'members'): self.store.read(1)

    def test_disk_install_preserves_other_user_files(self):
        other = self.store.disk.with_name('other-game.pure.zip'); other.write_bytes(b'other')
        self.store.install_disk(self.disk.getvalue())
        self.assertEqual(self.store.disk.read_bytes(),self.disk.getvalue())
        self.store.install_disk(b'')
        self.assertFalse(self.store.disk.exists())
        self.assertEqual(other.read_bytes(),b'other')

    def test_symlink_slot_and_overlay_rejected(self):
        target = self.root/'original'; target.write_bytes(b'original')
        self.store.path(1).symlink_to(target)
        with self.assertRaisesRegex(ValueError,'symlink'): self.store.read(1)
        self.store.disk.symlink_to(target)
        with self.assertRaisesRegex(ValueError,'symlink'): self.store.install_disk(self.disk.getvalue())
        self.assertEqual(target.read_bytes(),b'original')

    def test_linked_saves_or_state_folder_rejected_before_resolve(self):
        real = self.root/'elsewhere'; (real/'states').mkdir(parents=True)
        (self.root/'linked').symlink_to(real, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'symlink or junction'):
            StateStore(self.root/'linked', self.root/'core', self.root/'game.zip', 'trace')
        (self.root/'plain').mkdir()
        (self.root/'plain'/'states').symlink_to(real/'states', target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'symlink or junction'):
            StateStore(self.root/'plain', self.root/'core', self.root/'game.zip', 'trace')
        with self.assertRaisesRegex(ValueError, 'symlink or junction'):
            StateStore(self.root/'saves', self.root/'core', self.root/'game.zip', 'trace', overlay=self.root/'linked')
        self.assertEqual(list((real/'states').iterdir()), [])

    def test_junction_counts_as_a_link_but_other_reparse_points_do_not(self):
        target = self.root/'folder'; target.mkdir()
        real = os.lstat(target)
        def fake(tag, attributes=stat.FILE_ATTRIBUTE_REPARSE_POINT):
            return SimpleNamespace(st_mode=real.st_mode, st_file_attributes=attributes, st_reparse_tag=tag)
        for tag, expected in ((0xA0000003, True), (0xA000000C, True), (0x9000001A, False), (0, False)):
            with self.subTest(tag=hex(tag)), patch('tools.pc_state_store.os.lstat', return_value=fake(tag)):
                self.assertIs(is_link(target), expected)
        with patch('tools.pc_state_store.os.lstat', return_value=fake(0xA0000003, 0)):
            self.assertFalse(is_link(target))  # the tag alone, without the reparse attribute
        self.assertFalse(is_link(self.root/'missing'))

    def test_unsafe_disk_member_rejected_before_replace(self):
        self.store.disk.write_bytes(self.disk.getvalue())
        bad = io.BytesIO()
        with zipfile.ZipFile(bad,'w') as z: z.writestr('../outside',b'bad')
        with self.assertRaisesRegex(ValueError,'unsafe'): self.store.install_disk(bad.getvalue())
        self.assertEqual(self.store.disk.read_bytes(),self.disk.getvalue())

    def test_bounded_zip_reads_reject_forged_headers_and_bad_crc(self):
        # Corrupt the CRC stored in the local and central headers.
        raw_disk = bytearray(self.disk.getvalue())
        with zipfile.ZipFile(io.BytesIO(bytes(raw_disk))) as z:
            info = z.getinfo('ROSTER.DAT')
        crc_bytes = struct.pack('<I', info.CRC)
        bad_crc = struct.pack('<I', info.CRC ^ 1)
        corrupted = bytes(raw_disk).replace(crc_bytes, bad_crc)
        with self.assertRaisesRegex(ValueError, 'CRC mismatch'):
            self.store.install_disk(corrupted)
        # Over-limit archive is rejected before touching the live overlay.
        big = io.BytesIO()
        with zipfile.ZipFile(big, 'w', compression=zipfile.ZIP_DEFLATED) as z:
            z.writestr('ROSTER.DAT', b'A' * 2048)
        with patch('tools.pc_state_store.MAX_DISK', 1024):
            with self.assertRaisesRegex(ValueError, 'expands beyond size limit'):
                self.store.install_disk(big.getvalue())
        # A spoofed header claiming 0 bytes fails on every Python runtime (by
        # streaming cap on Python <=3.13 or truncated-read CRC mismatch on 3.14+).
        spoofed = bytearray(big.getvalue())
        with zipfile.ZipFile(io.BytesIO(bytes(spoofed))) as z:
            info = z.getinfo('ROSTER.DAT')
        spoofed[info.header_offset + 22:info.header_offset + 26] = struct.pack('<I', 0)
        cd = spoofed.find(b'PK\x01\x02')
        spoofed[cd + 24:cd + 28] = struct.pack('<I', 0)
        with patch('tools.pc_state_store.MAX_DISK', 1024):
            with self.assertRaisesRegex(ValueError, 'expands beyond size limit|CRC mismatch'):
                self.store.install_disk(bytes(spoofed))
        # _read_member enforces the hard streaming byte cap independent of ZIP headers.
        from tools.pc_state_store import _read_member
        fake_archive = SimpleNamespace(open=lambda _name: io.BytesIO(b'x' * 32))
        self.assertEqual(_read_member(fake_archive, 'state.bin', 32), b'x' * 32)
        with self.assertRaisesRegex(ValueError, 'exceeds limit'):
            _read_member(fake_archive, 'state.bin', 16)


class FakeWorker:
    """Stands in for the native worker subprocess; no emulator or guest memory."""
    killed = False
    process = SimpleNamespace(returncode=0)
    def __init__(self, argv, lock, resume=None):
        self.argv, self.resume, self.closed = argv, resume, False
        # What a resume worker would find in its workspace when it starts.
        self.files = sorted(p.name for p in Path(resume).iterdir()) if resume else None
        self.state = (Path(resume)/'state.bin').read_bytes() if resume else None
        self.ready = {'type': 'ready', 'id': -1}
        type(self).made.append(self)
    def request(self, message):
        return type(self).reply(self, message)
    def close(self):
        self.closed = True
        if type(self).close_error and self is type(self).made[0]: raise type(self).close_error


class SupervisorCheckpointTests(unittest.TestCase):
    setUp = SaveStateTests.setUp

    SAVE = {'op': 'save_state', 'id': 7, 'slot': 1}
    STEP = {'op': 'step', 'id': 8, 'frames': 1, 'keys': []}
    QUIT = {'op': 'quit'}

    def session(self, reply, commands, close_error=None, args=None, store=None, base=None):
        worker = type('Worker', (base or FakeWorker,), {'made': [], 'reply': staticmethod(reply), 'close_error': close_error})
        stdin = io.StringIO(''.join(json.dumps(command) + '\n' for command in commands))
        args = args or SimpleNamespace(saves=self.root/'saves', core=self.root/'core', content=self.root/'game.zip', backend='trace')
        out, err, raised = io.StringIO(), io.StringIO(), None
        with patch.object(pc_state_host, 'Worker', worker), patch.object(pc_state_host, 'StateStore', store or (lambda *a, **k: self.store)), \
                patch.object(sys, 'stdin', stdin), contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try: pc_state_host.supervise(args, [], lambda saves: MagicMock(), validate_command)
            except Exception as error: raised = error
        lines = [json.loads(line) for line in out.getvalue().splitlines()]
        self.assertEqual(lines[0]['type'], 'ready')
        return lines, worker.made, err.getvalue(), raised

    def supervise(self, reply, close_error=None):
        lines, made, err, raised = self.session(reply, [self.SAVE, self.QUIT], close_error)
        self.assertIsNone(raised)
        return lines[1], made, err

    def captured(self, message):
        for name in ('state.bin', 'resume.json'): _cc_copy(self.capture/name, Path(message['directory'])/name)
        return {'type': 'captured'}

    def test_malformed_current_presentation_cannot_capture_or_replace_previous(self):
        self.store.write(1, self.capture)
        path = self.store.path(1)
        first = path.read_bytes()
        (self.capture/'state.bin').write_bytes(b'newer')
        self.store.write(1, self.capture)
        # A correctly hashed archive can still carry a value the viewer cannot consume.
        manifest, files = self.store.read(1)
        resume = json.loads(files['resume.json'])
        resume['packet']['presentation'] = []
        raw = files['resume.json'] = json.dumps(resume).encode()
        manifest['files']['resume.json'] = {'size': len(raw), 'sha256': sha(raw)}
        with zipfile.ZipFile(path, 'w') as archive:
            archive.writestr('manifest.json', json.dumps(manifest))
            for name, data in files.items():
                archive.writestr(name, data)
        capture = MagicMock()
        load = {'op': 'load_state', 'id': 7, 'slot': 1}
        lines, made, _, raised = self.session(capture, [load, self.QUIT])
        self.assertIsNone(raised)
        self.assertFalse(lines[0]['slots'][1]['valid'])
        self.assertFalse(lines[1]['success'])
        self.assertIn('checkpoint presentation', lines[1]['message'])
        capture.assert_not_called()
        self.assertEqual(len(made), 1)
        self.store.write(1, self.capture)
        self.assertEqual(path.with_suffix('.previous.zip').read_bytes(), first)
        self.assertEqual(self.store.read(1, previous=True)[1]['state.bin'], b'native-state')

    def test_refused_capture_from_a_live_worker_leaves_no_workspace(self):
        reply = lambda worker, message: {'type': 'capture_error', 'message': 'The original game is not ready for a checkpoint yet'}
        result, made, _ = self.supervise(reply)
        self.assertEqual((result['type'], result['success'], result['message']), ('state_result', False, 'The original game is not ready for a checkpoint yet'))
        self.assertEqual(len(made), 1)  # the session carried on with the same live worker
        self.assertEqual(list(self.store.root.glob('.capture-*')), [])
        self.assertFalse(self.store.path(1).exists())

    def test_worker_death_during_capture_stops_visibly_and_keeps_the_workspace(self):
        def reply(worker, message):
            if message['op'] == '_capture': raise RuntimeError('Original-game worker ended before replying')
            raise BrokenPipeError(32, 'Broken pipe')  # a dead worker's stdin
        lines, made, _, raised = self.session(reply, [self.SAVE, self.STEP, self.QUIT])
        # The dead worker is never kept: no step reaches it, and the client is
        # told why instead of the host exiting silently.
        self.assertIsInstance(raised, RuntimeError)
        self.assertEqual([line['type'] for line in lines], ['ready', 'error'])
        self.assertIn('Checkpoint recovery failed', lines[-1]['message'])
        self.assertIn('ended before replying', lines[-1]['message'])
        self.assertEqual(len(made), 1)
        self.assertTrue(made[0].closed)
        self.assertEqual(len(list(self.store.root.glob('.capture-*'))), 1)
        self.assertFalse(self.store.path(1).exists())

    def test_worker_death_after_a_complete_capture_recovers_from_it(self):
        def reply(worker, message):
            if message['op'] == '_capture':
                self.captured(message)
                raise RuntimeError('detach failed after the capture was written')
            return {'type': 'sample', 'id': message['id']}
        lines, made, err, raised = self.session(reply, [self.SAVE, self.STEP, self.QUIT])
        self.assertIsNone(raised)
        self.assertEqual([line['type'] for line in lines], ['ready', 'state_result', 'sample'])
        self.assertTrue(lines[1]['success'], lines[1])
        self.assertEqual(len(made), 2)
        self.assertIn('campaign.zip', made[1].files)
        self.assertTrue(self.store.slots()[1]['valid'])
        self.assertIn('detach failed', err)
        self.assertEqual(list(self.store.root.glob('.capture-*')), [])

    def test_overlay_copy_failure_after_capture_resumes_the_untouched_overlay(self):
        self.store.disk.write_bytes(self.disk.getvalue())
        def fail(path, raw):
            if Path(path).name == 'campaign.zip': raise OSError(errno.ENOSPC, 'No space left on device')
        with patch.object(pc_state_host, 'atomic_write', side_effect=fail):
            result, made, _ = self.supervise(lambda worker, message: self.captured(message))
        self.assertFalse(result['success'])
        self.assertIn('No space left', result['message'])
        self.assertEqual(result['restored']['timeline_reset'], True)
        # The resume worker finds no overlay copy and so keeps the live one.
        self.assertEqual(len(made), 2)
        self.assertNotIn('campaign.zip', made[1].files)
        self.assertEqual(self.store.disk.read_bytes(), self.disk.getvalue())
        self.assertFalse(self.store.path(1).exists())

    def test_rollback_never_revalidates_the_live_overlay(self):
        # The capture flush leaves an overlay the store rejects, so the slot
        # write fails after the worker closed. Recovery must still succeed.
        def reply(worker, message):
            self.store.disk.write_bytes(b'not a campaign archive')
            return self.captured(message)
        result, made, _ = self.supervise(reply)
        self.assertFalse(result['success'])
        self.assertTrue(result['restored'])
        self.assertEqual(len(made), 2)
        self.assertIn('campaign.zip', made[1].files)
        self.assertFalse(self.store.path(1).exists())

    def test_unvalidatable_live_overlay_fails_before_capture(self):
        self.store.disk.write_bytes(b'not a campaign archive')
        requests = []
        result, made, _ = self.supervise(lambda worker, message: requests.append(message))
        self.assertFalse(result['success'])
        self.assertNotIn('restored', result)
        self.assertEqual((requests, len(made)), ([], 1))  # still the same live worker
        self.assertEqual(list(self.store.root.glob('.capture-*')), [])

    def test_snapshot_start_uses_a_fresh_overlay_and_removes_it(self):
        stale = self.store.disk; stale.write_bytes(b'written by an earlier diagnostic run')
        stores = []
        def store(*a, **k):
            stores.append(StateStore(*a, **k)); return stores[-1]
        args = SimpleNamespace(saves=self.root/'saves', core=self.root/'core', content=self.root/'game.zip',
                               backend='reference', state=self.root/'reference.state')
        lines, made, _, raised = self.session(lambda worker, message: None, [self.QUIT], args=args, store=store)
        self.assertIsNone(raised)
        flag, overlay = made[0].argv[-2:]
        self.assertEqual(flag, '--saves')
        overlay = Path(overlay)
        self.assertEqual(overlay.parent, (self.root/'saves').resolve())
        self.assertEqual(stores[0].disk.parent, overlay)
        self.assertEqual(stores[0].root, (self.root/'saves'/'states').resolve())  # slots persist
        self.assertFalse(overlay.exists())
        self.assertEqual(stale.read_bytes(), b'written by an earlier diagnostic run')

    def test_client_pipe_close_ends_quietly_but_worker_pipe_close_is_reported(self):
        for error in (BrokenPipeError(32, 'Broken pipe'), OSError(errno.EINVAL, 'Invalid argument')):
            with self.subTest(error=error):
                worker = type('Worker', (FakeWorker,), {'made': [], 'reply': None, 'close_error': None})
                stdout = SimpleNamespace(write=MagicMock(side_effect=error), flush=lambda: None)
                args = SimpleNamespace(saves=self.root/'saves', core=self.root/'core', content=self.root/'game.zip', backend='trace')
                with patch.object(pc_state_host, 'Worker', worker), patch.object(pc_state_host, 'StateStore', lambda *a, **k: self.store), \
                        patch.object(sys, 'stdin', io.StringIO('')), patch.object(sys, 'stdout', stdout):
                    self.assertIsNone(pc_state_host.supervise(args, [], lambda saves: MagicMock(), validate_command))
                self.assertTrue(worker.made[0].closed)
        lines, _, _, raised = self.session(lambda worker, message: (_ for _ in ()).throw(BrokenPipeError(32, 'Broken pipe')),
                                       [self.STEP, self.QUIT])
        self.assertIsInstance(raised, BrokenPipeError)
        self.assertEqual(lines[-1]['type'], 'error')

    def test_close_fault_after_captured_still_saves_and_resumes(self):
        def reply(worker, message):
            for name in ('state.bin', 'resume.json'): _cc_copy(self.capture/name, Path(message['directory'])/name)
            return {'type': 'captured'}
        result, made, err = self.supervise(reply, BrokenPipeError(32, 'Broken pipe'))
        self.assertTrue(result['success'], result)
        self.assertEqual(result['restored']['timeline_reset'], True)
        self.assertEqual(len(made), 2)
        self.assertIsNotNone(made[1].resume)
        self.assertTrue(self.store.slots()[1]['valid'])
        self.assertIn('Broken pipe', err)
        self.assertEqual(list(self.store.root.glob('.capture-*')), [])

    def test_uncertain_exit_keeps_capture_without_starting_another_worker(self):
        class Unreaped(FakeWorker):
            process = SimpleNamespace(returncode=None)

        lines, made, errors, raised = self.session(lambda worker, msg: self.captured(msg),
            [self.SAVE, self.QUIT], OSError('wait failed'), base=Unreaped)
        self.assertIn('wait failed', errors)
        self.assertIn('Cannot confirm worker exit', str(raised))
        self.assertEqual(lines[-1]['type'], 'error')
        self.assertEqual(len(made), 1)
        self.assertEqual(len(list(self.store.root.glob('.capture-*/state.bin'))), 1)

    def test_load_previous_installs_the_overwritten_archive_and_keeps_both_slots(self):
        self.store.write(1, self.capture)
        first = self.store.read(1)[1]
        (self.capture/'state.bin').write_bytes(b'changed')
        self.store.write(1, self.capture)
        live, previous = self.store.path(1).read_bytes(), self.store.path(1).with_suffix('.previous.zip').read_bytes()
        (self.capture/'state.bin').write_bytes(b'live-session')
        load = {'op': 'load_previous', 'id': 9, 'slot': 1}
        lines, made, _, raised = self.session(lambda worker, message: self.captured(message), [load, self.QUIT])
        self.assertIsNone(raised)
        result = lines[1]
        self.assertTrue(result['success'], result)
        self.assertEqual(result['message'], 'Overwritten slot 1 loaded; previous session kept in recovery slot')
        self.assertEqual(result['restored']['timeline_reset'], True)
        self.assertEqual(len(made), 2)
        self.assertEqual(made[1].files, sorted(first))  # the restore workspace held the archive
        self.assertEqual(made[1].state, b'native-state')
        self.assertEqual(self.store.read(0)[1]['state.bin'], b'live-session')
        self.assertEqual(self.store.path(1).read_bytes(), live)
        self.assertEqual(self.store.path(1).with_suffix('.previous.zip').read_bytes(), previous)
        self.assertEqual(self.store.disk.read_bytes(), first['campaign.zip'])
        self.assertIn('previous_saved_at', result['slots'][1])

    @staticmethod
    def failing_resume(fails):
        """A worker whose first resume from a workspace whose name starts with `fails` refuses."""
        class Refusing(FakeWorker):
            refused = []
            def __init__(self, argv, lock, resume=None):
                if resume and Path(resume).name.startswith(fails) and not type(self).refused:
                    type(self).refused.append(resume)
                    raise RuntimeError('Restored RAM does not match the checkpoint')
                super().__init__(argv, lock, resume)
        return Refusing

    def test_unresumable_save_keeps_the_slot_and_its_archive(self):
        self.store.write(1, self.capture)
        kept = self.store.path(1).read_bytes()
        lines, made, _, raised = self.session(lambda worker, message: self.captured(message), [self.SAVE, self.QUIT],
                                              base=self.failing_resume('.capture-'))
        self.assertIsNone(raised)
        self.assertFalse(lines[1]['success'])
        self.assertIn('does not match', lines[1]['message'])
        self.assertTrue(lines[1]['restored'])
        # Only a capture that resumed is ever written to a slot.
        self.assertEqual(self.store.path(1).read_bytes(), kept)
        self.assertFalse(self.store.path(1).with_suffix('.previous.zip').exists())

    def test_failed_slot_write_keeps_the_worker_that_already_resumed(self):
        def fail(*_): raise OSError(28, 'No space left on device')
        with patch.object(self.store, 'write', side_effect=fail):
            result, made, _ = self.supervise(lambda worker, message: self.captured(message))
        self.assertFalse(result['success'])
        self.assertIn('No space left', result['message'])
        self.assertEqual(len(made), 2)  # the resumed worker is the rollback; no second restart

    def test_undo_names_the_restored_session_and_keeps_the_new_undo_point(self):
        self.store.write(0, self.capture)
        (self.capture/'state.bin').write_bytes(b'live-session')
        load = {'op': 'load_state', 'id': 9, 'slot': 0}
        lines, made, _, raised = self.session(lambda worker, message: self.captured(message), [load, self.QUIT])
        self.assertIsNone(raised)
        self.assertTrue(lines[1]['success'], lines[1])
        self.assertEqual(made[-1].state, b'native-state')
        self.assertEqual(self.store.read(0)[1]['state.bin'], b'live-session')
        self.assertEqual(lines[1]['message'], 'Restored previous session')

    def test_failed_recovery_slot_load_keeps_that_undo_point(self):
        (self.capture/'state.bin').write_bytes(b'undo-point')
        self.store.write(0, self.capture)
        (self.capture/'state.bin').write_bytes(b'live-session')
        load = {'op': 'load_state', 'id': 9, 'slot': 0}
        lines, made, _, raised = self.session(lambda worker, message: self.captured(message), [load, self.QUIT],
                                              base=self.failing_resume('.restore-'))
        self.assertIsNone(raised)
        self.assertFalse(lines[1]['success'])
        self.assertEqual(made[-1].state, b'live-session')  # rolled back to the live game
        self.assertEqual(self.store.read(0)[1]['state.bin'], b'undo-point')

    def test_worker_overlay_copy_pairs_with_the_captured_ram(self):
        # A worker copies the flushed overlay inside its capture; a later change
        # to the live file (a cold boot deleting SIM.OUT) never reaches the slot.
        def reply(worker, message):
            _cc_copy(self.capture/'campaign.zip', Path(message['directory'])/'campaign.zip')
            self.store.disk.write_bytes(b'changed after the capture')
            return self.captured(message)
        result, made, _ = self.supervise(reply)
        self.assertTrue(result['success'], result)
        self.assertEqual(self.store.read(1)[1]['campaign.zip'], self.disk.getvalue())

    def test_save_after_the_client_has_gone_is_kept_without_an_orphan_worker(self):
        def reply(worker, message):
            worker.client_closed.wait(5)  # the client closed its pipe mid-save
            return self.captured(message)
        lines, made, _, raised = self.session(reply, [self.SAVE])
        self.assertIsNone(raised)
        self.assertEqual(len(made), 1, 'no resume worker started for a departed client')
        self.assertEqual(self.store.read(1)[1]['state.bin'], b'native-state')

    def test_load_after_the_client_has_gone_starts_nothing(self):
        self.store.write(1, self.capture)
        def reply(worker, message):
            worker.client_closed.wait(5)
            return self.captured(message)
        lines, made, _, raised = self.session(reply, [{'op': 'load_state', 'id': 9, 'slot': 1}])
        self.assertIsNone(raised)
        self.assertEqual(len(made), 1)
        self.assertFalse(self.store.path(0).exists())

    def test_second_load_with_damaged_overlay_keeps_dated_earlier_recovery(self):
        self.store.write(1, self.capture)
        (self.capture/'state.bin').write_bytes(b'first live session')
        def reply(worker, message):
            if message['op'] == 'step':
                self.store.disk.write_bytes(b'damaged')
                (self.capture/'state.bin').write_bytes(b'second live session')
                return {'type': 'sample'}
            return self.captured(message)
        load = {'op': 'load_state', 'id': 9, 'slot': 1}
        lines, made, _, raised = self.session(reply, [load, self.STEP, dict(load, id=10),
                                                      dict(load, id=11, slot=0), self.QUIT])
        self.assertIsNone(raised)
        first, second, restored = [lines[i]['slots'][0] for i in (1, 3, 4)]
        self.assertFalse(first['earlier_recovery'])
        self.assertTrue(second['earlier_recovery'] and second['undo_unavailable'])
        self.assertEqual(second['saved_at'], first['saved_at'])
        self.assertEqual(second['stage'], 'Simulation')
        self.assertEqual(made[-1].state, b'first live session')
        self.assertFalse(restored['earlier_recovery'] or restored['undo_unavailable'])
        reopened = StateStore(self.root/'saves', self.root/'core', self.root/'game.zip', 'trace')
        self.assertTrue(reopened.slots()[0]['earlier_recovery'])

    def test_damaged_live_overlay_still_loads_a_good_slot(self):
        self.store.write(1, self.capture)
        self.store.disk.write_bytes(b'not a campaign archive')
        load = {'op': 'load_state', 'id': 9, 'slot': 1}
        lines, made, _, raised = self.session(lambda worker, message: self.captured(message), [load, self.QUIT])
        self.assertIsNone(raised)
        self.assertTrue(lines[1]['success'], lines[1])
        self.assertIn('recovery slot not updated', lines[1]['message'])
        self.assertIn('damaged campaign overlay', lines[1]['message'])
        self.assertFalse(self.store.path(0).exists())
        self.assertEqual(self.store.disk.read_bytes(), self.disk.getvalue())

    def test_failed_load_with_a_damaged_overlay_rolls_back_to_the_live_pairing(self):
        # The capture carries no overlay copy here, so the damaged live bytes
        # must come back with the live RAM instead of the selected slot's overlay.
        self.store.write(1, self.capture)
        damaged = b'not a campaign archive'
        self.store.disk.write_bytes(damaged)
        requests = []
        def reply(worker, message):
            requests.append(message)
            return self.captured(message)
        load = {'op': 'load_state', 'id': 9, 'slot': 1}
        lines, made, _, raised = self.session(reply, [load, self.QUIT], base=self.failing_resume('.restore-'))
        self.assertIsNone(raised)
        self.assertFalse(lines[1]['success'])
        self.assertTrue(lines[1]['restored'])
        self.assertTrue(requests[0].get('skip_overlay'))
        self.assertEqual(self.store.disk.read_bytes(), damaged)
        self.assertEqual(list(self.store.disk.parent.glob('.*.damaged')), [])
        self.assertFalse(self.store.path(0).exists())

    def test_load_previous_without_an_archive_keeps_the_live_worker(self):
        requests = []
        lines, made, _, raised = self.session(lambda worker, message: requests.append(message),
                                              [{'op': 'load_previous', 'id': 9, 'slot': 2}, self.QUIT])
        self.assertIsNone(raised)
        self.assertFalse(lines[1]['success'])
        self.assertIn('no overwritten archive', lines[1]['message'])
        self.assertEqual((requests, len(made)), ([], 1))
        self.assertFalse(self.store.path(0).exists())

    def fake_process(self, error):
        def broken(*_): raise error
        stdin = SimpleNamespace(write=broken, flush=broken, close=broken)
        process = SimpleNamespace(poll=lambda: None, stdin=stdin, wait=MagicMock(return_value=0), stdout=MagicMock())
        worker = object.__new__(pc_state_host.Worker); worker.process = process
        return worker, process

    def test_startup_reports_close_failure_without_losing_primary_error(self):
        from tools.verify_pc_save_states import Client
        for cls, args in ((pc_state_host.Worker, ([], MagicMock())), (Client, (self.root, None))):
            with self.subTest(cls=cls), patch('subprocess.Popen'), patch('threading.Thread'), \
                    patch.object(cls, 'read', side_effect=RuntimeError('bad handshake')), \
                    patch.object(cls, 'close', side_effect=OSError('close failed')), \
                    contextlib.redirect_stderr(io.StringIO()) as errors:
                with self.assertRaisesRegex(RuntimeError, 'bad handshake'):
                    cls(*args)
                self.assertIn('close failed', errors.getvalue())

    def test_worker_close_tolerates_a_pipe_the_worker_already_closed(self):
        # Windows reports a write to an exited child's pipe as EINVAL.
        for error in (BrokenPipeError(32, 'Broken pipe'), OSError(errno.EINVAL, 'Invalid argument')):
            with self.subTest(error=error):
                worker, process = self.fake_process(error)
                worker.close()
                process.wait.assert_called_once()
                process.stdout.close.assert_called_once()

    def test_worker_close_always_reaps_even_on_an_unexpected_pipe_error(self):
        worker, process = self.fake_process(OSError(errno.EIO, 'I/O error'))
        with self.assertRaisesRegex(OSError, 'I/O error'): worker.close()
        process.wait.assert_called_once()
        process.stdout.close.assert_called_once()

    def hung_process(self):
        calls = []
        def wait(timeout=None):
            calls.append(timeout)
            if timeout is not None: raise subprocess.TimeoutExpired('worker', timeout)
            return -9
        stdin = SimpleNamespace(write=lambda _: None, flush=lambda: None, close=lambda: None)
        process = SimpleNamespace(poll=lambda: None, stdin=stdin, wait=wait, kill=MagicMock(), stdout=MagicMock())
        return process, calls

    def test_worker_hung_in_shutdown_is_killed_once_the_client_has_gone(self):
        process, calls = self.hung_process()
        gone = SimpleNamespace(is_set=lambda: True)
        worker = object.__new__(type('Worker', (pc_state_host.Worker,), {'client_closed': gone}))
        worker.process = process
        with patch.object(pc_state_host, 'ORPHAN_GRACE', 0.0):
            with self.assertRaisesRegex(RuntimeError, 'hung in shutdown'): worker.close()
        process.kill.assert_called_once()
        self.assertEqual(calls[-1], None)  # reaped after the kill
        process.stdout.close.assert_called_once()
        self.assertTrue(worker.killed)
        worker.close()  # already stopped: nothing more to reap
        process.kill.assert_called_once()

    def test_worker_shutdown_waits_without_limit_while_the_client_is_connected(self):
        process, calls = self.hung_process()
        connected = SimpleNamespace(is_set=lambda: len(calls) >= 8)  # the client leaves after eight bounded waits
        worker = object.__new__(type('Worker', (pc_state_host.Worker,), {'client_closed': connected}))
        worker.process = process
        with patch.object(pc_state_host, 'ORPHAN_GRACE', 0.0):
            with self.assertRaisesRegex(RuntimeError, 'hung in shutdown'): worker.close()
        self.assertGreaterEqual(len(calls), 9)
        self.assertTrue(all(timeout == 0.25 for timeout in calls[:8]))

    def test_worker_request_reports_its_own_closed_pipe(self):
        for error in (BrokenPipeError(32, 'Broken pipe'), OSError(errno.EINVAL, 'Invalid argument')):
            with self.subTest(error=error):
                worker, _ = self.fake_process(error)
                with self.assertRaisesRegex(RuntimeError, 'ended before accepting a command'):
                    worker.request({'op': 'step'})


if __name__ == '__main__': unittest.main()
