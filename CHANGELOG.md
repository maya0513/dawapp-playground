# Changelog

## 0.1.0

最初の公開状態。内容は次の通り。

- 6 つの独立したヘッドレス DAW 実験（timeline / tracker /
  score / pattern / graph / generative）。各実験は曲ファイルを
  読み込み、WAV / MIDI / MusicXML を書き出す
- 全実装共通のテスト曲「さくら」（DaisyField、パブリック
  ドメイン）と、timeline / score への実在曲の移植
- timeline / score / tracker の編集操作
  （移調、クオンタイズ、ヒューマナイズ、分割、結合、
  コピーオンライト）
- timeline のテンポマップ・拍子マップ、SMF format 1 書き出し、
  FX チェーン（equal-power パン、ローパス、ディレイ）
- LLM 操作性実験の記録（docs/llm-operability.md）
- 比較と所見のドキュメント（docs/comparison.md、
  docs/findings.md、docs/test-pieces.md）
