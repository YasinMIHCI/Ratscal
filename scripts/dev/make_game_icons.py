"""Ratscal — the mini-games' pixel-art icons (lobby, scoreboard).

    python scripts/dev/make_game_icons.py

Writes assets/icons/games/<name>.png: 24x24 RGBA, drawn here in code with
the game's palette (scripts/ui_style.gd) and a dark outline added around
every shape. Shown at 3x (72 px) with nearest filtering, like the reference
lobby the owner sent (2026-10-16). Pure Python (zlib PNG writer), no
third-party asset.

A new mini-game: add a function drawing its icon, an entry in ICONS, run
this, then add the path to GameManager.MINIGAME_ICONS.
"""
import os
import struct
import zlib

SIZE = 24
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "icons", "games")


def hex_color(h):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)


# The palette (ui_style.gd + a few shades).
INK = hex_color("1a1418")
CREAM = hex_color("ecdfc8")
CREAM_DARK = hex_color("b9a98f")
ACCENT = hex_color("ff3d61")
ACCENT_DARK = hex_color("a3203a")
GREEN = hex_color("6fd38f")
GREEN_DARK = hex_color("2f8a55")
GOLD = hex_color("f2c14e")
GOLD_DARK = hex_color("b8862a")
GREY = hex_color("6a5f66")
GREY_DARK = hex_color("3d3439")
WOOD = hex_color("8a5a3c")
WOOD_DARK = hex_color("5a3826")
VOID = hex_color("140f11")
TEAL = hex_color("5ee0c8")


class Canvas:
    def __init__(self):
        self.px = [[None] * SIZE for _ in range(SIZE)]

    def put(self, x, y, c):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            self.px[y][x] = c

    def rect(self, x0, y0, x1, y1, c):
        """Inclusive corners."""
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                self.put(x, y, c)

    def ellipse(self, cx, cy, rx, ry, c):
        for y in range(SIZE):
            for x in range(SIZE):
                if ((x + 0.5 - cx) / rx) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                    self.put(x, y, c)

    def glyph(self, x0, y0, rows, c):
        for dy, row in enumerate(rows):
            for dx, ch in enumerate(row):
                if ch == "#":
                    self.put(x0 + dx, y0 + dy, c)

    def outline(self, c=INK):
        """A 1 px dark outline around everything drawn (8-neighbourhood)."""
        add = []
        for y in range(SIZE):
            for x in range(SIZE):
                if self.px[y][x] is not None:
                    continue
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        nx, ny = x + dx, y + dy
                        if 0 <= nx < SIZE and 0 <= ny < SIZE and self.px[ny][nx] not in (None, c):
                            add.append((x, y))
                            break
                    else:
                        continue
                    break
        for x, y in add:
            self.px[y][x] = c

    def save(self, name):
        raw = b""
        for row in self.px:
            raw += b"\x00" + b"".join(bytes(p if p else (0, 0, 0, 0)) for p in row)

        def chunk(tag, data):
            return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

        png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
        png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
        os.makedirs(OUT_DIR, exist_ok=True)
        path = os.path.abspath(os.path.join(OUT_DIR, name + ".png"))
        with open(path, "wb") as f:
            f.write(png)
        print(path)


# ---------------------------------------------------------------------------
# The icons
# ---------------------------------------------------------------------------

def two_buttons():
    """Les deux boutons: a green and a red arcade button on their pedestals."""
    c = Canvas()
    for x0, cap, cap_dark in ((2, GREEN, GREEN_DARK), (13, ACCENT, ACCENT_DARK)):
        c.rect(x0, 13, x0 + 8, 21, GREY)  # pedestal
        c.rect(x0 + 6, 13, x0 + 8, 21, GREY_DARK)
        c.rect(x0, 13, x0 + 8, 13, CREAM_DARK)  # its top edge
        c.rect(x0, 11, x0 + 8, 12, GREY_DARK)  # the ring the cap sits in
        c.ellipse(x0 + 4.5, 10.6, 4.4, 2.6, cap_dark)
        c.ellipse(x0 + 4.5, 9.6, 4.2, 2.4, cap)
        c.put(x0 + 3, 8, CREAM)
        c.put(x0 + 4, 8, CREAM)
    c.outline()
    c.save("two_buttons")


