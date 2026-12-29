"""Ratscal — the counting, falling and exploding sounds (2026-12-29), made by
the project itself.

    python -B scripts/dev/audio/synth_goofy.py [name ...]     (needs ffmpeg)

Same rules as synth_juice.py: pure Python, fixed seeds, one process per
sound, assets/sounds/synth/*.ogg.

  juice_chip / mult / fire / total   the points being counted (score_tally.gd)
  goofy_*                            a rat pushed over (shove.gd)
  boom_*                             "Sonnerie fantôme"'s booby-trapped phone
  noise_*                            "L'imitateur": noises to copy with one's mouth
"""
import math
import random
import sys
from concurrent.futures import ProcessPoolExecutor

from synth_juice import blip, env, mix_at, note, noise_sweep, square, triangle
from synth_sounds import RATE, TAU, Biquad, OnePole, seconds, soft_clip, write


def ping(freq, secs, decay, detune=0.0):
    n = seconds(secs)
    return [(math.sin(TAU * freq * i / RATE) + 0.5 * math.sin(TAU * freq * (2.76 + detune) * i / RATE) * math.exp(-i / RATE * decay))
            * math.exp(-decay * i / RATE) * env(i, n, 0.001, 0.01) for i in range(n)]


# ------------------------------------------------------------------ counting

def chip():
    """One clay chip on the pile, with a note in it (pitched up as they fall)."""
    rng = random.Random(40)
    out = [0.0] * seconds(0.24)
    hp = OnePole(1800, True)
    mix_at(out, 0.0, [hp(rng.random() * 2 - 1) * math.exp(-i / RATE * 210) for i in range(seconds(0.03))], 0.9)
    mix_at(out, 0.0, ping(note(3), 0.22, 17.0), 0.8)
    mix_at(out, 0.0, ping(note(15), 0.16, 26.0), 0.35)
    mix_at(out, 0.012, ping(2350, 0.05, 80.0), 0.3)
    write("juice_chip", out, 0.72)


def mult():
    """The multiplier: a blade up, then a slammed fifth."""
    out = [0.0] * seconds(0.9)
    mix_at(out, 0.0, noise_sweep(41, 0.13, 900, 6500, 1.2, lambda k: k ** 1.6), 1.4)
    n = seconds(0.75)
    p, seg = [0.0] * 5, []
    chord = [note(-21), note(-9), note(-2), note(3), note(10)]
    lp = OnePole(5200)
    for i in range(n):
        t = i / RATE
        s = 0.0
        for j, f in enumerate(chord):
            p[j] += f * (1.0 + 0.08 * math.exp(-t * 40)) / RATE
            s += square(p[j], 0.5 if j < 2 else 0.25) * (0.4 if j < 2 else 0.2)
        seg.append(soft_clip(lp(s) * 1.5) * math.exp(-t * 4.6) * env(i, n, 0.001, 0.08))
    mix_at(out, 0.12, seg)
    write("juice_mult", out, 0.86)


def fire():
    """The number catches fire: whoomp, then crackles."""
    rng = random.Random(42)
    total = 1.25
    n = seconds(total)
    out = []
    lp, lp2 = OnePole(700), OnePole(1500)
    for i in range(n):
        t = i / RATE
        swell = min(t / 0.09, 1.0) * (math.exp(-max(t - 0.09, 0.0) * 3.4))
        x = rng.random() * 2 - 1
        flutter = 0.75 + 0.25 * math.sin(TAU * 11 * t + 2 * math.sin(TAU * 3.1 * t))
        out.append((lp(x) * 3.0 + lp2(x) * 0.6) * swell * flutter)
    for _ in range(26):
        at = rng.uniform(0.12, total - 0.08)
        hp = OnePole(2200, True)
        mix_at(out, at, [hp(rng.random() * 2 - 1) * math.exp(-i / RATE * 420) for i in range(seconds(0.014))], rng.uniform(0.3, 0.9))
    write("juice_fire", [s * env(i, len(out), 0.002, 0.2) for i, s in enumerate(out)], 0.8)


def total():
    """The final number lands: a cannon under a bright chord."""
    rng = random.Random(43)
    out = [0.0] * seconds(1.7)
    n = seconds(0.9)
    p, seg = 0.0, []
    lp = OnePole(3200)
    for i in range(n):
        t = i / RATE
        p += (38 + 190 * math.exp(-t * 22)) / RATE
        seg.append(soft_clip(math.sin(TAU * p) * 2.2 * math.exp(-t * 5.0) + lp(rng.random() * 2 - 1) * math.exp(-t * 30) * 1.6))
    mix_at(out, 0.0, seg, 1.0)
    for i, st in enumerate([3, 7, 10, 15, 19]):
        mix_at(out, 0.012 * i, blip(note(st), 1.5, 3.0, 0.25, 0.45), 0.5)
    for i, st in enumerate([27, 31, 34, 39, 43, 46]):
        mix_at(out, 0.1 + i * 0.045, blip(note(st), 0.4, 10.0, 0.5, 0.2), 0.2)
    write("juice_total", out, 0.92)


