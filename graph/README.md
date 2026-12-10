# graph(モジュラーグラフ)

## 核心のデータモデル

プロジェクト = ノードと接続のグラフ。タイムラインは存在しない。

ノードの種類は sequencer(音符の列を持つ)、osc(波形)、gain、
filter(1 ポールローパス)、lfo、mixer、output。
接続には信号の種類があり、イベント/オーディオ/制御(モジュレーション)
を取り違えると評価時にエラーになる。評価はトポロジカル順。

sequencer ノードの中だけに「時間を持った音符」があり、
その時間は拍(Double)。全体の評価はサンプル単位で進む。

## 選んだ表現

- 時間: 拍(Double)→サンプルフレーム。tick は輸出のときだけ作る
- 音高: MIDI 番号。スペルは書き出し時にシャープ系で推測
- 繰り返し: なし(結線で回す概念はあるが、この実装では循環は禁止でエラー)
- 形式: JSON(ノード配列+接続配列)
- 層: 演奏のみ。楽譜という概念がない

## 「さくら」のパッチ

メロディ sequencer → 三角波 osc → gain(LFO で音量を 0.25Hz で揺らす)
と、ベース sequencer → 矩形波 osc → gain 0.35 を mixer で混ぜ、
3200Hz のローパスを通して output へ。

## 形式の例

```json
{ "format": "dawapp-playground/graph", "bpm": 112,
  "nodes": [ { "id": "seqM", "type": "sequencer", "channel": 0,
               "notes": [ { "start": 0.0, "duration": 1.0,
                            "pitch": 74, "velocity": 96 } ] },
             { "id": "oscM", "type": "osc", "waveform": "triangle" } ],
  "connections": [ { "from": "seqM", "to": "oscM" } ] }
```

## 実行方法

```
moon run cmd/graph_cli -- songs/sakura/graph.json outputs/sakura
```

WAV / MIDI / MusicXML が `outputs/sakura/graph.*` に出る。

## 良かった点

- 「音の通り道」がデータそのもの。エフェクトの差し替えは結線の変更
- 信号種別の検査で、変な結線を評価前に止められる
- 時間がサンプル単位なので、LFO のような連続変化が自然に乗る

## 借金・問題

- ノードが「太い 1 レコード」(全種別分のフィールドを持つ)に
  なった。kind 文字列で分岐するので、型の助けがない。
  ノード種別ごとの型に分けるべきだった
- 曲の全体像(何小節あるか)がグラフから読み取りにくい。
  時間は sequencer の中身に埋まっていて、プロジェクトの
  「長さ」は全 sequencer の最大値でしかない
- 調号・スペルの概念がない。MusicXML は fifths=0 固定で書き、
  音名はシャープ推測。この曲では D#(=E♭)のような誤記が出る
- フィルタは audio.mbt に既製がなかったので 1 ポールを自前実装した

## カバレッジの例外

- `eval.mbt` の未知 kind の分岐(198 行目): validate が先に
  未知 kind を弾くので、評価の match の受け口は到達しない
- `eval.mbt` の AudioFailed(213 行目): tracker の README と同じ理由
- `export.mbt` の MidiFailed(140 行目): pattern の README と同じ理由

## 本物へ持ち帰ること

- グラフは「音響処理の表現」としては強いが、「曲の表現」としては弱い。
  本物ではタイムラインの下にグラフがある(トラックの内部処理として)
  形が自然で、グラフ単独をプロジェクト形式にするのは無理があった
- ノードは種別ごとの型に分けること。文字列 kind は借金になる
