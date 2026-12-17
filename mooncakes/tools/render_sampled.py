#!/usr/bin/env python3
"""サンプル音源でテスト曲をレンダリングする。

チェロのトラックは Karoryfer x bigcat cello（CC0 1.0、
https://github.com/sfzinstruments/karoryfer-bigcat.cello ）の
弓奏サステインサンプルで鳴らす。音高ごとに最も近い
サンプルを選び、ピッチシフト（リサンプル）で合わせ、
ベロシティ層と上下弓のラウンドロビンを使う。サンプルは
先に fetch_samples.py で取得しておく。

他のトラック（パッド、ベース）は既存の合成音色に相当する
簡単な合成で控えめに鳴らす。ミックスには Schroeder
残響とソフトクリップを掛ける。

使い方:
  python3 mooncakes/tools/render_sampled.py \
"""

import math
import re
import struct
import sys
import wave
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = ROOT / ".samples" / "karoryfer-bigcat-cello"
SFZ = SAMPLES / "Programs" / "vc_arco_sus_map.sfz"
SR = 44100

NOTE_RE = re.compile(
    r"^note (\S+) track=(\S+) at=(\S+) dur=(\S+) vel=(\d+)"
)
TRACK_RE = re.compile(r"^track (\S+) instrument=(\S+) pan=(\S+)")
TEMPO_RE = re.compile(r"^tempo at=(\S+) bpm=(\S+)")
SEMITONES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def pitch_to_midi(name: str) -> int:
    m = re.match(r"^([A-G])(#|b)?(-?\d+)$", name)
    if not m:
        raise ValueError(f"bad pitch: {name}")
    letter, accidental, octave = m.groups()
    value = SEMITONES[letter] + (int(octave) + 1) * 12
    if accidental == "#":
        value += 1
    elif accidental == "b":
        value -= 1
    return value


def parse_song(path: Path):
    bpm = 120.0
    tempos = []  # (beat, bpm)
    tracks = {}  # name -> (instrument, pan)
    notes = []  # (midi, track, start_beat, dur_beat, velocity)
    for line in path.read_text().splitlines():
        if line.startswith("bpm "):
            bpm = float(line.split()[1])
        elif m := TEMPO_RE.match(line):
            tempos.append((float(Fraction(m.group(1))), float(m.group(2))))
        elif m := TRACK_RE.match(line):
            tracks[m.group(1)] = (m.group(2), float(m.group(3)))
        elif m := NOTE_RE.match(line):
            notes.append(
                (
                    pitch_to_midi(m.group(1)),
                    m.group(2),
                    float(Fraction(m.group(3))),
                    float(Fraction(m.group(4))),
                    int(m.group(5)),
                )
            )
    tempos.sort()
    return bpm, tempos, tracks, notes


def beat_to_seconds(beat: float, bpm: float, tempos) -> float:
    seconds = 0.0
    current_beat = 0.0
    current_bpm = bpm
    for at, next_bpm in tempos:
        if at >= beat:
            break
        seconds += (at - current_beat) * 60.0 / current_bpm
        current_beat = at
        current_bpm = next_bpm
    seconds += (beat - current_beat) * 60.0 / current_bpm
    return seconds


def parse_sfz(path: Path):
    """弓奏サステインのリージョン一覧を返す。"""
    regions = []
    current = None
    for raw in path.read_text(errors="replace").splitlines():
        line = raw.strip()
        if line == "<region>":
            if current and "sample" in current:
                regions.append(current)
            current = {}
        elif current is not None and "=" in line:
            key, value = line.split("=", 1)
            current[key.strip()] = value.strip()
    if current and "sample" in current:
        regions.append(current)
    out = []
    for r in regions:
        sample = r["sample"].replace("\\", "/")
        if "sus" not in sample:
            continue  # ハーモニクス等のノイズは使わない
        out.append(
            {
                "path": (path.parent / sample).resolve(),
                "lokey": int(r.get("lokey", 0)),
                "hikey": int(r.get("hikey", 127)),
                "lovel": int(r.get("lovel", 1)),
                "hivel": int(r.get("hivel", 127)),
                "keycenter": int(r.get("pitch_keycenter") or pitch_to_midi(Path(sample).stem.split("_")[0]) - 12),
                "seq": int(r.get("seq_position", 1)),
            }
        )
    return out


_sample_cache = {}


def load_sample(path: Path):
    if path in _sample_cache:
        return _sample_cache[path]
    with wave.open(str(path)) as w:
        frames = w.readframes(w.getnframes())
        width = w.getsampwidth()
        channels = w.getnchannels()
    if width == 3:
        values = [
            int.from_bytes(frames[i : i + 3], "little", signed=True) / 8388608.0
            for i in range(0, len(frames), 3)
        ]
    elif width == 2:
        values = [
            v / 32768.0
            for v in struct.unpack(f"<{len(frames) // 2}h", frames)
        ]
    else:
        raise ValueError(f"unsupported sample width {width}: {path}")
    if channels == 2:
        values = [
            (values[i] + values[i + 1]) * 0.5
            for i in range(0, len(values), 2)
        ]
    _sample_cache[path] = values
    return values


_note_cache = {}


