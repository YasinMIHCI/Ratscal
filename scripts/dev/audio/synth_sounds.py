"""Ratscal — the sounds made by the project itself (no third-party asset).

    python scripts/dev/audio/synth_sounds.py        (needs ffmpeg in the PATH)

Writes assets/sounds/synth/*.ogg (Vorbis, mono). Pure Python (no numpy):
every sound is computed sample by sample, with a fixed random seed so a
re-run gives the same files. Loops are seamless: either exactly periodic, or
generated a bit longer and crossfaded (equal power) into their own start.

The phone follows the French network (the game's language): 440 Hz tones,
ringback 1.5 s on / 3.5 s off, busy 0.5 s / 0.5 s, the line band-limited to
300-3400 Hz. The bell is the old two-gong telephone bell, hammer at 20 Hz.
"""
import math
import os
import random
import struct
import subprocess
import sys
import tempfile
import wave

RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "..", "..", "assets", "sounds", "synth")
TAU = 2.0 * math.pi


# ---------------------------------------------------------------------------
# Small DSP kit
# ---------------------------------------------------------------------------

class OnePole:
    """One-pole low-pass (hp=True: the matching high-pass)."""

    def __init__(self, cutoff, hp=False):
        self.a = math.exp(-TAU * cutoff / RATE)
        self.hp = hp
        self.y = 0.0

    def __call__(self, x):
        self.y = (1.0 - self.a) * x + self.a * self.y
        return x - self.y if self.hp else self.y


class Biquad:
    """RBJ band-pass (constant peak gain)."""

    def __init__(self, freq, q):
        w = TAU * freq / RATE
        alpha = math.sin(w) / (2.0 * q)
        a0 = 1.0 + alpha
        self.b0, self.b2 = alpha / a0, -alpha / a0
        self.a1, self.a2 = -2.0 * math.cos(w) / a0, (1.0 - alpha) / a0
        self.x1 = self.x2 = self.y1 = self.y2 = 0.0

    def __call__(self, x):
        y = self.b0 * x + self.b2 * self.x2 - self.a1 * self.y1 - self.a2 * self.y2
        self.x2, self.x1 = self.x1, x
        self.y2, self.y1 = self.y1, y
        return y


def phone_line():
    """The telephone band: 300-3400 Hz (two poles each side)."""
    hp1, hp2 = OnePole(300, True), OnePole(300, True)
    lp1, lp2 = OnePole(3400), OnePole(3400)
    return lambda x: lp2(lp1(hp2(hp1(x))))


def seconds(s):
    return int(round(s * RATE))


def crossfade_loop(samples, loop_len):
    """`samples` is longer than `loop_len`: its extra tail is faded into the
    start, so playing [0, loop_len) in a loop has no seam."""
    x = len(samples) - loop_len
    out = samples[:loop_len]
    for i in range(x):
        k = i / x
        out[i] = samples[i] * math.sin(k * math.pi / 2) + samples[loop_len + i] * math.cos(k * math.pi / 2)
    return out


def normalize(samples, peak=0.89):
    m = max(abs(s) for s in samples) or 1.0
    return [s * peak / m for s in samples]


def soft_clip(x):
    return math.tanh(x)


def write(name, samples, peak=0.89):
    samples = normalize(samples, peak)
    os.makedirs(OUT_DIR, exist_ok=True)
    tmp = os.path.join(tempfile.gettempdir(), "ratscal_%s.wav" % name)
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples))
    out = os.path.abspath(os.path.join(OUT_DIR, name + ".ogg"))
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", tmp,
                    "-c:a", "libvorbis", "-q:a", "5", out], check=True)
    os.remove(tmp)
    print("%-16s %6.2f s  %s" % (name, len(samples) / RATE, out))


# ---------------------------------------------------------------------------
# The phone
# ---------------------------------------------------------------------------

