"""The approved icon as macOS application icon, the checkout's icon wrapper and
the game's own window icon. Visual and Dock evidence is recorded in
docs/standalone-macos.md; these are the reproducible contracts."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import app_icon  # noqa: E402

ICON = ROOT / 'docs/images/abrams-icon.png'
DARWIN_TOOLS = sys.platform == 'darwin' and all(shutil.which(tool) for tool in ('plutil', 'iconutil'))


class ConformTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.image = app_icon.conform(ICON)
        cls.outline = Image.open(app_icon.OUTLINE)

    def test_outline_asset_is_the_recorded_system_shape(self):
        self.assertEqual((self.outline.size, self.outline.mode), ((1024, 1024), 'L'))
        self.assertEqual(self.outline.getbbox(), (100, 100, 924, 924))
        body = self.outline.point(lambda value: 255 if value == 255 else 0).getbbox()
        self.assertEqual(body, (100, 100, 924, 924))
        self.assertLess(app_icon.OUTLINE.stat().st_size, 16_000)
        self.assertIn('macOS 27.2.1', app_icon.__doc__)

    def test_alpha_is_exactly_the_outline(self):
        # Opaque art everywhere inside the outline (no gaps for a plate to show
        # through) and nothing outside it.
        self.assertEqual(self.image.size, (1024, 1024))
        difference = ImageChops.difference(self.image.getchannel('A'), self.outline)
        self.assertLessEqual(difference.getextrema()[1], 1)

    def test_deterministic(self):
        self.assertEqual(app_icon.conform(ICON).tobytes(), self.image.tobytes())

    def test_cover_keeps_the_measured_margin(self):
        # 834 is the smallest cover whose opaque art reaches the outline's corners.
        self.assertGreaterEqual(app_icon.COVER, 834 + 4)
        thin = app_icon.conform(ICON, cover=826).getchannel('A')
        self.assertGreater(ImageChops.difference(thin, self.outline).getextrema()[1], 1)

    def test_plate_detector(self):
        plate = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
        plate.paste((214, 214, 214, 255), mask=self.outline)
        self.assertGreater(app_icon.plate_share(plate), 0.9)
        self.assertLess(app_icon.plate_share(self.image), 0.1)

    def test_import_needs_no_pyobjc(self):
        code = 'import sys; sys.path.insert(0, "tools"); import app_icon; print(sorted(m for m in sys.modules if m in ("AppKit", "Quartz", "objc")))'
        result = subprocess.run([sys.executable, '-c', code], cwd=ROOT, check=True, capture_output=True, text=True)
        self.assertEqual(result.stdout.strip(), '[]')

    def test_refuses_to_write_inside_the_original_sources(self):
        for command in (['png', str(ICON), str(ROOT / 'game' / 'icon.png')], ['icns', str(ICON), str(ROOT / 'GENESIS' / 'icon.icns')],
                        ['outline', str(ROOT / 'GAME' / 'outline.png')]):
            self.assertEqual(app_icon.main(command), 2, command)
            self.assertFalse(Path(command[-1]).exists(), command)

    @unittest.skipUnless(DARWIN_TOOLS, 'macOS iconutil')
    def test_icns_and_optional_presentation_check(self):
        with tempfile.TemporaryDirectory() as temp:
            icns = app_icon.build_icns(ICON, Path(temp) / 'Abrams.icns')
            self.assertEqual(icns.read_bytes()[:4], b'icns')
            self.assertFalse((Path(temp) / 'Abrams.icns.partial').exists())
            result = app_icon.check(icns)
            if result is None:
                self.skipTest('pyobjc unavailable: presentation not checked')
            self.assertFalse(result['plate'], result)


def fake_checkout(temp):
    root = Path(temp) / 'check out'
    for name in ['tools/dev_app_icon.sh', 'tools/app_icon.py', 'tools/source_guard.py', 'tools/app_icon_outline.png', 'tools/godot.sh']:
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_bytes((ROOT / name).read_bytes())
        (root / name).chmod((ROOT / name).stat().st_mode & 0o777)
    (root / 'docs/images').mkdir(parents=True)
    Image.new('RGBA', (300, 300), (180, 40, 20, 255)).save(root / 'docs/images/abrams-icon.png')
    engine = root / '.runtime/pinned/Godot.app/Contents'
    (engine / 'MacOS').mkdir(parents=True)
    (engine / 'Resources').mkdir()
    (engine / 'MacOS/Godot').write_text('#!/bin/sh\necho "stock $*"\n')
    (engine / 'MacOS/Godot').chmod(0o755)
    (engine / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleExecutable': 'Godot', 'CFBundleIdentifier': 'org.godotengine.godot', 'CFBundleName': 'Godot',
        'CFBundleIconFile': 'GodotLG.icns', 'CFBundleIconName': 'GodotLG', 'CFBundlePackageType': 'APPL',
        'CFBundleDocumentTypes': [{'CFBundleTypeRole': 'Editor'}], 'UTExportedTypeDeclarations': [{}],
        'UTImportedTypeDeclarations': [{}], 'NSHighResolutionCapable': True}))
    os.symlink('pinned/Godot.app', root / '.runtime/Godot.app')
    return root


def tree_digest(path):
    rows = []
    for item in sorted(Path(path).rglob('*')):
        rows.append((str(item.relative_to(path)), os.readlink(item) if item.is_symlink() else
                     hashlib.sha256(item.read_bytes()).hexdigest() if item.is_file() else 'dir'))
    return json.dumps(rows)


@unittest.skipUnless(DARWIN_TOOLS, 'macOS plutil and iconutil')
class WrapperToolTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which('clang'), 'macOS background launcher needs clang')
    def test_background_window_is_hidden_and_passes_clicks_before_ordering(self):
        # Exercise the real launcher against a recording receiver. No NSWindow
        # or NSApplication is created, even if a future change breaks hiding.
        with tempfile.TemporaryDirectory() as temp:
            root = fake_checkout(temp)
            probe = root/'probe'
            source = r"""