def slot_machine():
    """Machine à sous: the red cabinet, "67" on the reels, the lever."""
    c = Canvas()
    c.rect(3, 4, 17, 21, ACCENT)  # cabinet
    c.rect(15, 4, 17, 21, ACCENT_DARK)
    c.rect(3, 2, 17, 4, GOLD)  # marquee
    c.rect(3, 4, 17, 4, GOLD_DARK)
    for x in (4, 7, 10, 13, 16):
        c.put(x, 3, CREAM)  # bulbs
    c.rect(5, 7, 15, 13, CREAM)  # reel window
    c.rect(5, 12, 15, 13, CREAM_DARK)
    c.glyph(6, 8, ["###", "#..", "###", "#.#", "###"], ACCENT_DARK)  # 6
    c.glyph(11, 8, ["###", "..#", ".#.", ".#.", ".#."], ACCENT_DARK)  # 7
    c.rect(5, 16, 15, 18, VOID)  # coin tray
    c.put(9, 17, GOLD)
    c.put(11, 17, GOLD)
    c.rect(19, 9, 19, 15, GREY)  # lever
    c.rect(18, 15, 19, 16, GREY_DARK)
    c.ellipse(19.5, 7.5, 1.9, 1.9, ACCENT)
    c.put(19, 6, CREAM)
    c.outline()
    c.save("slot_machine")


def pair_impair():
    """Pair ou impair: a door ajar, the hall's light spilling in."""
    c = Canvas()
    c.rect(5, 2, 18, 21, WOOD_DARK)  # frame
    c.rect(7, 4, 16, 21, VOID)  # the dark room beyond
    c.rect(11, 4, 16, 21, GOLD)  # light through the gap
    c.rect(14, 4, 16, 21, GOLD_DARK)
    # The leaf, swung in, seen almost edge-on (narrower at the bottom).
    for y in range(4, 22):
        c.rect(7, y, 10 if y < 13 else 9, y, WOOD)
    c.rect(8, 6, 9, 6, GOLD)  # brass number plate
    c.put(9, 13, GOLD)  # knob
    # The light on the floor in front of the door.
    c.rect(10, 22, 19, 22, GOLD_DARK)
    c.rect(12, 23, 21, 23, GOLD_DARK)
    c.outline()
    c.save("pair_impair")


def radio():
    """La radio: an old cathedral radio, its dial lit, a "?" in the air."""
    c = Canvas()
    c.ellipse(11.5, 11.0, 8.4, 7.0, WOOD)  # the arched top
    c.rect(3, 11, 20, 21, WOOD)  # cabinet
    c.rect(17, 11, 20, 21, WOOD_DARK)
    c.ellipse(11.5, 11.5, 5.6, 4.6, CREAM_DARK)  # fabric grille
    c.rect(6, 11, 17, 14, CREAM_DARK)
    for x in (8, 11, 14):
        c.rect(x, 7, x, 14, WOOD_DARK)  # its wooden slats
    c.rect(6, 16, 17, 17, GOLD)  # dial window, lit
    c.put(11, 16, ACCENT)  # the needle
    c.put(11, 17, ACCENT)
    c.rect(6, 19, 7, 20, GREY_DARK)  # knobs
    c.rect(16, 19, 17, 20, GREY_DARK)
    c.rect(4, 22, 5, 22, WOOD_DARK)  # feet
    c.rect(18, 22, 19, 22, WOOD_DARK)
    c.glyph(19, 0, [".##.", "#..#", "..#.", ".#..", "....", ".#.."], ACCENT)  # who is it?
    c.outline()
    c.save("radio")


def roulette():
    """La roulette russe: a revolver seen from the side, its six-shot drum."""
    c = Canvas()
    c.rect(2, 7, 15, 9, GREY)  # barrel
    c.rect(2, 9, 15, 9, GREY_DARK)
    c.rect(2, 6, 3, 6, GREY_DARK)  # front sight
    c.ellipse(15.5, 10.0, 3.6, 3.6, GREY_DARK)  # the drum
    c.ellipse(15.5, 9.6, 3.0, 3.0, GREY)
    for x, y in ((14, 8), (17, 8), (14, 11), (17, 11)):
        c.put(x, y, VOID)  # chambers
    c.put(15, 10, ACCENT)  # the one with the bullet
    c.rect(18, 6, 20, 13, GREY_DARK)  # frame + hammer
    c.rect(20, 5, 21, 6, GREY_DARK)
    for y in range(13, 22):  # wooden grip, raked back
        x0 = 17 + (y - 13) // 3
        c.rect(x0, y, x0 + 4, y, WOOD)
        c.put(x0 + 4, y, WOOD_DARK)
    c.ellipse(15.0, 15.0, 2.2, 2.0, GREY_DARK)  # trigger guard
    c.put(15, 15, VOID)
    c.put(15, 14, GREY)  # trigger
    c.glyph(3, 13, ["##.", "#.#", "##.", "#.#", "#.#"], ACCENT)  # "R"
    c.outline()
    c.save("roulette")


