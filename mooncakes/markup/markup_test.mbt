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

///|
test "track declaration is not modal" {
  // Every track declared first, notes grouped by part and
  // naming their track: the pattern that used to collapse
  // into the last declared track.
  let result = @markup.parse(
    "title T\n" +
    "track Melody instrument=koto\n" +
    "track Bass instrument=bass\n" +
    "track Pad instrument=pad\n" +
    "note D5 track=Melody at=0 dur=2\n" +
    "note C5 track=Melody at=2 dur=1\n" +
    "note D3 track=Bass at=0 dur=4\n" +
    "note D4 track=Pad at=0 dur=4\n",
  )
  @debug.assert_eq(result.diagnostics.length(), 0)
  @debug.assert_eq(result.project.notes[0].track, "Melody")
  @debug.assert_eq(result.project.notes[1].track, "Melody")
  @debug.assert_eq(result.project.notes[2].track, "Bass")
  @debug.assert_eq(result.project.notes[3].track, "Pad")
  // The same shape without track= is diagnosed per note
  // instead of silently landing on Pad.
  let ambiguous = @markup.parse(
    "track Melody instrument=koto\n" +
    "track Bass instrument=bass\n" +
    "track Pad instrument=pad\n" +
    "note D5 at=0 dur=2\n" +
    "note D3 at=0 dur=4\n",
  )
  @debug.assert_eq(ambiguous.diagnostics.length(), 2)
  @debug.assert_eq(ambiguous.project.notes[0].track, "")
  @debug.assert_eq(ambiguous.project.notes[1].track, "")
}

///|
test "track omission only when unambiguous" {
  // One declared track: omission means that track, wherever
  // the declaration stands.
  let sole = @markup.parse("note C4 at=0 dur=1\ntrack Piano instrument=piano\n")
  @debug.assert_eq(sole.diagnostics.length(), 0)
  @debug.assert_eq(sole.project.notes[0].track, "Piano")
  // No declared track: Main, as before.
  let none = @markup.parse("note C4 at=0 dur=1\n")
  @debug.assert_eq(none.diagnostics.length(), 0)
  @debug.assert_eq(none.project.notes[0].track, "Main")
  // Naming an undeclared track is a diagnostic.
  let undeclared = @markup.parse(
    "track Piano instrument=piano\nnote C4 track=Organ at=0 dur=1\n",
  )
  @debug.assert_eq(undeclared.diagnostics.length(), 1)
  @debug.assert_eq(undeclared.project.notes[0].track, "Organ")
}

///|
test "duplicate track declaration is diagnosed" {
  let result = @markup.parse(
    "track Piano instrument=piano\ntrack Piano instrument=piano\nnote C4 at=0 dur=1\n",
  )
  @debug.assert_eq(result.project.notes[0].track, "Piano")
  @debug.assert_eq(result.diagnostics.length(), 1)
}

///|
test "quoted values round trip" {
  let text = "title Quoted\n" +
    "track \"Grand Piano\" instrument=\"grand piano\" pan=0\n" +
    "note C4 track=\"Grand Piano\" at=0 dur=1 lyric=\"a tempo #1\"\n" +
    "entity id=e1 plane=annotation kind=words at=0 dur=0 label=\"rit. e dim.\" note=\"x=y\"\n" +
    "opaque id=o1 format=rights payload=\"all rights reserved\"\n"
  let first = @markup.parse(text)
  @debug.assert_eq(first.diagnostics.length(), 0)
  @debug.assert_eq(first.project.notes[0].track, "Grand Piano")
  @debug.assert_eq(first.project.notes[0].lyric, "a tempo #1")
  let second = @markup.parse(@markup.to_markup(first.project))
  @debug.assert_eq(second.diagnostics.length(), 0)
  @debug.assert_eq(second.project.notes[0].track, "Grand Piano")
  @debug.assert_eq(second.project.notes[0].lyric, "a tempo #1")
  @debug.assert_eq(
    second.project.opaque_items[0].payload,
    "all rights reserved",
  )
  let mut label = ""
  for entity in second.project.entities {
    if entity.kind == "words" {
      label = entity.label
      @debug.assert_eq(entity.attr("note"), "x=y")
    }
  }
  @debug.assert_eq(label, "rit. e dim.")
}

///|
test "quoted escapes and trailing comments" {
  let text = "title Escapes\n" +
    "track Main bare-token\n" +
    "note C4 track=Main at=0 dur=1 lyric=\"say \\\"hi\\\" \\\\ now\" # comment\n" +
    "entity id=e1 plane=annotation kind=words at=0 dur=0 label=\"a\\\"b\" bare\n"
  let parsed = @markup.parse(text)
  @debug.assert_eq(parsed.project.notes[0].lyric, "say \"hi\" \\ now")
  let second = @markup.parse(@markup.to_markup(parsed.project))
  @debug.assert_eq(second.project.notes[0].lyric, "say \"hi\" \\ now")
  @debug.assert_eq(second.project.entities[1].label, "a\"b")
}

///|
test "quoted equals in entity attribute" {
  let parsed = @markup.parse(
    "entity id=e1 plane=annotation kind=words at=0 dur=0 label=\"a=b\" note=\"x=y\"\n",
  )
  @debug.assert_eq(parsed.project.entities[0].label, "a=b")
  @debug.assert_eq(parsed.project.entities[0].attr("note"), "x=y")
}

///|
test "quoted bare token" {
  let parsed = @markup.parse(
    "entity id=e1 plane=annotation kind=words at=0 dur=0 \"a=b\"\n",
  )
  @debug.assert_eq(parsed.project.entities.length(), 1)
}
