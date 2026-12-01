#!/usr/bin/env python3
"""St. Patrick's Day audio: two traditional Irish tunes (public domain) — the jig "The Irish Washerwoman" on a fiddle
over a plucked bodhrán-like beat, and the "Londonderry Air" on soft piano — plus a coin's clink and a fiddle flourish.

    python3 scripts/make_stpatrick_audio.py   ->  Sources/Resources/Sounds/stpatrick_*.m4a, coin.m4a, fiddle.m4a
"""
import math, random
from make_music import RATE, freq, write
from make_rain_audio import play as piano

random.seed(17)


def fiddle(buf, t, note, length, gain):
    f = freq(note)
    s, n = int(t * RATE), int(length * RATE)
    ph = 0.0
    for i in range(min(n, len(buf) - s)):
        u = i / RATE
        vib = 1 + 0.008 * math.sin(2 * math.pi * 6 * u) * min(1, u * 4)
        ph += f * vib / RATE
        x = ph % 1
        saw = 2 * x - 1
        env = min(1, u * 60) * min(1, (length - u) * 30)
        buf[s + i] += (saw * 0.55 + math.sin(2 * math.pi * ph) * 0.45) * env * gain


def drum(buf, t, gain):
    s = int(t * RATE)
    for i in range(int(0.18 * RATE)):
        if s + i >= len(buf):
            break
        u = i / RATE
        buf[s + i] += (math.sin(2 * math.pi * (95 - 40 * u) * u) + random.uniform(-1, 1) * 0.3 * math.exp(-u * 60)) * math.exp(-u * 18) * gain


def washerwoman():
    e = 60 / 330  # quick eighths, 6/8
    A = "B4 C5 B4 A4 G4 F#4 G4 D4 B3 D4 G4 B4 A4 G4 A4 B4 C5 A4 B4 C5 B4 A4 G4 F#4 G4 D4 B3 D4 G4 B4 A4 F#4 D4 G4 G4 G4".split()
    B = "B4 G4 B4 D5 B4 G4 C5 A4 C5 E5 C5 A4 B4 G4 B4 D5 B4 G4 A4 F#4 D4 D4 E4 F#4 B4 G4 B4 D5 B4 G4 C5 A4 C5 E5 C5 A4 B4 D5 C5 B4 A4 F#4 G4 G4 G4".split()
    tune = (A + A + B + B) * 2
    total = len(tune) * e + 3
    buf = [0.0] * int(total * RATE)
    t = 0.3
    for k, n in enumerate(tune):
        fiddle(buf, t, n, e * 0.95, 0.28)
        if k % 3 == 0:
            drum(buf, t, 0.5 if k % 6 == 0 else 0.3)
        if k % 6 == 0:
            piano(buf, t, "G2" if (k // 6) % 4 != 2 else "D3", 6 * e, 0.16)
        t += e
    write("stpatrick_washerwoman", buf, peak=0.7)


def londonderry():
    beat = 60 / 72
    tune = [("D4", .5), ("E4", .5), ("F#4", .5), ("E4", 1.5), ("F#4", .5), ("B4", .5), ("A4", .5), ("F#4", .5), ("E4", .5), ("D4", 1.5),
            ("B3", .5), ("D4", .5), ("E4", .5), ("F#4", 1.5), ("G4", .5), ("F#4", .5), ("E4", .5), ("D4", .5), ("E4", 2.5),
            ("D4", .5), ("E4", .5), ("F#4", .5), ("E4", 1.5), ("F#4", .5), ("B4", .5), ("A4", .5), ("F#4", .5), ("E4", .5), ("D4", 1.5),
            ("D4", .5), ("E4", .5), ("F#4", .5), ("E4", 1), ("D4", .5), ("D4", 2.5),
            ("A4", .5), ("B4", .5), ("C#5", .5), ("D5", 1.5), ("C#5", .5), ("B4", .5), ("C#5", .5), ("B4", .5), ("A4", .5), ("F#4", 1.5),
            ("A4", .5), ("B4", .5), ("C#5", .5), ("D5", 1.5), ("C#5", .5), ("B4", .5), ("A4", .5), ("F#4", .5), ("E4", 2.5),
            ("A4", .5), ("A4", .5), ("D5", 1.5), ("C#5", .5), ("B4", .5), ("A4", .5), ("F#4", .5), ("D4", 1.5),
            ("E4", .5), ("F#4", .5), ("B4", 1), ("A4", .5), ("F#4", .5), ("E4", .5), ("D4", 3)]
    chords = [["D3", "A3", "F#4"], ["G2", "D3", "B3"], ["D3", "A3", "F#4"], ["A2", "E3", "C#4"]]
    total = sum(b for _, b in tune) * beat + 5
    buf = [0.0] * int(total * RATE)
    t = 0.4
    for note, b in tune:
        piano(buf, t, note, b * beat + 0.7, 0.32)
        t += b * beat
    t, k = 0.4, 0
    while t < total - 4:
        for j, n in enumerate(chords[k % 4]):
            piano(buf, t + j * beat * 0.5, n, 2.2, 0.09)
        t += 3 * beat
        k += 1
    write("stpatrick_londonderry", buf, peak=0.7)


def coin():
    buf = [0.0] * int(0.6 * RATE)
    for start, f in [(0, 2900), (0.07, 3700)]:
        s = int(start * RATE)
        for i in range(int(0.5 * RATE)):
            if s + i >= len(buf):
                break
            u = i / RATE
            buf[s + i] += (math.sin(2 * math.pi * f * u) + 0.5 * math.sin(2 * math.pi * f * 1.51 * u)) * math.exp(-u * 9) * 0.5
    write("coin", buf, peak=0.5)


def flourish():
    e = 0.09
    buf = [0.0] * int(1.6 * RATE)
    t = 0.05
    for n in "D5 E5 F#5 G5 A5 B5 A5 F#5 D5".split():
        fiddle(buf, t, n, e, 0.4)
        t += e
    fiddle(buf, t, "D5", 0.6, 0.4)
    write("fiddle", buf, peak=0.55)


def main():
    coin(); flourish(); washerwoman(); londonderry()


if __name__ == "__main__":
    main()
