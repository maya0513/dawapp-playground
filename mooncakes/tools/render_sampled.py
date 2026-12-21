#!/usr/bin/env python3
"""サンプル音源でテスト曲をレンダリングする。

チェロのトラックは Karoryfer x bigcat cello（CC0 1.0、
https://github.com/sfzinstruments/karoryfer-bigcat.cello ）の
録音サンプルで鳴らす。サンプルは先に fetch_samples.py で
取得しておく。

鳴らし方は、サンプル弦楽器の確立したプラクティスに沿う。

- 奏法の選択：短い音はスタッカート（短弓）の録音、長い音は
  弓奏サステインの録音を使う。全部をサステインで鳴らさない
- レガートのつなぎ：つながった音ではサステイン録音の遅い
  立ち上がりを飛ばして胴の部分から入り、前の音と短く
  クロスフェードする。チェロは単音の声部として扱う
- ダイナミクス層のクロスフェード：p/mp/mf/f の録音を
  切り替えではなく混ぜ、フレーズの強弱を作る
- 表情の曲線：強さは固定値にせず、小節の頭のアクセント、
  フレーズの山、拡大拍子の区間のクレッシェンドで形作る
- ビブラートの遅延：長い音では立ち上がりの後に遅れて
  ビブラートを入れる（音源付属の SFZ が LFO で行う方式）
- ヒューマナイズ：タイミング、強さ、音高に小さな揺らぎを
  入れる。乱数はシード固定で決定的
- リリースと残響：音の終わりは自然に減衰させ、部屋の
  響きをステレオで薄く足す
- 弓圧と音色：強弱は音量だけでなく、中高域の開き具合
  （明るさ）と連動させる。参考演奏との帯域比較では、
  素のサンプルは250Hz〜4kHzが基音に対して約10dB強く
  明るすぎたため、弱奏ほど暗く、強奏ほど開く形で整える

他のトラック（パッド、ベース）は簡単な合成で控えめに鳴らす。

使い方:
  python3 mooncakes/tools/render_sampled.py \
      input.daw \
      output.wav
"""

import math
import random
import re
import struct
import sys
import wave
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = ROOT / ".samples" / "karoryfer-bigcat-cello"
PROGRAMS = SAMPLES / "Programs"
SR = 44100

NOTE_RE = re.compile(r"^note (\S+) track=(\S+) at=(\S+) dur=(\S+) vel=(\d+)")
TRACK_RE = re.compile(r"^track (\S+) instrument=(\S+) pan=(\S+)")
TEMPO_RE = re.compile(r"^tempo at=(\S+) bpm=(\S+)")
METER_RE = re.compile(r"^meter at=(\S+) beats=(\S+) unit=(\S+)")
SEMITONES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
LAYERS = ("p", "mp", "mf", "f")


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
    meters = []  # (beat, beats, unit)
    tracks = {}  # name -> (instrument, pan)
    notes = []  # dict
    for line in path.read_text().splitlines():
        if line.startswith("bpm "):
            bpm = float(line.split()[1])
        elif m := TEMPO_RE.match(line):
            tempos.append((float(Fraction(m.group(1))), float(m.group(2))))
        elif m := METER_RE.match(line):
            meters.append(
                (
                    float(Fraction(m.group(1))),
                    float(Fraction(m.group(2))),
                    float(Fraction(m.group(3))),
                )
            )
        elif m := TRACK_RE.match(line):
            tracks[m.group(1)] = (m.group(2), float(m.group(3)))
        elif m := NOTE_RE.match(line):
            notes.append(
                {
                    "midi": pitch_to_midi(m.group(1)),
                    "track": m.group(2),
                    "start": float(Fraction(m.group(3))),
                    "dur": float(Fraction(m.group(4))),
                    "vel": int(m.group(5)),
                }
            )
    tempos.sort()
    meters.sort()
    return bpm, tempos, meters, tracks, notes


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