# ------------------------------------------------------------------- falling

def boing():
    """A jaw harp / door spring."""
    n = seconds(0.85)
    p, out = 0.0, []
    for i in range(n):
        t = i / RATE
        wob = math.sin(TAU * (13 - 5 * t) * t)
        p += (150 + 95 * t + 62 * wob * math.exp(-t * 2.2)) / RATE
        s = math.sin(TAU * p) + 0.55 * math.sin(TAU * 3 * p) * (0.5 + 0.5 * wob) + 0.35 * math.sin(TAU * 5 * p) * (0.5 - 0.5 * wob)
        out.append(s * math.exp(-t * 4.2) * env(i, n, 0.002, 0.08))
    write("goofy_boing", out, 0.8)


def whistle():
    """The slide whistle of someone going down."""
    n = seconds(0.62)
    rng = random.Random(44)
    p, out = 0.0, []
    breath = Biquad(1900, 1.5)
    for i in range(n):
        t, k = i / RATE, i / n
        f = 1750 * (0.24 ** (k ** 1.35)) * (1 + 0.012 * math.sin(TAU * 8 * t))
        p += f / RATE
        out.append((math.sin(TAU * p) + 0.12 * math.sin(TAU * 2 * p) + breath(rng.random() * 2 - 1) * 0.25) * env(i, n, 0.02, 0.07))
    write("goofy_whistle", out, 0.6)


def thud():
    """A rat hits the floor: flop, then two small bounces."""
    rng = random.Random(45)
    out = [0.0] * seconds(0.75)
    for at, gain, f in [(0.0, 1.0, 92), (0.24, 0.42, 120), (0.38, 0.2, 150)]:
        n = seconds(0.3)
        lp = OnePole(900)
        p, seg = 0.0, []
        for i in range(n):
            t = i / RATE
            p += (f * (0.55 + 0.9 * math.exp(-t * 30))) / RATE
            seg.append(soft_clip(math.sin(TAU * p) * 1.8 * math.exp(-t * 15) + lp(rng.random() * 2 - 1) * 2.6 * math.exp(-t * 36)))
        mix_at(out, at, seg, gain)
    write("goofy_thud", out, 0.88)


def squeak():
    """A squeezed rat."""
    n = seconds(0.3)
    p, out = 0.0, []
    lp = OnePole(6000)
    for i in range(n):
        k = i / n
        f = 1050 + 1250 * math.sin(math.pi * k ** 0.6) + 90 * math.sin(TAU * 34 * i / RATE)
        p += f / RATE
        out.append(lp(square(p, 0.3) * 0.5 + math.sin(TAU * p)) * math.sin(math.pi * k) ** 0.6)
    write("goofy_squeak", out, 0.55)


def birds():
    """Little stars and birds around a stunned head."""
    out = [0.0] * seconds(1.1)
    for i, st in enumerate([22, 27, 24, 29, 22, 27]):
        n = seconds(0.12)
        p, seg = 0.0, []
        for j in range(n):
            k = j / n
            p += note(st) * (1 + 0.22 * math.sin(math.pi * k)) / RATE
            seg.append(math.sin(TAU * p) * math.sin(math.pi * k))
        mix_at(out, i * 0.17, seg, 0.8)
    write("goofy_birds", out, 0.4)


# ---------------------------------------------------------------- explosions

