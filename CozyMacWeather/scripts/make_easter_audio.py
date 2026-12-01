#!/usr/bin/env python3
"""Easter audio, synthesised like the other themes': two public-domain spring pieces on flute and piano with
birdsong around them — Vivaldi's "Spring" (La primavera, 1725: the opening theme and its bird trills) and Grieg's
"Morning Mood" (Peer Gynt, 1875) — and the theme's effects: an egg found (a little chime), a chick's cheep, the
bunny's boing, a lamb's baa and an eggshell cracking.

    python3 scripts/make_easter_audio.py   ->  Sources/Resources/Sounds/easter_*.m4a, egg_found.m4a, …
"""
import math, random
from make_music import RATE, freq, write
from make_rain_audio import piano_note, play as piano

random.seed(4)


def flute(buf, t, note, length, gain):
    """A soft flute: a pure tone with a touch of second harmonic, breathy onset, gentle vibrato."""
    if note == "R":
        return
    f = freq(note)
    s, n = int(t * RATE), int(length * RATE)
    ph = 0.0
    for i in range(min(n, len(buf) - s)):
        u = i / RATE
        vib = 1 + 0.006 * math.sin(2 * math.pi * 5.2 * u) * min(1, u * 3)
        ph += f * vib / RATE
        env = min(1, u * 25) * min(1, (length - u) * 12)
        v = math.sin(2 * math.pi * ph) + 0.18 * math.sin(4 * math.pi * ph) + random.uniform(-1, 1) * 0.03 * math.exp(-u * 20)
        buf[s + i] += v * env * gain


def birds(buf, gain, density):
    """Little birds: quick chirps and trills here and there."""
    for _ in range(int(len(buf) / RATE * density)):
        s = random.randint(0, len(buf) - RATE)
        base = random.uniform(2600, 4200)
        notes = random.randint(2, 6)
        for k in range(notes):
            st = s + int(k * random.uniform(0.06, 0.1) * RATE)
            d = random.uniform(0.04, 0.08)
            f0, f1 = base * random.uniform(0.9, 1.15), base * random.uniform(0.7, 1.3)
            ph = 0.0
            for i in range(int(d * RATE)):
                if st + i >= len(buf):
                    break
                u = i / (d * RATE)
                ph += (f0 + (f1 - f0) * u) / RATE
                buf[st + i] += math.sin(2 * math.pi * ph) * math.sin(math.pi * u) * gain


def spring():
    """Vivaldi, Spring: the ritornello, the birds' trills, the ritornello again; piano chords under it."""
    tempo = 108
    beat = 60 / tempo
    theme = [("E5", .5), ("G#5", .5), ("G#5", .5), ("G#5", .5), ("F#5", .25), ("E5", .25), ("B5", 1.5),
             ("B5", .25), ("A5", .25), ("G#5", .5), ("G#5", .5), ("G#5", .5), ("F#5", .25), ("E5", .25), ("B5", 1.5),
             ("B5", .25), ("A5", .25), ("G#5", .5), ("A5", .5), ("B5", .5), ("A5", .5), ("G#5", .5), ("F#5", .5), ("D#5", .5), ("B4", .5),
             ("E5", .5), ("G#5", .5), ("G#5", .5), ("G#5", .5), ("F#5", .25), ("E5", .25), ("B5", 1.5),
             ("B5", .25), ("A5", .25), ("G#5", .5), ("A5", .5), ("B5", .5), ("A5", .5), ("G#5", .5), ("F#5", .5), ("E5", 2)]
    trill = []
    for top, low in (("B5", "C#6"), ("E6", "F#6"), ("G#5", "A5"), ("B5", "C#6")):
        trill += [(top, .125), (low, .125)] * 8
    melody = [("R", .5)] + theme + trill + theme
    chords = [["E3", "B3", "E4"], ["E3", "G#3", "B3"], ["B2", "F#3", "B3"], ["E3", "B3", "E4"]]
    total = sum(b for _, b in melody) * beat + 4
    buf = [0.0] * int(total * RATE)
    t = 0.3
    for note, b in melody:
        flute(buf, t, note, b * beat * 0.95, 0.32)
        t += b * beat
    t, k = 0.3, 0
    while t < total - 3:
        for note in chords[k % 4]:
            piano(buf, t, note, 2 * beat + 0.4, 0.09)
        t += 2 * beat
        k += 1
    birds(buf, 0.05, 0.7)
    write("easter_spring", buf, peak=0.7)


