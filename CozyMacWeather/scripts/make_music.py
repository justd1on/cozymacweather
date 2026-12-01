#!/usr/bin/env python3
"""Plays traditional (public-domain) English Christmas carols on a synthesised music box with a soft bass, and makes
sleigh bells. Pure Python; the WAVs are turned into small AAC files with macOS's afconvert.

    python3 scripts/make_music.py   ->  Sources/Resources/Sounds/carol_*.m4a, sleigh_bells.m4a
"""
import math, random, struct, subprocess, wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sources/Resources/Sounds"
RATE = 22050

NOTES = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}


def freq(name):
    """'C5', 'F#4' -> Hz."""
    pitch, octave = name[:-1], int(name[-1])
    return 440 * 2 ** ((NOTES[pitch] + 12 * (octave + 1) - 69) / 12)


# Melodies as (note, beats); "R" is a rest. Bass: (note, beats) per bar, played softly under it.
CAROLS = {
    "jingle_bells": (168, [
        ("E5", 1), ("E5", 1), ("E5", 2), ("E5", 1), ("E5", 1), ("E5", 2), ("E5", 1), ("G5", 1), ("C5", 1.5), ("D5", .5), ("E5", 4),
        ("F5", 1), ("F5", 1), ("F5", 1.5), ("F5", .5), ("F5", 1), ("E5", 1), ("E5", 1), ("E5", .5), ("E5", .5),
        ("E5", 1), ("D5", 1), ("D5", 1), ("E5", 1), ("D5", 2), ("G5", 2),
        ("E5", 1), ("E5", 1), ("E5", 2), ("E5", 1), ("E5", 1), ("E5", 2), ("E5", 1), ("G5", 1), ("C5", 1.5), ("D5", .5), ("E5", 4),
        ("F5", 1), ("F5", 1), ("F5", 1.5), ("F5", .5), ("F5", 1), ("E5", 1), ("E5", 1), ("E5", .5), ("E5", .5),
        ("G5", 1), ("G5", 1), ("F5", 1), ("D5", 1), ("C5", 4)],
        [("C3", 4), ("C3", 4), ("C3", 4), ("C3", 4), ("F2", 4), ("C3", 4), ("G2", 4), ("G2", 4),
         ("C3", 4), ("C3", 4), ("C3", 4), ("C3", 4), ("F2", 4), ("C3", 4), ("G2", 4), ("C3", 4)], True),
    "we_wish_you": (150, [
        ("D4", 1), ("G4", 1), ("G4", .5), ("A4", .5), ("G4", .5), ("F#4", .5), ("E4", 1), ("E4", 1),
        ("E4", 1), ("A4", 1), ("A4", .5), ("B4", .5), ("A4", .5), ("G4", .5), ("F#4", 1), ("D4", 1),
        ("D4", 1), ("B4", 1), ("B4", .5), ("C5", .5), ("B4", .5), ("A4", .5), ("G4", 1), ("E4", 1),
        ("D4", .5), ("D4", .5), ("E4", 1), ("A4", 1), ("F#4", 1), ("G4", 3)],
        [("G2", 1), ("G2", 3), ("C3", 3), ("A2", 3), ("D3", 3), ("B2", 3), ("E3", 3), ("C3", 3), ("D3", 3), ("G2", 3)], False),
    "deck_the_halls": (132, [
        ("G4", 1.5), ("F4", .5), ("E4", 1), ("D4", 1), ("C4", 1), ("D4", 1), ("E4", 1), ("C4", 1),
        ("D4", .5), ("E4", .5), ("F4", .5), ("D4", .5), ("E4", 1.5), ("D4", .5), ("C4", 1), ("B3", 1), ("C4", 2),
        ("G4", 1.5), ("F4", .5), ("E4", 1), ("D4", 1), ("C4", 1), ("D4", 1), ("E4", 1), ("C4", 1),
        ("D4", .5), ("E4", .5), ("F4", .5), ("D4", .5), ("E4", 1.5), ("D4", .5), ("C4", 1), ("B3", 1), ("C4", 4)],
        [("C3", 4), ("C3", 4), ("G2", 4), ("C3", 4), ("C3", 4), ("C3", 4), ("G2", 4), ("C3", 4)], False),
    "silent_night": (96, [
        ("G4", 1.5), ("A4", .5), ("G4", 1), ("E4", 3), ("G4", 1.5), ("A4", .5), ("G4", 1), ("E4", 3),
        ("D5", 2), ("D5", 1), ("B4", 3), ("C5", 2), ("C5", 1), ("G4", 3),
        ("A4", 2), ("A4", 1), ("C5", 1.5), ("B4", .5), ("A4", 1), ("G4", 1.5), ("A4", .5), ("G4", 1), ("E4", 3),
        ("A4", 2), ("A4", 1), ("C5", 1.5), ("B4", .5), ("A4", 1), ("G4", 1.5), ("A4", .5), ("G4", 1), ("E4", 3),
        ("D5", 2), ("D5", 1), ("F5", 1.5), ("D5", .5), ("B4", 1), ("C5", 3), ("E5", 3),
        ("C5", 1.5), ("G4", .5), ("E4", 1), ("G4", 1.5), ("F4", .5), ("D4", 1), ("C4", 6)],
        [("C3", 6), ("C3", 6), ("G2", 6), ("C3", 6), ("F2", 6), ("C3", 6), ("F2", 6), ("C3", 6), ("G2", 6), ("C3", 6),
         ("G2", 6), ("C3", 6)], False),
    "joy_to_the_world": (120, [
        ("C5", 2), ("B4", 1.5), ("A4", .5), ("G4", 3), ("F4", 1), ("E4", 2), ("D4", 2), ("C4", 3),
        ("G4", 1), ("A4", 3), ("A4", 1), ("B4", 3), ("B4", 1), ("C5", 6), ("R", 1),
        ("C5", 1), ("C5", 1), ("B4", 1), ("A4", 1), ("G4", 1), ("G4", 1.5), ("F4", .5), ("E4", 1),
        ("C5", 1), ("C5", 1), ("B4", 1), ("A4", 1), ("G4", 1), ("G4", 1.5), ("F4", .5), ("E4", 1), ("C4", 4)],
        [("C3", 4), ("G2", 4), ("C3", 4), ("F2", 4), ("G2", 4), ("C3", 4), ("C3", 4), ("C3", 4), ("C3", 4), ("C3", 4)], False),
}