def cello_note(region, midi: int, seconds: float):
    """サンプルをピッチシフトして音符の長さに切り出す。"""
    ratio = 2.0 ** ((midi - region["keycenter"]) / 12.0)
    key = (str(region["path"]), round(ratio, 4), round(seconds, 3))
    if key in _note_cache:
        return _note_cache[key]
    source = load_sample(region["path"])
    ring = seconds + 0.35
    n = int(ring * SR)
    out = [0.0] * n
    release = 0.22
    for i in range(n):
        pos = i * ratio
        idx = int(pos)
        if idx + 1 >= len(source):
            break
        frac = pos - idx
        v = source[idx] * (1.0 - frac) + source[idx + 1] * frac
        t = i / SR
        env = 1.0
        if t < 0.005:
            env = t / 0.005
        if t > seconds:
            env *= math.exp(-(t - seconds) / (release / 3.0))
        out[i] = v * env
    _note_cache[key] = out
    return out


def synth_note(instrument: str, midi: int, seconds: float):
    key = (instrument, midi, round(seconds, 3))
    if key in _note_cache:
        return _note_cache[key]
    freq = 440.0 * 2.0 ** ((midi - 69) / 12.0)
    ring = seconds + 1.0
    n = int(ring * SR)
    out = [0.0] * n
    lp = 0.0
    for i in range(n):
        t = i / SR
        if instrument == "pad":
            attack = min(1.0, t / 0.35)
            rel = 1.0
            if t > seconds:
                rel = math.exp(-(t - seconds) * 3.0)
            v = (
                math.sin(2 * math.pi * freq * t)
                + 0.6 * math.sin(2 * math.pi * freq * 1.003 * t)
                + 0.35 * math.sin(2 * math.pi * freq * 2.0 * t)
            )
            lp += 0.08 * (v - lp)
            out[i] = lp * attack * rel * 0.32
        else:  # bass / timpani-like
            env = math.exp(-t * 1.4)
            attack = min(1.0, t / 0.01)
            out[i] = (
                attack
                * env
                * (
                    0.85 * math.sin(2 * math.pi * freq * t)
                    + 0.25 * math.sin(2 * math.pi * freq * 2.0 * t)
                )
                * 0.6
            )
    _note_cache[key] = out
    return out


def reverb(samples):
    out = [0.0] * len(samples)
    for delay in (1557, 1617, 1491, 1422):
        buffer = [0.0] * delay
        idx = 0
        lp = 0.0
        for i, x in enumerate(samples):
            delayed = buffer[idx]
            lp += 0.28 * (delayed - lp)
            buffer[idx] = x + lp * 0.78
            out[i] += delayed * 0.25
            idx = (idx + 1) % delay
    for delay in (225, 556):
        buffer = [0.0] * delay
        idx = 0
        for i in range(len(out)):
            delayed = buffer[idx]
            v = out[i] + delayed * 0.5
            buffer[idx] = v
            out[i] = delayed - v * 0.5
            idx = (idx + 1) % delay
    return out


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    song_path, out_path = Path(sys.argv[1]), Path(sys.argv[2])
    if not SFZ.exists():
        print(
            "サンプルがありません。先に "
            "python3 mooncakes/tools/fetch_samples.py を実行してください",
            file=sys.stderr,
        )
        return 1
    bpm, tempos, tracks, notes = parse_song(song_path)
    regions = parse_sfz(SFZ)
    end_beat = max(start + dur for _, _, start, dur, _ in notes)
    end_seconds = beat_to_seconds(end_beat, bpm, tempos) + 2.5
    frames = int(end_seconds * SR)
    left = [0.0] * frames
    right = [0.0] * frames
    round_robin = {}
    for midi, track, start, dur, velocity in notes:
        instrument, pan = tracks[track]
        start_s = beat_to_seconds(start, bpm, tempos)
        dur_s = beat_to_seconds(start + dur, bpm, tempos) - start_s
        if instrument == "cello":
            candidates = [
                r
                for r in regions
                if r["lokey"] <= midi <= r["hikey"]
                and r["lovel"] <= velocity <= r["hivel"]
            ]
            if not candidates:
                candidates = [
                    min(regions, key=lambda r: abs(r["keycenter"] - midi))
                ]
            rr_key = (candidates[0]["keycenter"], candidates[0]["lovel"])
            turn = round_robin.get(rr_key, 0)
            round_robin[rr_key] = turn + 1
            region = candidates[turn % len(candidates)]
            samples = cello_note(region, midi, dur_s)
            gain = velocity / 127.0 * 0.9
        else:
            samples = synth_note(instrument, midi, dur_s)
            gain = velocity / 127.0
        angle = (max(-1.0, min(1.0, pan)) + 1.0) * math.pi / 4.0
        gl, gr = math.cos(angle), math.sin(angle)
        offset = int(start_s * SR)
        for i, v in enumerate(samples):
            pos = offset + i
            if 0 <= pos < frames:
                left[pos] += v * gain * gl
                right[pos] += v * gain * gr
    wet_l, wet_r = reverb(left), reverb(right)
    peak = 0.0
    mixed = []
    for i in range(frames):
        for dry, wet in ((left[i], wet_l[i]), (right[i], wet_r[i])):
            v = (dry + wet * 0.22) * 0.8
            mixed.append(v)
            peak = max(peak, abs(v))
    scale = 0.89 / peak if peak > 0 else 1.0
    pcm = b"".join(
        struct.pack("<h", int(max(-1.0, min(1.0, v * scale)) * 32767))
        for v in mixed
    )
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(out_path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)
    rms = math.sqrt(sum((v * scale) ** 2 for v in mixed) / len(mixed))
    print(
        f"{out_path}: {frames / SR:.2f}s peak={peak * scale:.3f} "
        f"rms={rms:.4f} notes={len(notes)}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
