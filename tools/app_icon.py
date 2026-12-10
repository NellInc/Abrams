#!/usr/bin/env python3
"""Turn the approved Abrams icon into a macOS application icon that macOS shows
as drawn, without its grey plate.

Observed on macOS 27.2.1 (build 26B131): an application icon whose alpha does not
match the system icon outline is shrunk onto a grey plate in the Dock, the app
switcher and Finder. Art merely fitted inside the outline, a full-bleed square
and analytic superellipse masks all got the plate; the art's opaque interior
scaled to cover the outline and multiplied by the system's own outline did not.
conform() applies that recipe. [Inference] On earlier macOS the result reads as
an icon on Apple's standard 824-in-1024 grid.

app_icon_outline.png is that outline, 1024 x 1024, 8-bit grey: 255 inside the
824 px body (x and y 100..923), an anti-aliased edge, 0 outside. macOS 27.2.1
drew it as the plate behind a non-conforming icon; the file keeps that plate's
alpha with its soft shadow cut away, clip((alpha - 200) / 55). Regenerate it on
a newer macOS with `python3 tools/app_icon.py outline <out.png>` (needs pyobjc)
and compare before replacing the tracked file.

Pillow only at import time. pyobjc is optional and only used by `check` and
`outline`, which say so and exit 3 when it is missing.

Usage:
  python3 tools/app_icon.py png  SOURCE.png OUT.png         conforming 1024 PNG
  python3 tools/app_icon.py icns SOURCE.png OUT.icns [--check]
  python3 tools/app_icon.py check APP_OR_ICNS [--save OUT.png]
  python3 tools/app_icon.py outline OUT.png
"""
from __future__ import annotations

import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

from PIL import Image, ImageChops

try:
    from tools.source_guard import inside_source
except ImportError:  # run as a script: tools/ is the import root
    from source_guard import inside_source

OUTLINE = Path(__file__).with_name('app_icon_outline.png')
CANVAS = 1024
# From 834 the art's opaque interior covers the whole outline, so alpha equals
# the outline exactly; 838 keeps four pixels of margin. (Measured on macOS
# 27.2.1: every cover from 834 to 846 is presented without the plate, and 826
# leaves visible gaps at the corners.)
COVER = 838
ICONSET = [(extent, scale) for extent in (16, 32, 128, 256, 512) for scale in (1, 2)]


