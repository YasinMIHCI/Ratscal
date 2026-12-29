"""Ratscal — the "game juice" sounds (2026-12-29), made by the project itself.

    python -B scripts/dev/audio/synth_juice.py [name ...]     (needs ffmpeg)

Same rules as synth_sounds.py (whose small DSP kit it uses): pure Python,
fixed seeds, assets/sounds/synth/*.ogg. Each sound is computed in its own
process, so the whole set takes a few seconds.

The instruments stay in the game's world: a cheap 8-bit casino (square /
triangle leads), a muted trombone, a snare, a small crowd.
"""
import math
import random
import sys
from concurrent.futures import ProcessPoolExecutor

from synth_sounds import RATE, TAU, Biquad, OnePole, seconds, soft_clip, write


def note(semitones_from_a4):
    return 440.0 * 2.0 ** (semitones_from_a4 / 12.0)


def env(i, n, attack=0.005, release=0.05):
    t, total = i / RATE, n / RATE
    a = min(t / attack, 1.0) if attack > 0 else 1.0
    r = min((total - t) / release, 1.0) if release > 0 else 1.0
    return max(min(a, r), 0.0)


def square(phase, duty=0.5):
    return 1.0 if (phase % 1.0) < duty else -1.0


def triangle(phase):
    p = phase % 1.0
    return 4.0 * abs(p - 0.5) - 1.0


def mix_at(out, start, samples, gain=1.0):
    at = seconds(start)
    need = at + len(samples)
    if need > len(out):
        out.extend([0.0] * (need - len(out)))
    for i, s in enumerate(samples):
        out[at + i] += s * gain


def blip(freq, secs, decay=9.0, duty=0.25, lead=0.6):
    """One 8-bit note: a thin square over a triangle."""
    n = seconds(secs)
    out = []
    p = 0.0
    lp = OnePole(5200)
    for i in range(n):
        t = i / RATE
        p += freq * (1.0 + 0.004 * math.sin(TAU * 6.0 * t)) / RATE
        s = lead * square(p, duty) * 0.5 + (1.0 - lead) * triangle(p)
        out.append(lp(s) * math.exp(-decay * t) * env(i, n, 0.002, 0.02))
    return out


def noise_sweep(seed, secs, f0, f1, q, shape):
    """Band-passed noise whose band glides from f0 to f1 (whooshes)."""
    rng = random.Random(seed)
    n = seconds(secs)
    out = []
    band = Biquad(f0, q)
    for i in range(n):
        k = i / n
        if i % 64 == 0:
            fresh = Biquad(f0 * (f1 / f0) ** k, q)
            fresh.x1, fresh.x2, fresh.y1, fresh.y2 = band.x1, band.x2, band.y1, band.y2
            band = fresh
        out.append(band(rng.random() * 2 - 1) * shape(k))
    return out


def whoosh():
    write("juice_whoosh", noise_sweep(20, 0.34, 350, 2600, 1.4, lambda k: math.sin(math.pi * k) ** 1.6), 0.7)


def throw():
    write("juice_throw", noise_sweep(21, 0.2, 700, 2300, 1.6, lambda k: math.sin(math.pi * k ** 0.7) ** 1.3), 0.6)


def pop():
    n = seconds(0.09)
    p, out = 0.0, []
    for i in range(n):
        k = i / n
        p += (320 + 900 * k) / RATE
        out.append(math.sin(TAU * p) * math.exp(-5.0 * k) * env(i, n, 0.001, 0.02))
    write("juice_pop", out, 0.8)


def slam():
    rng = random.Random(22)
    n = seconds(0.55)
    lp, hp = OnePole(2400), OnePole(180, True)
    p, out = 0.0, []
    for i in range(n):
        t = i / RATE
        p += (46 + 130 * math.exp(-t * 26)) / RATE
        body = math.sin(TAU * p) * math.exp(-t * 7.5)
        crack = lp(hp(rng.random() * 2 - 1)) * math.exp(-t * 34) * 1.3
        out.append(soft_clip((body * 1.5 + crack) * 1.4) * env(i, n, 0.001, 0.08))
    write("juice_slam", out, 0.92)


def win():
    out = []
    for i, st in enumerate([3, 7, 10, 15]):  # C E G C
        mix_at(out, i * 0.075, blip(note(st), 0.5 if i < 3 else 0.9, 7.0 if i < 3 else 4.2))
    for i, st in enumerate([27, 31, 34, 39]):
        mix_at(out, 0.3 + i * 0.05, blip(note(st), 0.35, 11.0, 0.5, 0.2), 0.28)
    write("juice_win", out, 0.8)


