///|
fn demo() -> @ir.Project {
  let mut p = @ir.Project::empty("Demo & <Test>")
  p = {
    ..p,
    bpm: 112.0,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="D5",
        midi=74,
        lyric="sa",
      ),
      @ir.Note::new(
        id="n2",
        track="Melody",
        start=@ir.Rational::from_int(1),
        duration=@ir.Rational::new(1, 2),
        spelled="Bb4",
        midi=70,
        cents=30.0,
        articulation="staccato",
      ),
      @ir.Note::new(
        id="n3",
        track="Bass",
        start=@ir.Rational::from_int(2),
        duration=@ir.Rational::from_int(2),
        spelled="D3",
        midi=50,
      ),
    ],
    entities: [
      {
        id: "p1",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("state", "down")],
      },
    ],
    choices: [{ id: "c1", options: ["a", "b"], chosen: "", }],
    opaque_items: [{ id: "o1", format: "x", payload: "y", }],
    tempo_map: [{ at: @ir.Rational::from_int(4), bpm: 72.0, }],
    meter_map: [{ at: @ir.Rational::from_int(0), beats: 4, unit: 4, }],
  }
  p
}

///|
test "smf round trip" {
  let (bytes, report) = @convert.export_smf(demo())
  @debug.assert_eq(bytes.length() > 14, true)
  @debug.assert_eq(report.dropped.length() >= 2, true)
  let (back, import_report) = @convert.import_smf(bytes)
  @debug.assert_eq(back.notes.length(), 3)
  @debug.assert_eq(back.notes[0].midi, 74)
  @debug.assert_eq(import_report.preserved.length() > 0, true)
  let (empty, bad) = @convert.import_smf(b"not midi")
  @debug.assert_eq(empty.notes.length(), 0)
  @debug.assert_eq(bad.dropped.length(), 1)
  @debug.assert_eq(@convert.spelled_of_midi(60), "C4")
  @debug.assert_eq(@convert.spelled_of_midi(70), "A#4")
}

///|
test "musicxml round trip" {
  let (xml, report) = @convert.export_musicxml(demo())
  @debug.assert_eq(report.format, "MusicXML")
  let (back, _) = @convert.import_musicxml(xml)
  // two parts flattened: melody notes then bass note
  @debug.assert_eq(back.notes.length(), 3)
  @debug.assert_eq(back.notes[0].spelled, "D5")
  @debug.assert_eq(back.notes[0].lyric, "sa")
  @debug.assert_eq(back.notes[1].spelled, "Bb4")
  @debug.assert_eq(back.notes[1].midi, 70)
}

///|
test "more converter branches" {
  let mut p = demo()
  p = {
    ..p,
    registries: [
      {
        id: "koto",
        kind: @ir.RegistryKind::Instrument,
        name: "Koto",
        state: "",
      },
    ],
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="F#4",
        midi=66,
      ),
      @ir.Note::new(
        id="n2",
        track="Melody",
        start=@ir.Rational::from_int(1),
        duration=@ir.Rational::from_int(1),
        spelled="C",
        midi=60,
      ),
    ],
  }
  let (_, report) = @convert.export_smf(p)
  @debug.assert_eq(report.dropped.length() >= 3, true)
  let (xml, _) = @convert.export_musicxml(p)
  let (back, _) = @convert.import_musicxml(xml)
  @debug.assert_eq(back.notes[0].spelled, "F#4")
  let (imported, _) = @convert.import_musicxml(
    "<score-partwise><part><measure><note><pitch><step>E</step><octave>4</octave></pitch><duration>480</duration></note><note><pitch><step>X</step><octave>4</octave></pitch><duration>480</duration></note></measure></part></score-partwise>",
  )
  @debug.assert_eq(imported.notes.length(), 2)
  @debug.assert_eq(imported.notes[0].midi, 64)
}

///|
test "smf note-on velocity zero closes the note" {
  // Format 0, PPQ 480: note on C4, then note on velocity 0
  // one beat later instead of a note off.
  let bytes = Bytes::from_array([
    b'M', b'T', b'h', b'd', 0, 0, 0, 6, 0, 0, 0, 1, 0x01, 0xE0, b'M', b'T', b'r',
    b'k', 0, 0, 0, 13, 0, 0x90, 60, 100, 0x83, 0x60, 0x90, 60, 0, 0, 0xFF, 0x2F,
    0,
  ])
  let (back, _) = @convert.import_smf(bytes)
  @debug.assert_eq(back.notes.length(), 1)
  @debug.assert_eq(back.notes[0].midi, 60)
  @debug.assert_eq(back.notes[0].duration, @ir.Rational::from_int(1))
}

///|
test "musicxml defensive branches" {
  // A spelled pitch with no octave digit exports as octave 4.
  let mut p = demo()
  p = {
    ..p,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C#",
        midi=61,
      ),
    ],
  }
  let (xml, _) = @convert.export_musicxml(p)
  let (back, _) = @convert.import_musicxml(xml)
  @debug.assert_eq(back.notes[0].spelled, "C#4")
  // Steps G, A and B.
  let (imported, _) = @convert.import_musicxml(
    "<score-partwise><part><measure><note><pitch><step>G</step><octave>4</octave></pitch><duration>480</duration></note><note><pitch><step>A</step><octave>4</octave></pitch><duration>480</duration></note><note><pitch><step>B</step><octave>4</octave></pitch><duration>480</duration></note></measure></part></score-partwise>",
  )
  @debug.assert_eq(imported.notes[0].midi, 67)
  @debug.assert_eq(imported.notes[1].midi, 69)
  @debug.assert_eq(imported.notes[2].midi, 71)
  // A chunk too short to contain a rest tag.
  let (short, _) = @convert.import_musicxml("<note>x")
  @debug.assert_eq(short.notes.length(), 1)
}