def music_box(buf, start, f, length, gain):
    """A plucked tine: bright attack, a ringing fundamental and a quieter inharmonic overtone, long decay."""
    n = min(int(length * RATE), len(buf) - start)
    for i in range(n):
        t = i / RATE
        env = math.exp(-t * 3.2) * min(1, t * 400)
        s = math.sin(2 * math.pi * f * t) + 0.35 * math.sin(2 * math.pi * f * 3.01 * t) * math.exp(-t * 6) \
            + 0.12 * math.sin(2 * math.pi * f * 5.43 * t) * math.exp(-t * 12)
        buf[start + i] += s * env * gain


def bass(buf, start, f, length, gain):
    n = min(int(length * RATE), len(buf) - start)
    for i in range(n):
        t = i / RATE
        env = math.exp(-t * 1.6) * min(1, t * 60)
        buf[start + i] += (math.sin(2 * math.pi * f * t) + 0.25 * math.sin(4 * math.pi * f * t)) * env * gain


def bell(buf, start, gain, rng):
    """One sleigh bell: a cluster of high metallic partials, a sharp strike and a quick fade."""
    base = rng.uniform(2200, 3600)
    parts = [(base * r, a) for r, a in ((1, 1), (1.48, .6), (2.11, .45), (2.76, .3))]
    n = min(int(0.35 * RATE), len(buf) - start)
    for i in range(n):
        t = i / RATE
        env = math.exp(-t * 16) * min(1, t * 2000)
        buf[start + i] += sum(math.sin(2 * math.pi * f * t) * a for f, a in parts) * env * gain