#import <AppKit/AppKit.h>
@interface Recorder : NSObject
@property CGFloat alphaValue;
@property BOOL hasShadow, ignoresMouseEvents, safe;
@end
@implementation Recorder
- (void)orderBack:(id)sender {
    self.safe = self.alphaValue == 0 && !self.hasShadow && self.ignoresMouseEvents;
}
@end
int main(void) {
    @autoreleasepool {
        SEL ops[] = {@selector(orderFront:), @selector(makeKeyAndOrderFront:), @selector(orderFrontRegardless)};
        for (int i=0; i<3; ++i) {
            Recorder *r = [Recorder new];
            r.alphaValue = 1; r.hasShadow = YES;
            IMP fn = [NSWindow instanceMethodForSelector:ops[i]];
            if (i<2) ((void (*)(id, SEL, id))fn)(r,ops[i],nil);
            else ((void (*)(id, SEL))fn)(r,ops[i]);
            if (!r.safe) return 10+i;
        }
    }
    return 0;
}
"""
            subprocess.run(['clang', '-x', 'objective-c', '-fobjc-arc', '-framework', 'AppKit',
                            '-o', str(probe), '-'], input=source, text=True, check=True)
            env = dict(os.environ, ABRAMS_PYTHON=sys.executable, ABRAMS_GODOT_BACKGROUND='1',
                       GODOT_BIN=str(probe))
            run = subprocess.run([str(root/'tools/godot.sh')], env=env, capture_output=True, text=True)
            self.assertIn('activation disabled', run.stderr)
            self.assertEqual(run.returncode, 0, run.stderr)

    def test_background_only_uses_engine_flags_and_private_cache(self):
        with tempfile.TemporaryDirectory() as temp:
            root = fake_checkout(temp)
            env = dict(os.environ, ABRAMS_PYTHON=sys.executable, ABRAMS_GODOT_BACKGROUND='1',
                       GODOT_BIN=str(root/'.runtime/Godot.app/Contents/MacOS/Godot'))
            cache = root/'.runtime/godot-background'
            source = root/'GAME'
            source.mkdir()
            cache.symlink_to(source)
            def launch(*args):
                return subprocess.run([str(root/'tools/godot.sh'), *args], env=env, capture_output=True, text=True)
            self.assertEqual(launch('--headless').returncode, 0)
            for args in [('--', '--headless'), ('--output', 'folder --help here')]:
                refused = launch(*args)
                self.assertNotEqual(refused.returncode, 0)
                self.assertIn('original sources', refused.stderr)
            self.assertEqual(list(source.iterdir()), [])
            cache.unlink()
            compiler = root/'clang'
            compiler.write_text('#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\necho stub > "$2"\n')
            compiler.chmod(0o755)
            env['PATH'] = str(root) + os.pathsep + env['PATH']
            self.assertEqual(launch().returncode, 0)
            compiler.write_text('#!/bin/sh\nexit 1\n')
            self.assertEqual(launch().returncode, 0)
            library, = cache.iterdir()
            library.unlink()
            self.assertNotEqual(launch().returncode, 0)
            self.assertEqual(list(cache.iterdir()), [])

    def test_build_rebuild_and_remove(self):
        with tempfile.TemporaryDirectory() as temp:
            root = fake_checkout(temp)
            tool, app = root / 'tools/dev_app_icon.sh', root / '.runtime/Godot-Abrams.app'
            engine_before = tree_digest(root / '.runtime/pinned')
            env = dict(os.environ, ABRAMS_PYTHON=sys.executable)
            run = lambda *args: subprocess.run(['sh', str(tool), *args], env=env, check=True, capture_output=True, text=True).stdout

            self.assertIn('Built', run())
            info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
            self.assertEqual(info['CFBundleIconFile'], 'Abrams.icns')
            self.assertEqual((info['CFBundleIdentifier'], info['CFBundleName']), ('org.godotengine.godot', 'Godot'))
            self.assertTrue(info['NSHighResolutionCapable'])
            for key in ['CFBundleIconName', 'CFBundleDocumentTypes', 'UTExportedTypeDeclarations', 'UTImportedTypeDeclarations']:
                self.assertNotIn(key, info)
            self.assertEqual(os.readlink(app / 'Contents/MacOS/Godot'), '../../../Godot.app/Contents/MacOS/Godot')
            self.assertEqual((app / 'Contents/Resources/Abrams.icns').read_bytes()[:4], b'icns')
            self.assertEqual(os.readlink(root / '.runtime/Godot.app'), 'pinned/Godot.app')
            self.assertEqual(tree_digest(root / '.runtime/pinned'), engine_before)

            built = tree_digest(app)
            stamp = (app / 'Contents/Resources/Abrams.icns').stat().st_mtime_ns
            self.assertIn('Up to date', run())
            self.assertEqual((tree_digest(app), (app / 'Contents/Resources/Abrams.icns').stat().st_mtime_ns), (built, stamp))
            self.assertEqual(sorted(p.name for p in (root / '.runtime').iterdir()), ['Godot-Abrams.app', 'Godot.app', 'pinned'])

            Image.new('RGBA', (300, 300), (20, 40, 180, 255)).save(root / 'docs/images/abrams-icon.png')
            self.assertIn('Built', run())
            self.assertNotEqual(tree_digest(app), built)
            self.assertEqual(sorted(p.name for p in (root / '.runtime').iterdir()), ['Godot-Abrams.app', 'Godot.app', 'pinned'])

            self.assertIn('Removed', run('--remove'))
            self.assertFalse(app.exists())
            self.assertEqual(tree_digest(root / '.runtime/pinned'), engine_before)

    def test_godot_launcher_prefers_the_wrapper(self):
        with tempfile.TemporaryDirectory() as temp:
            root = fake_checkout(temp)
            env = {k: v for k, v in os.environ.items() if k != 'GODOT_BIN'}
            env['ABRAMS_PYTHON'] = sys.executable
            launch = lambda extra=None: subprocess.run([str(root / 'tools/godot.sh'), '--version'], env=dict(env, **(extra or {})),
                                                       check=True, capture_output=True, text=True).stdout.strip()
            self.assertEqual(launch(), f'stock --path {root}/godot --version')
            subprocess.run(['sh', str(root / 'tools/dev_app_icon.sh')], env=env, check=True, capture_output=True)
            # The wrapper's link runs the same stock binary; the path is what differs.
            wrapper = root / '.runtime/Godot-Abrams.app/Contents/MacOS/Godot'
            probe = root / 'which.sh'
            probe.write_text('#!/bin/sh\necho "$0"\n')
            probe.chmod(0o755)
            os.replace(root / '.runtime/pinned/Godot.app/Contents/MacOS/Godot', root / 'stock')
            os.symlink(probe, root / '.runtime/pinned/Godot.app/Contents/MacOS/Godot')
            self.assertEqual(launch(), str(wrapper))
            self.assertEqual(launch({'GODOT_BIN': str(root / 'stock')}), f'stock --path {root}/godot --version')


class EntryPointTests(unittest.TestCase):
    def test_both_entry_points_set_the_window_icon_from_their_root(self):
        theme = (ROOT / 'godot/scripts/pc_interface_theme.gd').read_text(encoding='utf-8')
        helper = theme.split('static func apply_window_icon', 1)[1].split('\nstatic func ', 1)[0]
        for guard in ['OS.get_name()=="macOS"', 'OS.has_feature("web")', 'DisplayServer.has_feature(DisplayServer.FEATURE_ICON)',
                      'FileAccess.file_exists(path)', '"branding/abrams-icon.png"', 'image.resize(256,256', 'DisplayServer.set_icon(image)']:
            self.assertIn(guard, helper)
        self.assertLess(helper.index('FileAccess.file_exists(path)'), helper.index('DisplayServer.set_icon'))
        for name in ['pc_bridge_viewer.gd', 'portable_setup.gd']:
            script = (ROOT / 'godot/scripts' / name).read_text(encoding='utf-8')
            with self.subTest(script=name):
                self.assertIn('const InterfaceTheme = preload("res://scripts/pc_interface_theme.gd")', script)
                self.assertEqual(script.count('InterfaceTheme.apply_window_icon(directory)'), 1)
                initialize = script.split('func _initialize()', 1)[1].split('\nfunc ', 1)[0]
                self.assertIn('InterfaceTheme.apply_window_icon(directory)', initialize)
                # Called right after the kit or checkout root is resolved.
                self.assertLess(initialize.index('var directory :='), initialize.index('apply_window_icon'))
        # The portable setup project is staged from a fixed file list; the helper
        # must live in a script that list already carries.
        launcher = (ROOT / 'tools/standalone/portable_launcher.py').read_text(encoding='utf-8')
        self.assertIn("'scripts/pc_interface_theme.gd'", launcher)

    def test_shipped_and_source_kits(self):
        allow = json.loads((ROOT / 'tools/package/allowlist.json').read_text())
        for name in ['tools/app_icon.py', 'tools/dev_app_icon.sh']:
            self.assertIn(name, allow['source'])
        # Source kits carry no images; the outline travels with the branding art
        # that the app build needs anyway.
        for name in ['branding/abrams-icon.png', 'tools/app_icon_outline.png']:
            self.assertIn(name, allow['private'])
        builder = (ROOT / 'tools/standalone/build.py').read_text(encoding='utf-8')
        self.assertIn("'tools/app_icon.py'", builder)
        self.assertIn("'tools/app_icon_outline.png'", builder)
        self.assertNotIn("'sips'", builder)
        self.assertNotIn('import app_icon', builder)  # Pillow stays out of the builder's own imports


if __name__ == '__main__':
    unittest.main()