def conform(source, cover: int = COVER, outline=OUTLINE) -> Image.Image:
    """The art cropped to its opaque box, scaled so its shorter side is `cover`,
    centred on a 1024 canvas, with alpha multiplied by the system outline."""
    art = Image.open(source).convert('RGBA')
    box = art.getchannel('A').point(lambda value: 255 if value > 127 else 0).getbbox()
    if box is None:
        raise ValueError(f'{source}: no opaque pixels')
    art = art.crop(box)
    # The approved art's interior alpha is 252..254; an icon is opaque inside its outline.
    art.putalpha(art.getchannel('A').point(lambda value: 255 if value >= 248 else value))
    scale = cover / min(art.size)
    art = art.resize((round(art.width * scale), round(art.height * scale)), Image.LANCZOS)
    canvas = Image.new('RGBA', (CANVAS, CANVAS), (0, 0, 0, 0))
    canvas.alpha_composite(art, ((CANVAS - art.width) // 2, (CANVAS - art.height) // 2))
    mask = Image.open(outline).convert('L')
    if mask.size != (CANVAS, CANVAS):
        raise ValueError(f'{outline}: outline must be {CANVAS} x {CANVAS}')
    canvas.putalpha(ImageChops.multiply(canvas.getchannel('A'), mask))
    return canvas


def write_iconset(image: Image.Image, directory) -> Path:
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    for extent, scale in ICONSET:
        side = extent * scale
        name = 'icon_%dx%d%s.png' % (extent, extent, '@2x' if scale == 2 else '')
        image.resize((side, side), Image.LANCZOS).save(directory / name)
    return directory


def build_icns(source, output, cover: int = COVER) -> Path:
    """Writes OUTPUT.icns from SOURCE through conform(); macOS only (iconutil)."""
    output = Path(output)
    with tempfile.TemporaryDirectory(prefix='abrams-icon-') as work:
        iconset = write_iconset(conform(source, cover), Path(work) / 'Abrams.iconset')
        built = Path(work) / 'Abrams.icns'
        subprocess.run(['iconutil', '-c', 'icns', str(iconset), '-o', str(built)], check=True)
        # Never leave a partial file where a cache would take it as finished.
        partial = output.with_name(output.name + '.partial')
        shutil.move(built, partial)
        os.replace(partial, output)
    return output


def _appkit():
    try:
        import AppKit  # noqa: PLC0415 - optional, macOS only
    except ImportError:
        return None
    return AppKit


def _throwaway_bundle(icns: Path, parent: Path) -> Path:
    # The icon cache is keyed by path, so every query gets a fresh bundle.
    app = Path(tempfile.mkdtemp(prefix='icon-check-', suffix='.app', dir=parent))
    (app / 'Contents/MacOS').mkdir(parents=True)
    (app / 'Contents/Resources').mkdir()
    os.symlink(Path(icns).resolve(), app / 'Contents/Resources/Icon.icns')  # macOS follows it
    executable = app / 'Contents/MacOS/run'
    executable.write_text('#!/bin/sh\nexit 0\n')
    executable.chmod(0o755)
    (app / 'Contents/Info.plist').write_bytes(plistlib.dumps({
        'CFBundleExecutable': 'run', 'CFBundleIdentifier': 'local.abrams.iconcheck.' + app.stem[-8:].replace('_', '-'),
        'CFBundleName': 'IconCheck', 'CFBundlePackageType': 'APPL', 'CFBundleIconFile': 'Icon.icns',
        'CFBundleInfoDictionaryVersion': '6.0'}))
    return app


def presented(path) -> Image.Image | None:
    """How macOS presents the bundle (or .icns, wrapped in a throwaway bundle) at
    1024 px, via NSWorkspace; None without pyobjc. Launches nothing."""
    AppKit = _appkit()
    if AppKit is None:
        return None
    path = Path(path).resolve()  # NSWorkspace answers relative paths with a generic document icon
    with tempfile.TemporaryDirectory(prefix='abrams-icon-check-') as work:
        app = _throwaway_bundle(path, Path(work)) if path.suffix == '.icns' else path
        icon = AppKit.NSWorkspace.sharedWorkspace().iconForFile_(str(app))
        icon.setSize_((CANVAS, CANVAS))
        rep = AppKit.NSBitmapImageRep.alloc().initWithBitmapDataPlanes_pixelsWide_pixelsHigh_bitsPerSample_samplesPerPixel_hasAlpha_isPlanar_colorSpaceName_bytesPerRow_bitsPerPixel_(
            None, CANVAS, CANVAS, 8, 4, True, False, AppKit.NSCalibratedRGBColorSpace, 0, 0)
        context = AppKit.NSGraphicsContext.graphicsContextWithBitmapImageRep_(rep)
        AppKit.NSGraphicsContext.saveGraphicsState()
        AppKit.NSGraphicsContext.setCurrentContext_(context)
        icon.drawInRect_fromRect_operation_fraction_(((0, 0), (CANVAS, CANVAS)), ((0, 0), (0, 0)), AppKit.NSCompositingOperationCopy, 1.0)
        AppKit.NSGraphicsContext.restoreGraphicsState()
        png = Path(work) / 'presented.png'
        rep.representationUsingType_properties_(AppKit.NSBitmapImageFileTypePNG, {}).writeToFile_atomically_(str(png), True)
        return Image.open(png).convert('RGBA').copy()


def plate_share(image: Image.Image, outline=OUTLINE) -> float:
    """Share of bright grey pixels in a band just inside the outline's top edge:
    near 1 when macOS drew its plate, near 0 when it drew the icon as given."""
    left, top, right, _ = Image.open(outline).getbbox()
    quarter = (right - left) // 4
    band = image.convert('RGBA').crop((left + quarter, top + 8, right - quarter, top + 18))
    pixels = list(band.getdata())
    grey = sum(1 for r, g, b, a in pixels if a > 250 and r > 150 and abs(r - g) < 8 and abs(g - b) < 8)
    return grey / len(pixels)


def check(path, save=None) -> dict | None:
    image = presented(path)
    if image is None:
        return None
    if save:
        image.save(save)
    share = plate_share(image)
    return {'plate': share > 0.5, 'grey_share': round(share, 3)}


def capture_outline(output) -> Path | None:
    """Regenerates the outline from the plate macOS draws behind a full-bleed square."""
    if _appkit() is None:
        return None
    with tempfile.TemporaryDirectory(prefix='abrams-outline-') as work:
        square = Image.new('RGBA', (CANVAS, CANVAS), (32, 64, 32, 255))
        iconset = write_iconset(square, Path(work) / 'Square.iconset')
        icns = Path(work) / 'Square.icns'
        subprocess.run(['iconutil', '-c', 'icns', str(iconset), '-o', str(icns)], check=True)
        alpha = presented(icns).getchannel('A')
    alpha.point(lambda value: max(0, min(255, int((value - 200) / 55.0 * 255)))).save(output)
    return Path(output)


def main(argv=None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    command = args.pop(0) if args else ''
    outputs = {'png': args[1:2], 'icns': args[1:2], 'check': args[2:3], 'outline': args[0:1]}.get(command, [])
    if any(inside_source(path) for path in outputs):
        print('output must be outside the original sources', file=sys.stderr)
        return 2
    if command == 'png' and len(args) == 2:
        conform(args[0]).save(args[1])
        return 0
    if command == 'icns' and len(args) in (2, 3) and args[2:] in ([], ['--check']):
        build_icns(args[0], args[1])
        if args[2:]:
            return _report(check(args[1]))
        return 0
    if command == 'check' and len(args) in (1, 3) and (len(args) == 1 or args[1] == '--save'):
        return _report(check(args[0], args[2] if len(args) == 3 else None))
    if command == 'outline' and len(args) == 1:
        if capture_outline(args[0]) is None:
            print('outline: needs pyobjc (AppKit); nothing written', file=sys.stderr)
            return 3
        print('wrote', args[0])
        return 0
    print(__doc__.split('Usage:')[1].rstrip(), file=sys.stderr)
    return 2


def _report(result) -> int:
    if result is None:
        print('check: skipped, pyobjc (AppKit) is not available', file=sys.stderr)
        return 3
    print('macOS presents it %s (grey share %.3f)' % ('ON THE GREY PLATE' if result['plate'] else 'without a plate', result['grey_share']))
    return 1 if result['plate'] else 0


if __name__ == '__main__':
    sys.exit(main())
