#!/usr/bin/env python3
"""MuseScore 3 を apt パッケージで取得する。

Ubuntu の apt パッケージ musescore3 3.2.3+dfsg2-21
（GPL-2.0-or-later）と、不足する共有ライブラリを
バージョン固定でダウンロードし、SHA256 を確認して
.musescore/ 以下に展開するだけ（インストールは
しない）。本体はリポジトリに含めない（.gitignore 済み）。

実行には LD_LIBRARY_PATH=.musescore/usr/lib/x86_64-linux-gnu
と QT_QPA_PLATFORM=offscreen が要る。musicxml_verify.py が
その形で呼び出す。
"""

import hashlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / ".musescore"

PACKAGES = [
    (
        "musescore3",
        "3.2.3+dfsg2-21",
        "016bbaf008a26805510ac94155292439bee7f9ccc9b5cde9665ab906d626fcc8",
    ),
    (
        "musescore3-common",
        "3.2.3+dfsg2-21",
        "df4387aa2f65cb3f992b9ab8dd7395cbd3c302da092b7ecf32adc99203469c75",
    ),
    (
        "libqt5xml5t64",
        "5.15.18+dfsg-1ubuntu1",
        "aeb5551f7ddb3b37c97a384ec485304384eed402d755a987f76a16d9d8a70462",
    ),
    (
        "libqt5xmlpatterns5",
        "5.15.18-1",
        "1f0ae65375820ae9d6be3c81f1dd290e4224d3ae7724db8fb10729ed6dca6413",
    ),
    (
        "libqt5printsupport5t64",
        "5.15.18+dfsg-1ubuntu1",
        "c6f802a5042b842c35422643042aa3b00fc601611461f2b1987b111ee8f83bf6",
    ),
    (
        "libqt5help5",
        "5.15.18-1",
        "eaf64a2e8fbb0ab8a3a0ec8f49f10af0bc82bd4064586f7dc9cd59335eaa2c90",
    ),
    (
        "libqt5sql5t64",
        "5.15.18+dfsg-1ubuntu1",
        "3606bab5fb5250741b63e202fe95571076eb367726bca55e43263b1c31005fdd",
    ),
    (
        "libportaudio2",
        "19.7.0+git20260206.e1b70d33-0ubuntu1",
        "2c6290fe3730f63569a0f3ee4b24ffcaede479611af608f5f9f643336e0df16d",
    ),
    (
        "libportmidi2",
        "2:2.0.8-1",
        "2734304444295fbb2e69589ab898f7e0f374a70e56d822714099a82f9d226faa",
    ),
    (
        "libpoppler-qt5-1t64",
        "26.01.0-2ubuntu0.3",
        "cd2bee815e10bc2b2887243f0bf52d8e7343321720d571c1d08b7f487fd31bff",
    ),
]

BINARY = DEST / "usr" / "bin" / "mscore3"


def fetch() -> Path:
    if BINARY.exists():
        print(f"already fetched: {BINARY}")
        return BINARY
    DEST.mkdir(parents=True, exist_ok=True)
    for name, version, sha256 in PACKAGES:
        subprocess.run(
            ["apt-get", "download", f"{name}={version}"],
            cwd=DEST,
            check=True,
        )
        deb = next(DEST.glob(f"{name}_*.deb"))
        digest = hashlib.sha256(deb.read_bytes()).hexdigest()
        if digest != sha256:
            raise SystemExit(f"SHA256 mismatch for {deb.name}: {digest}")
        subprocess.run(["dpkg-deb", "-x", str(deb), str(DEST)], check=True)
        deb.unlink()
        print(f"fetched {name}={version}")
    return BINARY


def main() -> int:
    print(fetch())
    return 0


if __name__ == "__main__":
    sys.exit(main())