def parse_sfz(path: Path, kind: str):
    """指定した奏法フォルダのリージョン一覧を返す。"""
    regions = []
    current = {}
    group = {}
    in_group = False
    for raw in path.read_text(errors="replace").splitlines():
        line = raw.strip()
        if line == "<group>":
            group = {}
            in_group = True
        elif line == "<region>":
            if "sample" in current:
                regions.append(current)
            current = dict(group)
            in_group = False
        elif "=" in line and not line.startswith("//"):
            key, value = line.split("=", 1)
            target = group if in_group else current
            target[key.strip()] = value.strip()
    if "sample" in current:
        regions.append(current)
    out = []
    for r in regions:
        sample = r["sample"].replace("\\", "/")
        if f"/{kind}/" not in sample:
            continue
        name = Path(sample).stem
        layer = next((x for x in LAYERS if f"_{x}_" in name or name.endswith(f"_{x}")), None)
        # この音源の SFZ のキー割り当ては、サンプルの実音より
        # 1オクターブ低い。例えば C2_mf_1.wav の基本周波数は
        # 約131Hz（科学的表記で C3、MIDI 48）だが、SFZ の
        # pitch_keycenter は36である。ファイル名のオクターブ
        # 表記（中央のCをC3とする方式）をそのまま MIDI 番号に
        # 換算したためと思われる。FFTで実音を確認した上で、
        # lokey/hikey/keycenter を全て12上げて使う。これを
        # しないと書かれた音より1オクターブ高く鳴る。
        out.append(
            {
                "path": (path.parent / sample).resolve(),
                "lokey": int(r.get("lokey", 0)) + 12,
                "hikey": int(r.get("hikey", 127)) + 12,
                "keycenter": int(r.get("pitch_keycenter", 60)) + 12,
                "seq": int(r.get("seq_position", 1)),
                "layer": layer,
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
        values = [v / 32768.0 for v in struct.unpack(f"<{len(frames) // 2}h", frames)]
    else:
        raise ValueError(f"unsupported sample width {width}: {path}")
    if channels == 2:
        values = [(values[i] + values[i + 1]) * 0.5 for i in range(0, len(values), 2)]
    # 層ごとの音量差をならすための基準RMS（胴の部分で測る）
    body = values[int(0.35 * SR) : int(1.35 * SR)] or values
    rms = math.sqrt(sum(v * v for v in body) / len(body)) or 1.0
    peak = max(abs(v) for v in values) or 1.0
    entry = (values, rms, peak)
    _sample_cache[path] = entry
    return entry


def cubic(source, pos: float) -> float:
    idx = int(pos)
    if idx < 1 or idx + 2 >= len(source):
        if 0 <= idx < len(source):
            return source[idx]
        return 0.0
    frac = pos - idx
    a, b, c, d = source[idx - 1], source[idx], source[idx + 1], source[idx + 2]
    return b + 0.5 * frac * (c - a + frac * (2.0 * a - 5.0 * b + 4.0 * c - d + frac * (3.0 * (b - c) + d - a)))


_segment_cache = {}


def biquad(samples, kind, freq, gain_db, q=0.9):
    """RBJ 形式のピーキング／シェルフを掛ける。"""
    if abs(gain_db) < 0.05:
        return samples
    a_amp = 10.0 ** (gain_db / 40.0)
    w = 2.0 * math.pi * freq / SR
    alpha = math.sin(w) / (2.0 * q)
    cw = math.cos(w)
    if kind == "peak":
        b0, b1, b2 = 1 + alpha * a_amp, -2 * cw, 1 - alpha * a_amp
        a0, a1, a2 = 1 + alpha / a_amp, -2 * cw, 1 - alpha / a_amp
    else:  # high shelf
        sq = 2.0 * math.sqrt(a_amp) * alpha
        b0 = a_amp * ((a_amp + 1) + (a_amp - 1) * cw + sq)
        b1 = -2 * a_amp * ((a_amp - 1) + (a_amp + 1) * cw)
        b2 = a_amp * ((a_amp + 1) + (a_amp - 1) * cw - sq)
        a0 = (a_amp + 1) - (a_amp - 1) * cw + sq
        a1 = 2 * ((a_amp - 1) - (a_amp + 1) * cw)
        a2 = (a_amp + 1) - (a_amp - 1) * cw - sq
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    out = []
    x1 = x2 = y1 = y2 = 0.0
    for x in samples:
        y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        out.append(y)
        x2, x1, y2, y1 = x1, x, y1, y
    return out


def bow_tone(samples, dyn):
    """弓圧に相当する明るさの変化。

    参考演奏（チェロ単独の録音）との帯域比較で、素の
    サンプルは基音（100〜250Hz）に対して250Hz〜4kHzが
    約10dB強かった。胴の響きを残して中高域を抑え、
    強く弾くほど少しだけ開くようにする。
    """
    open_amount = 0.55 + 0.45 * dyn  # 弱奏で暗く、強奏で開く
    out = biquad(samples, "peak", 420.0, -5.5 * open_amount, 0.8)
    out = biquad(out, "peak", 950.0, -7.5 * open_amount, 0.9)
    out = biquad(out, "peak", 2600.0, -6.5 * open_amount, 1.0)
    out = biquad(out, "shelf", 5200.0, -4.0 * open_amount, 0.7)
    return out


def cello_segment(layers, midi: int, seconds: float, legato: bool, dyn0: float, dyn1: float, rr: int, interval: int = 0, repeated: bool = False, accent: float = 0.0):
    """1音分の波形を作る。

    layers は強弱層ごとのリージョン候補リスト（p/mp/mf/f）。
    dyn0/dyn1 は音の頭と終わりの強さ（0..1）で、層の
    クロスフェードと表情の曲線を決める。
    """
    articulation = "staccato" if seconds <= 0.42 else "sus"
    # 強さは粗く量子化して、繰り返し音の波形を使い回す
    dyn0 = round(dyn0 / 0.03) * 0.03
    dyn1 = round(dyn1 / 0.03) * 0.03
    key = (articulation, midi, round(seconds, 3), legato, round(dyn0, 2), round(dyn1, 2), rr, interval, repeated, round(accent, 2))
    if key in _segment_cache:
        return _segment_cache[key]

    tail = 0.09 if legato else (0.14 if articulation == "staccato" else 0.30)
    if repeated:
        tail = min(tail, 0.07)  # 弓の返しでは前の音を早く収める
    n = int((seconds + tail) * SR)
    # レガートの飛ばし量とつなぎ時間は音程差で変える。
    # 大きく跳ぶほど左手の移動に時間がかかり、つなぎは長く、
    # サンプルの胴の部分から入る量も増やす
    leap = min(abs(interval), 12) / 12.0
    offset = (0.30 + 0.18 * leap) if (articulation == "sus" and legato) else (0.06 if articulation == "sus" else 0.025)
    attack = (0.032 + 0.038 * leap) if legato else (0.010 if articulation == "staccato" else 0.075)

    def layer_pos(dyn: float) -> float:
        return max(0.0, min(0.999, dyn)) * 3.0

    lo_needed = int(layer_pos(min(dyn0, dyn1)))
    hi_needed = int(layer_pos(max(dyn0, dyn1))) + 1
    # 必要な層だけをリサンプルする（線形補間）
    waves = {}
    for layer_index in range(lo_needed, min(hi_needed, 3) + 1):
        candidates = layers[layer_index]
        if not candidates:
            continue
        region = candidates[rr % len(candidates)]
        source, rms, peak = load_sample(region["path"])
        ratio = 2.0 ** ((midi - region["keycenter"]) / 12.0)
        scale = 0.055 / rms if articulation == "sus" else 0.30 / peak
        start = offset * SR
        last = len(source) - 2
        idxs = [min(last, int(start + i * ratio)) for i in range(n)]
        wave = [
            (source[j] + (source[j + 1] - source[j]) * ((start + i * ratio) % 1.0)) * scale
            if start + i * ratio < last else 0.0
            for i, j in enumerate(idxs)
        ]
        waves[layer_index] = wave

    # ビブラート：長い音だけ、遅れて入る。音源付属SFZの
    # LFO（遅延とフェード付き）と同じ考え方で、波形を
    # 時間軸方向に小さく揺らして掛ける
    if articulation == "sus" and seconds > 0.7 and waves:
        depth = 0.0075  # 約13セント
        rate = 5.3
        delay = 0.35
        fade = 0.45
        phase0 = (midi % 7) * 0.9
        # 位相のずれを積分して読み出し位置を作る
        shift = []
        acc = 0.0
        for i in range(n):
            t = i / SR
            if t > delay:
                acc += depth * min(1.0, (t - delay) / fade) * math.sin(
                    2.0 * math.pi * rate * (t - delay) + phase0
                )
            shift.append(acc)
        for li, wave in list(waves.items()):
            last = len(wave) - 2
            waves[li] = [
                wave[min(last, max(0, int(i + shift[i])))] * (1.0 - abs(shift[i]) % 1.0)
                + wave[min(last, max(0, int(i + shift[i])) + 1)] * (abs(shift[i]) % 1.0)
                for i in range(n)
            ]

    # 層のクロスフェード：強さの曲線 dyn0→dyn1 に沿って
    # 音の中で混ぜ方を変える。長い音の膨らみは、音量だけで
    # なく録音された強弱層そのものの移り変わりになる
    dyn_mid = (dyn0 + dyn1) / 2.0
    mixed_wave = [0.0] * n
    for i in range(n):
        t = i / SR
        swell = math.sin(math.pi * min(1.0, t / max(seconds, 0.001))) if seconds > 0.7 else 0.0
        dyn = dyn0 + (dyn1 - dyn0) * min(1.0, t / max(seconds, 0.001)) + 0.10 * swell
        pos = layer_pos(max(0.0, min(0.999, dyn)))
        lo = int(pos)
        frac = pos - lo
        total = 0.0
        weight = 0.0
        for li, wgt in ((lo, math.cos(frac * math.pi / 2.0)), (lo + 1, math.sin(frac * math.pi / 2.0))):
            wave = waves.get(li)
            if wave is not None:
                total += wgt * wave[i]
                weight += wgt
        mixed_wave[i] = total / weight if weight > 0 else 0.0
    mixed_wave = bow_tone(mixed_wave, dyn_mid)
    gain = 0.14 + 0.86 * dyn_mid**1.65
    # 包絡：立ち上がり、短弓の収まり、リリース
    env = []
    for i in range(n):
        t = i / SR
        e = 1.0
        if t < attack:
            e = 0.5 - 0.5 * math.cos(t / attack * math.pi)
        if t > seconds:
            e *= math.exp(-(t - seconds) / (tail / 2.6))
        elif articulation == "staccato" and t > seconds * 0.72:
            e *= 1.0 - 0.45 * (t - seconds * 0.72) / max(seconds * 0.28, 0.001)
        if seconds > 0.7 and t <= seconds:
            # 長い音の膨らみ：頭で少し抑え、中で開き、終わりで収まる
            e *= 0.88 + 0.24 * math.sin(math.pi * min(1.0, t / seconds)) ** 1.5
        if not legato and t < 0.055:
            # 弓の噛みつき：音の頭だけ短く強くする。
            # アクセントと繰り返し音の弓の返しではさらに強く
            bite = 0.38 + 0.75 * accent + (0.28 if repeated else 0.0)
            e *= 1.0 + bite * math.exp(-t / 0.016)
        env.append(e * gain)
    out = [v * e for v, e in zip(mixed_wave, env)]
    _segment_cache[key] = out
    return out


def synth_note(instrument: str, midi: int, seconds: float):
    key = (instrument, midi, round(seconds, 3))
    if key in _segment_cache:
        return _segment_cache[key]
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
                * (0.85 * math.sin(2 * math.pi * freq * t) + 0.25 * math.sin(2 * math.pi * freq * 2.0 * t))
                * 0.6
            )
    _segment_cache[key] = out
    return out


def reverb(samples, seed_delays):
    """ステレオで響きがずれる Schroeder 残響。

    響きは低域が中心なので、ウェット経路は1/4に間引いて
    計算し、線形補間で戻す。
    """
    factor = 4
    decimated = [
        (samples[i] + samples[i + 1] + samples[i + 2] + samples[i + 3]) * 0.25
        for i in range(0, len(samples) - factor + 1, factor)
    ]
    out = [0.0] * len(decimated)
    for delay in seed_delays:
        delay = max(1, delay // factor)
        buffer = [0.0] * delay
        idx = 0
        lp = 0.0
        for i, x in enumerate(decimated):
            delayed = buffer[idx]
            lp += 0.18 * (delayed - lp)
            buffer[idx] = x + lp * 0.68
            out[i] += delayed * 0.25
            idx = (idx + 1) % delay
    for delay in (56, 139):
        buffer = [0.0] * delay
        idx = 0
        for i in range(len(out)):
            delayed = buffer[idx]
            v = out[i] + delayed * 0.5
            buffer[idx] = v
            out[i] = delayed - v * 0.5
            idx = (idx + 1) % delay
    wet = [0.0] * len(samples)
    last = len(out) - 2
    for i in range(len(samples)):
        pos = i / factor
        idx = min(last, int(pos))
        frac = pos - idx
        wet[i] = out[idx] * (1.0 - frac) + out[idx + 1] * frac
    return wet


def shape_dynamics(cello, meters):
    """フレーズと小節に沿った強さ（0..1）を各音に付ける。"""
    bar_starts = {round(at, 6) for at, _, _ in meters}
    # フレーズは休符（間隔）で分ける
    phrases = []
    current = []
    for note in cello:
        if current and note["start"] - (current[-1]["start"] + current[-1]["dur"]) > 0.25:
            phrases.append(current)
            current = []
        current.append(note)
    if current:
        phrases.append(current)
    for phrase in phrases:
        total = max(n["start"] + n["dur"] for n in phrase) - phrase[0]["start"]
        for note in phrase:
            base = 0.30 + 0.55 * (note["vel"] / 127.0)
            # フレーズの山：中ほどで少し強く、終わりで少し弱く
            pos = (note["start"] - phrase[0]["start"]) / max(total, 0.001)
            arc = 0.11 * math.sin(pos * math.pi) - 0.08 * max(0.0, pos - 0.85) / 0.15
            # 小節の頭はアクセント、それ以外は少し控える
            accent = 0.09 if round(note["start"], 6) in bar_starts else -0.02
            note["accent"] = 1.0 if round(note["start"], 6) in bar_starts else 0.0
            # 同じ音の繰り返しは、繰り返すほど少しずつ強く
            dyn = max(0.08, min(0.97, base + arc + accent))
            note["dyn0"] = dyn
            # 長い音は音の中で膨らんでから収まる
            if note["dur"] >= 1.0:
                note["dyn1"] = max(0.08, min(0.97, dyn - 0.10))
                note["dyn0"] = max(0.08, dyn - 0.06)
            else:
                note["dyn1"] = dyn
    # 拡大拍子の区間は、区間を通してクレッシェンドする
    for note in cello:
        if 8 <= note["start"] < 148:
            note["dyn0"] = min(0.97, note["dyn0"] + 0.16 * (note["start"] - 8) / 140.0)
            note["dyn1"] = min(0.97, note["dyn1"] + 0.16 * (note["start"] - 8) / 140.0)
        if 148 <= note["start"] < 237.5:
            # 長い音と旋律部分は、参考演奏では拡大拍子より
            # わずかに弱い程度で、大きく沈まない
            note["dyn0"] = min(0.97, note["dyn0"] + 0.10)
            note["dyn1"] = min(0.97, note["dyn1"] + 0.10)
        if note["start"] >= 310:
            note["dyn0"] = min(0.97, note["dyn0"] + 0.14)
            note["dyn1"] = min(0.97, note["dyn1"] + 0.14)
        if 237.5 <= note["start"] < 310:
            note["dyn0"] = min(0.97, note["dyn0"] + 0.20 * (note["start"] - 237.5) / 72.5)
            note["dyn1"] = min(0.97, note["dyn1"] + 0.20 * (note["start"] - 237.5) / 72.5)


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    song_path, out_path = Path(sys.argv[1]), Path(sys.argv[2])
    sus_sfz = PROGRAMS / "vc_arco_sus_map.sfz"
    stacc_sfz = PROGRAMS / "vc_arco_staccato_map.sfz"
    if not sus_sfz.exists():
        print(
            "サンプルがありません。先に python3 mooncakes/tools/fetch_samples.py を実行してください",
            file=sys.stderr,
        )
        return 1
    bpm, tempos, meters, tracks, notes = parse_song(song_path)
    sus_regions = parse_sfz(sus_sfz, "sus")
    stacc_regions = parse_sfz(stacc_sfz, "staccato")

    def layers_for(regions, midi):
        layers = []
        for layer in LAYERS:
            candidates = [
                r
                for r in regions
                if r["layer"] == layer and r["lokey"] <= midi <= r["hikey"]
            ]
            if not candidates:
                pool = [r for r in regions if r["layer"] == layer]
                if pool:
                    nearest = min(pool, key=lambda r: abs(r["keycenter"] - midi))
                    candidates = [r for r in pool if r["keycenter"] == nearest["keycenter"]]
            candidates.sort(key=lambda r: r["seq"])
            layers.append(candidates)
        return layers

    cello = sorted(
        (n for n in notes if tracks[n["track"]][0] == "cello"),
        key=lambda n: n["start"],
    )
    shape_dynamics(cello, meters)
    # レガート判定：前のチェロ音とつながっているか
    for prev, note in zip(cello, cello[1:]):
        gap = note["start"] - (prev["start"] + prev["dur"])
        note["interval"] = note["midi"] - prev["midi"]
        note["repeated"] = gap <= 0.01 and note["midi"] == prev["midi"]
        # 同じ音の繰り返しはレガートではなく弓の返し
        note["legato"] = gap <= 0.01 and not note["repeated"]
    if cello:
        cello[0]["legato"] = False

    end_beat = max(n["start"] + n["dur"] for n in notes)
    end_seconds = beat_to_seconds(end_beat, bpm, tempos) + 2.5
    frames = int(end_seconds * SR)
    left = [0.0] * frames
    right = [0.0] * frames
    rng = random.Random(20261217)
    round_robin = {}
    for note in notes:
        instrument, pan = tracks[note["track"]]
        start_s = beat_to_seconds(note["start"], bpm, tempos)
        dur_s = beat_to_seconds(note["start"] + note["dur"], bpm, tempos) - start_s
        if instrument == "cello":
            regions = stacc_regions if dur_s <= 0.42 else sus_regions
            layers = layers_for(regions, note["midi"])
            rr_key = (note["midi"], "stacc" if dur_s <= 0.42 else "sus")
            turn = round_robin.get(rr_key, 0)
            round_robin[rr_key] = turn + 1
            legato = note.get("legato", False) and dur_s > 0.42
            samples = cello_segment(
                layers,
                note["midi"],
                dur_s,
                legato,
                note["dyn0"],
                note["dyn1"],
                turn,
                note.get("interval", 0),
                note.get("repeated", False),
                note.get("accent", 0.0),
            )
            # ヒューマナイズ：小さなタイミングと強さの揺らぎ
            jitter = rng.uniform(-0.006, 0.006) * min(1.0, dur_s / 0.17)
            if legato:
                jitter *= 0.4
            start_s += jitter
            gain = rng.uniform(0.96, 1.04)
            if legato:
                start_s -= 0.016 + 0.020 * min(abs(note.get("interval", 0)), 12) / 12.0  # 前の音とのクロスフェード分
        else:
            samples = synth_note(instrument, note["midi"], dur_s)
            gain = note["vel"] / 127.0 * 0.6
        angle = (max(-1.0, min(1.0, pan)) + 1.0) * math.pi / 4.0
        gl, gr = math.cos(angle), math.sin(angle)
        offset = int(start_s * SR)
        # モノラル録音にわずかな左右のずれで幅を作る
        haas = 6 if instrument == "cello" else 0
        for buffer, g, shift in ((left, gain * gl, 0), (right, gain * gr, haas)):
            begin = offset + shift
            end = min(frames, begin + len(samples))
            if begin < 0:
                samples_part = samples[-begin : -begin + (end - 0)]
                begin = 0
            else:
                samples_part = samples[: end - begin]
            if end > begin:
                buffer[begin:end] = [
                    a + b * g for a, b in zip(buffer[begin:end], samples_part)
                ]
    wet_l = reverb(left, (1557, 1617, 1491, 1422))
    wet_r = reverb(right, (1619, 1553, 1487, 1447))
    # 初期反射：壁からの短い跳ね返りを左右でずらして足す。
    # 残響を増やさずに部屋の広さだけを作る
    for buffer, taps in ((left, ((1015, 0.10), (1807, 0.07), (2957, 0.045))),
                         (right, ((1323, 0.09), (2207, 0.06), (3407, 0.04)))):
        source = buffer[:]
        lp = 0.0
        smoothed = []
        for v in source:
            lp += 0.35 * (v - lp)
            smoothed.append(lp)
        for delay, amount in taps:
            for i in range(delay, frames):
                buffer[i] += smoothed[i - delay] * amount
    mixed = [0.0] * (frames * 2)
    # 歪みは倍音を足して明るくするので使わない。ピークは
    # 最後の正規化だけで収める
    def limit(v):
        # 大きなピークだけを丸める。全体に歪みを掛けると
        # 倍音が増えて明るくなりすぎる
        if abs(v) <= 0.82:
            return v
        return math.copysign(0.82 + 0.18 * math.tanh((abs(v) - 0.82) / 0.18), v)

    mixed[0::2] = [limit(d + w * 0.11) for d, w in zip(left, wet_l)]
    mixed[1::2] = [limit(d + w * 0.11) for d, w in zip(right, wet_r)]
    peak = max(max(mixed), -min(mixed)) if mixed else 0.0
    scale = 0.89 / peak if peak > 0 else 1.0
    pcm = b"".join(
        struct.pack("<h", int(max(-1.0, min(1.0, v * scale)) * 32767)) for v in mixed
    )
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(out_path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm)
    rms = math.sqrt(sum((v * scale) ** 2 for v in mixed) / len(mixed))
    print(f"{out_path}: {frames / SR:.2f}s peak={peak * scale:.3f} rms={rms:.4f} notes={len(notes)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
