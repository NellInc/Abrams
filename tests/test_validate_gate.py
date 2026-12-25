"""tools/validate.sh runs every Godot test and requires the receipt it prints.

The gate's receipt regexes and the tests' print statements drift independently
(the 2026-10 'PC_DRAW_PASS: basic axes' receipt outlived its print and stopped
the gate at a passing check). These tests read the gate's own --list table and
instantiate each test script's print templates, so a renamed receipt, a new
test under godot/tests or a check without a receipt fails here first.
"""
import itertools
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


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


ROOT = Path(__file__).resolve().parents[1]
GATE = ROOT / 'tools/validate.sh'
TESTS = ROOT / 'godot/tests'
GENERIC = ('PASS', 'true', 'false', 'x')
FORMAT = re.compile(r'%(?:\.\d+)?[dsf]')


def manual_script(name):
    """The harness a not_run row names: its own file, else the one it runs natively."""
    script = 'test_' + name + '.gd'
    if not (TESTS / script).exists() and name.endswith('_native'):
        script = 'test_' + name[:-len('_native')] + '.gd'
    return script


def gate_table(focus='0'):
    result = subprocess.run(['sh', str(GATE), '--list'], cwd=ROOT, check=True, text=True, capture_output=True,
                            env=dict(os.environ, VALIDATE_LIVE_FOCUS=focus))
    return [line.split('\t', 3) for line in result.stdout.splitlines() if line.strip()]


def _string_end(text, at):
    quote, at = text[at], at + 1
    while text[at] != quote:
        at += 2 if text[at] == '\\' else 1
    return at + 1


def _split(text, separator):
    """Top-level split on a one-character separator, outside strings and brackets."""
    parts, depth, start, at = [], 0, 0, 0
    while at < len(text):
        char = text[at]
        if char in '"\'':
            at = _string_end(text, at)
            continue
        if char in '([{': depth += 1
        elif char in ')]}': depth -= 1
        elif char == separator and depth == 0:
            parts.append(text[start:at]); start = at + 1
        at += 1
    parts.append(text[start:])
    return [part.strip() for part in parts]


def _literals(text):
    found, at = [], 0
    while at < len(text):
        if text[at] in '"\'':
            end = _string_end(text, at)
            found.append(text[at + 1:end - 1].encode().decode('unicode_escape'))
            at = end
        else:
            at += 1
    return found


def _is_literal(text):
    return len(text) >= 2 and text[0] in '"\'' and _string_end(text, 0) == len(text)


def _term(term):
    """A print argument term as [literal str | hole tuple | None (JSON)].

    A hole is ('%d',) for a number or ('%s', literals...) for any other value;
    template_matches() fills them.
    """
    if _is_literal(term):
        return [_literals(term)[0]]
    head = _split(term, '%')
    if len(head) == 2 and _is_literal(head[0]):
        literal = _literals(head[0])[0]
        args = head[1].strip()
        args = _split(args[1:-1], ',') if args.startswith('[') else [args]
        pieces, index = [], 0
        for part, spec in itertools.zip_longest(FORMAT.split(literal), FORMAT.findall(literal)):
            pieces.append(part)
            if spec is None:
                continue
            source = args[index] if index < len(args) else ''
            index += 1
            if spec.endswith('f'):
                pieces.append(('0.000001',))
            elif spec == '%d':
                pieces.append(('%d',))
            else:
                pieces.append(('%s', *_literals(source)))
        return pieces
    if 'JSON.stringify' in term:
        return [None]
    if term.startswith('(') and term.endswith(')') and ' if ' not in term:
        return _expression(term[1:-1])
    return [('%s', *_literals(term))]


def _expression(text):
    pieces = []
    for term in _split(text, '+'):
        pieces.extend(_term(term))
    return pieces


def print_templates(path, seen=None):
    """Templates of every print() in path and the scripts it extends."""
    seen = seen or set()
    if path in seen or not path.is_file():
        return []
    seen.add(path)
    text = path.read_text()
    templates = []
    for match in re.finditer(r'(?<![\w.])print\(', text):
        depth, at = 1, match.end()
        while depth:
            if text[at] in '"\'':
                at = _string_end(text, at); continue
            depth += {'(': 1, ')': -1}.get(text[at], 0)
            at += 1
        pieces = []
        for argument in _split(text[match.end():at - 1], ','):
            pieces.extend(_expression(argument))
        templates.append(pieces)
    parent = re.search(r'^extends\s+"res://(tests/[^"]+\.gd)"', text, re.M)
    if parent:
        templates += print_templates(ROOT / 'godot' / parent.group(1), seen)
    return templates


