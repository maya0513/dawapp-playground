#!/usr/bin/env python3
"""MusicXML と MuseScore の実機確認。

1. OpenScore（CC0）の実在楽譜2曲を取得する
   （fetch_scores.py。Schubert の歌曲と Beethoven の
   弦楽四重奏）。
2. Schubert は MuseScore が書き出した MusicXML を、
   Beethoven は圧縮 MusicXML（.mxl）を直接読み込み、
   マークアップを経て書き出し直し、再度読み込んで
   音符の多重集合が一致するかを見る。損失レポートの
   dropped もそのまま表示する。
3. 書き出した MusicXML を MuseScore で PDF と MIDI に
   変換できること、元の MusicXML を MuseScore で MIDI
   にしたものと音符数が一致するかを見る。MuseScore が
   書く format 1 の MIDI は import-midi で読み込み、
   音符数が直接数えた note-on の数と一致するかも見る。
4. テスト曲「さくら」の書き出しも MuseScore で変換する。

MuseScore は apt パッケージ展開（fetch_musescore.py）、
作業ファイルは .scores/verify/ 以下（未コミット）。
"""

import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fetch_musescore
import fetch_scores

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".scores" / "verify"
DAW_CLI = (
    ROOT / "_build" / "native" / "debug" / "build"
    / "mooncakes" / "cmd" / "daw_cli" / "daw_cli.exe"
)


def run(args: list[str], env: dict | None = None) -> str:
    result = subprocess.run(
        args, cwd=ROOT, env=env, check=True,
        capture_output=True, text=True,
    )
    return result.stdout + result.stderr


def musescore_env() -> dict:
    env = dict(os.environ)
    env["LD_LIBRARY_PATH"] = str(
        fetch_musescore.DEST / "usr" / "lib" / "x86_64-linux-gnu"
    )
    env["QT_QPA_PLATFORM"] = "offscreen"
    home = fetch_musescore.DEST / "home"
    home.mkdir(parents=True, exist_ok=True)
    env["HOME"] = str(home)
    return env


def notes_of_daw(path: Path) -> Counter:
    notes = Counter()
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.startswith("note "):
            continue
        tokens = re.findall(r'"(?:[^"\\]|\\.)*"|\S+', line)
        spelled = tokens[1].strip('"')
        attrs = {}
        for token in tokens[2:]:
            if "=" in token:
                key, value = token.split("=", 1)
                attrs[key] = value.strip('"')
        notes[(
            attrs.get("track", ""), spelled, attrs.get("at", ""),
            attrs.get("dur", ""), attrs.get("lyric", ""),
        )] += 1
    return notes


def entities_of_daw(path: Path) -> Counter:
    kinds = Counter()
    for line in path.read_text(encoding="utf-8").splitlines():
        match = re.search(r"\bkind=(\S+)", line)
        if line.startswith("entity ") and match:
            kinds[match.group(1)] += 1
        elif line.startswith("track "):
            kinds["track"] += 1
    return kinds


def dropped_of(report: str) -> str:
    for line in report.splitlines():
        if line.startswith("dropped:"):
            return line[len("dropped:"):].strip() or "(なし)"
    return "(レポートなし)"


def midi_note_count(path: Path) -> int:
    # Count note-ons directly, as an independent check
    # on the format 1 SMF importer.
    data = path.read_bytes()
    assert data[:4] == b"MThd"
    pos = 14
    count = 0
    while pos + 8 <= len(data):
        assert data[pos:pos + 4] == b"MTrk", data[pos:pos + 4]
        length = int.from_bytes(data[pos + 4:pos + 8], "big")
        track = data[pos + 8:pos + 8 + length]
        pos += 8 + length
        i = 0
        status = 0
        while i < len(track):
            while track[i] & 0x80:  # delta time VLQ
                i += 1
            i += 1
            if track[i] & 0x80:
                status = track[i]
                i += 1
            if status == 0xFF:  # meta
                i += 1
                size = 0
                while True:
                    size = (size << 7) | (track[i] & 0x7F)
                    i += 1
                    if not track[i - 1] & 0x80:
                        break
                i += size
            elif status in (0xF0, 0xF7):  # sysex
                size = 0
                while True:
                    size = (size << 7) | (track[i] & 0x7F)
                    i += 1
                    if not track[i - 1] & 0x80:
                        break
                i += size
            else:
                kind = status & 0xF0
                if kind == 0x90 and track[i + 1] > 0:
                    count += 1
                i += 1 if kind in (0xC0, 0xD0) else 2
    return count


