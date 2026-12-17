# 変更履歴

## 未リリース

- 82項目カタログを手書きラベルから実測判定に変更
  （typed 9、partial 29、preserved-only 44、missing 0）。
  カタログは `mooncakes/catalog` に移動
- マークアップの往復で発音（`midi=`）が落ちないようにした
- 損失レポートが automation、links、registries、
  tempo/meterマップの脱落も名指しするようにした

## 0.2.0

- レジストリ、型付き選択、不透明ペイロード、正確な
  有理数時間を持つ11の面の内部表現
- パーサ、診断、往復変換を持つマークアップ記法
- 損失レポート付きのSMFとMusicXMLの変換器
- 合成音色とWAVレンダリング
- 性質テスト付きの編集操作
- 適応音楽、空間音声、反例の実験
- LLM操作性の採点器と実験
- WAV、MP3、MP4、MIDI、MusicXMLのレンダリング付き
  テスト曲