def write(name, buf, peak=0.8):
    m = max(abs(v) for v in buf) or 1
    path = OUT / f"{name}.wav"
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(v / m * peak * 32767)) for v in buf))
    subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "64000", str(path), str(OUT / f"{name}.m4a")], check=True)
    path.unlink()


def carol(name, tempo, melody, bassline, bells):
    beat = 60 / tempo
    total = sum(b for _, b in melody) * beat + 2.5
    buf = [0.0] * int(total * RATE)
    t = 0.4
    for note, beats in melody:
        if note != "R":
            music_box(buf, int(t * RATE), freq(note), min(beats * beat + 1.2, 3), 0.55)
        t += beats * beat
    t = 0.4
    for note, beats in bassline:
        bass(buf, int(t * RATE), freq(note), beats * beat + 0.3, 0.32)
        t += beats * beat
    if bells:  # sleigh bells on the beat for Jingle Bells
        rng = random.Random(7)
        t = 0.4
        while t < total - 2:
            for k in range(3):
                bell(buf, int((t + k * 0.03 + rng.uniform(0, .01)) * RATE), 0.05, rng)
            t += beat
    write(f"carol_{name}", buf)


def sleigh_bells():
    """Two seconds of bells shaking: the sleigh flying past."""
    rng = random.Random(3)
    buf = [0.0] * int(2.6 * RATE)
    t = 0.0
    while t < 2.2:
        swell = math.sin(math.pi * t / 2.2)
        for _ in range(rng.randint(2, 4)):
            bell(buf, int((t + rng.uniform(0, 0.05)) * RATE), 0.15 + 0.85 * swell, rng)
        t += rng.uniform(0.07, 0.13)
    write("sleigh_bells", buf, 0.7)


def mumble(name, pitch, seed):
    """Cartoon gibberish: short voiced syllables with a vowel colour each (two formants) and a lilting pitch,
    like a character talking in a game. Not words in any language."""
    rng = random.Random(seed)
    vowels = [(730, 1090), (530, 1840), (270, 2290), (570, 840), (300, 870), (660, 1700)]  # a, e, i, o, u, ae
    buf = [0.0] * int(1.6 * RATE)
    t = 0.02
    for k in range(rng.randint(6, 8)):
        dur = rng.uniform(0.07, 0.13)
        f1, f2 = rng.choice(vowels)
        f0 = pitch * rng.uniform(0.85, 1.25) * (1.12 if k == 2 else 1)
        start = int(t * RATE)
        n = int(dur * RATE)
        for i in range(min(n, len(buf) - start)):
            x = i / RATE
            env = math.sin(math.pi * i / n) ** 0.6
            f = f0 * (1 + 0.06 * math.sin(2 * math.pi * 7 * x))
            v = 0.0
            for h in range(1, int(3400 / f0)):
                fh = f * h
                gain = math.exp(-((fh - f1) / 130) ** 2) + 0.6 * math.exp(-((fh - f2) / 200) ** 2) + 0.02
                v += math.sin(2 * math.pi * fh * x) * gain / h ** 0.3
            buf[start + i] += v * env
        t += dur + rng.uniform(0.02, 0.06)
    write(name, buf[:int((t + 0.05) * RATE)], 0.7)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for i in range(3):
        mumble(f"mumble_man_{i}", 120, 10 + i)
        mumble(f"mumble_woman_{i}", 230, 20 + i)
    if "--voices-only" in __import__("sys").argv:
        return
    for name, (tempo, melody, bassline, bells) in CAROLS.items():
        carol(name, tempo, melody, bassline, bells)
        print("carol", name)
    sleigh_bells()


if __name__ == "__main__":
    main()
