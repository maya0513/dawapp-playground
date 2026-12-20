#!/usr/bin/env python3
"""CLAP プラグインを取得する。

対象は2つ。Nekobi（DPF-Plugins の TB-303 風シンセ、
GPL-2+、https://github.com/DISTRHO/DPF-Plugins）と
Dragonfly Hall Reverb（GPL-3+、
https://github.com/michaelwillis/dragonfly-reverb）。
どちらも Ubuntu の apt パッケージをバージョン固定で
ダウンロードし、SHA256 を確認して .plugins/ 以下に
展開するだけ（インストールはしない）。プラグイン本体は
リポジトリに含めない（.gitignore 済み）。

Surge XT は apt に無く、取得が宣言的な方法に寄せにくい
ため、今回は apt で取得できるこの2つを対象にした。
"""

import hashlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / ".plugins"

PACKAGES = [
    (
        "dpf-plugins-clap",
        "1.7+ds-3build1",
        "d9d76bc2e1a50b1fbee1ba0a6026813d2e62145dc7395e5916b11721b97953ab",
        "usr/lib/clap/Nekobi.clap",
    ),
    (
        "dragonfly-reverb-clap",
        "3.2.10-3build2",
        "e49aa584568ba1847014285daf050c0ef853737ed6d4f00a64e33d089a2201e4",
        "usr/lib/clap/DragonflyHallReverb.clap",
    ),
]


def fetch(name: str, version: str, sha256: str, member: str) -> Path:
    target = DEST / member
    if target.exists():
        print(f"already fetched: {target}")
        return target
    DEST.mkdir(parents=True, exist_ok=True)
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
    print(f"fetched {name}={version} -> {target}")
    return target


def main() -> int:
    for name, version, sha256, member in PACKAGES:
        fetch(name, version, sha256, member)
    return 0


if __name__ == "__main__":
    sys.exit(main())