def kaboom():
    """The booby-trapped phone: much too much."""
    rng = random.Random(46)
    total_s = 3.6
    n = seconds(total_s)
    out = []
    p = q = 0.0
    lp, lp2, hp = OnePole(5000), OnePole(260), OnePole(1500, True)
    for i in range(n):
        t = i / RATE
        if i % 128 == 0:
            lp.a = math.exp(-TAU * (180 + 5200 * math.exp(-t * 2.6)) / RATE)
        x = rng.random() * 2 - 1
        p += (24 + 170 * math.exp(-t * 9)) / RATE
        q += (41 + 60 * math.exp(-t * 3)) / RATE
        s = math.sin(TAU * p) * 2.6 * math.exp(-t * 1.5)
        s += math.sin(TAU * q) * 1.3 * math.exp(-t * 1.1)
        s += lp(x) * 3.6 * math.exp(-t * 1.35)
        s += lp2(x) * 6.0 * math.exp(-t * 0.95) * (0.7 + 0.3 * math.sin(TAU * 3.7 * t))
        s += hp(x) * 2.0 * math.exp(-t * 26)
        # a second blow, late: the handset's own bell goes up too
        if t > 0.42:
            d = t - 0.42
            s += math.sin(TAU * (70 * d + 9 * (1 - math.exp(-d * 9)))) * 1.7 * math.exp(-d * 4.0) + x * 1.4 * math.exp(-d * 13)
        out.append(soft_clip(s * 1.15) * env(i, n, 0.001, 0.5))
    for _ in range(34):  # debris raining down
        at = rng.triangular(0.5, total_s - 0.5, 1.1)
        f = rng.choice([420, 610, 880, 1240, 1710, 2300]) * rng.uniform(0.9, 1.1)
        mix_at(out, at, ping(f, 0.16, rng.uniform(22, 40)), rng.uniform(0.04, 0.2))
    write("boom_kaboom", out[:n], 0.97)


def bell_fall():
    """What's left of the phone lands and rolls: ding... ding-ding-ding."""
    out = [0.0] * seconds(2.0)
    at, gap, gain = 0.0, 0.42, 1.0
    rng = random.Random(47)
    while gap > 0.028:
        for f, g in [(1180, 1.0), (1590, 0.5), (2870, 0.3)]:
            mix_at(out, at, ping(f * rng.uniform(0.99, 1.01), 0.5, 9.0), gain * g * 0.5)
        at += gap
        gap *= 0.74
        gain *= 0.86
    write("boom_bell", out, 0.6)


def fuse_ring():
    """The ghost's phone: the two-gong bell, a little wrong (it drags and bends)."""
    total_s = 2.4
    n = seconds(total_s)
    out = [0.0] * n
    gongs = [(1010, 1.0), (1330, 0.9), (2480, 0.4), (3350, 0.25)]
    phases = [0.0] * 4
    level = 0.0
    last = -1
    for i in range(n):
        t = i / RATE
        on = t % 1.2 < 0.85
        strike = int(t * 19)
        if on and strike != last:
            last = strike
            level = min(level + 0.55, 1.0)
        level *= math.exp(-(5.0 if on else 6.5) / RATE)
        bend = 1.0 + 0.018 * math.sin(TAU * 1.7 * t) + 0.03 * math.sin(TAU * 0.83 * t)
        s = 0.0
        for j, (f, g) in enumerate(gongs):
            phases[j] += f * bend / RATE
            s += math.sin(TAU * phases[j]) * g
        chatter = 0.55 + 0.45 * (1.0 - (t * 19) % 1.0)
        out[i] = s * level * chatter
    edge = seconds(0.02)
    for i in range(edge):
        out[i] *= i / edge
        out[n - 1 - i] *= i / edge
    write("phone_ghost", out, 0.85)


# ------------------------------------------------------ noises to copy

def siren():
    n = seconds(2.6)
    lp = OnePole(2600)
    p, out = 0.0, []
    for i in range(n):
        t = i / RATE
        p += (435 if t % 1.3 < 0.65 else 580) / RATE
        out.append(lp(square(p, 0.5) * 0.7 + triangle(p) * 0.4) * env(i, n, 0.01, 0.12))
    write("noise_siren", out, 0.62)


def mosquito():
    n = seconds(2.4)
    p, out = 0.0, []
    for i in range(n):
        t, k = i / RATE, i / n
        near = 0.18 + 0.82 * math.sin(math.pi * k) ** 2 * (0.6 + 0.4 * math.sin(TAU * 1.6 * t))
        p += (560 + 70 * math.sin(TAU * 0.9 * t) + 26 * math.sin(TAU * 6.5 * t) + 60 * near) / RATE
        out.append((square(p, 0.35) * 0.4 + math.sin(TAU * 2 * p) * 0.5) * near * env(i, n, 0.05, 0.1))
    write("noise_mosquito", out, 0.55)


def moped():
    n = seconds(2.8)
    rng = random.Random(48)
    lp, body = OnePole(1300), Biquad(230, 1.4)
    p, out = 0.0, []
    for i in range(n):
        t, k = i / RATE, i / n
        rev = 26 + 74 * min(k * 1.6, 1.0) ** 1.5 - (24 if 0.55 < k < 0.63 else 0)
        p += rev / RATE
        bang = math.exp(-(p % 1.0) * 5.5)
        x = (rng.random() * 2 - 1) * bang
        out.append(soft_clip(lp(x * 1.7 + bang - 0.3) + body(x) * 3.0) * env(i, n, 0.04, 0.3))
    write("noise_moped", out, 0.75)


