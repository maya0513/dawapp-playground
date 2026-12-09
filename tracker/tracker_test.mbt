///|
fn err_tag(e : @tracker.TrackerError) -> String {
  match e {
    BadLine(_) => "BadLine"
    BadHeader(_) => "BadHeader"
    BadNote(_) => "BadNote"
    UnknownPattern(_) => "UnknownPattern"
    WrongCellCount(..) => "WrongCellCount"
    AudioFailed(_) => "AudioFailed"
    MidiFailed(_) => "MidiFailed"
  }
}

///|
fn parse_err(text : String) -> String {
  let r : Result[@tracker.Song, @tracker.TrackerError] = Ok(
    @tracker.parse_song(text),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => "ok"
    Err(e) => err_tag(e)
  }
}

///|
const DemoSong : String = "title: Demo\nbpm: 120\nsteps: 8\norder: 0 0\n\npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n"

///|
test "text helpers" {
  @debug.assert_eq(@tracker.split_lines("a\nb\n"), ["a", "b", ""])
  @debug.assert_eq(@tracker.split_lines("a\r\nb"), ["a", "b"])
  @debug.assert_eq(@tracker.split_words("  a  b\tc "), ["a", "b", "c"])
  @debug.assert_eq(@tracker.split_words(""), [])
  @debug.assert_eq(@tracker.trim("  hi\t "), "hi")
  @debug.assert_eq(@tracker.trim("hi"), "hi")
}

///|
test "parse cells" {
  @debug.assert_eq(@tracker.parse_cell("--"), @tracker.Cell::Empty)
  match @tracker.parse_cell("Bb4") {
    @tracker.Cell::Note(token~, midi~) => {
      @debug.assert_eq(token, "Bb4")
      @debug.assert_eq(midi, 70)
    }
    _ => fail("expected note")
  }
  match @tracker.parse_cell("F#3") {
    @tracker.Cell::Note(midi~, ..) => @debug.assert_eq(midi, 54)
    _ => fail("expected note")
  }
  @debug.assert_eq(@tracker.token_spelling("Bb4"), ("B", -1, 4))
  @debug.assert_eq(@tracker.token_spelling("D5"), ("D", 0, 5))
  @debug.assert_eq(@tracker.token_spelling("F#3"), ("F", 1, 3))
}

///|
test "cell parse errors" {
  let bad = ["H4", "D", "D#", "Dx4", "D55", "B9"]
  for token in bad {
    let r : Result[@tracker.Cell, @tracker.TrackerError] = Ok(
      @tracker.parse_cell(token),
    ) catch {
      e => Err(e)
    }
    match r {
      Ok(_) => fail("expected BadNote for \{token}")
      Err(e) => @debug.assert_eq(err_tag(e), "BadNote")
    }
  }
  // "D-" has a non-digit octave.
  let r : Result[@tracker.Cell, @tracker.TrackerError] = Ok(
    @tracker.parse_cell("D-"),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected BadNote")
    Err(e) => @debug.assert_eq(err_tag(e), "BadNote")
  }
}

///|
test "parse song and expand" {
  let song = @tracker.parse_song(DemoSong)
  @debug.assert_eq(song.title(), "Demo")
  @debug.assert_eq(song.bpm(), 120.0)
  @debug.assert_eq(song.steps(), 8)
  @debug.assert_eq(song.patterns().length(), 1)
  @debug.assert_eq(song.order(), [0, 0])
  @debug.assert_eq(@tracker.ticks_per_step(song), 240)
  @debug.assert_eq(@tracker.total_ticks(song), 3840)
  let notes = @tracker.expand(song)
  // Per pattern: melody D5 (2 steps), D5 (2), E5 (4); bass D3 (8).
  @debug.assert_eq(notes.length(), 8)
  @debug.assert_eq(notes[0].pitch(), 74)
  @debug.assert_eq(notes[0].duration(), 480)
  @debug.assert_eq(notes[2].duration(), 960)
  @debug.assert_eq(notes[3].channel(), 1)
  @debug.assert_eq(notes[3].duration(), 1920)
  @debug.assert_eq(notes[4].start(), 1920)
  @debug.assert_eq(notes[0].token(), "D5")
  @debug.assert_eq(notes[0].velocity(), 96)
}

///|
test "parse errors" {
  @debug.assert_eq(parse_err(""), "BadHeader")
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: fast\nsteps: 8\norder: 0\npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "BadHeader",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 3\norder: 0\npattern 0\nM: D5 -- D5\nB: D3 -- --\n",
    ),
    "BadHeader",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: 5\npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "UnknownPattern",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: \npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "BadHeader",
  )
  @debug.assert_eq(parse_err("title: X\nweird line\n"), "BadLine")
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: 0\nM: D5 -- D5 -- E5 -- -- --\n",
    ),
    "BadLine",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: 0\npattern 0\nM: D5 -- D5 --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "WrongCellCount",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: 0\npattern 0\nM: D5 -- D5 -- E5 -- -- --\n",
    ),
    "BadLine",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: 0\npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\npattern 1\nM: D5 -- D5 -- E5 -- -- --\n",
    ),
    "BadLine",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: x\npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "BadHeader",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: x\norder: 0\npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "BadHeader",
  )
}

