#!/usr/bin/env python3
"""Authoring tool (NOT part of any implementation and never imported
by MoonBit code): builds the per-format Sakura files in songs/sakura/
(timeline/score/pattern/graph/generative JSON plus the
sample.wav tone) from the canonical melody table below.
The tracker file (songs/sakura/tracker.txt) is hand-written.

The melody table was EXTRACTED from the DaisyField source file
songs/sakura/source/NGS04-Sakura-Koto.xml (MusicXML, divisions=8,
tempo 112, 4/4, key signature -1 flat) and cross-checked against
NGS04-Sakura-Koto.mid (51 note-ons, first note D5). Times are
converted to PPQ-480 ticks. Spelling is kept from the MusicXML
(B flat, not A sharp).
"""
import json, math, struct, os

ROOT = os.path.join(os.path.dirname(__file__), "..")
SAKURA_DIR = os.path.join(ROOT, "songs", "sakura")

# (step, alter, octave, midi)
D5 = ("D", 0, 5, 74); E5 = ("E", 0, 5, 76); F5 = ("F", 0, 5, 77)
BB4 = ("B", -1, 4, 70); A4 = ("A", 0, 4, 69); F4 = ("F", 0, 4, 65)
E4 = ("E", 0, 4, 64); G4 = ("G", 0, 4, 67)

Q = 480; H = 960; E = 240; BAR = 1920

# Melody as (bar_index_0based, start_beat_in_bar*480, note, dur_ticks)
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

def melody_notes():
    """Absolute (start_tick, midi, dur_ticks, spelled) list."""
    out = []
    for bi, bar in enumerate(BARS):
        for start, note, dur in bar:
            out.append((bi * BAR + start, note[3], dur, note))
    return out

def write_sample_wav():
    """A4 pluck (sine + harmonics, exponential decay), 1.2 s."""
    sr = 44100
    n = int(sr * 1.2)
    frames = bytearray()
    for i in range(n):
        t = i / sr
        env = math.exp(-4.0 * t)
        v = env * (0.8 * math.sin(2 * math.pi * 440 * t)
                    + 0.3 * math.sin(2 * math.pi * 880 * t)
                    + 0.12 * math.sin(2 * math.pi * 1320 * t))
        frames += struct.pack("<h", int(max(-1.0, min(1.0, v)) * 32767 * 0.7))
    data = bytes(frames)
    hdr = (b"RIFF" + struct.pack("<I", 36 + len(data)) + b"WAVE"
           + b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, sr, sr * 2, 2, 16)
           + b"data" + struct.pack("<I", len(data)))
    with open(os.path.join(SAKURA_DIR, "sample.wav"), "wb") as f:
        f.write(hdr + data)

def phrase_clip(cid, bar_indexes):
    notes = []
    for k, bi in enumerate(bar_indexes):
        for start, note, dur in BARS[bi]:
            notes.append({"start": k * BAR + start, "duration": dur,
                          "pitch": note[3], "velocity": 96})
    return {"id": cid, "kind": "notes", "notes": notes}

