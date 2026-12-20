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
| `mooncakes/ir` | 11の面のモデル、レジストリ、lint診断 |
| `mooncakes/catalog` | 82項目の表現カタログを構築・往復・編集・書き出し・解釈の実測で判定 |
| `mooncakes/markup` | モデル向けの行ベース記法、そのパーサ、診断、往復変換 |
| `mooncakes/convert` | 損失レポート付きのSMF、MusicXML、DAWprojectの入出力 |
| `mooncakes/render` | 綺麗な合成音色（撥弦、ピアノ、パッド、ベース、フルート、チェロ）、残響（オフラインとストリーミング）、ステレオミックス、WAV書き出し |
| `mooncakes/edit` | 純粋関数としての編集操作と性質テスト |
| `mooncakes/adaptive` | 適応音楽の状態機械とパターン関数 |
| `mooncakes/spatial` | 音オブジェクト、軌跡、ステレオ描画の手がかり |
| `mooncakes/counterexamples` | より単純なモデルを崩す19件の事例を、それぞれモデルで構築 |
| `mooncakes/llm` | 言語モデルが書いたマークアップの機械採点器 |
| `mooncakes/plugin` | プラグイン hosting の形式中立な抽象（記述子、パラメータ、不透明な状態） |
| `mooncakes/clap` | CLAP プラグインを読み込む最小ホスト（native、C境界の裏、ストリーミング処理） |
| `mooncakes/vst3` | VST3 プラグインを読み込む最小ホスト（native、C++、同じ形のC境界の裏） |
| `mooncakes/realtime` | リアルタイム再生の純粋な部分（ブロック予算と統計、遅延補償、編集コマンド） |
| `mooncakes/audio` | ALSA 音声入出力、単調時計、ロックフリー編集キューと編集スレッド（native） |
| `mooncakes/cli` | 注入可能な入出力を持つコマンドラインインターフェース本体 |
| `mooncakes/cmd/daw_cli` | 実ファイルシステムへの配線だけのエントリポイント |
| `mooncakes/cmd/plugin_cli` | CLAP / VST3 ホストの info / render / verify（拡張子で形式を選ぶ） |
| `mooncakes/cmd/realtime_cli` | リアルタイム再生と録音の play / record / play-plugin / measure / verify |

## 構成

実験パッケージは全て `mooncakes/` の下にまとまっている。
ルートには曲、出力、ドキュメントと設定だけを置く。

```text
.
├── mooncakes/        実験パッケージ群
│   ├── ir/           内部表現
│   ├── catalog/      82項目カタログの実測
│   ├── markup/       マークアップ記法
│   ├── convert/      SMF、MusicXML、DAWprojectの変換器
│   ├── render/       音色合成とWAV書き出し
│   ├── edit/         編集操作
│   ├── adaptive/     適応音楽
│   ├── spatial/      空間音声
│   ├── counterexamples/  反例
│   ├── llm/          言語モデルの採点器
│   ├── plugin/       プラグイン抽象
│   ├── clap/         CLAP ホスト（native）
│   ├── vst3/         VST3 ホスト（native）
│   ├── realtime/     リアルタイム再生の純粋な部分
│   ├── audio/        ALSA 入出力と編集キュー（native）
│   ├── cli/          コマンドラインインターフェース本体
│   ├── cmd/daw_cli/  エントリポイントの配線
│   ├── cmd/plugin_cli/ プラグインホストの配線
│   ├── cmd/realtime_cli/ リアルタイム再生の配線
│   └── tools/        テスト曲の生成スクリプト
├── songs/            テスト曲と原典
├── outputs/          曲ごとのレンダリングと書き出し
├── docs/             所見と記法のドキュメント
├── README.md
├── CHANGELOG.md
├── justfile
├── mise.toml
└── moon.mod
```

## テスト曲

`songs/` にはテスト曲がマークアップで置かれ、原典は
`songs/*/source/` にある。「さくら」はパッド、ベース、
ピアノで編曲され、他は原典MIDIファイルから
`mooncakes/tools/gen_songs.py` で変換されている。
全曲（約100秒）の書き起こしと出典メモだけを置いている。レンダリングと
書き出しは曲ごとに `outputs/<曲名>/` にWAV、MIDI、MusicXML、
DAWprojectで置かれる。

各曲の出典と権利は `songs/*/source/README.md` に記録して
ある。要約すると、「さくら」とそのピアノ編曲版、BWV 269は
原典ファイルだけを置いてレンダリング結果は含めていない。
楽譜ファイルは含めず、書き起こしとそのレンダリングだけを
置いている。このリポジトリ自体にはライセンスファイルを
置いていない。