///|
test "render and exports" {
  let song = @tracker.parse_song(DemoSong)
  let buf = @tracker.render(song)
  @debug.assert_eq(buf.channels, 1)
  if buf.peak() <= 0.0 {
    fail("silence")
  }
  let wav = @tracker.render_wav(song)
  if wav.length() <= 44 {
    fail("wav too small")
  }
  let mid = @tracker.export_midi(song)
  let decoded = @midi.decode(mid)
  @debug.assert_eq(decoded.events.length(), @tracker.midi_events(song).length())
  let xml = @tracker.to_musicxml(song)
  if !xml.contains("<fifths>-1</fifths>") {
    fail("missing key")
  }
  if !xml.contains("<alter>-1</alter>") {
    // DemoSong has no flat notes; add one below instead.
    let song2 = @tracker.parse_song(
      "title: F\nbpm: 120\nsteps: 8\norder: 0\npattern 0\nM: Bb4 -- -- -- -- -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    )
    if !@tracker.to_musicxml(song2).contains("<alter>-1</alter>") {
      fail("missing alter")
    }
  }
}

///|
test "note types" {
  @debug.assert_eq(@tracker.note_type(1920), ("whole", 0))
  @debug.assert_eq(@tracker.note_type(1440), ("half", 1))
  @debug.assert_eq(@tracker.note_type(960), ("half", 0))
  @debug.assert_eq(@tracker.note_type(720), ("quarter", 1))
  @debug.assert_eq(@tracker.note_type(480), ("quarter", 0))
  @debug.assert_eq(@tracker.note_type(360), ("eighth", 1))
  @debug.assert_eq(@tracker.note_type(240), ("eighth", 0))
  @debug.assert_eq(@tracker.note_type(120), ("16th", 0))
  @debug.assert_eq(@tracker.note_type(100), ("quarter", 0))
  @debug.assert_eq(@tracker.xml_escape("a&b"), "a&amp;b")
}

///|
test "midi encode failure" {
  // A hand-built song with an out-of-range pitch cannot come
  // from the parser; encode must still fail cleanly.
  let song = @tracker.Song::new(
    title="F",
    bpm=120.0,
    steps=8,
    patterns=[
      @tracker.Pattern::new(
        melody=[@tracker.Cell::Note(token="X9", midi=200)],
        bass=[@tracker.Cell::Empty],
      ),
    ],
    order=[0],
  )
  let r : Result[Bytes, @tracker.TrackerError] = Ok(@tracker.export_midi(song)) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected MidiFailed")
    Err(e) => @debug.assert_eq(err_tag(e), "MidiFailed")
  }
}

///|
test "expanded note constructors" {
  let n = @tracker.ExpandedNote::new(
    start=1,
    duration=2,
    pitch=3,
    velocity=4,
    channel=1,
    token="D5",
  )
  @debug.assert_eq(n.start(), 1)
  @debug.assert_eq(n.duration(), 2)
  @debug.assert_eq(n.pitch(), 3)
  @debug.assert_eq(n.velocity(), 4)
  @debug.assert_eq(n.channel(), 1)
  @debug.assert_eq(n.token(), "D5")
  let p = @tracker.Pattern::new(melody=[], bass=[])
  @debug.assert_eq(p.melody().length(), 0)
  @debug.assert_eq(p.bass().length(), 0)
}

///|
test "more coverage" {
  match @tracker.parse_cell("C4") {
    @tracker.Cell::Note(midi~, ..) => @debug.assert_eq(midi, 60)
    _ => fail("expected note")
  }
  match @tracker.parse_cell("G4") {
    @tracker.Cell::Note(midi~, ..) => @debug.assert_eq(midi, 67)
    _ => fail("expected note")
  }
  @debug.assert_eq(
    @tracker.render_tone(@oscillator.Waveform::Sine, -1.0, 44100, 4).length(),
    4,
  )
  @debug.assert_eq(@tracker.xml_escape("<a>\"b\""), "&lt;a&gt;&quot;b&quot;")
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 0\nsteps: 8\norder: 0\npattern 0\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "BadHeader",
  )
  @debug.assert_eq(parse_err("title: X\nbpm:\n"), "BadHeader")
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: 0\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "BadLine",
  )
  @debug.assert_eq(
    parse_err(
      "title: X\nbpm: 120\nsteps: 8\norder: 0\npattern 0\nM: D5 -- D5 -- E5 -- -- --\npattern 1\nM: D5 -- D5 -- E5 -- -- --\nB: D3 -- -- -- -- -- -- --\n",
    ),
    "BadLine",
  )
  let song = @tracker.parse_song(
    "title: G\nbpm: 120\nsteps: 8\norder: 0\npattern 0\nM: -- -- D5 -- -- E5 -- --\nB: -- -- -- -- D3 -- -- --\n",
  )
  let xml = @tracker.to_musicxml(song)
  if !xml.contains("<rest/>") {
    fail("missing rest")
  }
  if !xml.contains("<dot/>") {
    fail("missing dot")
  }
}

///|
test "final coverage bits" {
  match @tracker.parse_cell("A4") {
    @tracker.Cell::Note(midi~, ..) => @debug.assert_eq(midi, 69)
    _ => fail("expected note")
  }
  @debug.assert_eq(@tracker.xml_escape("it's"), "it&apos;s")
  // A fully empty bass row produces a whole-measure rest.
  let song = @tracker.parse_song(
    "title: E\nbpm: 120\nsteps: 8\norder: 0\npattern 0\nM: D5 -- -- -- -- -- -- --\nB: -- -- -- -- -- -- -- --\n",
  )
  let xml = @tracker.to_musicxml(song)
  if !xml.contains("<duration>1920</duration>") {
    fail("missing whole rest")
  }
}
