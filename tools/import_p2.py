#!/usr/bin/env python3
"""Phase 2 importer: mechanically convert downloaded source files
(MIDI / MusicXML) into timeline JSON and score JSON ports.

This is a tools/ script (build-time only), like tools/gen_songs.py
in Phase 1. It never reconstructs music from memory: every note
comes from a file under songs/<name>/source/.

Treatments per piece (all documented in each source README and in
the generated import-report.md):
- tick rescale to PPQ 480 with round-half-up, error recorded
  in timeline; score keeps the exact tick count as an ugly
  whole-note fraction (e.g. 53/640) - exact but un-notatable
  timing (rescaled, rounding recorded); score is QUANTIZED to a
  16th-note grid and the displacement is measured
- sakura-piano: grace notes (no duration in the XML) are dropped
  and counted; spelling is taken from the XML exactly
"""
import json, struct, sys
import xml.etree.ElementTree as ET
from fractions import Fraction

PPQ = 480

def vlq(data, i):
    v = 0
    while True:
        b = data[i]; i += 1; v = (v << 7) | (b & 0x7f)
        if not (b & 0x80):
            break
    return v, i

def parse_midi(path):
    d = open(path, "rb").read()
    assert d[:4] == b"MThd", path
    fmt, ntrk, div = struct.unpack(">HHH", d[8:14])
    i = 14; tracks = []
    for _ in range(ntrk):
        assert d[i:i+4] == b"MTrk"
        ln = struct.unpack(">I", d[i+4:i+8])[0]; i += 8; end = i + ln
        tick = 0; evs = []; running = None
        while i < end:
            delta, i = vlq(d, i); tick += delta
            b = d[i]
            if b & 0x80:
                status = b; i += 1
                running = status if status < 0xf0 else None
            else:
                status = running
            if status == 0xff:
                mt = d[i]; i += 1; ln2, i = vlq(d, i)
                evs.append((tick, "meta", mt, d[i:i+ln2])); i += ln2
            elif status in (0xf0, 0xf7):
                ln2, i = vlq(d, i); i += ln2
            else:
                hi = status & 0xf0
                n = 1 if hi in (0xc0, 0xd0) else 2
                evs.append((tick, "chan", status, list(d[i:i+n]))); i += n
        tracks.append(evs); i = end
    return fmt, div, tracks

def midi_notes(tracks):
    on = {}; out = []
    for ti, evs in enumerate(tracks):
        for tick, kind, a, b in evs:
            if kind != "chan":
                continue
            hi = a & 0xf0; ch = a & 0x0f
            if hi == 0x90 and b[1] > 0:
                on.setdefault((ch, b[0], ti), []).append((tick, b[1]))
            elif hi == 0x80 or (hi == 0x90 and b[1] == 0):
                k = (ch, b[0], ti)
                if k in on and on[k]:
                    s, v = on[k].pop(0)
                    out.append(dict(start=s, end=tick, pitch=b[0], vel=v, group=f"track{ti}"))
    for (ch, p, ti), lst in on.items():
        for s, v in lst:
            out.append(dict(start=s, end=s, pitch=p, vel=v, group=f"track{ti}"))
    out.sort(key=lambda n: (n["start"], n["pitch"]))
    return out

def midi_meta(tracks):
    tempos = []; sigs = []; fifths = 0
    for evs in tracks:
        for tick, kind, a, b in evs:
            if kind != "meta":
                continue
            if a == 0x51:
                tempos.append((tick, round(60000000 / int.from_bytes(b, "big"), 3)))
            elif a == 0x58:
                sigs.append((tick, b[0], 2 ** b[1]))
            elif a == 0x59:
                fifths = struct.unpack("b", b[0:1])[0]
    tempos.sort(); sigs.sort()
    return tempos, sigs, fifths

SHARP = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
FLAT = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

def spell(pitch, fifths):
    names = FLAT if fifths < 0 else SHARP
    return f"{names[pitch % 12]}{pitch // 12 - 1}"

def rhu(x):
    """Round half up (x >= 0)."""
    import math
    return math.floor(x + 0.5)

def rescale(notes, ppq, report):
    out = []
    maxerr = 0.0
    for n in notes:
        s_exact = n["start"] * PPQ / ppq
        e_exact = n["end"] * PPQ / ppq
        s = rhu(s_exact); e = max(s + 1, rhu(e_exact))
        maxerr = max(maxerr, abs(s - s_exact), abs(e - e_exact))
        out.append(dict(start=s, dur=e - s, pitch=n["pitch"], vel=n["vel"],
                        group=n["group"], spell=n.get("spell")))
    report["rescale_max_err_ticks"] = round(maxerr, 3)
    return out