def clown():
    """Le clown: a clown's face, red nose, pointy hat, and a "?"."""
    c = Canvas()
    c.ellipse(11.5, 14.0, 7.0, 6.5, CREAM)  # the mask
    c.ellipse(11.5, 15.0, 6.6, 5.0, CREAM_DARK)
    c.ellipse(11.5, 13.6, 6.2, 5.4, CREAM)
    for x in (8, 15):
        c.rect(x, 12, x + 1, 13, VOID)  # eyes
    c.ellipse(11.5, 15.5, 1.9, 1.9, ACCENT)  # the nose
    c.put(11, 15, CREAM)
    c.rect(9, 18, 14, 18, ACCENT_DARK)  # smile
    c.put(8, 17, ACCENT_DARK)
    c.put(15, 17, ACCENT_DARK)
    for y in range(1, 8):  # pointy hat
        half = (y - 1) // 2
        c.rect(11 - half, y, 12 + half, y, GOLD)
        c.put(12 + half, y, GOLD_DARK)
    c.ellipse(11.5, 0.8, 1.2, 1.0, CREAM)
    for x in range(4, 20, 3):  # the ruff
        c.ellipse(x + 0.5, 21.0, 1.6, 1.3, CREAM_DARK)
    c.glyph(19, 2, [".##.", "#..#", "..#.", ".#..", "....", ".#.."], TEAL)
    c.outline()
    c.save("clown")


def pair():
    """On fait la paire: two red handsets joined by their curly cord."""
    c = Canvas()
    for x0 in (1, 13):
        c.rect(x0 + 2, 4, x0 + 7, 6, ACCENT)  # the grip
        c.rect(x0 + 2, 6, x0 + 7, 6, ACCENT_DARK)
        c.ellipse(x0 + 2.0, 6.5, 2.2, 2.6, ACCENT)  # ear and mouth pieces
        c.ellipse(x0 + 8.0, 6.5, 2.2, 2.6, ACCENT)
        c.put(x0 + 2, 7, ACCENT_DARK)
        c.put(x0 + 8, 7, ACCENT_DARK)
    for i, x in enumerate(range(5, 20)):  # the cord, curling down between them
        y = 14 + (1 if i % 2 == 0 else 0) + (2 if 7 <= x <= 17 else 0)
        c.put(x, y, GREY)
    c.ellipse(11.5, 19.0, 3.2, 2.6, GREEN)  # the knot: a pair
    c.put(10, 18, CREAM)
    c.outline()
    c.save("pair")


def middle():
    """Le nombre du milieu: a number line, three marks, the middle one lit."""
    c = Canvas()
    c.rect(1, 15, 22, 16, CREAM_DARK)  # the line
    for x in (2, 21):
        c.rect(x, 12, x, 19, CREAM_DARK)  # its ends
    for x, h in ((5, 3), (17, 3)):
        c.rect(x, 15 - h, x, 16 + h, GREY)  # two numbers
    c.rect(11, 9, 12, 21, GOLD)  # the middle one, closest to the average
    c.rect(12, 9, 12, 21, GOLD_DARK)
    c.ellipse(11.5, 5.5, 3.0, 3.0, TEAL)  # the average, pointing at it
    c.glyph(10, 4, ["###", "#.#", "###"], VOID)
    c.outline()
    c.save("middle")


def _ballot_box(c, mark, mark_dark):
    c.rect(3, 12, 20, 22, WOOD)  # the box
    c.rect(17, 12, 20, 22, WOOD_DARK)
    c.rect(3, 11, 20, 11, WOOD_DARK)
    c.rect(7, 11, 16, 11, VOID)  # the slot
    c.rect(8, 2, 15, 10, CREAM)  # the ballot going in
    c.rect(14, 2, 15, 10, CREAM_DARK)
    return c


