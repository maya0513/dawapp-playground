# dawapp-playground

DAW（音楽制作ソフト）の内部データ形式を比べるための実験リポジトリ。
同じ曲を 6 つの異なるデータモデルで実装し直し、どこが楽で
どこが借金になるかを記録する。将来の DAW の設計判断の材料が目的で、
製品ではない。実験と記録が成果物。

各実装はヘッドレス（画面なし）で、曲ファイルを読み込んで
WAV / MIDI / MusicXML を書き出す。実装同士は独立で、互いに
import しない。重複は意図的で、比較の材料になっている。

## 6 つの実装

| 実装 | モデル | 時間 | 音高 | 繰り返し | 形式 |
|---|---|---|---|---|---|
| [timeline](timeline/README.md) | テープ式タイムライン（トラック＋クリップ配置） | tick（PPQ 480） | MIDI 番号 | 参照（クリップ共有） | JSON |
| [tracker](tracker/README.md) | パターン＋オーダー表 | ステップ（8 分音符） | 記名＋番号 | 参照（パターン共有） | 独自テキスト |
| [score](score/README.md) | 楽譜層＋演奏層 | 有理数（全音符の分数） | スペル保持 | 展開（声部に直書き） | JSON |
| [pattern](pattern/README.md) | ミニ記法（ライブコーディング風） | サイクル（1 小節） | 記名（小文字） | 記法自体 | JSON＋記法文字列 |
| [graph](graph/README.md) | モジュラーグラフ | 拍（Double）→サンプル | MIDI 番号 | なし（結線） | JSON |
| [generative](generative/README.md) | フレーズ＋和声からの生成 | ステップ→展開後 tick | スペル保持 | 生成 | JSON |

横断比較は [docs/comparison.md](docs/comparison.md)、
所見と限界は [docs/findings.md](docs/findings.md)、
LLM に各形式を触らせた実験は
[docs/llm-operability.md](docs/llm-operability.md)。

## テスト曲

全実装共通のテスト曲は「さくら」（DaisyField の箏メロディ版、
パブリックドメイン、14 小節・51 音）。メロディは原典ファイルから
機械的に取り出したもので全実装で同一、伴奏は実装ごとに付けている。

表現力の限界を見るための曲も timeline と score に移植してある:
「さくら」ピアノ編曲版、バッハ BWV 269 コラール、
出典・ライセンス・移植で落とした情報は
[docs/test-pieces.md](docs/test-pieces.md) と各曲の
`songs/<曲名>/source/README.md` にある。
リポジトリに含めていない。

## 動かし方

前提: [mise](https://mise.jdx.dev/)（このリポジトリの
`mise.toml` が MoonBit を入れる）と
[just](https://github.com/casey/just)。

```
just render         # 「さくら」を 6 実装で WAV/MIDI/MusicXML に
just render-pieces  # 他のテスト曲（timeline/score）をレンダリング
just share          # render + ffmpeg で MP3/MP4 も作る
just edit-example   # 編集操作の実例（outputs/edited/）
just ci             # fmt チェック + 全ターゲット check/test + info チェック
just test           # ライブラリのテストを native/wasm/wasm-gc/js で
just test-native    # CLI 含む全テストを native で
just coverage       # カバレッジ
just release-check  # 全部
```

個別実行の例:

```
moon run cmd/timeline_cli -- songs/sakura/timeline.json outputs/sakura
```

## 聴き方

レンダリング結果は `outputs/<曲名>/` に、実装ごとのファイル名で
置いてある。例えば `outputs/sakura/timeline.wav`。
WAV / MP3 / MIDI は通常の音楽プレイヤーで開ける。
「さくら」については共有用に MP3（SoundCloud 想定）と
波形付き MP4（YouTube / Instagram 想定）も同梱している。
MusicXML（`.xml`）は MuseScore 等の楽譜ソフトで開ける形式だが、
このリポジトリでは整形式 XML と MusicXML 4.0 partwise の構造の
確認までで、楽譜ソフトでの実読み込みは未確認
（[docs/findings.md](docs/findings.md) の限界を参照）。

## リポジトリ構成

```
timeline/ tracker/ score/ pattern/ graph/ generative/
                          実験パッケージ（各 README.md あり）
cmd/<name>_cli/           実行ファイル（native のみ）
cmd/edit_cli/             編集操作の実例
songs/<曲名>/             曲ごとの各形式ファイル
songs/<曲名>/source/      原典ファイルと出典・ライセンスのメモ
outputs/<曲名>/           レンダリング結果（実装ごとのファイル名）
outputs/edited/           編集操作の実例の出力
tools/                    曲ファイル生成・変換用 Python（開発用）
docs/                     比較、所見、テスト曲と LLM 実験の記録
```

モジュールは root の 1 つ（`maya0513/dawapp-playground`）で、
実験ごとにパッケージを分けている。ビルド・テスト・カバレッジの
ゲートを 1 か所で回せて、実験同士の独立性は「import しない」
規律で保てるため。共通ライブラリも作っていない。

依存する MoonBit パッケージは `moonbitlang/x`、`maya0513/audio`、
`maya0513/music` の 3 つだけ。それ以外は自前実装。
ffmpeg は just の共有レンダリング（MP3/MP4 化）でのみ使い、
MoonBit の依存ではない。

## 開発ゲートとカバレッジ

- `moon check --deny-warn --target all`: 通過
- テスト: ライブラリ 6 パッケージ合計 111 件が 4 ターゲット
  （native / wasm / wasm-gc / js）すべて通過。native では
  CLI 含め 165 件通過
- カバレッジ: 未カバー 93 行。内訳は、CLI 7 つの薄い
  `main.mbt` が 44 行（入口のみで、実処理は全 CLI とも
  注入可能な `run` をテスト済み）、CLI の書き出し失敗時の
  catch 節など約 17 行（解析済みの曲では到達できない防御）、
  残り約 32 行は各ライブラリの防御コード
  （timeline/render の biquad 係数失敗時の分岐、score/edit の
  BadPitch / BadDuration の最終分岐、tracker/edit の
  パーサ経由では作れない Song への UnknownPattern など）。
  到達可能な行はすべてカバーした

## 既知の限界

- score はテンポマップ・拍子変化に未対応（単一 bpm、拍子固定）
- 三連符を MusicXML の tuplet として書く方法はどのモデルにもない
- ペダル、装飾音符（長さなし）は置き場所がない
- generative の「生成される最終音」はファイル側から変更できない
- MusicXML の検証は整形性と構造まで（楽譜ソフトでの実確認は未実施）

詳しくは [docs/findings.md](docs/findings.md)。
