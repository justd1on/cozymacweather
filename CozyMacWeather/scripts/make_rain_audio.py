#!/usr/bin/env python3
"""Rain audio, synthesised like the other themes' (scripts/make_music.py): quiet piano music over soft rain —
Erik Satie's Gymnopédie No. 1 (1888, public domain) and an original lullaby, "Rainy Window" — and the theme's
sound effects: thunder (three claps), a splash, a frog's croak, a rubber duck's squeak, a street lamp's buzz, and
a scrub (rust being rubbed off a widget).

    python3 scripts/make_rain_audio.py   ->  Sources/Resources/Sounds/rain_*.m4a, thunder_*.m4a, …
"""
import math, random
from make_music import RATE, freq, write

random.seed(2026)

# MARK: - Instruments

_piano_cache = {}


def piano_note(f, length):
    """A soft felt piano: a few partials, each fading faster the higher it is, a gentle attack, a long tail."""
    key = (round(f, 2), round(length, 2))
    if key in _piano_cache:
        return _piano_cache[key]
    n = int(length * RATE)
    partials = [(1, 1.0, 1.0), (2.003, 0.42, 1.8), (3.009, 0.18, 2.8), (4.02, 0.08, 4.0), (5.04, 0.04, 5.5)]
    out = [0.0] * n
    for ratio, amp, fade in partials:
        w = 2 * math.pi * f * ratio / RATE
        d = math.exp(-fade * (1.1 + f / 900) / RATE)
        env = amp
        for i in range(n):
            out[i] += math.sin(w * i) * env
            env *= d
    attack = int(0.006 * RATE)
    release = int(0.25 * RATE)
    for i in range(min(attack, n)):
        out[i] *= i / attack
    for i in range(max(n - release, 0), n):
        out[i] *= (n - i) / release
    _piano_cache[key] = out
    return out


def play(buf, t, note, length, gain):
    if note == "R":
        return
    wave = piano_note(freq(note), length)
    s = int(t * RATE)
    for i, v in enumerate(wave):
        if s + i >= len(buf):
            break
        buf[s + i] += v * gain


def rain_bed(buf, gain):
    """Soft rain under the music: filtered noise with a slow swell, and the odd drop."""
    lp = 0.0
    hp_prev = 0.0
    swell_phase = random.uniform(0, 6.28)
    for i in range(len(buf)):
        x = random.uniform(-1, 1)
        lp += (x - lp) * 0.35            # takes the hiss off
        hp = lp - hp_prev * 0.995         # and the rumble
        hp_prev = lp
        swell = 0.75 + 0.25 * math.sin(i / RATE * 0.21 + swell_phase)
        buf[i] += hp * gain * swell
    for _ in range(int(len(buf) / RATE * 3)):  # drops on the sill
        s = random.randint(0, len(buf) - 2000)
        f = random.uniform(1800, 3200)
        g = random.uniform(0.01, 0.035)
        for i in range(1600):
            t = i / RATE
            buf[s + i] += math.sin(2 * math.pi * (f + 900 * t / 0.07) * t) * math.exp(-t * 90) * g


# MARK: - Music

