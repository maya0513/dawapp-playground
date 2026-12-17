#!/usr/bin/env python3
"""Generate markup test pieces from the source files in songs/*/source/.

The Sakura melody table below was extracted mechanically from
songs/sakura/source/NGS04-Sakura-Koto.xml (DaisyField, public
domain transcription by Tom Potter) and cross-checked against
the matching MIDI file. The other pieces are converted from
their source MIDI files by the small SMF reader in this file.
reference performance video, as described in
Nothing here is reproduced from memory.
"""
import os, struct
from fractions import Fraction

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]


def spelled(midi):
    return NAMES[midi % 12] + str(midi // 12 - 1)


def frac(ticks, ppq):
    f = Fraction(ticks, ppq)
    return str(f.numerator) if f.denominator == 1 else f"{f.numerator}/{f.denominator}"


# (step, alter, octave, midi)
D5 = ("D", 0, 5, 74); E5 = ("E", 0, 5, 76); F5 = ("F", 0, 5, 77)
BB4 = ("B", -1, 4, 70); A4 = ("A", 0, 4, 69); F4 = ("F", 0, 4, 65)
E4 = ("E", 0, 4, 64); G4 = ("G", 0, 4, 67)
Q, H, E, BAR = 480, 960, 240, 1920
BARS = [
    [(0, D5, Q), (Q, D5, Q), (2 * Q, E5, H)],
    [(0, D5, Q), (Q, D5, Q), (2 * Q, E5, H)],
    [(0, D5, Q), (Q, E5, Q), (2 * Q, F5, Q), (3 * Q, E5, Q)],
    [(0, D5, Q), (Q, E5, E), (Q + E, D5, E), (2 * Q, BB4, H)],
    [(0, A4, Q), (Q, F4, Q), (2 * Q, A4, Q), (3 * Q, BB4, Q)],
    [(0, A4, Q), (Q, A4, E), (Q + E, F4, E), (2 * Q, E4, H)],
    [(0, D5, Q), (Q, E5, Q), (2 * Q, F5, Q), (3 * Q, E5, Q)],
    [(0, D5, Q), (Q, E5, E), (Q + E, D5, E), (2 * Q, BB4, H)],
    [(0, A4, Q), (Q, F4, Q), (2 * Q, A4, Q), (3 * Q, BB4, Q)],
    [(0, A4, Q), (Q, A4, E), (Q + E, F4, E), (2 * Q, E4, H)],
    [(0, D5, Q), (Q, D5, Q), (2 * Q, E5, H)],
    [(0, D5, Q), (Q, D5, Q), (2 * Q, E5, H)],
    [(0, G4, Q), (Q, A4, Q), (2 * Q, BB4, H)],
    [(0, E5, E), (E, D5, E), (Q, BB4, Q), (2 * Q, A4, H)],
]


def note_name(note):
    step, alter, octave, _ = note
    return step + ("b" if alter < 0 else "#" if alter > 0 else "") + str(octave)


def gen_sakura():
    lines = [
        "# Sakura, koto melody from DaisyField (public domain),",
        "# arranged here with pad, bass and piano for a pleasant render.",
        "title Sakura",
        "bpm 112",
        "registry instrument koto name=Koto",
        "registry tuning equal name=EqualTemperament",
        "meter at=0 beats=4 unit=4",
        "track Melody instrument=koto pan=-0.15",
    ]
    for bi, bar in enumerate(BARS):
        for start, note, dur in bar:
            at = Fraction(bi * BAR + start, Q)
            lines.append(
                f"note {note_name(note)} track=Melody at={at} dur={Fraction(dur, Q)} vel=100"
            )
    # pad chords: Dm, Dm, Bb, F, Dm, A7-ish colour, following the melody
    chords = [
        (0, ["D3", "F3", "A3"]), (8, ["D3", "F3", "A3"]),
        (16, ["Bb2", "D3", "F3"]), (24, ["F3", "A3", "C4"]),
        (32, ["D3", "F3", "A3"]), (40, ["A2", "E3", "G3"]),
        (48, ["G2", "Bb2", "D3"]), (52, ["D3", "F3", "A3"]),
    ]
    lines.append("track Pad instrument=pad pan=0.2")
    for at, chord in chords:
        for name in chord:
            lines.append(f"note {name} track=Pad at={at} dur=8 vel=52")
    lines.append("track Bass instrument=bass pan=0")
    roots = ["D2"] * 4 + ["A1"] * 2 + ["D2"] * 2 + ["A1"] * 2 + ["D2"] * 2 + ["G2", "D2"]
    for i, root in enumerate(roots):
        lines.append(f"note {root} track=Bass at={i * 4} dur=4 vel=78")
    lines.append("track Piano instrument=piano pan=0.35")
    for bi in range(14):
        for step, name in [(0, "D4"), (1, "F4"), (2, "A4"), (3, "F4")]:
            lines.append(f"note {name} track=Piano at={bi * 4 + step} dur=1 vel=44")
    lines += [
        "entity id=form1 plane=structure kind=section at=0 dur=56 label=whole",
        "entity id=room plane=spatial kind=environment at=0 dur=56 label=hall reverb=soft",
        "automation param=volume at=0 value=0.9 interp=linear",
        "tempo at=52 bpm=96",
    ]
    path = os.path.join(ROOT, "songs", "sakura", "sakura.daw")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write("\n".join(lines) + "\n")


def read_vlq(data, pos):
    value = 0
    while True:
        byte = data[pos]
        pos += 1
        value = (value << 7) | (byte & 0x7F)
        if not byte & 0x80:
            return value, pos


def read_smf(path):
    data = open(path, "rb").read()
    assert data[:4] == b"MThd"
    _, fmt, ntracks, ppq = struct.unpack(">IHHH", data[4:14])
    pos = 14
    notes, tempo = [], None
    for _ in range(ntracks):
        assert data[pos:pos + 4] == b"MTrk", data[pos:pos + 4]
        length = struct.unpack(">I", data[pos + 4:pos + 8])[0]
        end = pos + 8 + length
        pos += 8
        tick, status, open_notes = 0, 0, {}
        while pos < end:
            delta, pos = read_vlq(data, pos)
            tick += delta
            if data[pos] & 0x80:
                status = data[pos]
                pos += 1
            if status == 0xFF:
                meta = data[pos]
                size, pos = read_vlq(data, pos + 1)
                payload = data[pos:pos + size]
                if meta == 0x51 and size == 3:
                    tempo = tempo or 60_000_000 / int.from_bytes(payload, "big")
                pos += size
            elif status in (0xF0, 0xF7):
                size, pos = read_vlq(data, pos)
                pos += size
            else:
                kind, channel = status & 0xF0, status & 0x0F
                nbytes = 1 if kind in (0xC0, 0xD0) else 2
                args = data[pos:pos + nbytes]
                pos += nbytes
                if kind == 0x90 and args[1] > 0:
                    open_notes.setdefault((channel, args[0]), []).append((tick, args[1]))
                elif kind in (0x80, 0x90):
                    stack = open_notes.get((channel, args[0]), [])
                    if stack:
                        start, vel = stack.pop(0)
                        notes.append((start, tick - start, args[0], vel, channel))
        pos = end
    notes.sort()
    return ppq, tempo or 120.0, notes


PIECES = [
    ("sakura-piano", "source/NGS04-Sakura-Piano.mid", "Sakura piano arrangement"),
    ("bwv269", "source/bwv_269.mid", "BWV 269 chorale"),
]


def gen_piece(slug, source, title):
    path = os.path.join(ROOT, "songs", slug, source)
    if not os.path.exists(path):
        print("skip", slug)
        return
    ppq, tempo, notes = read_smf(path)
    lines = [
        f"# Converted from {source} by mooncakes/tools/gen_songs.py.",
        f"title {title}",
        f"bpm {tempo:.2f}",
        "track Piano instrument=piano pan=0",
    ]
    # Excerpts: the first 64 beats, so renders stay a
    # reasonable size. The full source is in source/.
    notes = [n for n in notes if n[0] < 64 * ppq]
    for start, dur, pitch, vel, _ch in notes:
        if dur <= 0:
            dur = ppq // 4
        lines.append(
            f"note {spelled(pitch)} track=Piano at={frac(start, ppq)} dur={frac(dur, ppq)} vel={vel}"
        )
    out = os.path.join(ROOT, "songs", slug, slug + ".daw")
    open(out, "w").write("\n".join(lines) + "\n")
    print(slug, len(notes), "notes, bpm", round(tempo, 2))


if __name__ == "__main__":
    gen_sakura()
    for slug, source, title in PIECES:
        gen_piece(slug, source, title)