def template_matches(pieces, receipt):
    if None in pieces:
        # A JSON receipt: require the literal before the object to match the
        # regex's literal head; the object's content is the test's own output.
        head = ''.join(p for p in pieces[:pieces.index(None)] if isinstance(p, str))
        literal = re.match(r'\^((?:[^\\^$.|?*+()\[\]{}]|\\.)*)', receipt).group(1).replace('\\', '')
        return bool(head) and (literal.startswith(head) or head.startswith(literal))
    # Numbers and words the receipt pins (e.g. '32 cases', 'early-close') are
    # candidate values, alongside each hole's own literals.
    numbers = ('0', '1', '12', *re.findall(r'(?<![\w\[-])\d+(?![\w\]-])', receipt))
    words = (*GENERIC, *re.findall(r'[A-Za-z][A-Za-z0-9_-]*', receipt))
    holes = []
    for piece in pieces:
        if not isinstance(piece, tuple):
            continue
        if piece[0] == '%d':
            holes.append(tuple(dict.fromkeys(numbers)))
        elif piece[0] == '%s':
            holes.append(tuple(dict.fromkeys((*piece[1:], *numbers, *words))))
        else:
            holes.append(piece)
    pattern = re.compile(receipt)
    for fill in itertools.islice(itertools.product(*holes), 500000):
        values = iter(fill)
        line = ''.join(p if isinstance(p, str) else next(values) for p in pieces)
        if pattern.search(line):
            return True
    return False


class ValidateGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.table = gate_table()

    def test_shell_syntax(self):
        subprocess.run(['sh', '-n', str(GATE)], check=True)

    def test_web_unit_stages_run_the_same_tests_as_the_public_package(self):
        unit = ['web_prototype_unit', 'web_package_site', 'web_build_remaster', 'web_browser_observer']
        rows = [r for r in self.table if r[1] in unit]
        self.assertEqual([r[1] for r in rows], unit)
        scripts = []
        for tier, name, receipt, command in rows:
            self.assertEqual(tier, 'default')
            if name == 'web_prototype_unit':
                self.assertTrue(command.startswith('node --test --test-reporter=tap '))
                self.assertRegex('# pass 1', receipt)
                self.assertNotRegex('# pass 0', receipt)
            else:
                self.assertTrue(command.endswith(f' web-prototype/test_{name[4:]}.py -q'))
                self.assertRegex('OK', receipt)
            scripts.extend(re.findall(r'web-prototype/(test_\w+\.(?:mjs|py))', command))
        self.assertEqual(len(scripts), len(set(scripts)))
        package = ROOT / 'web-prototype/package.json'
        if package.is_file():
            script = json.loads(package.read_text())['scripts']['test']
            self.assertEqual(scripts, re.findall(r'test_\w+\.(?:mjs|py)', script))

    def test_local_web_stages_own_their_process_and_receipt(self):
        expected = [
            ('web_derived_art', 'test_derived_art.mjs', 'PASS: visitor-derived Genesis effects match the desktop decode'),
            ('web_claim_catalog', 'test_claim_catalog.mjs', 'PASS: 336060 visitor-derived claim catalog bytes match desktop'),
            ('web_core', 'test_core.mjs', '{"stage":"desktop-frontend-replay","frames":241}'),
            ('web_mission', 'test_mission.mjs', '{"stage":"desktop-replay","events":534}'),
            ('web_prototype_local', 'test_bridge.mjs', '{"stage":"step-save-load-step","loads":4,"core_workers":{}}')]
        package = ROOT / 'web-prototype/package.json'
        if package.is_file():  # Deliberately absent in the source-only kit.
            local = json.loads(package.read_text())['scripts']['test:local']
            self.assertEqual(re.findall(r'test_\w+\.mjs', local), [file for _, file, _ in expected])
            self.assertIn('node --expose-gc test_bridge.mjs', local)
        rows = [r for r in self.table if r[1] in {name for name, _, _ in expected}]
        self.assertEqual([r[1] for r in rows], [name for name, _, _ in expected])
        for (tier, name, receipt, command), (_, file, positive) in zip(rows, expected):
            with self.subTest(stage=name):
                self.assertEqual(tier, 'default')
                prefix = 'node --expose-gc' if file=='test_bridge.mjs' else 'node'
                self.assertEqual(command, f'{prefix} web-prototype/{file}')
                self.assertRegex(positive, receipt)
                self.assertNotRegex('{"stage":"load","load":3}', receipt)
                self.assertNotRegex('{"stage":"step-save-load-step","loads":0,"core_workers":{}}', receipt)
                if name in ('web_core', 'web_mission', 'web_prototype_local'):
                    self.assertRegex('SKIP: local inputs absent (GAME/SIM.EXE)', receipt)

    def test_local_web_stages_share_deadline_and_report_missing_game(self):
        functions = 'run_web_stage() {' + GATE.read_text().split('run_web_stage() {', 1)[1].split('# The source kit ships', 1)[0]
        # A deterministic shell clock exercises expiry without timing out a child.
        script = '''set -eu
LIST=0
OUT=.
now=100
date() { echo "$now"; }
run_check() { echo "$1 $CHECK_TIMEOUT"; now=$((now+1)); }
''' + functions + '\nlocal_web_checks\necho "restored $CHECK_TIMEOUT"\n'
        with tempfile.TemporaryDirectory() as work:
            first = subprocess.run(['sh', '-c', script], cwd=work, capture_output=True, text=True,
                                   env=dict(os.environ, CHECK_TIMEOUT='10'), check=True)
            self.assertEqual(first.stdout.splitlines(), ['web_derived_art 10', 'web_core 9', 'web_mission 8',
                                                         'web_prototype_local 7', 'restored 10'])
            self.assertIn('SKIP: test_claim_catalog (GAME/ absent)', (Path(work)/'results.txt').read_text())
            (Path(work)/'GAME').mkdir()
            last = subprocess.run(['sh', '-c', script], cwd=work, capture_output=True, text=True,
                                  env=dict(os.environ, CHECK_TIMEOUT='2'))
            self.assertEqual(last.returncode, 124)
            self.assertEqual(last.stdout.splitlines(), ['web_derived_art 2', 'web_claim_catalog 1'])
            self.assertIn('FAIL web_core web-suite-timeout=2s', (Path(work)/'results.txt').read_text())

    def test_live_resize_selects_the_platform_menu_contract(self):
        for platform, test, other in [('Darwin', 'pc_play_resize', 'pc_play_resize_inline'),
                                      ('Linux', 'pc_play_resize_inline', 'pc_play_resize')]:
            with self.subTest(platform=platform):
                # Inspect both command tables without launching either window.
                table = subprocess.check_output(
                    ['sh', '-c', 'uname() { echo "$TEST_OS"; }; . "$0"', str(GATE), '--list'],
                    cwd=ROOT, text=True, env=dict(os.environ, TEST_OS=platform, VALIDATE_LIVE_FOCUS='1'))
                rows = [line.split('\t', 3) for line in table.splitlines() if line.strip()]
                self.assertEqual([r[0] for r in rows if r[1]==other], ['manual'])
                [(tier, _, receipt, cmd)] = [r for r in rows if r[1]==test]
                self.assertEqual(tier, 'live')
                self.assertIn(f'--script res://tests/test_{test}.gd -- --boot --play --capture --frame-audit', cmd)
                self.assertNotIn('--request-profile-focus', cmd)
                self.assertTrue(any(template_matches(t, receipt) for t in print_templates(TESTS / f'test_{test}.gd')))
                if platform == 'Linux':
                    self.assertEqual(receipt, '^PC_PLAY_RESIZE_INLINE: 6 samples, 0 errors$')

    @unittest.skipUnless(shutil.which('perl'), 'validate.sh requires Perl')
    def test_nonzero_exit_with_receipt_is_not_a_signal_or_a_pass(self):
        body = GATE.read_text().split('run_check() {', 1)[1].split('\n}\n', 1)[0]
        probe = ("TIER=default; LIST=0; OUT=.; CHECK_TIMEOUT=30\n"
                 "receipt_for() { echo '^DONE$'; }\nrun_check() {" + body +
                 "\n}\nrun_check isolated sh -c 'echo DONE; exit 143'")
        with tempfile.TemporaryDirectory() as directory:
            result = subprocess.run(['sh', '-c', probe], cwd=directory, capture_output=True, text=True)
            self.assertEqual(result.returncode, 143, result.stderr)
            log = (Path(directory) / 'isolated.log').read_text()
            self.assertRegex(log, r'DONE\nCHECK_PROCESS: exit=143 signal=0 alarm=0 elapsed=\d+s')
            self.assertEqual((Path(directory) / 'results.txt').read_text(), 'FAIL isolated exit=143\n')

    def test_foreground_requires_explicit_opt_in_and_only_for_live_input(self):
        override = 'env ABRAMS_GODOT_BACKGROUND=0 '
        expected = {'pc_conveniences', 'pc_mix_bridge', 'pc_endurance', 'pc_soak'}
        for focus in ('0', '1'):
            activated = set()
            for tier, name, _, command in gate_table(focus):
                self.assertEqual(command.count('--request-profile-focus'),
                                 int(focus == '1' and name in expected), name)
                if 'ABRAMS_GODOT_BACKGROUND=' in command:
                    self.assertEqual(tier, 'live')
                    self.assertTrue(command.startswith(override + './tools/godot.sh '), name)
                    self.assertIn(' -- ', command)
                    self.assertTrue(command.endswith(' --request-profile-focus'), name)
                    activated.add(name)
            self.assertEqual(activated, expected if focus == '1' else set())
        with self.assertRaises(subprocess.CalledProcessError) as invalid:
            gate_table('yes')
        self.assertEqual(invalid.exception.returncode, 2)

    def test_listing_runs_nothing(self):
        # A private copy, so a concurrent real gate run cannot race this check.
        with tempfile.TemporaryDirectory() as directory:
            (Path(directory) / 'tools').mkdir()
            _cc_copy2(GATE, Path(directory) / 'tools/validate.sh')
            listed = subprocess.run(['sh', 'tools/validate.sh', '--list'], cwd=directory, check=True, text=True, capture_output=True)
            self.assertEqual(len(listed.stdout.splitlines()), len(self.table))
            self.assertEqual(sorted(p.name for p in Path(directory).iterdir()), ['tools'])

    def test_mistyped_limits_fail_instead_of_disabling_themselves(self):
        with tempfile.TemporaryDirectory() as directory:
            (Path(directory) / 'tools').mkdir()
            _cc_copy2(GATE, Path(directory) / 'tools/validate.sh')
            for name, value in [('VALIDATE_MAX_SKIPS', 'abc'), ('VALIDATE_CHECK_TIMEOUT', '10m')]:
                run = subprocess.run(['sh', 'tools/validate.sh', '--list'], cwd=directory, text=True,
                                     capture_output=True, env={'PATH': '/usr/bin:/bin', name: value})
                self.assertEqual(run.returncode, 2, name)
                self.assertIn(f'{name} must be a whole number', run.stderr)
                overflow = subprocess.run(['sh', 'tools/validate.sh', '--list'], cwd=directory, text=True,
                                          capture_output=True, env={'PATH':'/usr/bin:/bin', name:'9'*25})
                self.assertEqual(overflow.returncode, 2)
                self.assertIn(f'{name} exceeds', overflow.stderr)

    def test_partial_skips_reach_the_summary(self):
        # A passing check's own NOT RUN or SKIP lines are copied to results.txt,
        # and a whole optional family that is absent is recorded there too.
        source = GATE.read_text()
        run_check = source.split('run_check() {', 1)[1].split('\n}\n', 1)[0]
        self.assertIn("grep -E 'NOT[_ ]RUN|^SKIP:' \"$OUT/$name.log\" | sed \"s/^/NOT RUN in $name: /\" >> \"$OUT/results.txt\"", run_check)
        self.assertIn("echo 'NOT RUN tactical vehicles and ground crews: optional Blender Tactical assets are not installed' >> \"$OUT/results.txt\"", source)
        sample = 'PC_WORLD_AUDIO_RETAINED_JSON: NOT RUN\nSUNO_ASSETS_NOT_RUN: optional local masters absent\nPC_X: 5 checks, 0 errors\n'
        noted = subprocess.run(['sh', '-c', "grep -E 'NOT[_ ]RUN|^SKIP:' | sed 's/^/NOT RUN in x: /'"], input=sample,
                               text=True, capture_output=True).stdout.splitlines()
        self.assertEqual(len(noted), 2)

    def test_unittest_skip_counts_reach_the_summary(self):
        # The web-prototype unittest run, like reference, records its skips.
        run_check = GATE.read_text().split('run_check() {', 1)[1].split('\n}\n', 1)[0]
        self.assertIn("printf 'SKIPPED %s total=%s\\n' \"$name\" \"$skipped\" >> \"$OUT/results.txt\"", run_check)
        script = "skipped=$(sed -n 's/^OK (skipped=\\([0-9][0-9]*\\))$/\\1/p' | tail -n 1); echo \"$skipped\""
        for log, expected in [('Ran 9 tests\n\nOK (skipped=3)\n', '3'), ('Ran 9 tests\n\nOK\n', '')]:
            counted = subprocess.run(['sh', '-c', script], input=log, text=True, capture_output=True).stdout.strip()
            self.assertEqual(counted, expected)

    def test_check_names_are_unique(self):
        names = [row[1] for row in self.table]
        self.assertEqual(len(names), len(set(names)))

    def test_every_godot_test_is_run_or_explicitly_not_run(self):
        scripts = {path.name for path in TESTS.glob('test_*.gd')}
        covered = set()
        for tier, name, receipt, command in self.table:
            if tier == 'manual':
                covered.add(manual_script(name))
                self.assertTrue(command.strip() and command != '-', name)
            covered.update(re.findall(r'res://tests/(test_[\w]+\.gd)', command))
        self.assertEqual(sorted(scripts - covered), [], 'add these to tools/validate.sh (run_check or not_run)')
        self.assertEqual(sorted(covered - scripts), [], 'tools/validate.sh names tests that do not exist')

    def test_every_native_pixel_mode_runs_or_is_explained(self):
        # A harness's --native comparison never ran in any tier until
        # 2026-11-01, so its receipts silently accepted the headless subset.
        native = {path.name for path in TESTS.glob('test_*.gd') if '"--native"' in path.read_text()}
        covered = set()
        for tier, name, receipt, command in self.table:
            if tier == 'manual':
                covered.add(manual_script(name))  # not run at all, or its --native mode, with a reason
            for script, after in re.findall(r'res://tests/(test_[\w]+\.gd)(.*)', command):
                if tier != 'default' and re.search(r'(^| )--native( |$)', after):
                    covered.add(script)
        self.assertEqual(sorted(native - covered), [], 'run these with --native in the native tier, or not_run <name>_native with a reason')

    def test_native_pixel_runs_write_only_fresh_output(self):
        for tier, name, receipt, command in self.table:
            if tier == 'native' and ' --native' in command:
                with self.subTest(check=name):
                    self.assertRegex(command, r'--output .+/artifacts/validation-[0-9TZ]+/native/')
            # A windowed frame cap depends on timing and can cut a native run short.
            if tier == 'native':
                with self.subTest(check=name, frame_cap=True):
                    self.assertNotIn('--quit-after', command)

    def test_default_tier_is_headless(self):
        for tier, name, receipt, command in self.table:
            if tier == 'default' and './tools/godot.sh' in command:
                with self.subTest(check=name):
                    self.assertIn('--headless', command)

    def test_frontend_completeness_supplies_its_pinned_lifecycle_fixture(self):
        from tests.gate_fixtures import FIXTURES
        command = next(row[3] for row in self.table if row[1] == 'pc_frontend_completeness')
        fixture = 'artifacts/pc-live-type-lifecycle-01'
        self.assertIn('-- --fixture ' + str(ROOT / fixture / 'report.json'), command)
        self.assertIn('pc_frontend_completeness', FIXTURES[fixture])
        self.assertIn(fixture + '/report.json', (TESTS / 'test_pc_frontend_completeness.gd').read_text())

    def test_every_godot_receipt_matches_a_print_in_its_script(self):
        for tier, name, receipt, command in self.table:
            script = re.search(r'--script res://(tests/[\w]+\.gd)', command)
            if tier == 'manual' or not script:
                continue
            with self.subTest(check=name):
                self.assertTrue(receipt.startswith('^'), receipt)
                templates = print_templates(ROOT / 'godot' / script.group(1))
                self.assertTrue(any(template_matches(t, receipt) for t in templates),
                                f'{name}: {receipt!r} matches no print() in {script.group(1)}')

    def test_receipts_reject_reported_failures(self):
        failing = {'PC_DRAW_PASS: 40 checks, 1 errors', 'PC_TACTICAL_HUD: 12 checks, 2 errors',
                   'PC_COCKPIT_ART: 50 checks, 1 failures', 'PC_MODERN: FAIL; 12 checks; native=false',
                   'PC_CAMERA: 12 projections; maximum original-pixel error 1.250000',
                   'PC_TERRAIN_STYLE: {"changed_terrain_pixels":0,"checks":3,"errors":["x"],"native":false}',
                   'PC_FRONTEND_SCENE: 12 checks, 0 errors, 23 selectors, 7 missions',
                   'PC_DRAW_PASS: 0 checks, 0 errors'}
        receipts = [row[2] for row in self.table if row[0] != 'manual']
        for line in failing:
            with self.subTest(line=line):
                self.assertFalse(any(re.search(r, line) for r in receipts))

    def test_gate_runs_the_findings_receipts(self):
        rows = {row[1]: row for row in self.table}
        self.assertEqual(rows['pc_draw_pass'][2], '^PC_DRAW_PASS: [1-9][0-9]* checks, 0 errors([,;] .*)?$')
        self.assertIn('pc_tactical_hud', rows)
        self.assertIn('-- --live', rows['pc_dynamic_map'][3])
        self.assertIn('--native', rows['pc_modern_native'][3])
        self.assertEqual(rows['pc_modern_native'][0], 'native')
        for shard in (0,1,2,3,4,5,7):self.assertIn(f'pc_tactical_vehicles_format_{shard}',rows)
        self.assertNotIn('pc_tactical_vehicles_format_6',rows)
        for kind in ('passthrough','partial','scene_bank'):
            row=rows[f'pc_tactical_vehicles_format_6_{kind}']
            self.assertIn(f'--format-shard 6 --scene-format-kind {kind}',row[3])
            self.assertIn(f'PC_TACTICAL_SCENE_FORMAT: {kind};',row[2])
        for shard in range(1,6):self.assertIn(f'pc_tactical_vehicles_native_{shard}',rows)
        self.assertNotIn('pc_tactical_vehicles_native_0',rows)
        for phase,option in (('scene','--scene-only'),('views','--defer-scene-contracts')):
            row=rows[f'pc_tactical_vehicles_native_0_{phase}']
            self.assertIn(f'--view-shard 0 {option}',row[3])
            self.assertIn(f'PC_TACTICAL_NATIVE_PHASE: {phase};',row[2])
        for contract in ['groundlight', 'diffusion', 'finishgrain']:
            self.assertEqual(rows[f'pc_tactical_{contract}_gpu'][0], 'native')
        self.assertEqual(rows['pc_soak'][0], 'live')
        gate = GATE.read_text()
        self.assertIn('SHADER ERROR:', gate)
        self.assertIn('python_skips', gate)
        self.assertIn('ABRAMS_PYTHON', gate)
        self.assertIn('tests.gate_fixtures --verify', gate)

    def test_every_file_the_gate_runs_ships_in_the_source_kit(self):
        # tools/validate.sh is in the source kit, so every script, module and
        # fixture it names must be too, or the kit's own gate cannot run.
        source = set(json.loads((ROOT / 'tools/package/allowlist.json').read_text())['source'])
        self.assertIn('tools/validate.sh', source)
        named = set()
        for tier, name, receipt, command in self.table:
            named.update('godot/' + path for path in re.findall(r'res://((?:tests|scripts)/[\w/.-]+)', command))
            named.update(module.replace('.', '/') + '.py' for module in re.findall(r'-m ((?:tests|tools)(?:\.\w+)+)', command))
        if 'tests/gate_fixtures.py' in named:
            named.add('tests/gate_fixtures.json')
        self.assertEqual(sorted(named - source), [], 'add these to tools/package/allowlist.json "source"')

    def test_godot_launcher_prefers_pinned_engine(self):
        launcher = (ROOT / 'tools/godot.sh').read_text()
        self.assertLess(launcher.index('.runtime/Godot.app'), launcher.index('command -v godot'))
        self.assertIn('GODOT_VERSION=4.8.stable', GATE.read_text())


if __name__ == '__main__':
    unittest.main()