def gymnopedie():
    """Gymnopédie No. 1 (Satie): the left hand's low note and chord swaying between two bars, the melody over it."""
    tempo = 72  # Lent et douloureux, 3/4
    beat = 60 / tempo
    bars_a = [("G2", ["B3", "D4", "F#4"]), ("D2", ["A3", "C#4", "F#4"])]
    melody = [  # (note, beats), starting on the fifth bar
        ("R", 1), ("F#5", 1), ("A5", 1), ("G5", 1), ("F#5", 1), ("C#5", 1), ("B4", 1), ("C#5", 1), ("D5", 1), ("A4", 3),
        ("F#4", 3), ("F#4", 3), ("F#4", 3), ("F#4", 3),
        ("R", 1), ("F#5", 1), ("A5", 1), ("G5", 1), ("F#5", 1), ("C#5", 1), ("B4", 1), ("C#5", 1), ("D5", 1), ("A4", 3),
        ("C#5", 3), ("F#5", 3), ("E5", 3), ("E5", 3),
        ("R", 1), ("A4", 1), ("B4", 1), ("C5", 1), ("E5", 1), ("D5", 1), ("B4", 1), ("D5", 1), ("C5", 1), ("B4", 3),
        ("D5", 3), ("D5", 3), ("D5", 3), ("D5", 3),
        ("R", 1), ("F#5", 1), ("A5", 1), ("G5", 1), ("F#5", 1), ("C#5", 1), ("B4", 1), ("C#5", 1), ("D5", 1), ("A4", 3),
        ("F#4", 3), ("F#4", 3), ("F#4", 6),
    ]
    beats = 12 + sum(b for _, b in melody)
    bars = int(beats // 3) + 1
    total = bars * 3 * beat + 5
    buf = [0.0] * int(total * RATE)
    t = 0.5
    for k in range(bars):  # the accompaniment: four bars alone, then under the melody
        low, chord = bars_a[k % 2]
        play(buf, t, low, 3 * beat + 0.8, 0.30)
        for note in chord:
            play(buf, t + beat, note, 2 * beat + 0.6, 0.13)
        t += 3 * beat
    t = 0.5 + 12 * beat
    for note, b in melody:
        play(buf, t, note, b * beat + 0.9, 0.34)
        t += b * beat
    rain_bed(buf, 0.06)
    write("rain_gymnopedie", buf, peak=0.7)


def rainy_window():
    """"Rainy Window", an original lullaby: rolling arpeggios (C, Am, F, G…) and a slow tune over them."""
    tempo = 84
    beat = 60 / tempo
    chords = [["C3", "G3", "C4", "E4"], ["A2", "E3", "A3", "C4"], ["F2", "C3", "F3", "A3"], ["G2", "D3", "G3", "B3"],
              ["C3", "G3", "C4", "E4"], ["E2", "B2", "E3", "G#3"], ["A2", "E3", "A3", "C4"], ["F2", "C3", "F3", "A3"],
              ["D3", "A3", "D4", "F4"], ["G2", "D3", "G3", "B3"], ["C3", "G3", "C4", "E4"], ["C3", "G3", "C4", "E4"]]
    tune = [("E5", 2), ("G5", 1), ("E5", 1), ("C5", 3), ("D5", 1), ("E5", 2), ("D5", 1), ("C5", 1), ("A4", 4),
            ("F5", 2), ("E5", 1), ("D5", 1), ("C5", 2), ("D5", 2), ("B4", 4), ("G4", 4),
            ("E5", 2), ("G5", 1), ("E5", 1), ("C6", 3), ("B5", 1), ("G#5", 4), ("E5", 4),
            ("A5", 2), ("G5", 1), ("F5", 1), ("E5", 2), ("C5", 2), ("F5", 2), ("E5", 1), ("D5", 1), ("C5", 4),
            ("D5", 2), ("F5", 2), ("B4", 2), ("D5", 2), ("C5", 8)]
    rounds = 2
    total = rounds * len(chords) * 4 * beat + 6
    buf = [0.0] * int(total * RATE)
    t = 0.5
    for _ in range(rounds):
        for chord in chords:  # each bar: the chord rolled up and back, eighth notes
            pattern = [0, 1, 2, 3, 2, 1, 2, 3]
            for k, i in enumerate(pattern):
                play(buf, t + k * beat / 2, chord[i], 1.8, 0.11 if k else 0.2)
            t += 4 * beat
    t = 0.5 + 4 * 4 * beat * 0  # the tune comes in at once
    for r in range(rounds):
        t = 0.5 + r * len(chords) * 4 * beat
        for note, b in tune:
            play(buf, t, note, b * beat + 0.8, 0.3 if r == 0 else 0.26)
            t += b * beat
    rain_bed(buf, 0.06)
    write("rain_rainy_window", buf, peak=0.7)


# MARK: - Effects

def lowpass(buf, k):
    y = 0.0
    out = []
    for x in buf:
        y += (x - y) * k
        out.append(y)
    return out


def thunder(name, seed, crack, length):
    """A clap (bright, close) rolling into a long low rumble that swells and dies away."""
    rng = random.Random(seed)
    n = int(length * RATE)
    noise = [rng.uniform(-1, 1) for _ in range(n)]
    deep = lowpass(lowpass(noise, 0.02), 0.03)
    mid = lowpass(noise, 0.12)
    # rumble envelope: a few swells
    swells = [(rng.uniform(0.1, 0.6), rng.uniform(0.5, 1.0)) for _ in range(4)] + [(rng.uniform(0.6, 2.2), rng.uniform(0.3, 0.8)) for _ in range(5)]
    buf = [0.0] * n
    for i in range(n):
        t = i / RATE
        env = 0.0
        for at, a in swells:
            if t > at:
                env += a * math.exp(-(t - at) * 1.3) * min(1, (t - at) * 6)
        env *= min(1, (length - t) * 1.5)
        buf[i] = deep[i] * 9 * env + mid[i] * 1.2 * env * math.exp(-t * 2)
        if t < 0.35:
            buf[i] += noise[i] * crack * math.exp(-t * 14)  # the crack
    write(name, buf, peak=0.95)


def splash():
    rng = random.Random(7)
    n = int(0.9 * RATE)
    noise = [rng.uniform(-1, 1) for _ in range(n)]
    body = lowpass(noise, 0.25)
    buf = [0.0] * n
    for i in range(n):
        t = i / RATE
        buf[i] = body[i] * math.exp(-t * 7) * min(1, t * 200) + noise[i] * 0.25 * math.exp(-t * 18)
    for _ in range(14):  # droplets falling back
        s = int(rng.uniform(0.12, 0.7) * RATE)
        f = rng.uniform(900, 2200)
        for i in range(int(0.06 * RATE)):
            if s + i >= n:
                break
            t = i / RATE
            buf[s + i] += math.sin(2 * math.pi * (f + 2500 * t) * t) * math.exp(-t * 60) * 0.25
    write("splash", buf)


def croak():
    """Rib-bit: two buzzy pulses, the second higher."""
    n = int(0.55 * RATE)
    buf = [0.0] * n
    for start, length, f0 in [(0.0, 0.16, 140), (0.24, 0.2, 165)]:
        s = int(start * RATE)
        for i in range(int(length * RATE)):
            t = i / RATE
            f = f0 * (1 + 0.15 * t / length)
            phase = (f * t) % 1
            pulse = math.exp(-phase * 9)  # a glottal buzz
            formant = math.sin(2 * math.pi * 620 * t) * 0.6 + math.sin(2 * math.pi * 1100 * t) * 0.3
            env = math.sin(math.pi * t / length) ** 0.6
            buf[s + i] += pulse * (0.6 + formant) * env
    write("croak", buf)


def squeak():
    """A rubber duck: a nasal squeal sliding up and back, with a wobble."""
    n = int(0.42 * RATE)
    buf = [0.0] * n
    ph = 0.0
    for i in range(n):
        t = i / RATE
        f = 1150 + 420 * math.sin(math.pi * t / 0.42) + 30 * math.sin(2 * math.pi * 28 * t)
        ph += f / RATE
        x = ph % 1
        s = (1 if x < 0.3 else -0.45) * 0.6 + math.sin(2 * math.pi * ph) * 0.4
        env = min(1, t * 60) * min(1, (0.42 - t) * 20)
        buf[i] = s * env
    buf = lowpass(buf, 0.5)
    write("squeak", buf, peak=0.6)


def buzz():
    """A street lamp's electric buzz, flickering."""
    n = int(0.8 * RATE)
    buf = [0.0] * n
    for i in range(n):
        t = i / RATE
        saw = ((120 * t) % 1) * 2 - 1
        flick = 1 if int(t * 22) % 3 else 0.2
        env = min(1, t * 30) * min(1, (0.8 - t) * 10)
        buf[i] = (saw * 0.5 + math.sin(2 * math.pi * 240 * t) * 0.3) * flick * env
    write("buzz", buf, peak=0.5)


def scrub():
    """Three strokes of a stiff brush."""
    rng = random.Random(3)
    n = int(0.6 * RATE)
    noise = [rng.uniform(-1, 1) for _ in range(n)]
    hi = [noise[i] - noise[i - 1] for i in range(1, n)] + [0]
    buf = [0.0] * n
    for k in range(3):
        s = int(k * 0.19 * RATE)
        for i in range(int(0.16 * RATE)):
            if s + i >= n:
                break
            t = i / RATE
            buf[s + i] += hi[s + i] * math.sin(math.pi * t / 0.16) * 0.7
    write("scrub", buf, peak=0.5)


def main():
    thunder("thunder_0", 11, 1.0, 5.5)
    thunder("thunder_1", 23, 0.5, 6.5)
    thunder("thunder_2", 37, 0.8, 4.8)
    splash(); croak(); squeak(); buzz(); scrub()
    gymnopedie()
    rainy_window()


if __name__ == "__main__":
    main()
