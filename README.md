# dawapp-playground

MoonBitによるヘッドレスDAWの実験集。中心にあるのは
1つの内部表現で、11の面（文書、象徴、身体、演奏、音響、
空間、構造、プロセス、テキスト・声、提示、注釈）に
広がるエンティティのグラフ、6つのレジストリ、型付きの
選択、不透明ペイロード、正確な有理数の拍時間からなる。

狙いは、音楽表現をできるだけ落とさない表現である。
既存形式との互換性は端の変換器が担い、各変換器は
何が保存され、何が変換され、何が落ちたかを示す
損失レポートを返す。変換器の都合がモデルへ
跳ね返ることはない。

## 実験

| パッケージ | 何を試すか |
| --- | --- |
| `ir` | 11の面のモデル、レジストリ、lint診断、被覆を実測した82項目の表現カタログ |
| `markup` | モデル向けの行ベース記法、そのパーサ、診断、往復変換 |
| `convert` | 損失レポート付きのSMFとMusicXMLの入出力 |
| `render` | 綺麗な合成音色（撥弦、ピアノ、パッド、ベース、フルート）、残響、ステレオミックス、WAV書き出し |
| `edit` | 純粋関数としての編集操作と性質テスト |
| `adaptive` | 適応音楽の状態機械とパターン関数 |
| `spatial` | 音オブジェクト、軌跡、ステレオ描画の手がかり |
| `counterexamples` | より単純なモデルを崩す19件の事例を、それぞれモデルで構築 |
| `llm` | 言語モデルが書いたマークアップの機械採点器 |
| `cmd/daw_cli` | コマンドラインインターフェース |

## テスト曲

`songs/` にはテスト曲がマークアップで置かれ、原典は
`songs/*/source/` にある。「さくら」はパッド、ベース、
ピアノで編曲され、他は原典MIDIファイルから
`tools/gen_songs.py` で変換されている。レンダリングと
書き出しは `outputs/` にWAV、MIDI、MusicXMLで置かれる。

## 実行

```sh
just ci          # format, check all targets, tests, interfaces
just render      # render and export every test piece
just catalog     # the 82-item catalog with coverage
just counterexamples
moon run cmd/daw_cli -- lint songs/sakura/sakura.daw
moon run cmd/daw_cli -- render songs/sakura/sakura.daw out.wav
```

依存は `moonbitlang/x`、`maya0513/audio`、`maya0513/music`。
ライブラリは全ターゲットでビルドでき、CLIはnative。
ffmpegは `share` レシピでのみ使う。

## 所見

実験で分かったことは [docs/findings.md](docs/findings.md)、
記法は [docs/markup.md](docs/markup.md)、言語モデルの
実験は [docs/llm-operability.md](docs/llm-operability.md)
を参照。
