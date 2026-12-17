# Markup notation

One statement per line. Attributes are `key=value`. A `#` at
the start of a line, or preceded by a space, starts a
comment, so sharp signs in pitch names survive.

```text
title Sakura
bpm 112
registry instrument koto name=Koto
registry tuning equal name=EqualTemperament
meter at=0 beats=4 unit=4
track Melody instrument=koto pan=-0.15
note D5 at=0 dur=1 vel=100 lyric=sa
note Bb4 at=3 dur=2 art=legato cents=25
entity id=g1 plane=presentation kind=graphic-shape at=0 dur=4 label=arc
link g1 -> n1 kind=aligns
choice id=c1 options=a,b chosen=b
opaque id=o1 format=musicxml payload=xyz
tempo at=52 bpm=96
automation param=volume at=0 value=0.9 interp=linear
```

Statements:

- `title`, `bpm`: project title and headline tempo.
- `track Name instrument=... pan=...`: following notes belong
  to this track until the next `track` line. Instruments the
  renderer knows: `koto` (plucked string), `piano`, `pad`,
  `bass`, `flute`.
- `note Pitch at=beats dur=beats`: pitch is spelled
  (`D5`, `Bb4`, `F#4`). Optional `vel`, `cents`, `art`,
  `lyric`, `id`, `track`. Times are rational beats: `3`,
  `3/2` and `1.5` all work, so tuplets stay exact.
- `entity id=... plane=... kind=... at=... dur=... label=...`:
  anything on any plane. Extra attributes are kept as-is.
  Planes: document, symbolic, body, performance, sound,
  spatial, structure, process, text, presentation,
  annotation.
- `link A -> B kind=...`: alignment, derivation and other
  relations between entities and notes.
- `registry kind id name=... state=...`: kinds are agent,
  instrument, tuning, notation, device, site.
- `choice id=... options=a,b chosen=a`: something the work
  leaves open, and the value a performance fixed.
- `opaque id=... format=... payload=...`: data kept without
  interpretation.
- `tempo at=... bpm=...`, `meter at=... beats=... unit=...`,
  `automation param=... at=... value=... interp=...`.

The parser reports diagnostics with line numbers. Structural
problems (duplicate ids, dangling links, out-of-range
velocity, a chosen value outside its options) come from the
model's lint pass and are reported the same way.