def gen_timeline():
    clips = [
        phrase_clip("phraseX", [0, 1]),   # bars 1-2 (also 11-12)
        phrase_clip("phraseY", [2]),      # bar 3 (also 7)
        phrase_clip("phraseZ", [3]),      # bar 4 (also 8)
        phrase_clip("phraseP", [4]),      # bar 5 (also 9)
        phrase_clip("phraseQ", [5]),      # bar 6 (also 10)
        phrase_clip("phraseR", [12]),     # bar 13
        phrase_clip("phraseS", [13]),     # bar 14
        {"id": "bassD", "kind": "notes", "notes": [
            {"start": 0, "duration": BAR, "pitch": 38, "velocity": 80}]},
        {"id": "bassA", "kind": "notes", "notes": [
            {"start": 0, "duration": BAR, "pitch": 33, "velocity": 80}]},
        {"id": "bassG", "kind": "notes", "notes": [
            {"start": 0, "duration": BAR, "pitch": 43, "velocity": 80}]},
        {"id": "finale", "kind": "sample", "file": "sample.wav", "duration": 960},
    ]
    mel_placements = [
        ("phraseX", 0), ("phraseY", 3840), ("phraseZ", 5760),
        ("phraseP", 7680), ("phraseQ", 9600), ("phraseY", 11520),
        ("phraseZ", 13440), ("phraseP", 15360), ("phraseQ", 17280),
        ("phraseX", 19200), ("phraseR", 23040), ("phraseS", 24960),
    ]
    bass_placements = []
    roots = ["bassD"] * 4 + ["bassA"] * 2 + ["bassD"] * 2 + ["bassA"] * 2 \
        + ["bassD"] * 2 + ["bassG", "bassD"]
    for i, r in enumerate(roots):
        bass_placements.append({"clip": r, "start": i * BAR, "repeat": 1})
    proj = {
        "format": "dawapp-playground/timeline",
        "version": 1,
        "title": "Sakura (DaisyField NGS04-Sakura-Koto)",
        "bpm": 112,
        "ppq": 480,
        "sampleRate": 44100,
        "clips": clips,
        "tracks": [
            {"name": "Melody", "instrument": "triangle", "volume": 0.85,
             "pan": 0.0,
             "placements": [{"clip": c, "start": s, "repeat": 1}
                            for c, s in mel_placements],
             "automation": [
                 {"tick": 0, "param": "volume", "value": 0.8},
                 {"tick": 13440, "param": "volume", "value": 0.95},
                 {"tick": 24960, "param": "volume", "value": 1.0},
             ]},
            {"name": "Bass", "instrument": "bass", "volume": 0.35, "pan": 0.0,
             "placements": bass_placements, "automation": []},
            {"name": "Finale", "instrument": "sine", "volume": 0.5, "pan": 0.0,
             "placements": [{"clip": "finale", "start": 25920, "repeat": 1}],
             "automation": []},
        ],
    }
    with open(os.path.join(SAKURA_DIR, "timeline.json"), "w") as f:
        json.dump(proj, f, indent=1)
        f.write("\n")


DUR_TEXT = {Q: "1/4", H: "1/2", E: "1/8"}
SPELL_TEXT = {}
for _n in (D5, E5, F5, BB4, A4, F4, E4, G4):
    SPELL_TEXT[_n[3]] = _n[0] + ("b" if _n[1] == -1 else "#" if _n[1] == 1 else "") + str(_n[2])

def gen_score():
    notes = []
    perf = []
    idx = 0
    counts = []
    for bi, bar in enumerate(BARS):
        counts.append(len(bar))
        for j, (start, note, dur) in enumerate(bar):
            notes.append({"pitch": SPELL_TEXT[note[3]], "duration": DUR_TEXT[dur]})
            entry = {"index": idx, "velocity": 100 if j == 0 else 88}
            perf.append(entry)
            idx += 1
    # Phrase-final half notes get a slight layback and softer hit.
    last_idx = []
    acc = 0
    for c in counts:
        acc += c
        last_idx.append(acc - 1)
    for bar_no in (3, 7, 11, 13):
        e = perf[last_idx[bar_no]]
        e["tickOffset"] = 15
        e["velocity"] = 76
    roots = [("D3", "1/1")] * 4 + [("A2", "1/1")] * 2 + [("D3", "1/1")] * 2         + [("A2", "1/1")] * 2 + [("D3", "1/1")] * 2 + [("G2", "1/1"), ("D3", "1/1")]
    proj = {
        "format": "dawapp-playground/score",
        "title": "Sakura (score)",
        "bpm": 112,
        "fifths": -1,
        "voices": [
            {"name": "Melody", "instrument": "triangle", "notes": notes},
            {"name": "Drone", "instrument": "sine",
             "notes": [{"pitch": p, "duration": d} for p, d in roots]},
        ],
        "performance": perf,
    }
    import os as _os
    with open(_os.path.join(SAKURA_DIR, "score.json"), "w") as f:
        json.dump(proj, f, indent=1)
        f.write(chr(10))

PAT_BARS = [
    "d5@2 d5@2 e5@4",
    "d5@2 d5@2 e5@4",
    "d5@2 e5@2 f5@2 e5@2",
    "d5@2 e5 d5 bb4@4",
    "a4@2 f4@2 a4@2 bb4@2",
    "a4@2 a4 f4 e4@4",
    "d5@2 e5@2 f5@2 e5@2",
    "d5@2 e5 d5 bb4@4",
    "a4@2 f4@2 a4@2 bb4@2",
    "a4@2 a4 f4 e4@4",
    "d5@2 d5@2 e5@4",
    "d5@2 d5@2 e5@4",
    "g4@2 a4@2 bb4@4",
    "e5 d5 bb4@2 a4@4",
]
PAT_BASS = ["d3@8"] * 4 + ["a2@8"] * 2 + ["d3@8"] * 2 + ["a2@8"] * 2     + ["d3@8"] * 2 + ["g2@8", "d3@8"]

