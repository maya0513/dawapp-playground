# テスト曲その1「さくら」の出典

このフォルダには、テスト曲の原典ファイルをそのまま置いてある。

## 出典

- サイト: DaisyField(Archive of Japanese Traditional Music)
  https://www.daisyfield.com/
- 使ったファイル:
  - `NGS04-Sakura-Koto.xml`(箏のメロディのみの MusicXML)
    https://www.daisyfield.com/music/jpm/xml/NGS04-Sakura-Koto.xml
  - `NGS04-Sakura-Koto.mid`(同じ曲の MIDI)
    https://www.daisyfield.com/music/jpm/mid/NGS04-Sakura-Koto.mid
  - `NGS04-Sakura-Piano.xml`(Dittrich 1894 年のピアノ編曲。今回は使わず、将来の楽譜寄りテスト用に保管)
    https://www.daisyfield.com/music/jpm/xml/NGS04-Sakura-Piano.xml
- 権利: このアーカイブの転記は、Tom Potter 氏がパブリックドメインに提供したもの。
  MusicXML ファイル内にも "Transcription donated to the public domain, 2006 by Tom Potter" と書かれている。

## 「さくら」について

「さくら」は日本の伝統的な歌で、箏の練習曲としても知られる。
ここで使うのは箏版のメロディのみの版で、14 小節、4/4 拍子、ニ短調相当
(調号はフラット 1 つ)、テンポは四分音符 = 112。

## なぜメロディのみの版か

6 つの実装すべてで「同じメロディ」を表現して比べるのが目的なので、
全実装に共通する土台としてメロディのみの版を正本にした。
ピアノ編曲版は音が多く、実装ごとの表現力の差ではなく編曲の差が出てしまう。
ピアノ版は、将来「楽譜モデル」を深く試すときの候補として保管してある。

## メロディの取り出し方

メロディの音列(音高・長さ)は、このフォルダの MusicXML から機械的に取り出した。
記憶で再現したものではない。取り出した表は `tools/gen_songs.py` の `BARS` が正本で、
各実装の曲ファイルはそこから生成した。

注意点が 2 つある。

1. 原典 MIDI には、テンポがわずかに揺れる演奏表現(112 BPM の前後で微妙に変化)が入っている。
   この実験では全実装とも一定の 112 BPM で扱い、揺れは再現していない。
   「楽譜のテンポ」と「演奏のテンポ」が別物だという実例として、docs/findings.md に記録した。
2. 原典 MusicXML は MusicXML 1.0(Finale 2005 の出力)。この実験の書き出しは MusicXML 4.0。