def morning():
    """Grieg, Morning Mood: the flute's rising and falling tune over held chords, birds waking."""
    tempo = 132  # eighth notes, 6/8 felt in two
    e = 60 / tempo
    phrase = [("G#5", 1), ("F#5", 1), ("E5", 1), ("D#5", 1), ("E5", 1), ("F#5", 1),
              ("G#5", 1), ("F#5", 1), ("E5", 1), ("D#5", 1), ("E5", 1), ("F#5", 1),
              ("G#5", 1), ("F#5", 1), ("G#5", 1), ("B5", 1), ("G#5", 1), ("F#5", 1),
              ("G#5", 1), ("F#5", 1), ("G#5", 1), ("B5", 1), ("C#6", 1), ("B5", 1),
              ("G#5", 3), ("F#5", 3), ("E5", 6)]
    melody = phrase + [(n, b) for n, b in phrase]
    chords = [["E3", "B3", "G#4"], ["E3", "B3", "G#4"], ["E3", "C#4", "A4"], ["E3", "B3", "G#4"]]
    total = sum(b for _, b in melody) * e + 5
    buf = [0.0] * int(total * RATE)
    t = 0.4
    for i, (note, b) in enumerate(melody):
        flute(buf, t, note, b * e * 0.98 + 0.05, 0.3)
        t += b * e
    t, k = 0.4, 0
    while t < total - 4:
        for note in chords[k % 4]:
            piano(buf, t, note, 6 * e + 0.6, 0.08)
        t += 6 * e
        k += 1
    birds(buf, 0.06, 1.1)
    write("easter_morning", buf, peak=0.7)


def egg_found():
    buf = [0.0] * int(0.9 * RATE)
    for k, note in enumerate(["C6", "E6", "G6", "C7"]):
        f = freq(note)
        s = int(k * 0.07 * RATE)
        for i in range(int(0.6 * RATE)):
            if s + i >= len(buf):
                break
            u = i / RATE
            buf[s + i] += (math.sin(2 * math.pi * f * u) + 0.3 * math.sin(2 * math.pi * f * 2.76 * u)) * math.exp(-u * 7) * 0.4
    write("egg_found", buf)


def cheep():
    buf = [0.0] * int(0.45 * RATE)
    for k in range(2):
        s = int(k * 0.18 * RATE)
        ph = 0.0
        d = 0.12
        for i in range(int(d * RATE)):
            u = i / (d * RATE)
            ph += (4200 - 1500 * u) / RATE
            buf[s + i] += math.sin(2 * math.pi * ph) * math.sin(math.pi * u) ** 0.5
    write("cheep", buf, peak=0.55)


def boing():
    n = int(0.5 * RATE)
    buf = [0.0] * n
    ph = 0.0
    for i in range(n):
        u = i / RATE
        f = 180 + 260 * (1 - math.exp(-u * 8)) + 40 * math.sin(2 * math.pi * 14 * u) * math.exp(-u * 4)
        ph += f / RATE
        buf[i] = math.sin(2 * math.pi * ph) * math.exp(-u * 5) * min(1, u * 200)
    write("boing", buf, peak=0.6)


def baa():
    n = int(0.85 * RATE)
    buf = [0.0] * n
    ph = 0.0
    for i in range(n):
        u = i / RATE
        f = 290 * (1 + 0.04 * math.sin(2 * math.pi * 7 * u)) * (1 - 0.1 * u)
        ph += f / RATE
        x = ph % 1
        pulse = math.exp(-x * 6)
        formant = 0.6 * math.sin(2 * math.pi * 800 * u) + 0.4 * math.sin(2 * math.pi * 1250 * u)
        env = min(1, u * 15) * min(1, (0.85 - u) * 5)
        buf[i] = pulse * (0.5 + formant) * env
    write("baa", buf, peak=0.6)


def egg_crack():
    rng = random.Random(5)
    n = int(0.4 * RATE)
    buf = [0.0] * n
    for k in range(4):
        s = int((k * 0.07 + rng.uniform(0, 0.02)) * RATE)
        for i in range(int(0.03 * RATE)):
            if s + i >= n:
                break
            u = i / RATE
            buf[s + i] += rng.uniform(-1, 1) * math.exp(-u * 160)
    write("egg_crack", buf, peak=0.6)


def main():
    egg_found(); cheep(); boing(); baa(); egg_crack()
    spring(); morning()


if __name__ == "__main__":
    main()