## 実行

MoonBit ツールチェーンは `mise.toml` で固定している。
[mise](https://mise.jdx.dev/) と [just](https://just.systems/)
を用意し、次でツールチェーンを取得する。

```sh
mise install
just ci          # format, check all targets, tests, interfaces
just render      # render and export every test piece
just catalog     # 82項目カタログの実測判定
just proof       # Lean 4 で小さな核を証明（ciには含めない）
just bench       # 大きなプロジェクトでの性能測定（ciには含めない）
just bench large # 128,000/256,000音符での性能測定（数分かかる）
just counterexamples
moon run mooncakes/cmd/daw_cli -- lint songs/sakura/sakura.daw
moon run mooncakes/cmd/daw_cli -- render songs/sakura/sakura.daw out.wav
moon run mooncakes/cmd/daw_cli -- export-dawproject songs/sakura/sakura.daw out.dawproject
moon run mooncakes/cmd/daw_cli -- import-dawproject out.dawproject back.daw
just fetch-musescore # MuseScore 3 を取得（apt、未コミット）
just fetch-scores    # OpenScore の CC0 楽譜を取得（未コミット）
just musicxml-verify # 実在楽譜と MuseScore で MusicXML を検証
just dawproject-verify # 圧縮エントリの DAWproject を検証
moon run mooncakes/cmd/daw_cli -- import-musicxml score.musicxml score.daw
moon run mooncakes/cmd/daw_cli -- import-musicxml score.mxl score.daw
moon run mooncakes/cmd/daw_cli -- import-midi score.mid score.daw
just fetch-plugin   # CLAP/VST3 プラグインとSDKヘッダを取得（未コミット）
just clap-verify    # 実プラグインでCLAPホストを検証
just vst3-verify    # 実プラグインでVST3ホストを検証
just tuning-probe   # チューニングに従う最小CLAP楽器でcentsの受け渡しを測る
moon run mooncakes/cmd/plugin_cli -- tuning .plugins/usr/lib/clap/Nekobi.clap
moon run mooncakes/cmd/plugin_cli -- info .plugins/usr/lib/clap/Nekobi.clap
moon run mooncakes/cmd/plugin_cli -- render .plugins/usr/lib/vst3/Kars.vst3 songs/sakura/sakura.daw Melody out.wav
just rt-verify   # リアルタイム再生・ストリーミング残響・録音入力を検証
moon run mooncakes/cmd/realtime_cli -- play songs/sakura/sakura.daw null 512 2
moon run mooncakes/cmd/realtime_cli -- record null 2 record.wav
```

リアルタイム再生の内蔵シンセは、オフライン描画と同じ
Schroeder 残響をストリーミングで通す。録音は ALSA の
キャプチャデバイスから WAV ファイルへ書く。`record` の
既定デバイスは無音の null デバイスであり、マイクは
`record default` と明示したときだけ開く。実デバイスへの
可聴音の出力とマイク録音は、まだ確認していない。
確認できているのは null デバイスでの再生と録音、
ストリーミング残響とオフライン残響の一致である。

依存は `moonbitlang/x`、`maya0513/audio`、`maya0513/music`。
ライブラリは全ターゲットでビルドでき、CLIとプラグイン
ホストは native。プラグインは既存の生態系に向き合うための
もので、内部表現は記述子・同定されたパラメータ・不透明な
状態として受け取る。CLAP と VST3 の両バックエンドが同じ
抽象の裏にあり、同じ verify が両方に通る。対象プラグインは
apt パッケージをバージョン固定で展開して使う（Nekobi と
Kars は GPL-2+、Dragonfly Hall Reverb は GPL-3+）。
VST3 SDK は 3.8 以降 MIT で、ABI 宣言は自前で書き起こし、
公式ヘッダはレイアウト照合にだけ使う。本体はリポジトリに
含めない。
ffmpegは `share` レシピでのみ使う。

## 方針

純粋なプログラム部分については自前実装のみとする。
音源など自分では用意できないものについては、積極的に
フリーのサンプル音源 Karoryfer x bigcat cello
（CC0 1.0、https://github.com/sfzinstruments/karoryfer-bigcat.cello ）
で鳴らす。サンプル本体はリポジトリに含めず、
`just fetch-samples` で取得する。

## 所見

実験で分かったことは [docs/findings.md](docs/findings.md)、
記法は [docs/markup.md](docs/markup.md)、言語モデルの
実験は [docs/llm-operability.md](docs/llm-operability.md)
を参照。
