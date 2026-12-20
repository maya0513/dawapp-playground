#!/usr/bin/env python3
"""DAWproject の圧縮エントリ読み込みの確認。

テスト曲を DAWproject に書き出し（無圧縮 ZIP）、
エントリを deflate で圧縮し直したものと、データ
ディスクリプタ付きで圧縮したものを読み込み直して、
無圧縮の読み込み結果とマークアップが一致するかを見る。
他の DAW が通常書くのは圧縮エントリの方である。
"""

import io
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DAW_CLI = (
    ROOT / "_build" / "native" / "debug" / "build"
    / "mooncakes" / "cmd" / "daw_cli" / "daw_cli.exe"
)
SONGS = ["sakura", "bwv269"]


def run(args: list[str]) -> str:
    result = subprocess.run(
        args, cwd=ROOT, check=True, capture_output=True, text=True,
    )
    return result.stdout + result.stderr


class NonSeekable(io.RawIOBase):
    """zipfile にデータディスクリプタを書かせるための包み。"""

    def __init__(self, sink: io.BytesIO) -> None:
        self.sink = sink

    def writable(self) -> bool:
        return True

    def write(self, data: bytes) -> int:
        return self.sink.write(data)

    def seekable(self) -> bool:
        return False


def recompress(source: Path, descriptor: bool) -> bytes:
    sink = io.BytesIO()
    target = NonSeekable(sink) if descriptor else sink
    with zipfile.ZipFile(source) as archive, zipfile.ZipFile(
        target, "w", zipfile.ZIP_DEFLATED, compresslevel=9,
    ) as out:
        for info in archive.infolist():
            out.writestr(info.filename, archive.read(info.filename))
    return sink.getvalue()


def verify_song(name: str, work: Path) -> bool:
    stored = work / f"{name}.dawproject"
    run([
        str(DAW_CLI), "export-dawproject",
        f"songs/{name}/{name}.daw", str(stored),
    ])
    stored_daw = work / f"{name}-stored.daw"
    run([str(DAW_CLI), "import-dawproject", str(stored), str(stored_daw)])
    expected = stored_daw.read_text(encoding="utf-8")
    ok = True
    for label, descriptor in (("deflated", False), ("descriptor", True)):
        data = recompress(stored, descriptor)
        compressed = work / f"{name}-{label}.dawproject"
        compressed.write_bytes(data)
        imported = work / f"{name}-{label}.daw"
        report = run([
            str(DAW_CLI), "import-dawproject",
            str(compressed), str(imported),
        ])
        same = imported.read_text(encoding="utf-8") == expected
        notes = sum(
            1 for line in expected.splitlines()
            if line.startswith("note ")
        )
        print(f"{name} {label}: {stored.stat().st_size} -> "
              f"{len(data)} bytes, {notes} notes, identical: {same}")
        if "dropped: \n" not in report and "dropped:\n" not in report:
            dropped = [
                line for line in report.splitlines()
                if line.startswith("dropped:")
            ]
            print(f"  {dropped}")
        ok = ok and same
    return ok


def main() -> int:
    run(["moon", "build", "mooncakes/cmd/daw_cli", "--target", "native"])
    ok = True
    with tempfile.TemporaryDirectory() as tmp:
        for name in SONGS:
            ok = verify_song(name, Path(tmp)) and ok
    print("dawproject-verify:", "ok" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
