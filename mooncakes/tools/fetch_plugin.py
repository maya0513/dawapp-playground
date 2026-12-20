#!/usr/bin/env python3
"""CLAP / VST3 プラグインと VST3 SDK ヘッダを取得する。

対象プラグインは、CLAP が Nekobi（DPF-Plugins の
TB-303 風シンセ、GPL-2+、
https://github.com/DISTRHO/DPF-Plugins）、VST3 が同じ
パッケージの Kars（撥弦シンセ、GPL-2+。Nekobi の VST3 版は
このホストでは音符を受けると落ちるため対象から外した。
docs/findings.md 参照）、そして両形式で Dragonfly
Hall Reverb（GPL-3+、
https://github.com/michaelwillis/dragonfly-reverb）。
どちらも Ubuntu の apt パッケージをバージョン固定で
ダウンロードし、SHA256 を確認して .plugins/ 以下に
展開するだけ（インストールはしない）。プラグイン本体は
リポジトリに含めない（.gitignore 済み）。

VST3 SDK は 3.8 以降が MIT ライセンス
（https://github.com/steinbergmedia/vst3_pluginterfaces）。
apt の libvst3sdk-dev は 3.7 系で旧ライセンスのため使わず、
pluginterfaces をコミット固定で .sdk/ 以下に取得する。
ホスト実装は ABI 宣言を自前で書き起こしており、SDK
ヘッダはレイアウト照合のためだけに使う（ビルドには
含めない）。Surge XT は apt に無く、取得が宣言的な方法に
寄せにくいため、apt で取得できるこの2つを対象にした。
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
    (
        "dpf-plugins-vst3",
        "1.7+ds-3build1",
        "02e3ecdbe00d3076e9ff5ff9a4e21efc371d1e573d1d00e761ec816c75bad934",
        "usr/lib/vst3/Kars.vst3/Contents/x86_64-linux/Kars.so",
    ),
    (
        "dragonfly-reverb-vst3",
        "3.2.10-3build2",
        "941074ba19233d1aa90310f870f85fcadb289597b988524b25cbbd99f8c2e94a",
        "usr/lib/vst3/DragonflyHallReverb.vst3/Contents/x86_64-linux/DragonflyHallReverb.so",
    ),
]

# VST3 SDK 3.8.1 (MIT) pluginterfaces, for layout checks.
SDK_URL = "https://github.com/steinbergmedia/vst3_pluginterfaces"
SDK_COMMIT = "4f547e8e102b47de4a8b8aaf343c73b700786372"
SDK_DEST = ROOT / ".sdk" / "vst3_pluginterfaces"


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


def fetch_sdk() -> Path:
    if (SDK_DEST / "vst" / "ivstcomponent.h").exists():
        print(f"already fetched: {SDK_DEST}")
        return SDK_DEST
    SDK_DEST.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["git", "clone", "--quiet", SDK_URL, str(SDK_DEST)], check=True)
    subprocess.run(
        ["git", "-C", str(SDK_DEST), "checkout", "--quiet", SDK_COMMIT],
        check=True,
    )
    print(f"fetched {SDK_URL}@{SDK_COMMIT} -> {SDK_DEST}")
    return SDK_DEST


def main() -> int:
    for name, version, sha256, member in PACKAGES:
        fetch(name, version, sha256, member)
    fetch_sdk()
    return 0


if __name__ == "__main__":
    sys.exit(main())