def phone_bell():
    """One ring cycle of an old desk phone (5 s, loops): 1.5 s of a hammer
    beating two small gongs at 20 Hz, then the ring's tail and silence."""
    rng = random.Random(1)
    gongs = [
        (840.0, [(1.0, 1.0), (2.32, 0.55), (4.25, 0.28), (6.63, 0.12)]),
        (1065.0, [(1.0, 1.0), (2.41, 0.5), (4.08, 0.25), (6.9, 0.1)]),
    ]
    amp = [0.0, 0.0]
    decay = math.exp(-1.0 / (0.22 * RATE))
    hammer_period = RATE // 40  # 20 strokes per second, alternating gongs
    n = seconds(5.0)
    out = []
    click = 0.0
    for i in range(n):
        t = i / RATE
        if t < 1.5 and i % hammer_period == 0:
            g = (i // hammer_period) % 2
            amp[g] = min(amp[g] + 0.55, 1.25)
            click = 1.0
        s = 0.0
        for g, (f0, partials) in enumerate(gongs):
            if amp[g] > 1e-4:
                for ratio, a in partials:
                    s += amp[g] * a * math.sin(TAU * f0 * ratio * t)
            amp[g] *= decay
        s += click * (rng.random() * 2 - 1) * 0.35  # the hammer's tick
        click *= 0.82
        out.append(soft_clip(s * 0.45))
    write("phone_bell", out)


def tone_pattern(name, on, off, cycles, total):
    """440 Hz through the phone line: `on`/`off` seconds, `cycles` times."""
    line = phone_line()
    rng = random.Random(2)
    n = seconds(total)
    period = on + off
    ramp = 0.008
    out = []
    for i in range(n):
        t = i / RATE
        c, ph = divmod(t, period)
        g = 0.0
        if c < cycles and ph < on:
            g = min(1.0, ph / ramp, (on - ph) / ramp)
        s = g * math.sin(TAU * 440.0 * t) * 0.7 + (rng.random() * 2 - 1) * 0.012
        out.append(line(s))
    write(name, out, 0.7)


def rotary_dial():
    """Dialling "6-7" on a rotary phone: the finger winds the dial
    (ratchet), the spring brings it back sending one click per pulse
    (10 per second), digit 0 = 10 pulses."""
    rng = random.Random(3)
    out = []
    lp = OnePole(2500)
    body = Biquad(900, 4.0)

    def click(strength):
        for i in range(seconds(0.012)):
            e = math.exp(-i / (0.0025 * RATE))
            out.append(body(lp((rng.random() * 2 - 1) * e * strength)) * 2.5 + (rng.random() * 2 - 1) * e * 0.15)

    def silence(s, whir=0.0):
        for i in range(seconds(s)):
            out.append((rng.random() * 2 - 1) * whir * 0.03 + whir * 0.02 * math.sin(TAU * 140 * len(out) / RATE))

    silence(0.15)
    for digit in (6, 7):
        pulses = digit if digit else 10
        # Wind up: fast ratchet ticks, longer for bigger digits.
        for k in range(int(pulses * 1.8) + 3):
            click(0.25)
            silence(0.03)
        silence(0.12)
        # Return: the pulses, the governor's whir under them.
        for k in range(pulses):
            click(1.0)
            silence(0.088, whir=1.0)
        click(0.6)  # dial back home
        silence(0.4)
    write("rotary_dial", out)


def line_hiss():
    """The open line under a call: faint hiss, hum and rare crackles (4 s loop)."""
    rng = random.Random(4)
    line = phone_line()
    n = seconds(4.0)
    extra = seconds(0.5)
    out = []
    pop = 0.0
    for i in range(n + extra):
        t = i / RATE
        if rng.random() < 0.00025:
            pop = rng.uniform(0.3, 0.8)
        s = (rng.random() * 2 - 1) * 0.08 + 0.03 * math.sin(TAU * 50 * t) + pop * (rng.random() * 2 - 1)
        pop *= 0.9
        out.append(line(s))
    write("line_hiss", crossfade_loop(out, n), 0.5)


# ---------------------------------------------------------------------------
# Ambience (rooms + hall)
# ---------------------------------------------------------------------------

def fluo_hum():
    """A fluorescent tube's ballast: 100 Hz (French mains x2) and its
    harmonics, a bit of buzz. 2 s, exactly periodic + crossfaded hiss."""
    rng = random.Random(5)
    n = seconds(2.0)
    extra = seconds(0.4)
    hiss = OnePole(4000)
    out = []
    for i in range(n + extra):
        t = i / RATE
        s = (0.5 * math.sin(TAU * 100 * t) + 0.3 * math.sin(TAU * 200 * t) + 0.18 * math.sin(TAU * 300 * t)
             + 0.1 * math.sin(TAU * 400 * t) + 0.06 * math.copysign(1.0, math.sin(TAU * 100 * t)))
        s += hiss((rng.random() * 2 - 1)) * 0.25
        out.append(s)
    write("fluo_hum", crossfade_loop(out, n), 0.6)


def neon_buzz():
    """The hall's tired neons: a rough rectified 100 Hz buzz with crackle (3 s)."""
    rng = random.Random(6)
    n = seconds(3.0)
    extra = seconds(0.5)
    band = Biquad(1800, 1.5)
    out = []
    crackle = 0.0
    for i in range(n + extra):
        t = i / RATE
        s = abs(math.sin(TAU * 50 * t)) - 0.63  # rectified: 100 Hz, every harmonic
        s *= 0.6 + 0.4 * math.sin(TAU * 0.7 * t) ** 2
        if rng.random() < 0.0008:
            crackle = rng.uniform(0.4, 1.0)
        s += band((rng.random() * 2 - 1) * crackle) * 2.0
        crackle *= 0.995
        out.append(s)
    write("neon_buzz", crossfade_loop(out, n), 0.6)


def fan_whir():
    """The ceiling fan: low motor hum, air pushed by 4 blades turning once
    every 3.5 s (decor_furniture.ceiling_fan's default) — one 3.5 s loop."""
    rng = random.Random(7)
    n = seconds(3.5)
    extra = seconds(0.5)
    air = OnePole(500)
    air2 = OnePole(500)
    out = []
    for i in range(n + extra):
        t = i / RATE
        blade = 0.55 + 0.45 * math.cos(TAU * (4 / 3.5) * t) ** 2
        s = air2(air(rng.random() * 2 - 1)) * 6.0 * blade
        s += 0.12 * math.sin(TAU * 50 * t) + 0.05 * math.sin(TAU * 150 * t)
        s += 0.03 * math.sin(TAU * (1 / 3.5) * t) * math.sin(TAU * 900 * t)  # a faint squeak once a turn
        out.append(s)
    write("fan_whir", crossfade_loop(out, n), 0.6)


def tv_static():
    """The CRT's snow: band-passed noise, a little 50 Hz frame buzz (3 s)."""
    rng = random.Random(8)
    n = seconds(3.0)
    extra = seconds(0.5)
    hp = OnePole(800, True)
    lp = OnePole(6000)
    out = []
    for i in range(n + extra):
        t = i / RATE
        s = lp(hp(rng.random() * 2 - 1)) * (0.85 + 0.15 * math.sin(TAU * 50 * t))
        out.append(s)
    write("tv_static", crossfade_loop(out, n), 0.6)


def rain_bed():
    """Night rain against the building, a distant rumble: the bed under every
    3D scene (12 s loop)."""
    rng = random.Random(9)
    n = seconds(12.0)
    extra = seconds(1.5)
    hiss_lp, hiss_hp = OnePole(2200), OnePole(250, True)
    rumble1, rumble2 = OnePole(90), OnePole(90)
    drops = []  # [freq, amp, phase]
    out = []
    for i in range(n + extra):
        t = i / RATE
        swell = 0.75 + 0.25 * math.sin(TAU * t / 6.5) * math.sin(TAU * t / 2.3)
        s = hiss_lp(hiss_hp(rng.random() * 2 - 1)) * 0.9 * swell
        s += rumble2(rumble1(rng.random() * 2 - 1)) * 7.0
        if rng.random() < 0.004:
            drops.append([rng.uniform(1800, 4200), rng.uniform(0.05, 0.25), 0.0])
        for d in drops:
            s += d[1] * math.sin(d[2])
            d[2] += TAU * d[0] / RATE
            d[0] *= 0.9996
            d[1] *= 0.9965
        drops = [d for d in drops if d[1] > 0.002]
        out.append(s)
    write("rain_bed", crossfade_loop(out, n), 0.7)


def clock_tock():
    """The stopped wall clock's twitching second hand: one dry tick."""
    rng = random.Random(10)
    body = Biquad(2600, 6.0)
    wood = Biquad(420, 3.0)
    out = []
    for i in range(seconds(0.09)):
        e = math.exp(-i / (0.004 * RATE))
        x = (rng.random() * 2 - 1) * e
        out.append(body(x) * 3.0 + wood(x) * 2.0 + x * 0.2)
    write("clock_tock", out, 0.8)


if __name__ == "__main__":
    for make in (phone_bell, lambda: tone_pattern("ringback", 1.5, 3.5, 1, 5.0),
                 lambda: tone_pattern("busy", 0.5, 0.5, 3, 3.0), rotary_dial, line_hiss,
                 fluo_hum, neon_buzz, fan_whir, tv_static, rain_bed, clock_tock):
        make()
    sys.exit(0)