def vote_good():
    """Le vote bienveillant: a ballot with a green check going into the box."""
    c = _ballot_box(Canvas(), GREEN, GREEN_DARK)
    for x, y in ((9, 6), (10, 7), (11, 6), (12, 5), (13, 4)):
        c.put(x, y, GREEN_DARK)
    c.outline()
    c.save("vote_good")


def vote_bad():
    """Le vote malveillant: a ballot with a red cross going into the box."""
    c = _ballot_box(Canvas(), ACCENT, ACCENT_DARK)
    for k in range(5):
        c.put(9 + k, 4 + k, ACCENT_DARK)
        c.put(13 - k, 4 + k, ACCENT_DARK)
    c.outline()
    c.save("vote_bad")


def unknown():
    """Fallback for a mini-game without its icon yet: a ringing "?" phone line."""
    c = Canvas()
    c.ellipse(12, 12, 9.5, 9.5, GREY_DARK)
    c.ellipse(12, 11.5, 8.5, 8.5, GREY)
    c.glyph(10, 7, [".##.", "#..#", "...#", "..#.", ".#..", "....", ".#.."], TEAL)
    c.outline()
    c.save("unknown")


def bomb():
    """La patate chaude: a round black bomb, its fuse sparking."""
    c = Canvas()
    c.ellipse(10.5, 14.5, 7.6, 7.6, GREY_DARK)
    c.ellipse(9.5, 13.5, 6.0, 6.0, VOID)
    c.rect(6, 10, 7, 11, GREY)  # shine
    c.rect(9, 5, 12, 7, GREY)  # the cap
    c.rect(11, 5, 12, 7, GREY_DARK)
    for x, y in ((12, 4), (13, 3), (14, 3), (15, 2)):
        c.put(x, y, CREAM_DARK)  # the fuse
    for x, y in ((17, 1), (16, 0), (18, 0), (17, 2), (19, 2), (16, 2)):
        c.put(x, y, GOLD)
    c.put(17, 1, ACCENT)  # the spark's heart
    c.outline()
    c.save("bomb")


def blackjack():
    """Le Black Jack du rat: two playing cards fanned, an ace and a "21"."""
    c = Canvas()
    for y in range(4, 19):  # back card, tilted left
        x0 = 3 + (18 - y) // 5
        c.rect(x0, y, x0 + 8, y, CREAM_DARK)
    c.rect(10, 6, 20, 21, CREAM)  # front card
    c.rect(19, 7, 20, 21, CREAM_DARK)
    c.glyph(12, 8, [".#.", "#.#", "###", "#.#"], ACCENT)  # "A"
    c.glyph(13, 14, ["##..#.", "..#.##", ".#...#", "###..#"], INK)  # "21"
    c.put(18, 9, ACCENT)
    c.rect(17, 10, 19, 10, ACCENT)  # a little heart
    c.put(18, 11, ACCENT)
    c.outline()
    c.save("blackjack")


def chairs():
    """Les chaises musicales: a wooden chair and a music note."""
    c = Canvas()
    c.rect(4, 4, 6, 21, WOOD)  # back post (left), up to the backrest
    c.rect(4, 4, 13, 6, WOOD)  # backrest top
    c.rect(4, 12, 15, 14, WOOD)  # the seat
    c.rect(4, 14, 15, 14, WOOD_DARK)
    c.rect(13, 14, 15, 21, WOOD_DARK)  # front leg
    c.rect(5, 15, 6, 21, WOOD_DARK)
    c.ellipse(18.5, 9.5, 2.4, 1.8, GOLD)  # the note
    c.rect(20, 1, 20, 9, GOLD)
    c.rect(20, 1, 22, 2, GOLD)
    c.outline()
    c.save("chairs")


