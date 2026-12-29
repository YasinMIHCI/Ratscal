"""Ratscal — the game's own icon (the .exe and the window): a rat's head
in sunglasses and its denim collar, under the red-pink lamp.

    python scripts/dev/make_app_icon.py

Writes assets/icons/app/rat_icon.png (256 px, project.godot config/icon) and
assets/icons/app/rat_icon.ico (256..16 px, PNG-compressed entries: the
Windows export's application/icon and config/windows_native_icon). Drawn
here on a 32x32 grid with the game's palette (same style as
make_game_icons.py), scaled up with nearest-neighbour so the pixels stay
sharp; 16 px is a 2x2 average. Pure Python (zlib PNG writer), no
third-party asset. Owner's request, 2026-10-19.
"""
import os
import struct
import zlib

SIZE = 32
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "icons", "app")
ICO_SIZES = [256, 128, 64, 48, 32, 16]


def hex_color(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)


INK = hex_color("1a1418")
VOID = hex_color("140f11")
PANEL = hex_color("231a1f")
CREAM = hex_color("ecdfc8")
CREAM_DARK = hex_color("b9a98f")
ACCENT = hex_color("ff3d61")
ACCENT_DARK = hex_color("a3203a")
GLOW = hex_color("4a1c27")
FUR = hex_color("8d8288")
FUR_LIGHT = hex_color("aca1a6")
FUR_DARK = hex_color("5f555b")
EAR_PINK = hex_color("e58e9f")
DENIM = hex_color("3d5d8f")
DENIM_LIGHT = hex_color("6286bd")
SEAM = hex_color("d08a3a")


class Layer:
    def __init__(self):
        self.px = [[None] * SIZE for _ in range(SIZE)]

    def put(self, x, y, c):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            self.px[y][x] = c

    def rect(self, x0, y0, x1, y1, c):
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.put(x, y, c)

    def ellipse(self, cx, cy, rx, ry, c):
        for y in range(SIZE):
            for x in range(SIZE):
                if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                    self.put(x, y, c)

    def outline(self, c=INK):
        add = []
        for y in range(SIZE):
            for x in range(SIZE):
                if self.px[y][x] is not None:
                    continue
                if any(0 <= x + dx < SIZE and 0 <= y + dy < SIZE and self.px[y + dy][x + dx] not in (None, c)
                       for dy in (-1, 0, 1) for dx in (-1, 0, 1)):
                    add.append((x, y))
        for x, y in add:
            self.px[y][x] = c

    def over(self, other):
        """`other` drawn on top of this layer."""
        for y in range(SIZE):
            for x in range(SIZE):
                if other.px[y][x] is not None:
                    self.px[y][x] = other.px[y][x]


def background():
    """A dark rounded square, the lamp's red-pink glow from the top."""
    bg = Layer()
    bg.rect(0, 0, SIZE - 1, SIZE - 1, VOID)
    bg.ellipse(16, 7, 17, 13, GLOW)
    bg.ellipse(16, 4, 9, 6, ACCENT_DARK)
    bg.rect(13, 0, 18, 1, ACCENT)  # the lamp itself, at the top edge
    for x, y in ((0, 0), (1, 0), (0, 1), (SIZE - 1, 0), (SIZE - 2, 0), (SIZE - 1, 1),
                 (0, SIZE - 1), (1, SIZE - 1), (0, SIZE - 2), (SIZE - 1, SIZE - 1), (SIZE - 2, SIZE - 1), (SIZE - 1, SIZE - 2)):
        bg.px[y][x] = None  # rounded corners
    return bg


def rat():
    r = Layer()
    # Ears, then the head over them.
    for cx in (7.5, 24.5):
        r.ellipse(cx, 9.5, 5.2, 5.2, FUR)
        r.ellipse(cx, 9.8, 3.2, 3.2, EAR_PINK)
    r.ellipse(16, 17, 10.5, 9.0, FUR)
    r.ellipse(19.5, 18.5, 6.5, 7.0, FUR_DARK)  # shade on its right cheek
    r.ellipse(16, 16, 9.0, 7.5, FUR)
    r.ellipse(14, 12.5, 4.5, 2.0, FUR_LIGHT)  # top of the head catching the lamp
    # Muzzle, buck teeth, nose.
    r.ellipse(16, 23, 5.2, 3.8, FUR_LIGHT)
    r.rect(15, 26, 16, 27, CREAM)
    r.put(16, 27, CREAM_DARK)
    r.ellipse(16, 21.6, 2.2, 1.6, ACCENT)
    r.put(15, 21, CREAM)
    # Sunglasses: two dark lenses, a bridge, a faint pink sheen.
    r.ellipse(11.5, 16.5, 4.0, 3.0, VOID)
    r.ellipse(20.5, 16.5, 4.0, 3.0, VOID)
    r.rect(14, 15, 18, 15, VOID)
    r.rect(5, 15, 7, 15, VOID)  # the arms
    r.rect(25, 15, 27, 15, VOID)
    r.put(10, 15, ACCENT)
    r.put(9, 16, ACCENT_DARK)
    r.put(19, 15, ACCENT)
    r.put(18, 16, ACCENT_DARK)
    # The denim jacket's collar, orange seams.
    r.rect(7, 28, 25, 31, DENIM)
    r.rect(9, 27, 13, 29, DENIM_LIGHT)
    r.rect(19, 27, 23, 29, DENIM_LIGHT)
    r.rect(14, 29, 18, 31, FUR_DARK)  # the neck in the V
    for x in (9, 23):
        r.put(x, 30, SEAM)
    r.outline()
    # Whiskers drawn after the outline: thin, over the dark edge.
    for y, dy in ((22, -1), (24, 0)):
        for i in range(4):
            r.put(10 - i, y + (dy if i > 1 else 0), CREAM_DARK)
            r.put(22 + i, y + (dy if i > 1 else 0), CREAM_DARK)
    return r


def scaled(px, size):
    """The 32x32 grid at `size` px: nearest-neighbour up, 2x2 average down."""
    out = []
    for y in range(size):
        row = []
        for x in range(size):
            if size >= SIZE:
                row.append(px[y * SIZE // size][x * SIZE // size])
                continue
            f = SIZE // size
            cells = [px[y * f + j][x * f + i] for j in range(f) for i in range(f)]
            solid = [c for c in cells if c is not None]
            if len(solid) * 2 < len(cells):
                row.append(None)
                continue
            row.append(tuple(sum(c[k] for c in solid) // len(solid) for k in range(4)))
        out.append(row)
    return out


def png_bytes(px):
    size = len(px)
    raw = b""
    for row in px:
        raw += b"\x00" + b"".join(bytes(p if p else (0, 0, 0, 0)) for p in row)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    return png + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def main():
    icon = background()
    icon.over(rat())
    os.makedirs(OUT_DIR, exist_ok=True)
    pngs = [png_bytes(scaled(icon.px, s)) for s in ICO_SIZES]
    with open(os.path.join(OUT_DIR, "rat_icon.png"), "wb") as f:
        f.write(pngs[0])
    header = struct.pack("<HHH", 0, 1, len(pngs))
    entries = b""
    offset = 6 + 16 * len(pngs)
    for size, data in zip(ICO_SIZES, pngs):
        dim = 0 if size >= 256 else size
        entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    with open(os.path.join(OUT_DIR, "rat_icon.ico"), "wb") as f:
        f.write(header + entries + b"".join(pngs))
    print(os.path.abspath(OUT_DIR))


if __name__ == "__main__":
    main()
