#!/usr/bin/env python3
"""フリーのサンプル音源を取得する。

音源は Karoryfer x bigcat cello（ソロチェロ、演奏 Kamila
Borowiak）。ライセンスは CC0 1.0 Universal で、出典は
https://github.com/sfzinstruments/karoryfer-bigcat.cello 。
サンプル本体は大きいのでリポジトリには含めず、.samples/
以下に取得する（.gitignore 済み）。取得は git clone で、
コミットを固定する。
"""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / ".samples" / "karoryfer-bigcat-cello"
URL = "https://github.com/sfzinstruments/karoryfer-bigcat.cello"
COMMIT = "6fd75fbfc1dbb3109bf26220ba1adea46188a18b"


def main() -> int:
    if (DEST / "Programs" / "vc_arco_sus_map.sfz").exists():
        print(f"already fetched: {DEST}")
        return 0
    DEST.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "clone", "--quiet", URL, str(DEST)], check=True)
    subprocess.run(
        ["git", "-C", str(DEST), "checkout", "--quiet", COMMIT], check=True
    )
    print(f"fetched {URL}@{COMMIT} -> {DEST}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