def verify_score(name: str, musicxml: Path, env: dict) -> bool:
    print(f"== {name}: {musicxml} ({musicxml.stat().st_size} bytes)")
    daw = WORK / f"{name}.daw"
    report = run([str(DAW_CLI), "import-musicxml", str(musicxml), str(daw)])
    print(f"  import dropped: {dropped_of(report)}")
    notes = notes_of_daw(daw)
    print(f"  notes: {sum(notes.values())}, entities: "
          f"{dict(sorted(entities_of_daw(daw).items()))}")
    roundtrip = WORK / f"{name}-roundtrip.musicxml"
    report = run(
        [str(DAW_CLI), "export-musicxml", str(daw), str(roundtrip)]
    )
    print(f"  export dropped: {dropped_of(report)}")
    daw2 = WORK / f"{name}-roundtrip.daw"
    run([str(DAW_CLI), "import-musicxml", str(roundtrip), str(daw2)])
    notes2 = notes_of_daw(daw2)
    same = notes == notes2
    print(f"  roundtrip notes: {sum(notes2.values())}, identical: {same}")
    if not same:
        print(f"    only in original: {list((notes - notes2).items())[:5]}")
        print(f"    only in roundtrip: {list((notes2 - notes).items())[:5]}")
    ok = same
    for suffix in ("pdf", "mid"):
        converted = WORK / f"{name}-roundtrip.{suffix}"
        run(
            [str(fetch_musescore.BINARY), "-o", str(converted),
             str(roundtrip)],
            env=env,
        )
        size = converted.stat().st_size
        print(f"  MuseScore roundtrip -> {suffix}: {size} bytes")
        ok = ok and size > 0
    original_midi = WORK / f"{name}-original.mid"
    run(
        [str(fetch_musescore.BINARY), "-o", str(original_midi),
         str(musicxml)],
        env=env,
    )
    original_count = midi_note_count(original_midi)
    roundtrip_count = midi_note_count(WORK / f"{name}-roundtrip.mid")
    print(f"  MuseScore MIDI notes: original {original_count}, "
          f"roundtrip {roundtrip_count}")
    for label, midi, count in (
        ("original", original_midi, original_count),
        ("roundtrip", WORK / f"{name}-roundtrip.mid", roundtrip_count),
    ):
        imported = WORK / f"{name}-{label}-from-midi.daw"
        report = run([str(DAW_CLI), "import-midi", str(midi), str(imported)])
        imported_count = sum(notes_of_daw(imported).values())
        print(f"  import-midi {label}: {imported_count} notes, "
              f"dropped: {dropped_of(report)}")
        ok = ok and imported_count == count
    # Written notes above must match exactly. Playback
    # counts can differ a little because MuseScore
    # realizes ornaments (trills, mordents) in MIDI and
    # the realization depends on notation details we do
    # not carry (placement, accidental marks). Require
    # the counts to agree within 2 percent instead.
    return ok and abs(original_count - roundtrip_count) * 50 <= original_count


def main() -> int:
    WORK.mkdir(parents=True, exist_ok=True)
    fetch_musescore.fetch()
    env = musescore_env()
    version = run([str(fetch_musescore.BINARY), "--version"], env=env).strip()
    print(f"MuseScore: {version}")
    run(["moon", "build", "mooncakes/cmd/daw_cli", "--target", "native"])
    mscx, mxl = fetch_scores.fetch()
    # MuseScore が書き出した MusicXML（Schubert）。
    schubert_xml = WORK / "das-wandern.musicxml"
    run(
        [str(fetch_musescore.BINARY), "-o", str(schubert_xml), str(mscx)],
        env=env,
    )
    # 圧縮 MusicXML（.mxl）を直接読み込む（Beethoven）。
    ok = verify_score("das-wandern", schubert_xml, env)
    ok = verify_score("beethoven-op18-1", mxl, env) and ok
    # テスト曲の書き出しを MuseScore で開く。
    sakura_xml = WORK / "sakura.musicxml"
    run([
        str(DAW_CLI), "export-musicxml",
        "songs/sakura/sakura.daw", str(sakura_xml),
    ])
    for suffix in ("pdf", "mid"):
        converted = WORK / f"sakura.{suffix}"
        run([
            str(fetch_musescore.BINARY), "-o", str(converted),
            str(sakura_xml),
        ], env=env)
        print(f"sakura MuseScore -> {suffix}: "
              f"{converted.stat().st_size} bytes")
        ok = ok and converted.stat().st_size > 0
    # MuseScore が書く .mxl を直接読み込み、MusicXML を
    # 読み込んだ場合と音符数が一致するか見る。
    sakura_mxl = WORK / "sakura.mxl"
    run([
        str(fetch_musescore.BINARY), "-o", str(sakura_mxl),
        str(sakura_xml),
    ], env=env)
    sakura_daw = WORK / "sakura-from-musicxml.daw"
    run([str(DAW_CLI), "import-musicxml", str(sakura_xml), str(sakura_daw)])
    sakura_mxl_daw = WORK / "sakura-from-mxl.daw"
    run([str(DAW_CLI), "import-musicxml", str(sakura_mxl),
         str(sakura_mxl_daw)])
    xml_count = sum(notes_of_daw(sakura_daw).values())
    mxl_count = sum(notes_of_daw(sakura_mxl_daw).values())
    print(f"sakura MuseScore -> mxl: {sakura_mxl.stat().st_size} bytes, "
          f"notes {mxl_count} (MusicXML {xml_count})")
    ok = ok and mxl_count == xml_count and mxl_count > 0
    print("musicxml-verify:", "ok" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