def big_win():
    out = []
    melody = [(0.0, 3, 0.16), (0.14, 3, 0.16), (0.28, 3, 0.16), (0.42, 10, 0.4), (0.76, 7, 0.2), (0.93, 10, 0.2), (1.1, 15, 1.3)]
    for start, st, secs in melody:
        mix_at(out, start, blip(note(st), secs + 0.1, 2.2 if secs > 1 else 5.0))
        mix_at(out, start, blip(note(st - 5 if st != 7 else 2), secs + 0.1, 2.4 if secs > 1 else 5.0, 0.5), 0.55)
        mix_at(out, start, blip(note(st - 24), secs + 0.12, 3.0, 0.5, 0.15), 0.8)
    rng = random.Random(23)
    for i in range(16):
        mix_at(out, 1.1 + i * 0.06, blip(note(rng.choice([27, 31, 34, 39, 43])), 0.22, 14.0, 0.5, 0.2), 0.16)
    write("juice_bigwin", out, 0.85)


def lose():
    """The muted trombone: wah, wah, waaah."""
    out = []
    for start, st, secs in [(0.0, -2, 0.3), (0.34, -3, 0.3), (0.68, -4, 1.1)]:
        n = seconds(secs)
        p, seg = 0.0, []
        lp1, lp2 = OnePole(900), OnePole(900)
        for i in range(n):
            t, k = i / RATE, i / n
            vib = 0.013 * math.sin(TAU * 5.6 * t) * min(t * 4, 1.0) if secs > 1 else 0.0
            sag = -0.03 * max(k - 0.45, 0.0) if secs > 1 else 0.0
            p += note(st - 12) * (1.0 + vib + sag) / RATE
            saw = 2.0 * (p % 1.0) - 1.0
            opening = 350 + 1500 * (math.sin(math.pi * min(k * 1.25, 1.0)) ** 1.5)
            a = math.exp(-TAU * opening / RATE)
            lp1.a = lp2.a = a
            seg.append(lp2(lp1(saw)) * env(i, n, 0.03, 0.09))
        mix_at(out, start, seg)
    write("juice_lose", out, 0.75)


def coin():
    out = []
    mix_at(out, 0.0, blip(note(14), 0.09, 6.0, 0.5, 0.5))
    mix_at(out, 0.07, blip(note(19), 0.42, 7.5, 0.5, 0.5))
    write("juice_coin", out, 0.7)


def tick_up():
    write("juice_tick", blip(note(10), 0.07, 32.0, 0.5, 0.5), 0.6)


def drumroll():
    rng = random.Random(24)
    total = 1.7
    out = [0.0] * seconds(total)
    t = 0.0
    while t < total - 0.06:
        k = t / total
        hit = []
        hp = OnePole(900, True)
        body = Biquad(210, 2.0)
        for i in range(seconds(0.075)):
            x = (rng.random() * 2 - 1) * math.exp(-i / RATE * 46)
            hit.append(hp(x) * 0.55 + body(x) * 2.2)
        mix_at(out, t, hit, (0.25 + 0.75 * k ** 1.4) * rng.uniform(0.85, 1.0))
        t += 0.047 + rng.uniform(-0.003, 0.003)
    write("juice_drumroll", out[:seconds(total)], 0.75)


def cymbal():
    rng = random.Random(25)
    n = seconds(1.5)
    hp = OnePole(3200, True)
    partials = [(rng.uniform(3000, 8800), rng.uniform(0, 1)) for _ in range(14)]
    out = []
    for i in range(n):
        t = i / RATE
        s = hp(rng.random() * 2 - 1) * 0.8
        s += sum(math.sin(TAU * (f * t + ph)) for f, ph in partials) * 0.045
        out.append(s * (math.exp(-3.2 * t) * 0.8 + math.exp(-24 * t) * 0.6) * env(i, n, 0.001, 0.2))
    write("juice_cymbal", out, 0.6)


def buzzer():
    n = seconds(0.75)
    lp = OnePole(1900)
    out = []
    for i in range(n):
        t = i / RATE
        s = square(t * 116.5) * 0.5 + square(t * 155.6, 0.4) * 0.4 + square(t * 58.2) * 0.35
        out.append(soft_clip(lp(s) * 1.6) * env(i, n, 0.004, 0.09))
    write("juice_buzzer", out, 0.7)