def modem():
    """The old internet answering the phone."""
    rng = random.Random(49)
    out = []
    for f in [350, 0]:
        pass
    for d in range(7):  # dialling
        lo, hi = rng.choice([697, 770, 852, 941]), rng.choice([1209, 1336, 1477])
        n = seconds(0.075)
        mix_at(out, d * 0.105, [(math.sin(TAU * lo * i / RATE) + math.sin(TAU * hi * i / RATE)) * 0.4 * env(i, n, 0.003, 0.01) for i in range(n)])
    t0 = 0.85
    for f, secs in [(2100, 0.4), (1270, 0.16), (2225, 0.16), (1270, 0.12), (2225, 0.2)]:
        n = seconds(secs)
        mix_at(out, t0, [math.sin(TAU * f * i / RATE) * 0.6 * env(i, n, 0.005, 0.01) for i in range(n)])
        t0 += secs
    n = seconds(0.95)
    band = Biquad(1800, 0.7)
    seg, carrier = [], 0.0
    for i in range(n):
        if i % seconds(0.012) == 0:
            carrier = rng.choice([1200, 1650, 1850, 2400])
        seg.append((band(rng.random() * 2 - 1) * 2.0 + math.sin(TAU * carrier * i / RATE) * 0.55) * env(i, n, 0.01, 0.12))
    mix_at(out, t0, seg, 0.9)
    write("noise_modem", out, 0.6)


def cuckoo():
    out = [0.0] * seconds(1.9)
    rng = random.Random(50)
    for r in range(2):
        for i, st in enumerate([10, 6]):
            n = seconds(0.3)
            breath = Biquad(note(st), 6)
            mix_at(out, r * 0.95 + i * 0.36, [(math.sin(TAU * note(st) * j / RATE) + 0.18 * math.sin(TAU * 2 * note(st) * j / RATE)
                    + breath(rng.random() * 2 - 1) * 0.3) * env(j, n, 0.02, 0.09) for j in range(n)])
    write("noise_cuckoo", out, 0.65)


def whoopee():
    """The cushion."""
    n = seconds(1.15)
    rng = random.Random(51)
    lp, body = OnePole(1500), Biquad(420, 1.6)
    p, out = 0.0, []
    for i in range(n):
        t, k = i / RATE, i / n
        f = 118 - 46 * k + 17 * math.sin(TAU * 7 * t) + rng.uniform(-9, 9) + (40 * (k - 0.8) * 5 if k > 0.8 else 0)
        p += f / RATE
        gate = 1.0 if (p % 1.0) < 0.42 else -0.35
        flap = 0.62 + 0.38 * math.sin(TAU * (19 - 7 * k) * t)
        x = gate * flap + (rng.random() * 2 - 1) * 0.12
        out.append(soft_clip(lp(x) * 1.2 + body(x) * 1.6) * env(i, n, 0.008, 0.05))
    write("noise_whoopee", out, 0.75)


def cow():
    """A cow, more or less."""
    n = seconds(1.9)
    f1, f2, f3 = Biquad(330, 3.0), Biquad(760, 4.0), Biquad(2300, 5.0)
    p, out = 0.0, []
    for i in range(n):
        t, k = i / RATE, i / n
        f = 118 + 62 * math.sin(math.pi * min(k * 1.25, 1.0)) ** 0.8 + 3 * math.sin(TAU * 5 * t)
        p += f / RATE
        saw = 2.0 * (p % 1.0) - 1.0
        opening = min(max(k - 0.12, 0.0) * 4.0, 1.0)
        out.append((f1(saw) * 1.6 + f2(saw) * 1.5 * opening + f3(saw) * 0.35 * opening) * env(i, n, 0.12, 0.35))
    write("noise_cow", out, 0.75)


def laser():
    out = [0.0] * seconds(1.0)
    for r in range(3):
        n = seconds(0.26)
        p, seg = 0.0, []
        for i in range(n):
            k = i / n
            p += (2600 * (0.09 ** k)) / RATE
            seg.append((square(p, 0.4) * 0.5 + math.sin(TAU * p) * 0.5) * (1 - k) * env(i, n, 0.002, 0.02))
        mix_at(out, r * 0.3, seg)
    write("noise_laser", out, 0.6)


ALL = {f.__name__: f for f in (chip, mult, fire, total, boing, whistle, thud, squeak, birds, kaboom, bell_fall, fuse_ring,
                               siren, mosquito, moped, modem, cuckoo, whoopee, cow, laser)}


def run(name):
    ALL[name]()


if __name__ == "__main__":
    wanted = sys.argv[1:] or list(ALL)
    with ProcessPoolExecutor(max_workers=10) as pool:
        list(pool.map(run, wanted))