def gen_pattern():
    import os as _os
    proj = {
        "format": "dawapp-playground/pattern",
        "title": "Sakura (pattern)",
        "bpm": 112,
        "tracks": [
            {"name": "Melody", "instrument": "triangle", "bars": PAT_BARS},
            {"name": "Bass", "instrument": "square", "bars": PAT_BASS},
        ],
    }
    with open(_os.path.join(SAKURA_DIR, "pattern.json"), "w") as f:
        json.dump(proj, f, indent=1)
        f.write(chr(10))

def gen_graph():
    import os as _os
    mel = []
    for start, midi, dur, _sp in melody_notes():
        mel.append({"start": start / Q, "duration": dur / Q,
                    "pitch": midi, "velocity": 96})
    roots = [(0, 50), (4, 50), (8, 50), (12, 50), (16, 45), (20, 45),
             (24, 50), (28, 50), (32, 45), (36, 45), (40, 50), (44, 50),
             (48, 43), (52, 50)]
    bass = [{"start": float(b), "duration": 4.0, "pitch": p, "velocity": 80}
            for b, p in roots]
    proj = {
        "format": "dawapp-playground/graph",
        "title": "Sakura (graph)",
        "bpm": 112,
        "sampleRate": 44100,
        "nodes": [
            {"id": "seqM", "type": "sequencer", "channel": 0, "notes": mel},
            {"id": "oscM", "type": "osc", "waveform": "triangle"},
            {"id": "gainM", "type": "gain", "gain": 0.9},
            {"id": "lfo1", "type": "lfo", "rate": 0.25, "depth": 0.15},
            {"id": "seqB", "type": "sequencer", "channel": 1, "notes": bass},
            {"id": "oscB", "type": "osc", "waveform": "square"},
            {"id": "gainB", "type": "gain", "gain": 0.35},
            {"id": "mix", "type": "mixer"},
            {"id": "filt", "type": "filter", "cutoff": 3200.0},
            {"id": "out", "type": "output"},
        ],
        "connections": [
            {"from": "seqM", "to": "oscM"},
            {"from": "oscM", "to": "gainM"},
            {"from": "lfo1", "to": "gainM.mod"},
            {"from": "seqB", "to": "oscB"},
            {"from": "oscB", "to": "gainB"},
            {"from": "gainM", "to": "mix"},
            {"from": "gainB", "to": "mix"},
            {"from": "mix", "to": "filt"},
            {"from": "filt", "to": "out"},
        ],
    }
    with open(_os.path.join(SAKURA_DIR, "graph.json"), "w") as f:
        json.dump(proj, f, indent=1)
        f.write(chr(10))


def gen_generative():
    def bar_json(bi):
        out = []
        for start, note, dur in BARS[bi]:
            name = note[0] + ("b" if note[1] == -1 else "#" if note[1] == 1 else "") + str(note[2])
            out.append({"note": name, "len": dur // 240})
        return out
    phrases = {
        "A": [bar_json(0), bar_json(1)],
        "B": [bar_json(2)],
        "C": [bar_json(3)],
        "D": [bar_json(4)],
        "E": [bar_json(5)],
        "F": [bar_json(12)],
        "G": [bar_json(13)],
    }
    arrangement = ["A", "B", "C", "D", "E", "B", "C", "D", "E", "A", "F", "G"]
    roots = ["D"] * 4 + ["A"] * 2 + ["D"] * 2 + ["A"] * 2 + ["D"] * 2 + ["G", "D"]
    harmony = [{"root": r, "quality": "Minor"} for r in roots]
    proj = {
        "format": "dawapp-playground/generative",
        "title": "Sakura (generative)",
        "bpm": 112,
        "phrases": phrases,
        "arrangement": arrangement,
        "harmony": harmony,
    }
    with open(os.path.join(SAKURA_DIR, "generative.json"), "w") as f:
        json.dump(proj, f, indent=1)
        f.write("\n")

if __name__ == "__main__":
    os.makedirs(SAKURA_DIR, exist_ok=True)
    write_sample_wav()
    gen_timeline()
    gen_score()
    gen_pattern()
    gen_graph()
    gen_generative()
    print("melody notes:", len(melody_notes()))
    print("wrote songs/sakura/{timeline,score,pattern,graph,generative}.json and sample.wav")
