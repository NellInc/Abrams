from pathlib import Path
import ctypes as C
import struct
import unittest
import hashlib
import json
import tempfile
from types import SimpleNamespace

from tools.pc_live_state import SimStateReader, bearing
from tools.pc_reference_core import PcReferenceCore, KEYS, MemoryDescriptor, ThrottleState
from tools.pc_bridge_host import validate_command, frame_audit, lock_saves, FramePng, original_exited

ROOT = Path(__file__).resolve().parents[1]


class PcBridgeTests(unittest.TestCase):
    def test_observer_refusal_reports_the_frame_without_stepping_or_retrying(self):
        import io
        from contextlib import redirect_stderr
        from unittest.mock import Mock
        from tools.pc_bridge_host import capture_observer
        from tools.pc_reference_core import ObserverCaptureRefused

        core = PcReferenceCore.__new__(PcReferenceCore)
        core.pause_at_frame_end = Mock()
        native = core.core = SimpleNamespace(
            abrams_observer_checkpoint_abi=Mock(return_value=1),
            abrams_observer_checkpoint_size=Mock(return_value=24),
            abrams_observer_checkpoint_save=Mock(return_value=False),
            abrams_observer_checkpoint_load=Mock(return_value=False))
        log = io.StringIO()
        with redirect_stderr(log), self.assertRaisesRegex(ValueError, 'Saves unchanged.*try again') as caught:
            capture_observer(core, 3888)
        self.assertIsInstance(caught.exception.__cause__, ObserverCaptureRefused)
        self.assertIn('sequence 3888: Observer checkpoint capture refused', log.getvalue())
        native.abrams_observer_checkpoint_save.assert_called_once()
        native.abrams_observer_checkpoint_load.assert_not_called()
        core.pause_at_frame_end.assert_called_once()
        # An incompatible ABI or rejected restore is a different error.
        with self.assertRaisesRegex(ValueError, 'does not match'):
            core.observer_checkpoint(bytes(24))
        native.abrams_observer_checkpoint_abi.return_value = 2
        with self.assertRaisesRegex(ValueError, 'unsupported'):
            capture_observer(core, 3889)
        native.abrams_observer_checkpoint_save.assert_called_once()

    def test_worker_json_boundary_is_identical_for_line_and_binary(self):
        import io
        from unittest.mock import patch
        from tools import pc_state_host as host
        with patch.object(host, 'MAX_FRAME_JSON', 8):
            text = host.encode_reply({'x': 12})
            self.assertEqual(len(text), 8)
            for ending in ('\n', '\r\n'):
                line = text + ending
                self.assertEqual(host._read_line(io.StringIO(line)), line)
                self.assertEqual(host._read_binary_frame(io.BytesIO(line.encode())), line.encode())
            for bad in [text, text+'X\n', text+'X\r\n']:
                with self.assertRaises(RuntimeError): host._read_line(io.StringIO(bad))
                with self.assertRaises(RuntimeError): host._read_binary_frame(io.BytesIO(bad.encode()))
            for size, rgb in [(0, 0), (9, 0), (8, 1)]:
                with self.assertRaisesRegex(RuntimeError, 'frame length'):
                    host._read_binary_frame(io.BytesIO(struct.pack('<4sII', host.RAW_MAGIC, size, rgb)))
            wire = struct.pack('<4sII', host.RAW_MAGIC, 8, 0) + text.encode()
            self.assertEqual(host._read_binary_frame(io.BytesIO(wire)), wire)
            with self.assertRaisesRegex(RuntimeError, 'mid-frame'):
                host._read_binary_frame(io.BytesIO(wire[:-1]))
            for value in [123, float('nan')]:
                with self.assertRaises(ValueError): host.encode_reply({'x': value})

    def test_original_exit_needs_no_program_and_the_dos_display(self):
        # pc-menu-text-trace-04: the first sample after EXIT is still the
        # 320x200 game frame; the DOS prompt that follows is 640x350 text.
        start = {'name': 'START', 'psp': 477, 'load_segment': 493}
        game, prompt = (b'', 320, 200, 1280), (b'', 640, 350, 2560)
        self.assertFalse(original_exited(None, game))
        self.assertTrue(original_exited(None, prompt))
        self.assertFalse(original_exited(start, prompt))
        self.assertFalse(original_exited(start, game))
        self.assertFalse(original_exited(None, None))

    def test_frame_png_cache_requires_all_current_bytes_and_dimensions(self):
        import base64,io
        from PIL import Image
        calls=[]
        core=SimpleNamespace(last_video=(bytes([1,2,3,0])*4,2,2,8))
        def screenshot():
            calls.append(core.last_video)
            raw,w,h,pitch=core.last_video
            return Image.frombytes('RGB',(w,h),raw,'raw','BGRX',pitch)
        core.screenshot=screenshot
        encoder=FramePng()
        first=encoder.encode(core)
        self.assertEqual(encoder.encode(core),first)
        self.assertEqual(len(calls),1)
        for video in [(bytes([1,2,3,0])*3+bytes([1,2,4,0]),2,2,8),
                      (bytes([1,2,3,0])*4,4,1,16),calls[0]]:
            core.last_video=video
            value=encoder.encode(core)
            self.assertEqual(Image.open(io.BytesIO(base64.b64decode(value))).tobytes(),screenshot().tobytes())
        self.assertEqual(len(calls),7)
        self.assertEqual(encoder.encode(core),first)
        self.assertEqual(len(calls),7)

    @classmethod
    def setUpClass(cls):
        source = ROOT / "GAME/SIM.EXE"
        cls.reader = SimStateReader(source) if source.is_file() else None

    def fixture(self):
        ram = bytearray(640 * 1024)
        base, ds = 0x1ED0, 0x1BCD0
        for offset, anchor in self.reader.anchors:
            ram[base + offset:base + offset + len(anchor)] = anchor
        body, turret = 0x709E, 0x8FE0
        struct.pack_into("<HH", ram, ds + 0x7999, turret, body)
        struct.pack_into("<3H", ram, ds + body + 4, 2048, 2048, 50)
        struct.pack_into("<4h", ram, ds + 0x79B4, 80, 10, 6, 18)
        return ram, ds, body, turret

    def test_loop_end_diagnostic_pins_active_program_registers_and_relocated_code(self):
        if self.reader is None: self.skipTest('local original SIM required')
        from tests.test_pc_session import program_ram
        ram, _, _, _ = self.fixture()
        ram[:0x1ED0] = program_ram()[:0x1ED0]
        code = bytearray(self.reader.loop_end_instructions)
        for offset in (0xE6C,0xE80):
            value = struct.unpack_from('<H',code,offset-0xE54)[0]
            struct.pack_into('<H',code,offset-0xE54,value+0x1ED)
        ram[0x1ED0+0xE54:0x1ED0+0xE87] = code
        registers = [0]*8+[0x1ED,0x1ED+0x19E0,0,0]
        before = bytes(ram)
        self.assertEqual(self.reader.read_loop_end(before,registers,0xE85),self.reader.read(before))
        self.assertEqual(bytes(ram),before)
        for address in (0xB30,0x1DC8,0x1ED0+0xE54,0x1ED0+0xE6C,0x1ED0+0xE80):
            bad = bytearray(before); bad[address] ^= 1
            with self.assertRaises(ValueError): self.reader.read_loop_end(bytes(bad),registers,0xE85)
        for regs, ip, raw in ((registers,0xE62,before),(registers[:11],0xE85,before),
                              (registers[:8]+[0,0,0,0],0xE85,before),(registers,0xE85,before[:-1])):
            with self.assertRaises(ValueError): self.reader.read_loop_end(raw,regs,ip)

    def test_only_one_host_can_own_a_save_overlay_and_lock_releases(self):
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'saves'
            first=lock_saves(path)
            try:
                with self.assertRaisesRegex(ValueError,'already open'):
                    lock_saves(path)
                with lock_saves(Path(directory)/'independent'):pass
            finally:first.close()
            with lock_saves(path):pass
            for source in ('GAME','GENESIS','game','Genesis'):
                with self.assertRaisesRegex(ValueError,'outside original'):
                    lock_saves(ROOT/source/'forbidden-saves')

    def test_lock_refusal_reaches_the_player_as_a_json_error(self):
        import contextlib,io
        from tools.pc_state_host import supervise
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'saves'
            first=lock_saves(path)
            try:
                out=io.StringIO()
                args=SimpleNamespace(saves=path,backend='reference',core=path/'core',content=path/'game.zip')
                with contextlib.redirect_stdout(out),self.assertRaisesRegex(ValueError,'already open'):
                    supervise(args,[],lock_saves,validate_command)
            finally:first.close()
        lines=out.getvalue().splitlines()
        self.assertEqual(len(lines),1)
        self.assertEqual(json.loads(lines[0])['type'],'error')
        self.assertIn('already open in another Abrams window',json.loads(lines[0])['message'])

    STUB_WORKER = (
        "import json,os,sys,time\n"
        "marker=sys.argv[1]\n"
        "print(json.dumps({'type':'ready','pid':os.getpid()}),flush=True)\n"
        "for line in sys.stdin:\n"
        "    command=json.loads(line)\n"
        "    if command['op']=='quit':\n"
        "        open(marker,'w').close(); sys.exit(0)\n"
        "    if 'h' in command['keys']: time.sleep(3600)\n"
        "    if 's' in command['keys']: time.sleep(0.6)\n"
        "    print(json.dumps({'type':'sample','id':command['id']}),flush=True)\n")

    def supervise_stub(self, stdin, grace=5.0):
        """Run the real supervisor against a stub worker; returns (error, quit_flushed, output)."""
        import contextlib,io,subprocess
        from unittest import mock
        from tools import pc_state_host
        # Record every worker this test spawns, so cleanup only ever signals
        # owned handles; a bare PID may be reused, and os.kill(pid,0)
        # terminates on Windows rather than probing.
        spawned=[]; real_popen=subprocess.Popen
        def popen(*args,**kwargs):
            process=real_popen(*args,**kwargs); spawned.append(process); return process
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory); path=root/'saves'
            (root/'core').write_bytes(b'core'); (root/'game.zip').write_bytes(b'game')
            (root/'worker.py').write_text(self.STUB_WORKER)
            marker=root/'quit-flushed'
            args=SimpleNamespace(saves=path,backend='reference',core=root/'core',content=root/'game.zip')
            out=io.StringIO(); error=None; strays=[]
            try:
                with mock.patch.object(pc_state_host,'WORKER',root/'worker.py'),mock.patch.object(pc_state_host,'ORPHAN_GRACE',grace),\
                        mock.patch.object(pc_state_host.subprocess,'Popen',popen),\
                        mock.patch('sys.stdin',io.StringIO(stdin)),contextlib.redirect_stdout(out):
                    try: pc_state_host.supervise(args,[str(marker)],lock_saves,validate_command)
                    except Exception as raised: error=raised
                # The save overlay is free again however the session ended.
                lock_saves(path).close()
            finally:
                # Shared machine: never leave a stub behind, but record any survivor.
                for process in spawned:
                    if process.poll() is None:
                        strays.append(process.pid); process.kill(); process.wait()
            self.assertEqual(len(spawned),1)
            self.assertEqual(strays,[],'worker outlived its supervisor')
            return error,marker.exists(),[json.loads(line) for line in out.getvalue().splitlines()]

    def test_client_eof_during_a_hung_step_kills_only_the_owned_worker_and_frees_the_lock(self):
        step=json.dumps({'op':'step','id':1,'frames':1,'keys':['h']})+'\n'
        error,flushed,lines=self.supervise_stub(step,grace=0.3)
        self.assertRegex(str(error),'client closed while the original-game worker was unresponsive')
        self.assertFalse(flushed)
        self.assertEqual(lines[-1]['type'],'error')
        # A quit queued by the client before it vanished does not rescue a hung worker.
        error,flushed,_=self.supervise_stub(step+'{"op":"quit"}\n',grace=0.3)
        self.assertRegex(str(error),'unresponsive')
        self.assertFalse(flushed)

    def test_client_eof_never_kills_an_idle_or_replying_worker(self):
        step=lambda id,key:json.dumps({'op':'step','id':id,'frames':1,'keys':[key]})+'\n'
        # Normal quit, idle EOF, and a slow step that replies within the grace after EOF.
        for stdin in (step(1,'a')+'{"op":"quit"}\n','',step(1,'a'),step(1,'s')):
            with self.subTest(stdin=stdin):
                error,flushed,lines=self.supervise_stub(stdin,grace=3.0)
                self.assertIsNone(error)
                self.assertTrue(flushed)
                self.assertEqual([line['type'] for line in lines],['ready']+['sample']*stdin.count('step'))

    def test_missing_original_file_reaches_the_player_as_a_json_error(self):
        import subprocess,sys
        # A worker whose root has no imported game: the supervisor relays this
        # line, so the player sees the real cause, not 'ended before replying'.
        script=("import sys\nfrom pathlib import Path\nfrom tools import pc_bridge_host as host\n"
                "host.ROOT=Path(sys.argv[1])\nsys.argv=['pc_bridge_host.py','--saves',sys.argv[2],'--backend','trace','--state-worker']\n"
                "host.main()\n")
        with tempfile.TemporaryDirectory() as directory:
            result=subprocess.run([sys.executable,'-c',script,directory,str(Path(directory)/'saves')],cwd=ROOT,
                                  stdin=subprocess.DEVNULL,capture_output=True,text=True,timeout=60)
        self.assertNotEqual(result.returncode,0)
        lines=result.stdout.splitlines()
        self.assertEqual(len(lines),1,result.stderr)
        self.assertEqual(json.loads(lines[0]),{'type':'error','message':'Original game SIM.EXE is missing; import the original PC game again'})

    def test_worker_error_report_tolerates_a_supervisor_that_already_left(self):
        import errno,sys
        from unittest import mock
        from tools import pc_bridge_host as host
        # Windows reports writes to a departed reader as EINVAL, POSIX as EPIPE:
        # either way the real fault propagates alone, with no nested pipe fault.
        for make in (lambda: BrokenPipeError(32,'Broken pipe'), lambda: OSError(errno.EINVAL,'Invalid argument')):
            class Gone:
                closed=0
                def write(self,text): raise make()
                def close(self): Gone.closed+=1; raise make()
            with tempfile.TemporaryDirectory() as directory, \
                 mock.patch.object(host,'ROOT',Path(directory)), \
                 mock.patch.object(host.os,'fdopen',lambda *a,**k: Gone()), \
                 mock.patch.object(host.os,'dup',lambda fd: fd), mock.patch.object(host.os,'dup2',lambda *a: None), \
                 mock.patch.object(sys,'argv',['pc_bridge_host.py','--saves',str(Path(directory)/'saves'),'--backend','trace','--state-worker']):
                with self.assertRaisesRegex(ValueError,'SIM.EXE is missing') as caught:
                    host.main()
            self.assertIsInstance(caught.exception.__cause__,FileNotFoundError)
            self.assertEqual(Gone.closed,1)
        # Any other output fault is still a real error.
        class Broken:
            def write(self,text): raise OSError(errno.EIO,'I/O error')
            def close(self): pass
        with tempfile.TemporaryDirectory() as directory, \
             mock.patch.object(host,'ROOT',Path(directory)), \
             mock.patch.object(host.os,'fdopen',lambda *a,**k: Broken()), \
             mock.patch.object(host.os,'dup',lambda fd: fd), mock.patch.object(host.os,'dup2',lambda *a: None), \
             mock.patch.object(sys,'argv',['pc_bridge_host.py','--saves',str(Path(directory)/'saves'),'--backend','trace','--state-worker']):
            with self.assertRaises(OSError) as caught:
                host.main()
        self.assertEqual(caught.exception.errno,errno.EIO)

    @unittest.skipUnless((ROOT / 'GAME/SIM.EXE').is_file(), 'Requires separately supplied original PC executable')
    def test_anchor_rejects_absent_incomplete_and_ambiguous_images(self):
        self.assertIsNone(self.reader.read(bytes(640 * 1024)))
        with self.assertRaises(ValueError):
            self.reader.read(bytes(1024))
        ram, *_ = self.fixture()
        ram[0x1ED0 + 0x6790] ^= 1
        self.assertIsNone(self.reader.locate(ram))
        ram, *_ = self.fixture()
        for offset, anchor in self.reader.anchors:
            ram[0x40000 + offset:0x40000 + offset + len(anchor)] = anchor
        with self.assertRaisesRegex(ValueError, "ambiguous"):
            self.reader.locate(ram)

    @unittest.skipUnless((ROOT / 'GAME/SIM.EXE').is_file(), 'Requires separately supplied original PC executable')
    def test_read_only_state_uses_original_numeric_conventions(self):
        ram, ds, body, turret = self.fixture()
        ram[ds + body + 26], ram[ds + turret + 11] = 185, 71
        struct.pack_into("<h", ram, ds + body + 36, -66)
        before = bytes(ram)
        state = self.reader.read(ram)
        self.assertEqual(state["heading_degrees"], 100)
        self.assertEqual(state["bearing_degrees"], 0)
        self.assertEqual(state["speed_display"], -86)
        self.assertEqual(state["ammunition"], {"COAX": 80, "HEAT": 10, "SABOT": 6, "AX": 18})
        self.assertEqual(state["position_units"], "unverified-original-units")
        self.assertEqual(bytes(ram), before)

    @unittest.skipUnless((ROOT / 'GAME/SIM.EXE').is_file(), 'Requires separately supplied original PC executable')
    def test_uninitialized_or_unknown_fields_fail_closed(self):
        for offset, value in ((0x7999, 0), (0x799B, 65535)):
            ram, ds, *_ = self.fixture()
            struct.pack_into("<H", ram, ds + offset, value)
            self.assertIsNone(self.reader.read(ram))
        for offset, value in ((0x799D, 4), (0x79A9, 3)):
            ram, ds, *_ = self.fixture()
            ram[ds + offset] = value
            self.assertIsNone(self.reader.read(ram))

    def test_bearings_match_executed_original_fixture(self):
        import json
        fixture = json.loads((ROOT / "godot/tests/fixtures/pc_bearings.json").read_text())
        self.assertEqual(fixture["row_fields"], ["internal_byte", "display_degrees", "hit_bark_digits"])
        for row in fixture["rows"]:
            self.assertEqual(bearing(row[0]), row[1])

    def test_keyboard_callback_and_poll_agree_through_holds(self):
        core = PcReferenceCore.__new__(PcReferenceCore)
        core.pressed = set()
        events = []
        core.keyboard = lambda *event: events.append(event)
        core.set_keys(["kp6", "space"])
        for _ in range(120):
            self.assertEqual(core._input(0, 3, 0, KEYS["kp6"]), 1)
        core.set_keys(["kp6", "space"])
        self.assertEqual(len(events), 2)
        core.set_keys([])
        self.assertEqual(len(events), 4)
        self.assertEqual(core._input(0, 3, 0, KEYS["kp6"]), 0)
        self.assertEqual(core._input(1, 3, 0, KEYS["kp6"]), 0)
        self.assertEqual(core._input(0, 1, 0, KEYS["kp6"]), 0)

    def test_original_modifiers_precede_printable_keys_and_release_after_them(self):
        core=PcReferenceCore.__new__(PcReferenceCore)
        core.pressed=set();events=[];core.keyboard=lambda *event:events.append(event)
        core.set_keys(['3','shift'])
        self.assertEqual([event[:2] for event in events],[(True,304),(True,51)])
        self.assertEqual(core._input(0,3,0,304),1)
        core.set_keys(['shift','3'])
        self.assertEqual(len(events),2)
        core.set_keys([])
        self.assertEqual([event[:2] for event in events[2:]],[(False,51),(False,304)])
        core.set_keys(['ctrl','alt','q'])
        self.assertEqual([event[:2] for event in events[4:]],[(True,306),(True,308),(True,113)])

    def test_explicit_frame_stepping(self):
        core = PcReferenceCore.__new__(PcReferenceCore)
        state = ThrottleState()
        self.assertTrue(core._environment(71 | 0x10000, C.byref(state)))
        self.assertEqual((state.mode, state.rate), (1, 0.0))

    def test_opt_in_frame_audit_uses_only_already_paired_complete_bytes(self):
        ram = bytes((i*13+7)%256 for i in range(640*1024))
        video = bytes((i*19+2)%256 for i in range(320*200*4))
        core = SimpleNamespace(last_video=(video,320,200,1280),last_video_ram=ram)
        audit = frame_audit(core)
        self.assertEqual(audit, {'ram_sha256':hashlib.sha256(ram).hexdigest(),
            'video_sha256':hashlib.sha256(video).hexdigest(),'ram_bytes':655360,
            'video_bytes':256000,'width':320,'height':200,'pitch':1280})
        self.assertIs(core.last_video_ram,ram)
        self.assertIs(core.last_video[0],video)
        # No core methods exist on this object: the audit cannot fence, read or
        # advance the guest again and accidentally hash the next VGA boundary.
        for bad in [SimpleNamespace(last_video=None,last_video_ram=ram),
                    SimpleNamespace(last_video=core.last_video,last_video_ram=None),
                    SimpleNamespace(last_video=core.last_video,last_video_ram=ram[:-1]),
                    SimpleNamespace(last_video=(video[:-1],320,200,1280),last_video_ram=ram)]:
            with self.assertRaises(ValueError): frame_audit(bad)

    def test_alternative_core_still_requires_an_exact_explicit_pin(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "core.dylib"
            path.write_bytes(b"not a core")
            for pin in ("", "bad", "0" * 64):
                with self.assertRaisesRegex(ValueError, "fingerprinted"):
                    PcReferenceCore(path, Path("game.zip"), Path(directory) / "saves", expected_sha256=pin)

    def test_cross_build_restore_requires_explicit_source_receipt_pin(self):
        core = PcReferenceCore.__new__(PcReferenceCore)
        core.core_sha256 = "a" * 64
        core.pressed = set()
        core.set_keys = lambda _: None
        core.pause_at_frame_end = lambda: None
        loaded = []
        core.core = SimpleNamespace(retro_unserialize=lambda *args: loaded.append(args[1]) or True)
        with tempfile.TemporaryDirectory() as directory:
            state = Path(directory) / "reference.state"
            state.write_bytes(b"test state")
            receipt = {"core_sha256": "b" * 64, "pressed_keys": [],
                       "files": {state.name: hashlib.sha256(state.read_bytes()).hexdigest()}}
            receipt_path = state.with_name("receipt.json")
            receipt_path.write_text(json.dumps(receipt))
            with self.assertRaises(ValueError): core.restore(state)
            self.assertEqual(loaded, [])
            core.restore(state, expected_source_sha256="b" * 64)
            self.assertEqual(loaded, [10])
            receipt["pressed_keys"] = [32]
            receipt_path.write_text(json.dumps(receipt))
            with self.assertRaises(ValueError): core.restore(state, expected_source_sha256="b" * 64)
            self.assertEqual(loaded, [10])
            # No receipt means no pin, fingerprint or neutral-key check: refuse.
            receipt_path.unlink()
            for pin in (None, "a" * 64, "b" * 64):
                with self.assertRaisesRegex(ValueError, "requires the snapshot receipt"):
                    core.restore(state, expected_source_sha256=pin)
            self.assertEqual(loaded, [10])

    def test_protocol_accepts_only_bounded_keyboard_steps(self):
        validate_command({"op": "quit"})
        valid = {"op": "step", "id": 1, "frames": 60, "keys": ["kp6"]}
        validate_command(valid)
        cases = [None, [], {"op": "write_memory"}, {"op": "quit", "path": "elsewhere"}]
        cases += [valid | {"frames": v} for v in (0, 601, True, 1.5, "60")]
        cases += [valid | {"keys": v} for v in (["unknown"], ["kp6", "kp6"], [3], "kp6", [{}])]
        cases += [valid | {"id": v} for v in (-1, True, "1")]
        cases += [valid | {"path": "elsewhere"}]
        for case in cases:
            with self.subTest(case=case), self.assertRaises(ValueError):
                validate_command(case)

    def test_memory_maps_reconstruct_physical_order_and_reject_unknown_layout(self):
        core = PcReferenceCore.__new__(PcReferenceCore)
        core.pause_at_frame_end = lambda: None
        ram = C.create_string_buffer(b"OS" + bytes(640 * 1024 - 2))
        ptr = C.addressof(ram)
        os_map, game_map = MemoryDescriptor(), MemoryDescriptor()
        os_map.start, os_map.ptr, os_map.length = 0x100000, ptr, 6240
        game_map.start, game_map.ptr, game_map.length = 0, ptr + 6240, 655360 - 6240
        core.memory_maps = [game_map, os_map]
        self.assertEqual(core.conventional_memory(), ram.raw[:-1])
        game_map.ptr += 16
        with self.assertRaises(ValueError):
            core.conventional_memory()


if __name__ == "__main__":
    unittest.main()
