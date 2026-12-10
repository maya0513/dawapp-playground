# tools

曲ファイルの生成・変換に使う開発用 Python スクリプト。
MoonBit コードからは import されず、実行時の依存ではない。
生成済みの曲ファイルはリポジトリにコミットしてあるので、
通常のビルドやレンダリングにこれらは要らない。

- `gen_sakura.py` — 「さくら」の各形式ファイル
  （`songs/sakura/{timeline,score,pattern,graph,generative}.json`
  と `sample.wav`）を、原典 MusicXML から取り出した旋律表から
  生成する。tracker 形式（`songs/sakura/tracker.txt`）は手書き。
  実行すると上記ファイルを上書きする（現状では再生成しても
  差分は出ない）
- `import_pieces.py` — ダウンロードした原典ファイル
  （MIDI / MusicXML）を timeline JSON と score JSON に
  機械変換する。音はすべて `songs/<曲名>/source/` の
  ファイルから来ており、記憶で再現したものはない。
  使い方と曲ごとの扱いはスクリプト冒頭の docstring と
  各曲の `source/import-report.md` を参照