def imitator():
    """L'imitateur: a rat's open mouth, and the noise coming out of it."""
    c = Canvas()
    c.ellipse(8, 7, 3.6, 3.6, GREY)  # ears
    c.ellipse(3.5, 9, 2.6, 2.8, GREY)
    c.ellipse(8, 13, 7, 7, GREY)  # head
    c.ellipse(8, 7, 1.8, 1.8, ACCENT_DARK)
    c.rect(4, 10, 5, 11, CREAM)  # eye
    c.put(5, 11, INK)
    c.ellipse(12, 14.5, 3.2, 3.6, VOID)  # the mouth, wide open
    c.rect(11, 15, 13, 17, ACCENT)  # tongue
    c.rect(11, 11, 12, 12, CREAM)  # teeth
    for i, (x, h) in enumerate(((17, 2), (19, 4), (21, 6))):  # the noise
        c.rect(x, 14 - h, x, 14 + h, (GOLD, GOLD, GOLD_DARK)[i])
    c.outline()
    c.save("imitator")


def heist():
    """Casse du fromage: a wedge of cheese with a burglar's mask."""
    c = Canvas()
    for i in range(18):  # the wedge
        c.rect(3 + i, 13 - i // 3, 3 + i, 20, GOLD)
    c.rect(3, 18, 20, 20, GOLD_DARK)
    c.ellipse(8, 18, 1.8, 1.4, GOLD_DARK)
    c.ellipse(16.5, 18, 2.0, 1.6, GOLD_DARK)
    c.ellipse(18, 11, 1.4, 1.4, GOLD_DARK)
    c.rect(4, 11, 20, 15, INK)  # the mask
    c.rect(1, 12, 3, 13, INK)
    c.rect(21, 11, 22, 12, INK)
    c.rect(7, 12, 10, 13, CREAM)  # eyes
    c.rect(14, 12, 17, 13, CREAM)
    c.rect(9, 12, 10, 13, ACCENT)
    c.rect(16, 12, 17, 13, ACCENT)
    c.outline(CREAM_DARK)
    c.save("heist")


def undercover():
    """Le mot de travers: three word cards, one of them askew."""
    c = Canvas()
    for x in (2, 16):
        c.rect(x, 7, x + 5, 16, CREAM)
        c.rect(x + 1, 10, x + 4, 10, GREY)
        c.rect(x + 1, 13, x + 3, 13, GREY)
    for i in range(12):  # the odd one, leaning
        c.rect(8 + i // 4, 4 + i, 14 + i // 4, 4 + i, ACCENT)
    c.glyph(10, 6, ["###", "..#", ".#.", "...", ".#."], CREAM)
    c.rect(4, 20, 19, 20, GREY_DARK)
    c.outline()
    c.save("undercover")


def truth():
    """Vérité ou arnaque: a speech bubble, half green, half red."""
    c = Canvas()
    c.ellipse(12, 10, 10.5, 8, GREEN)
    for y in range(24):
        for x in range(12, 24):
            if c.px[y][x] is not None:
                c.px[y][x] = ACCENT
    for i in range(5):  # its tail
        c.rect(6, 16 + i, 11 - i, 16 + i, GREEN)
    c.glyph(4, 8, ["....#", "...#.", "#.#..", ".#..."], CREAM)
    c.glyph(15, 7, ["#...#", ".#.#.", "..#..", ".#.#.", "#...#"], CREAM)
    c.outline()
    c.save("truth")


def ghost_phone():
    """Sonnerie fantôme: the red phone's ghost, ringing in the dark."""
    c = Canvas()
    c.ellipse(12, 10, 7, 8, CREAM)
    c.rect(5, 10, 18, 19, CREAM)
    for x in (5, 9, 13, 17):  # the sheet's hem
        c.rect(x, 20, x + 1, 21, CREAM)
    c.rect(4, 3, 19, 5, ACCENT)  # the handset, as a hat
    c.rect(3, 4, 6, 7, ACCENT)
    c.rect(17, 4, 20, 7, ACCENT)
    c.ellipse(9.5, 11, 1.5, 2.0, VOID)
    c.ellipse(14.5, 11, 1.5, 2.0, VOID)
    c.ellipse(12, 16, 1.6, 2.0, VOID)
    c.outline()
    for x, y in ((1, 2), (0, 5), (22, 2), (23, 5)):
        c.rect(x, y, x, y + 1, GOLD)
    c.save("ghost_phone")


ICONS = [two_buttons, slot_machine, pair_impair, radio, roulette, clown, pair, middle, vote_good, vote_bad, bomb, blackjack, chairs,
         imitator, heist, undercover, truth, ghost_phone, unknown]

if __name__ == "__main__":
    for make in ICONS:
        make()
