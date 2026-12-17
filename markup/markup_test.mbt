///|
const SAMPLE : String = "title Sakura\n" +
  "bpm 112\n" +
  "# a comment\n" +
  "registry instrument koto name=Koto\n" +
  "meter at=0 beats=4 unit=4\n" +
  "track Melody instrument=koto pan=0\n" +
  "note D5 at=0 dur=1 vel=96 lyric=sa\n" +
  "note F#4 at=1 dur=1/2\n" +
  "note Bb4 at=3/2 dur=2 art=legato cents=25\n" +
  "entity id=g1 plane=presentation kind=graphic-shape at=0 dur=4 label=arc shape=curve\n" +
  "link g1 -> n1 kind=aligns\n" +
  "choice id=c1 options=a,b chosen=b\n" +
  "opaque id=o1 format=musicxml payload=xyz\n" +
  "tempo at=8 bpm=72\n" +
  "automation param=volume at=0 value=0.8 interp=linear\n"

///|
test "parse markup" {
  let result = @markup.parse(SAMPLE)
  @debug.assert_eq(result.diagnostics.length(), 0)
  @debug.assert_eq(result.project.title, "Sakura")
  @debug.assert_eq(result.project.notes.length(), 3)
  @debug.assert_eq(result.project.notes[1].midi, 66)
  @debug.assert_eq(result.project.notes[2].midi, 70)
  @debug.assert_eq(result.project.notes[2].cents, 25.0)
  @debug.assert_eq(result.project.entities.length(), 2)
  @debug.assert_eq(result.project.links.length(), 1)
  @debug.assert_eq(result.project.choices[0].chosen, "b")
  @debug.assert_eq(result.project.opaque_items[0].payload, "xyz")
  @debug.assert_eq(result.project.tempo_map.length(), 1)
  @debug.assert_eq(result.project.meter_map.length(), 1)
  @debug.assert_eq(result.project.automation.length(), 1)
  @debug.assert_eq(result.project.registries.length(), 1)
}

///|
test "markup round trip" {
  let first = @markup.parse(SAMPLE)
  let text = @markup.to_markup(first.project)
  let second = @markup.parse(text)
  @debug.assert_eq(second.diagnostics.length(), 0)
  @debug.assert_eq(second.project.notes.length(), first.project.notes.length())
  @debug.assert_eq(second.project.notes[2].spelled, "Bb4")
  @debug.assert_eq(
    second.project.entities.length(),
    first.project.entities.length(),
  )
  @debug.assert_eq(second.project.choices.length(), 1)
  @debug.assert_eq(second.project.opaque_items.length(), 1)
}

///|
test "diagnostics" {
  let result = @markup.parse(
    "bpm fast\nnote H9 at=0 dur=1\nentity id=e1 plane=nowhere kind=x\nlink a b\nregistry bogus x\ntempo at=0 bpm=fast\nfrobnicate now\n",
  )
  @debug.assert_eq(result.diagnostics.length() >= 6, true)
  @debug.assert_eq(@markup.midi_of_spelled("C4"), Some(60))
  @debug.assert_eq(@markup.midi_of_spelled("C"), None)
  @debug.assert_eq(@markup.midi_of_spelled("H4"), None)
  @debug.assert_eq(@markup.midi_of_spelled("Cx"), None)
}

///|
test "more markup branches" {
  let result = @markup.parse(
    "title Two Words Here\nnote C4 at=soon dur=1\nmeter at=0\nautomation param=volume at=0 value=loud\nnote D4 at=0 dur=0\n",
  )
  @debug.assert_eq(result.project.title, "Two Words Here")
  @debug.assert_eq(result.project.meter_map[0].beats, 4)
  @debug.assert_eq(result.diagnostics.length() >= 1, true)
}
