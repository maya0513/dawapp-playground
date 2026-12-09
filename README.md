# dawapp-playground

DAW(音楽制作ソフト)のデータ形式を比べるための実験リポジトリ。
将来つくる本物の DAW の設計判断のために、同じ曲を 6 つの異なる
データモデルで実装し直し、どこが楽でどこが借金になるかを記録する。

製品ではない。実験と記録が成果物。

## 前提のメモ

- 依頼文にあった「mdmi」は MIDI のことだと解釈した。
- MusicXML の確認先は MuseScore を想定したが、この PC には MuseScore が
  インストールされていなかったため、書き出した XML は
  「整形式 XML としてパースできること」と「MusicXML 4.0 partwise の
  構造に沿っていること」で確認した。MuseScore 実機での読み込み確認は未実施。

## テスト曲

全実装共通のテスト曲その1は「さくら」(DaisyField の箏メロディ版、
パブリックドメイン)。出典と採用理由は `songs/sakura/source/README.md`。
メロディは原典ファイルから機械的に取り出したもので、全実装で同一。
伴奏は実装ごとにその流儀で付けている。

## 6 つの実装

| 実装 | ひとこと | 時間 | 音高 | 繰り返し | 形式 |
|---|---|---|---|---|---|
| timeline | テープ式タイムライン | tick(PPQ 480) | MIDI 番号 | 参照(クリップ共有) | JSON |
| tracker | パターン+オーダー表 | ステップ(8 分音符) | 記名+番号 | 参照(パターン共有) | 独自テキスト |
| score | 楽譜+演奏の 2 層 | 有理数(全音符の分数) | スペル保持 | 展開(声部に直書き) | JSON |
| pattern | ミニ記法(ライブコーディング風) | サイクル(1 小節) | 記名(小文字) | テキスト自体 | JSON+記法文字列 |
| graph | モジュラーグラフ | 秒/サンプル | MIDI 番号 | なし(結線) | JSON |
| generative | フレーズ+和声の生成 | tick(展開後) | スペル保持 | 生成 | JSON |

各実装の詳しい話は、それぞれのフォルダの README.md。
横断比較は `docs/comparison.md`、正直な findings は `docs/findings.md`。

## 構成と「1 モジュール」方式の理由

```
timeline/ tracker/ score/ pattern/ graph/ generative/   実験パッケージ
cmd/<name>_cli/                                          実行ファイル(native のみ)
songs/<name>/                                            各形式の「さくら」
songs/sakura/source/                                     原典ファイルと出典メモ
outputs/<name>/                                          sakura.wav/.mid/.xml/.mp3/.mp4
tools/                                                   曲ファイル生成用 Python(実行時依存ではない)
docs/                                                    比較と findings
```

モジュールは root の 1 つ(`maya0513/dawapp-playground`)にし、
実験ごとにパッケージを分けた。理由は、ビルド・テスト・カバレッジの
ゲートを 1 か所で回せて、実験同士の独立性は「import しない」という
規律で保てるから。実験同士は import していない(重複は意図的で、
比較の材料)。共通ライブラリも作っていない。

依存する MoonBit パッケージは `moonbitlang/x`、`maya0513/audio`、
`maya0513/music` の 3 つだけ。それ以外は自前実装。
ffmpeg は just の共有レンダリング(MP3/MP4 化)でのみ使い、
MoonBit の依存ではない。

## 動かし方

前提: mise(このリポジトリの mise.toml が MoonBit を入れる)。

```
just ci             # fmt チェック + 全ターゲット check + 全ターゲット test + info チェック
just test           # ライブラリのテストを native/wasm/wasm-gc/js で
just test-native    # CLI 含む全テストを native で
just coverage       # カバレッジ(対象範囲は justfile のコメント参照)
just render         # 6 実装で「さくら」を WAV/MIDI/MusicXML に
just share          # render + ffmpeg で MP3/MP4 も作る
just release-check  # 全部
```

個別実行の例:

```
moon run cmd/timeline_cli -- songs/timeline/sakura.json outputs/timeline
```

## ゲートの現状(2026-12-10 時点)

- `moon check --deny-warn --target all`: 通過
- テスト: ライブラリ 6 パッケージ合計 79 件が 4 ターゲット
  (native/wasm/wasm-gc/js)すべて通過。native では CLI 含め 90 件通過
- カバレッジ: 到達可能な行はすべてカバー。残った未カバー行は
  「構造的に到達できない防御コード」で、各実験の README に
  1 行ずつ理由を書いた。CLI の `main.mbt`(薄い入口)は
  timeline_cli の `cli.mbt` だけがテスト対象で、他の CLI の
  main は未テスト(範囲の判断として docs/findings.md に記録)

## 出力ファイル

`outputs/<name>/sakura.wav|.mid|.xml|.mp3|.mp4` が成果物。
WAV は各実装のレンダリング、MID は SMF(format 0)、XML は MusicXML 4.0、
MP3/MP4 は共有用(SoundCloud / YouTube / Instagram 想定)。
