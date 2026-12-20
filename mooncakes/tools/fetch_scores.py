#!/usr/bin/env python3
"""実在の楽譜を OpenScore から取得する。

どちらも CC0 1.0（パブリックドメイン dedication）で
公開されている転写である。

- OpenScore Lieder Corpus（https://github.com/OpenScore/Lieder）:
  Schubert「Die schöne Müllerin」D.795 第1曲「Das Wandern」
  の MuseScore ファイル（lc5004731.mscx）。
- OpenScore String Quartets
  （https://github.com/OpenScore/StringQuartets）:
  Beethoven 弦楽四重奏曲第1番 Op.18 No.1 の圧縮 MusicXML
  （sq8071278.mxl）。

コミットを固定し、対象ファイルだけを sparse checkout で
.scores/ 以下に取得する。本体はリポジトリに含めない
（.gitignore 済み）。CC0 なので含めることもできるが、
15MB 級の mscx を実験リポジトリに抱えない形にした。
"""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / ".scores"

SCORES = [
    (
        "lieder",
        "https://github.com/OpenScore/Lieder.git",
        "38c5db510224d9facdc4b08d741fc788cfb58ea8",
        "scores/Schubert,_Franz/Die_schöne_Müllerin,_D.795/"
        "01_Das_Wandern/lc5004731.mscx",
    ),
    (
        "quartets",
        "https://github.com/OpenScore/StringQuartets.git",
        "2614b0b2958dd1ce3f52e172a43e5f4d0e29570f",
        "scores/Beethoven,_Ludwig_van/String_Quartet_No.1,_Op.18_No.1/"
        "sq8071278.mxl",
    ),
]


def fetch_one(name: str, url: str, commit: str, path: str) -> Path:
    target = DEST / name
    file_path = target / path
    if file_path.exists():
        print(f"already fetched: {file_path}")
        return file_path
    DEST.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            "git", "clone", "--quiet", "--filter=blob:none",
            "--no-checkout", url, str(target),
        ],
        check=True,
    )
    subprocess.run(
        ["git", "-C", str(target), "sparse-checkout", "set", "--no-cone", path],
        check=True,
    )
    subprocess.run(
        ["git", "-C", str(target), "checkout", "--quiet", commit],
        check=True,
    )
    print(f"fetched {url}@{commit} {path}")
    return file_path


def fetch() -> list[Path]:
    return [fetch_one(*score) for score in SCORES]


def main() -> int:
    for path in fetch():
        print(path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
