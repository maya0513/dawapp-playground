# テスト曲

各曲の原典ファイル、出典、ライセンス、移植で落とした情報の詳細は
`songs/<曲名>/source/README.md`（と同フォルダの
`import-report.md`）にある。ここは一覧。

| 曲 | フォルダ | 出典 | ライセンス | 役割 |
|---|---|---|---|---|
| さくら（箏メロディ版） | `songs/sakura/` | DaisyField（Archive of Japanese Traditional Music） | パブリックドメイン（転記は Tom Potter 氏が提供） | 全 6 実装共通のテスト曲。14 小節、51 音 |
| さくら（ピアノ編曲版） | `songs/sakura-piano/` | DaisyField、Dittrich 1894 年の編曲 | パブリックドメイン | 両手・多声部・テンポ変化のストレステスト |
| バッハ BWV 269 コラール | `songs/bwv269/` | Mutopia Project | パブリックドメイン | 四声（SATB）のストレステスト |

「さくら」以外の曲は timeline と score の 2 実装に移植してある
（`songs/<曲名>/timeline.json` と `songs/<曲名>/score.json`）。
レンダリング結果は `outputs/<曲名>/` にあるが、
リポジトリに含めていない。必要な場合は CLI で手元で
レンダリングする（出力は git-ignored）。

曲自体はいずれもパブリックドメイン。ライセンス表記は
各出典の版（転記・編曲・データセット）に対するもの。
