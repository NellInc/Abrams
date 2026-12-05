"""Bulk equivalents of the original presentation observers' byte comparisons.

No tolerance, colour key, skipped pixels or guest memory access is introduced.
"""

INVALID_EGA16 = bytes(int(i > 15) for i in range(256))
_PALETTE_TABLES: dict[tuple, tuple[bytes, bytes, bytes]] = {}
_MAX_PALETTE_TABLES = 64


def has_invalid_ega16(pixels) -> bool:
    if isinstance(pixels, (bytes, bytearray)):
        return bool(pixels.translate(INVALID_EGA16).count(1))
    return any(p < 0 or p > 15 for p in pixels)


def _palette_tables(palette):
    if len(palette) != 16:
        raise ValueError('invalid EGA indexed RGB data')
    try:
        key = tuple(tuple(color) for color in palette)
    except TypeError as error:
        raise ValueError('invalid EGA indexed RGB data') from error
    tables = _PALETTE_TABLES.get(key)
    if tables is not None:
        return tables
    if any(len(color) != 3 for color in key):
        raise ValueError('invalid EGA indexed RGB data')
    pad = bytes(240)
    try:
        tables = (
            bytes(color[0] for color in key) + pad,
            bytes(color[1] for color in key) + pad,
            bytes(color[2] for color in key) + pad,
        )
    except (TypeError, ValueError) as error:
        raise ValueError('invalid EGA indexed RGB data') from error
    if len(_PALETTE_TABLES) >= _MAX_PALETTE_TABLES:
        _PALETTE_TABLES.pop(next(iter(_PALETTE_TABLES)))
    _PALETTE_TABLES[key] = tables
    return tables


def bgrx_rect_rgb(raw, width, height, rect):
    x, y, w, h = rect
    if (any(type(n) is not int for n in (width, height, x, y, w, h))
            or width <= 0 or height <= 0 or min(x, y, w, h) < 0
            or x+w > width or y+h > height or len(raw) != width*height*4):
        raise ValueError('invalid packed BGRX crop')
    if w == 0 or h == 0:
        return b''
    stride = width * 4
    row_bytes = w * 4
    start = (y * width + x) * 4
    rows = b''.join(raw[at:at + row_bytes] for at in range(start, start + h * stride, stride))
    rgb = bytearray(w*h*3)
    rgb[0::3], rgb[1::3], rgb[2::3] = rows[2::4], rows[1::4], rows[0::4]
    return bytes(rgb)


def indexed_rgb(pixels, palette):
    t0, t1, t2 = _palette_tables(palette)
    if isinstance(pixels, (bytes, bytearray)):
        raw_pixels = pixels
    else:
        try:
            raw_pixels = bytes(pixels)
        except (TypeError, ValueError) as error:
            raise ValueError('invalid EGA indexed RGB data') from error
    if has_invalid_ega16(raw_pixels):
        raise ValueError('invalid EGA indexed RGB data')
    if not raw_pixels:
        return b''
    rgb = bytearray(len(raw_pixels)*3)
    rgb[0::3] = raw_pixels.translate(t0)
    rgb[1::3] = raw_pixels.translate(t1)
    rgb[2::3] = raw_pixels.translate(t2)
    return bytes(rgb)


class BgrxRectProof:
    """Exact RGB target with compiled row ranges and independent BGR byte planes.

    Every match reads all current RGB bytes. The fourth native byte is padding,
    exactly as in bgrx_rect_rgb. No digest or prior match grants a hit.
    """
    def __init__(self, rgb, width, height, rect):
        x, y, w, h = rect
        if (any(type(n) is not int for n in (width, height, x, y, w, h))
                or width <= 0 or height <= 0 or min(x, y, w, h) < 0
                or x+w > width or y+h > height):
            raise ValueError('invalid packed BGRX crop')
        self.length = width*height*4
        self.complete = len(rgb) == w*h*3
        self.rows = tuple((((y+row)*width+x)*4, ((y+row)*width+x+w)*4) for row in range(h))
        if self.complete:
            # Independent R/G/B byte planes avoid giant integer allocations while
            # verifying every single current R, G, B byte and ignoring X padding.
            self._r = bytes(rgb[0::3])
            self._g = bytes(rgb[1::3])
            self._b = bytes(rgb[2::3])

    def matches(self, raw):
        if len(raw) != self.length:
            raise ValueError('invalid packed BGRX crop')
        if not self.complete:
            return False
        if not self.rows:
            return True
        cropped = b''.join(raw[a:b] for a, b in self.rows)
        return cropped[2::4] == self._r and cropped[1::4] == self._g and cropped[0::4] == self._b
