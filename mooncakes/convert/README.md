# convert

SMF、MusicXML、DAWprojectの入出力。全ての変換器は
損失レポートを返す。

MusicXMLは score-partwise の読み書きと score-timewise の
読み込みに対応する。複数パート、複数声部、複数段、和音、
連符、装飾音、タイ、スラー、奏法、装飾、強弱、wedge、
歌詞の複数verse、ハーモニー、figured bass、調号・拍子・
音部記号・移調楽器、反復とending、D.C.等の再生ジャンプ、
テンポと拍子のマップ、音符IDが境界を越える。記譜情報は
音符レコードに欄が無いため `note-notation` エンティティに
入り、パート・小節・属性要素・方向要素はそれぞれ
エンティティになる。対応付けの詳細は
`musicxml.mbt` の冒頭コメントにある。

レイアウトと彫刻の要素（credit、defaults、ページ・段・
五線のレイアウト、フォント、色、位置属性など）と未知の
要素は、黙って落とさず損失レポートに要素名・属性名で
名指しする。圧縮MusicXML（.mxl）自体は直接読めない。
中身のMusicXMLを取り出してから読む。

実在楽譜とMuseScoreでの確認は `just musicxml-verify` で
行う。MuseScore 3.2.3（aptパッケージをバージョン固定で
展開、本体は未コミット）と、OpenScoreのCC0楽譜
（Schubert「Das Wandern」、Beethoven弦楽四重奏曲第1番
Op.18 No.1、コミット固定で取得、本体は未コミット）を使う。

DAWprojectは、Bitwig Studio、Studio One、Cubaseなどが
プロジェクト交換に使う形式で、ZIPコンテナの中に
project.xmlとmetadata.xmlを持つ。トラック、音符、テンポと
拍子のマップ、音量とパンの自動化、マーカー、オーディオ
クリップの参照、プラグインデバイスとそのパラメータ
（名前・値・範囲）、デバイスに紐付いた状態ファイルが
境界を越える。安定したパラメータIDはDAWprojectが
運ばない。
書き出しは無圧縮のZIPで、読み込みは無圧縮のエントリを
読む。他のDAWが通常書く圧縮エントリは、黙って飛ばさず
損失レポートに名指しする。デバイスの同定が無いプラグイン
状態はファイルとして埋め込まれるが、他のDAWはそれを
読み込めない。その限界もレポートに記録される。
