#!/usr/bin/env python3
"""Summer audio: two original sunny tunes ("Seaside" and "Sunny Afternoon") on a strummed ukulele with a whistled
melody and soft waves under them, plus a seagull's call and a crab's click.

    python3 scripts/make_summer_audio.py   ->  Sources/Resources/Sounds/summer_*.m4a, gull.m4a, click.m4a
"""
import math, random
from make_music import RATE, freq, write
from make_valentine_audio import pluck

random.seed(21)
CHORDS = {"C": ["G4", "C5", "E5", "A5"], "Am": ["A4", "C5", "E5", "A5"], "F": ["A4", "C5", "F5", "A5"], "G": ["G4", "B4", "D5", "G5"],
          "D": ["A4", "D5", "F#5", "A5"], "Em": ["G4", "B4", "E5", "G5"]}


def whistle(buf, t, note, length, gain):
    if note == "R":
        return
    f = freq(note) * 2
    s, n = int(t * RATE), int(length * RATE)
    ph = 0.0
    for i in range(min(n, len(buf) - s)):
        u = i / RATE
        ph += f * (1 + 0.012 * math.sin(2 * math.pi * 5.5 * u) * min(1, u * 3)) / RATE
        env = min(1, u * 20) * min(1, (length - u) * 10)
        buf[s + i] += (math.sin(2 * math.pi * ph) + random.uniform(-1, 1) * 0.04) * env * gain


def waves(buf, gain):
    lp = 0.0
    for i in range(len(buf)):
        lp += (random.uniform(-1, 1) - lp) * 0.05
        swell = 0.5 + 0.5 * math.sin(2 * math.pi * i / RATE / 7.0)
        buf[i] += lp * gain * (0.3 + swell)


def tune(name, tempo, progression, melody):
    beat = 60 / tempo
    total = len(progression) * 4 * beat + 4
    buf = [0.0] * int(total * RATE)
    t = 0.4
    for ch in progression:  # strum: down, down-up, up-down-up
        for k, at in enumerate([0, 1, 1.5, 2.5, 3, 3.5]):
            for j, n in enumerate(CHORDS[ch] if k % 2 == 0 else reversed(CHORDS[ch])):
                pluck(buf, int((t + at * beat + j * 0.012) * RATE), freq(n), 0.7, 0.11 if k == 0 else 0.07)
        t += 4 * beat
    t = 0.4 + 4 * beat  # the whistle comes in after a bar
    for note, b in melody:
        whistle(buf, t, note, b * beat * 0.95, 0.16)
        t += b * beat
    waves(buf, 0.18)
    write(name, buf, peak=0.7)


def main():
    prog = ["C", "Am", "F", "G"] * 6
    mel = [("E4", 1), ("G4", 1), ("C5", 1.5), ("B4", .5), ("A4", 2), ("C5", 1), ("A4", 1), ("F4", 1.5), ("A4", .5), ("G4", 2), ("R", 2),
           ("E4", 1), ("G4", 1), ("E5", 1.5), ("D5", .5), ("C5", 2), ("A4", 2), ("F4", 1), ("A4", 1), ("D5", 1), ("B4", 1), ("C5", 4)] * 2
    tune("summer_seaside", 112, prog, mel)
    prog2 = ["G", "Em", "C", "D"] * 6
    mel2 = [("D5", .5), ("B4", .5), ("G4", 1), ("B4", 1), ("D5", 1), ("E5", 2), ("D5", 1), ("B4", 1), ("C5", 1), ("E5", 1), ("D5", 2), ("R", 2),
            ("B4", 1), ("D5", 1), ("G5", 1.5), ("F#5", .5), ("E5", 2), ("C5", 2), ("A4", 1), ("C5", 1), ("B4", 1), ("A4", 1), ("G4", 4)] * 2
    tune("summer_afternoon", 120, prog2, mel2)
    # a gull: two falling cries
    buf = [0.0] * int(1.0 * RATE)
    for start in (0.0, 0.4):
        ph = 0.0
        for i in range(int(0.3 * RATE)):
            u = i / RATE
            f = 1500 - 900 * u / 0.3 + 60 * math.sin(2 * math.pi * 30 * u)
            ph += f / RATE
            x = ph % 1
            buf[int(start * RATE) + i] += (math.exp(-x * 4) - 0.25) * math.sin(math.pi * u / 0.3)
    write("gull", buf, peak=0.5)
    buf = [0.0] * int(0.35 * RATE)
    for k in range(3):
        s = int(k * 0.1 * RATE)
        for i in range(int(0.02 * RATE)):
            buf[s + i] += random.uniform(-1, 1) * math.exp(-i / RATE * 250) + math.sin(2 * math.pi * 2400 * i / RATE) * math.exp(-i / RATE * 200)
    write("click", buf, peak=0.5)


if __name__ == "__main__":
    main()