def timeline_json(title, bpm, notes):
    groups = []
    for n in notes:
        if n["group"] not in groups:
            groups.append(n["group"])
    clips = []; tracks = []
    for gi, g in enumerate(groups):
        gn = [n for n in notes if n["group"] == g]
        med = sorted(n["pitch"] for n in gn)[len(gn) // 2]
        inst = "triangle" if gi == 0 else ("bass" if med < 50 else "sine")
        clips.append(dict(id=f"c{gi}", kind="notes", notes=[
            dict(start=n["start"], duration=n["dur"], pitch=n["pitch"], velocity=n["vel"])
            for n in gn]))
        tracks.append(dict(name=g, instrument=inst, volume=0.7, pan=0.0,
                           placements=[dict(clip=f"c{gi}", start=0, repeat=1)], automation=[]))
    return dict(format="dawapp-playground/timeline", version=1, title=title, bpm=bpm,
                ppq=PPQ, sampleRate=44100, clips=clips, tracks=tracks)

def score_json(title, bpm, fifths, notes, report, quantize=None):
    """Split groups into monophonic lanes (greedy), sequentialise
    with rests, express durations as whole-note fractions."""
    if quantize:
        disp = []
        for n in notes:
            qs = rhu(n["start"] / quantize) * quantize
            qd = max(quantize, rhu(n["dur"] / quantize) * quantize)
            disp.append(abs(qs - n["start"]))
            n["start"] = qs; n["dur"] = qd
        report["quantize_grid"] = quantize
        report["quantize_displaced_notes"] = sum(1 for d in disp if d > 0)
        report["quantize_max_displacement"] = max(disp) if disp else 0
    groups = []
    for n in notes:
        if n["group"] not in groups:
            groups.append(n["group"])
    voices = []; performance = []; index = 0; trunc = 0
    for g in groups:
        gn = sorted([n for n in notes if n["group"] == g], key=lambda n: (n["start"], n["pitch"]))
        lanes = []  # list of (end_tick, [notes])
        for n in gn:
            placed = False
            for lane in lanes:
                if lane[0] <= n["start"]:
                    lane[1].append(n); lane[0] = n["start"] + n["dur"]; placed = True; break
            if not placed:
                lanes.append([n["start"] + n["dur"], [n]])
        report["lanes_" + g] = len(lanes)
        for li, (_, lane_notes) in enumerate(lanes):
            seq = []; cursor = 0
            med = sorted(n["pitch"] for n in lane_notes)[len(lane_notes) // 2]
            for n in lane_notes:
                if n["start"] > cursor:
                    rest = n["start"] - cursor
                    f = Fraction(rest, PPQ * 4)
                    seq.append(dict(rest=True, duration=f"{f.numerator}/{f.denominator}"))
                    index += 1
                    cursor = n["start"]
                dur = n["dur"]
                if n["start"] < cursor:  # overlap after snapping: truncate
                    dur = n["dur"] - (cursor - n["start"])
                    trunc += 1
                    if dur <= 0:
                        continue
                f = Fraction(dur, PPQ * 4)
                name = n["spell"] if n.get("spell") else spell(n["pitch"], fifths)
                seq.append(dict(pitch=name, duration=f"{f.numerator}/{f.denominator}"))
                if n["vel"] != (96 if len(voices) == 0 else 72):
                    performance.append(dict(index=index, tickOffset=0, velocity=n["vel"]))
                index += 1
                cursor = max(cursor, n["start"]) + dur if n["start"] >= cursor else cursor + dur
            voices.append(dict(name=f"{g}-{li}", instrument="triangle" if li == 0 and g == groups[0] else "sine",
                               notes=seq))
    report["truncated_overlaps"] = trunc
    return dict(format="dawapp-playground/score", title=title, bpm=bpm, fifths=fifths,
                voices=voices, performance=performance)

def write(path, obj):
    with open(path, "w") as f:
        json.dump(obj, f, indent=1, ensure_ascii=False)
    print("wrote", path)

def report_md(path, title, lines):
    with open(path, "w") as f:
        f.write(f"# import report: {title}\n\n")
        for k, v in lines.items():
            f.write(f"- {k}: {v}\n")
    print("wrote", path)

# ---------------- piece drivers ----------------

def from_midi(name, src, title, timeline_out, score_out, report_path,
              trim_end=None, quantize_score=None):
    fmt, ppq, tracks = parse_midi(src)
    tempos, sigs, fifths = midi_meta(tracks)
    raw = midi_notes(tracks)
    report = dict(source=src, source_format=fmt, source_ppq=ppq,
                  source_notes=len(raw), tempo_events=len(tempos),
                  tempo_first=tempos[0][1] if tempos else None,
                  timesig_events=sigs[:12], fifths=fifths)
    if trim_end is not None:
        kept = [n for n in raw if n["start"] < trim_end]
        report["trim_end_source_ticks"] = trim_end
        report["trimmed_out"] = len(raw) - len(kept)
        raw = kept
    notes = rescale(raw, ppq, report)
    report["kept_notes"] = len(notes)
    bpm = tempos[0][1] if tempos else 120.0
    write(timeline_out, timeline_json(title + " (timeline)", bpm, notes))
    snotes = [dict(n) for n in notes]
    write(score_out, score_json(title + " (score)", bpm, fifths, snotes, report, quantize=quantize_score))
    report_md(report_path, title, report)

def from_sakura_piano(src, title, timeline_out, score_out, report_path):
    r = ET.parse(src).getroot()
    part = r.find("part")
    divisions = 8; fifths = -1; bpm = None; tempo_events = []
    notes = []; dropped_grace = 0
    for meas in part.findall("measure"):
        for snd in meas.iter("sound"):
            if snd.get("tempo"):
                tempo_events.append(float(snd.get("tempo")))
                if bpm is None:
                    bpm = float(snd.get("tempo"))
    # second pass in document order with per-voice cursors
    cursors = {}  # (staff, voice) -> tick
    last_start = {}
    for meas in part.findall("measure"):
        for el in meas:
            if el.tag == "attributes":
                d = el.findtext("divisions")
                if d: divisions = int(d)
                k = el.find("key/fifths")
                if k is not None: fifths = int(k.text)
            elif el.tag == "backup":
                dur = int(el.findtext("duration"))
                # backup applies to the current voice context: apply to all voices of current staff is wrong;
                # Finale output: backup rewinds the single global cursor. We track a global cursor instead below.
                pass
            elif el.tag == "forward":
                pass
        # handled in the global-cursor pass below
    # Global-cursor pass (MusicXML semantics): one cursor per part,
    # backup/forward move it, chord notes share the previous start.
    cursor = 0; prev_start = 0
    for meas in part.findall("measure"):
        for el in meas:
            if el.tag == "note":
                if el.find("grace") is not None:
                    dropped_grace += 1
                    continue
                dur_el = el.findtext("duration")
                if dur_el is None:
                    dropped_grace += 1
                    continue
                dur = int(dur_el) * PPQ // (divisions * 4) * 4 // 4  # units of 1/divisions quarter -> ticks: dur * (480/divisions)
                dur = int(dur_el) * (PPQ // divisions)
                is_chord = el.find("chord") is not None
                start = prev_start if is_chord else cursor
                if el.find("rest") is None:
                    step = el.findtext("pitch/step")
                    alter = int(el.findtext("pitch/alter") or 0)
                    octave = int(el.findtext("pitch/octave"))
                    base = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}[step]
                    pitch = (octave + 1) * 12 + base + alter
                    acc = {1: "#", -1: "b", 2: "##", -2: "bb", 0: ""}[alter]
                    staff = el.findtext("staff") or "1"
                    voice = el.findtext("voice") or "1"
                    notes.append(dict(start=start, dur=dur, pitch=pitch, vel=96,
                                      group=f"staff{staff}-voice{voice}",
                                      spell=f"{step}{acc}{octave}"))
                if not is_chord:
                    prev_start = start
                    cursor = start + dur
            elif el.tag == "backup":
                cursor -= int(el.findtext("duration")) * (PPQ // divisions)
            elif el.tag == "forward":
                cursor += int(el.findtext("duration")) * (PPQ // divisions)
    report = dict(source=src, source_notes_with_grace=len(notes) + dropped_grace,
                  dropped_grace_notes=dropped_grace, kept_notes=len(notes), tempo_events=tempo_events,
                  divisions=divisions, fifths=fifths, bpm=bpm)
    write(timeline_out, timeline_json(title + " (timeline)", bpm, notes))
    snotes = [dict(n) for n in notes]
    write(score_out, score_json(title + " (score)", bpm, fifths, snotes, report))
    report_md(report_path, title, report)

if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "midi":
        # name src title tl score report [trim_end] [quantize]
        trim = int(sys.argv[8]) if len(sys.argv) > 8 and sys.argv[8] != "-" else None
        q = int(sys.argv[9]) if len(sys.argv) > 9 and sys.argv[9] != "-" else None
        from_midi(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6], sys.argv[7], trim, q)
    elif mode == "piano":
        from_sakura_piano(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6])