def heartbeat():
    out = []
    for start, gain, f in [(0.0, 1.0, 62), (0.2, 0.7, 54)]:
        n = seconds(0.22)
        p, seg = 0.0, []
        for i in range(n):
            t = i / RATE
            p += (f + 46 * math.exp(-t * 40)) / RATE
            seg.append(soft_clip(math.sin(TAU * p) * 1.8) * math.exp(-t * 17) * env(i, n, 0.004, 0.05))
        mix_at(out, start, seg, gain)
    write("juice_heartbeat", out, 0.9)


def sting():
    """An event is drawn: a dissonant tremolo chord sliding up, then a hit."""
    n = seconds(1.25)
    phases = [0.0] * 4
    notes = [note(-9), note(-3), note(0), note(6)]
    lp = OnePole(2600)
    out = []
    for i in range(n):
        t, k = i / RATE, i / n
        s = 0.0
        for j, f in enumerate(notes):
            phases[j] += f * (1.0 + 0.06 * k * k) / RATE
            s += triangle(phases[j]) * 0.5 + square(phases[j], 0.3) * 0.14
        trem = 0.62 + 0.38 * math.sin(TAU * (9 + 9 * k) * t)
        out.append(lp(s) * trem * (0.25 + 0.75 * k) * env(i, n, 0.02, 0.03))
    mix_at(out, 1.22, blip(note(-9), 0.7, 4.5, 0.4), 2.6)
    mix_at(out, 1.22, blip(note(-3), 0.7, 4.5, 0.4), 2.0)
    write("juice_sting", out, 0.8)


def level_up():
    out = []
    for i, st in enumerate([3, 5, 7, 8, 10, 12, 14, 15]):
        mix_at(out, i * 0.06, blip(note(st), 0.24, 9.0))
    for st in [15, 19, 22, 27]:
        mix_at(out, 0.52, blip(note(st), 1.1, 3.4, 0.5, 0.4), 0.6)
    write("juice_levelup", out, 0.8)


def splat():
    rng = random.Random(26)
    n = seconds(0.32)
    p, out = 0.0, []
    lp = OnePole(1500)
    drops = [(rng.uniform(0.03, 0.2), rng.uniform(380, 900)) for _ in range(7)]
    for i in range(n):
        t = i / RATE
        p += (230 * math.exp(-t * 18) + 60) / RATE
        s = math.sin(TAU * p) * math.exp(-t * 20) * 1.2
        s += lp(rng.random() * 2 - 1) * math.exp(-t * 26) * 2.4
        for at, f in drops:
            if t > at:
                d = t - at
                s += math.sin(TAU * f * d * (1 + 3 * d)) * math.exp(-d * 85) * 0.3
        out.append(soft_clip(s) * env(i, n, 0.001, 0.05))
    write("juice_splat", out, 0.85)


def jump():
    n = seconds(0.17)
    p, out = 0.0, []
    for i in range(n):
        k = i / n
        p += (190 + 330 * k ** 0.6) / RATE
        out.append((triangle(p) * 0.8 + square(p, 0.5) * 0.12) * (1 - k) ** 0.7 * env(i, n, 0.004, 0.03))
    write("juice_jump", out, 0.5)


def applause():
    """A small room clapping: a few hundred claps thinning out."""
    rng = random.Random(27)
    total = 3.2
    out = [0.0] * seconds(total)
    for _ in range(230):
        at = rng.triangular(0.0, total - 0.1, 0.45)
        band = Biquad(rng.uniform(900, 2100), rng.uniform(1.2, 2.6))
        fall = rng.uniform(75, 85)
        clap = [band(rng.random() * 2 - 1) * math.exp(-i / RATE * fall) for i in range(seconds(0.06))]
        k = at / total
        mix_at(out, at, clap, rng.uniform(0.3, 1.0) * (1.0 - k) ** 0.8 * min(at * 6 + 0.3, 1.0))
    write("juice_applause", out[:seconds(total)], 0.75)


def line_beep():
    """"This call is about to be cut": two short pips on the line."""
    out = []
    for start in (0.0, 0.14):
        n = seconds(0.08)
        mix_at(out, start, [math.sin(TAU * 1400 * i / RATE) * env(i, n, 0.004, 0.01) for i in range(n)])
    write("juice_linebeep", out, 0.5)


ALL = {f.__name__: f for f in (whoosh, throw, pop, slam, win, big_win, lose, coin, tick_up, drumroll, cymbal,
                               buzzer, heartbeat, sting, level_up, splat, jump, applause, line_beep)}


def run(name):
    ALL[name]()


if __name__ == "__main__":
    wanted = sys.argv[1:] or list(ALL)
    with ProcessPoolExecutor(max_workers=8) as pool:
        list(pool.map(run, wanted))
