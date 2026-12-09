# テスト曲その2「さくら」ピアノ編曲版(DaisyField)の出典

- サイト: DaisyField (Archive of Japanese Traditional Music) https://www.daisyfield.com/
- ファイル: NGS04-Sakura-Piano.xml / .mid
  https://www.daisyfield.com/music/jpm/xml/NGS04-Sakura-Piano.xml
  https://www.daisyfield.com/music/jpm/mid/NGS04-Sakura-Piano.mid
- 内容: Rudolf Dittrich 1894 年のピアノ編曲。1 パート、2 段譜、4 声部、
  和音 183 音、装飾音符(グレースノート)6 音。調号はフラット 1 つ、4/4。
- テンポは 1 つではない: 第2小節で 100、第20小節で 108、第24小節で 72
  (rit.)というテンポマップが XML に入っている。Phase 1 の両モデルは
  テンポを 1 つしか持てないため、移植では最初の 100 を採用し、
  残りは捨てた(捨てた事実をここに記録する)。
- 権利: 転記は Tom Potter 氏がパブリックドメインに提供(ファイル内にも明記)。
- 取り込み: tools/import_p2.py が XML から機械的に取り出した。
  グレースノートは長さを持たないため両モデルとも表現できず、6 音を
  落とした(import-report.md 参照)。声部内の和音は score では
  モノフォニックなレーンに分解した(声部 1 つが最大 4 レーンになった)。
