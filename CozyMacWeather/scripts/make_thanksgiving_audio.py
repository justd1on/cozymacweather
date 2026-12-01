#!/usr/bin/env python3
"""Thanksgiving music, synthesised like the other themes' on the soft piano: two public-domain Thanksgiving songs —
"Over the River and Through the Wood" (1844) and "We Gather Together" (Dutch hymn, 1597).

    python3 scripts/make_thanksgiving_audio.py  ->  Sources/Resources/Sounds/thanksgiving_*.m4a
"""
from make_music import RATE, write
from make_rain_audio import play as piano


def song(name, tempo, melody, chords, beats_per_chord, rounds=2):
    beat = 60 / tempo
    length = sum(b for _, b in melody)
    total = rounds * length * beat + 5
    buf = [0.0] * int(total * RATE)
    for r in range(rounds):
        t0 = 0.4 + r * length * beat
        t = t0
        for note, b in melody:
            piano(buf, t, note, b * beat + 0.6, 0.32)
            t += b * beat
        t = t0
        for k in range(int(length / beats_per_chord)):
            low, *upper = chords[k % len(chords)]
            piano(buf, t, low, beats_per_chord * beat + 0.5, 0.2)
            for j, n in enumerate(upper):
                piano(buf, t + beat * (1 + j * 0.5), n, 1.0, 0.08)
            t += beats_per_chord * beat
    write(name, buf, peak=0.7)


def main():
    # Over the River and Through the Wood (6/8, in F)
    over = [("C5", 1), ("C5", 1), ("C5", 1), ("A4", 2), ("C5", 1), ("D5", 1), ("D5", 1), ("D5", 1), ("C5", 3),
            ("C5", 1), ("C5", 1), ("C5", 1), ("A4", 2), ("C5", 1), ("C5", 1), ("C5", 1), ("C5", 1), ("G4", 3),
            ("C5", 1), ("C5", 1), ("C5", 1), ("A4", 2), ("C5", 1), ("D5", 1), ("D5", 1), ("D5", 1), ("C5", 3),
            ("F5", 2), ("F5", 1), ("E5", 1), ("D5", 1), ("C5", 1), ("C5", 1), ("A4", 1), ("G4", 1), ("F4", 3)]
    song("thanksgiving_over_the_river", 190, over,
         [["F2", "A3", "C4"], ["A#2", "D4", "F4"], ["F2", "A3", "C4"], ["C3", "E4", "G4"]], 3)
    # We Gather Together (3/4, in C)
    gather = [("G4", 1), ("C5", 1.5), ("D5", .5), ("E5", 1), ("D5", 1), ("C5", 1), ("D5", 1), ("G4", 2),
              ("G4", 1), ("A4", 1.5), ("B4", .5), ("C5", 1), ("B4", 1), ("A4", 1), ("B4", 1), ("G4", 2),
              ("G4", 1), ("C5", 1.5), ("D5", .5), ("E5", 1), ("F5", 1), ("E5", 1), ("D5", 1), ("C5", 2),
              ("E5", 1), ("D5", 1.5), ("C5", .5), ("B4", 1), ("C5", 1), ("D5", 1), ("B4", 1), ("C5", 3)]
    song("thanksgiving_we_gather", 96, gather,
         [["C3", "E4", "G4"], ["G2", "D4", "G4"], ["F2", "A3", "C4"], ["G2", "B3", "D4"]], 3)


if __name__ == "__main__":
    main()
