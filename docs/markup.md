# マークアップ記法

1行に1文。属性は `key=value`。行頭の `#`、または
空白に続く `#` がコメントを始めるため、音名の中の
シャープ記号は残る。

```text
title Sakura
bpm 112
registry instrument koto name=Koto
registry tuning equal name=EqualTemperament
meter at=0 beats=4 unit=4
track Melody instrument=koto pan=-0.15
track Bass instrument=bass pan=0
note D5 track=Melody at=0 dur=1 vel=100 lyric=sa
note Bb4 track=Melody at=3 dur=2 art=legato cents=25
note D3 track=Bass at=0 dur=4
entity id=g1 plane=presentation kind=graphic-shape at=0 dur=4 label=arc
link g1 -> n1 kind=aligns
choice id=c1 options=a,b chosen=b
opaque id=o1 format=musicxml payload=xyz
tempo at=52 bpm=96
automation param=volume at=0 value=0.9 interp=linear
```

文：

- `title`、`bpm`：プロジェクトの題名と代表テンポ。
- `track Name instrument=... pan=...`：トラックの宣言。
  宣言は選択ではないので、宣言の順序や位置で音符の
  所属は変わらない。レンダラが知る楽器は `koto`（撥弦）、
  `piano`、`pad`、`bass`、`flute`。
- `note Pitch track=Name at=beats dur=beats`：音高は綴りで
  書く（`D5`、`Bb4`、`F#4`）。所属トラックは `track=` で
  名指しする。省略できるのは宣言されたトラックが1つだけの
  とき（そのトラック）と、1つも無いとき（`Main`）だけで、
  複数宣言されているのに省略すると診断になる。宣言されて
  いないトラック名も診断になる。任意で `vel`、`cents`、
  `art`、`lyric`、`id`。綴りと発音が食い違う場合は
  `midi=` で発音側のMIDI番号を持つ。時間は有理数の拍で、`3`、
  `3/2`、`1.5` のいずれも使えるため、三連符が正確に保たれる。
- `entity id=... plane=... kind=... at=... dur=... label=...`：
  どの面の何でもよい。追加の属性はそのまま保持される。
  面は document、symbolic、body、performance、sound、
  spatial、structure、process、text、presentation、
  annotation。
- `link A -> B kind=...`：エンティティと音符の間の
  対応付け、派生、その他の関係。
- `registry kind id name=... state=...`：種類は agent、
  instrument、tuning、notation、device、site。
- `choice id=... options=a,b chosen=a`：作品が開いたままに
  するものと、演奏が確定した値。
- `opaque id=... format=... payload=...`：解釈せずに
  保持されるデータ。
- `tempo at=... bpm=...`、`meter at=... beats=... unit=...`、
  `automation param=... at=... value=... interp=...`。

パーサは行番号付きで診断を報告する。構造上の問題
（重複したid、宙に浮いたリンク、範囲外のベロシティ、
選択肢の外の確定値）はモデルのlintパスから来て、
同じ形で報告される。
