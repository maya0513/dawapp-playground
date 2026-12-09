///|
fn err_tag(e : @generative.GenError) -> String {
  match e {
    InvalidJson(_) => "InvalidJson"
    MissingField(_) => "MissingField"
    WrongType(_) => "WrongType"
    InvalidValue(name~, ..) => "InvalidValue:" + name
    UnknownPhrase(_) => "UnknownPhrase"
    BadPitch(_) => "BadPitch"
    BadChord(_) => "BadChord"
    PhraseLength(_) => "PhraseLength"
    AudioFailed(_) => "AudioFailed"
    MidiFailed(_) => "MidiFailed"
  }
}

///|
fn parse_err(text : String) -> String {
  let r : Result[@generative.Project, @generative.GenError] = Ok(
    @generative.parse_project(text),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => "ok"
    Err(e) => err_tag(e)
  }
}

///|
const DemoJson : String = "{\"format\":\"dawapp-playground/generative\",\"title\":\"Demo\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":2},{\"note\":\"D5\",\"len\":2},{\"note\":\"E5\",\"len\":4}]]},\"arrangement\":[\"A\",\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"},{\"root\":\"G\",\"quality\":\"Major\"}]}"

///|
test "parse expand generate" {
  let p = @generative.parse_project(DemoJson)
  @debug.assert_eq(p.title(), "Demo")
  @debug.assert_eq(p.bpm(), 112.0)
  @debug.assert_eq(p.phrases().length(), 1)
  @debug.assert_eq(p.phrases()[0].id(), "A")
  @debug.assert_eq(p.phrases()[0].bars().length(), 1)
  @debug.assert_eq(p.arrangement(), ["A", "A"])
  @debug.assert_eq(p.harmony().length(), 2)
  @debug.assert_eq(p.harmony()[0].root(), "D")
  @debug.assert_eq(p.harmony()[0].quality(), "Minor")
  @debug.assert_eq(@generative.total_bars(p), 2)
  @debug.assert_eq(@generative.total_ticks(p), 3840)
  @debug.assert_eq(@generative.find_phrase(p, "A").id(), "A")
  let notes = @generative.expand(p)
  // Per bar: melody 3 + bass 1 + pad 2 stabs x 3 tones = 10.
  // Bar 2 is the last bar: + 7 scale notes (8th is the octave,
  // still < 8 indices 0..7 -> 8 notes; see generate_harmony).
  let melody = notes.filter(fn(n) { n.channel() == 0 })
  @debug.assert_eq(melody.length(), 6)
  @debug.assert_eq(melody[0].pitch(), 74)
  @debug.assert_eq(melody[0].generated(), false)
  @debug.assert_eq(melody[0].token(), "D5")
  @debug.assert_eq(melody[2].duration(), 960)
  let bass = notes.filter(fn(n) { n.channel() == 1 })
  @debug.assert_eq(bass.length(), 2)
  @debug.assert_eq(bass[0].pitch(), 38)
  @debug.assert_eq(bass[0].generated(), true)
  @debug.assert_eq(bass[1].pitch(), 43)
  let generated = notes.filter(fn(n) { n.generated() })
  if generated.length() <= 10 {
    fail("expected generated harmony notes")
  }
  // Accessors.
  let pn = @generative.PhraseNote::new(note="D5", len=2)
  @debug.assert_eq(pn.note(), "D5")
  @debug.assert_eq(pn.len(), 2)
  let hb = @generative.HarmonyBar::new(root="D", quality="Minor")
  @debug.assert_eq(hb.root(), "D")
  let en = @generative.ExpandedNote::new(
    start=1,
    duration=2,
    pitch=3,
    velocity=4,
    channel=2,
    token="F4",
    generated=true,
  )
  @debug.assert_eq(en.start(), 1)
  @debug.assert_eq(en.duration(), 2)
  @debug.assert_eq(en.pitch(), 3)
  @debug.assert_eq(en.velocity(), 4)
  @debug.assert_eq(en.channel(), 2)
  @debug.assert_eq(en.token(), "F4")
  @debug.assert_eq(en.generated(), true)
}

///|
test "qualities and pitches" {
  @debug.assert_eq(
    @generative.parse_quality("Major"),
    @chord.ChordQuality::Major,
  )
  @debug.assert_eq(
    @generative.parse_quality("Dominant7"),
    @chord.ChordQuality::Dominant7,
  )
  @debug.assert_eq(
    @generative.parse_quality("Minor7"),
    @chord.ChordQuality::Minor7,
  )
  @debug.assert_eq(
    @generative.parse_quality("Major7"),
    @chord.ChordQuality::Major7,
  )
  let r : Result[@chord.ChordQuality, @generative.GenError] = Ok(
    @generative.parse_quality("Sus4"),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected BadChord")
    Err(e) => @debug.assert_eq(err_tag(e), "BadChord")
  }
  @debug.assert_eq(@generative.parse_pitch("Bb4").midi_number(), 70)
  let r2 : Result[@pitch.Pitch, @generative.GenError] = Ok(
    @generative.parse_pitch("H4"),
  ) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("expected BadPitch")
    Err(e) => @debug.assert_eq(err_tag(e), "BadPitch")
  }
}

///|
test "json roundtrip" {
  let p = @generative.parse_project(DemoJson)
  let again = @generative.parse_project(@generative.project_to_json(p))
  @debug.assert_eq(again.title(), p.title())
  @debug.assert_eq(again.arrangement(), p.arrangement())
  @debug.assert_eq(again.harmony(), p.harmony())
  @debug.assert_eq(again.phrases().length(), p.phrases().length())
}

///|
test "parse errors" {
  @debug.assert_eq(parse_err("{"), "InvalidJson")
  @debug.assert_eq(parse_err("[]"), "WrongType")
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"x\",\"title\":\"t\",\"bpm\":112,\"phrases\":{},\"arrangement\":[],\"harmony\":[]}",
    ),
    "InvalidValue:format",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"bpm\":112,\"phrases\":{},\"arrangement\":[],\"harmony\":[]}",
    ),
    "MissingField",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":0,\"phrases\":{},\"arrangement\":[],\"harmony\":[]}",
    ),
    "InvalidValue:bpm",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":\"fast\",\"phrases\":{},\"arrangement\":[],\"harmony\":[]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{},\"arrangement\":[\"A\"],\"harmony\":[]}",
    ),
    "InvalidValue:phrases",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":2}]]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"}]}",
    ),
    "PhraseLength",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":8}]]},\"arrangement\":[\"B\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"}]}",
    ),
    "UnknownPhrase",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":8}]]},\"arrangement\":[\"A\"],\"harmony\":[]}",
    ),
    "InvalidValue:harmony",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":0}]]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"}]}",
    ),
    "InvalidValue:note.len",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"H5\",\"len\":8}]]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"}]}",
    ),
    "BadPitch",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":8}]]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Sus4\"}]}",
    ),
    "BadChord",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"}]}",
    ),
    "InvalidValue:phrase",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":8}]]},\"arrangement\":[],\"harmony\":[]}",
    ),
    "InvalidValue:arrangement",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":[],\"arrangement\":[\"A\"],\"harmony\":[]}",
    ),
    "WrongType",
  )
}

///|
test "expand errors from hand-built projects" {
  // A phrase note whose pitch is out of MIDI range.
  let p = @generative.Project::new(
    title="X",
    bpm=112.0,
    phrases=[
      @generative.PhraseDef::new(id="A", bars=[
        [@generative.PhraseNote::new(note="Cb-1", len=8)],
      ]),
    ],
    arrangement=["A"],
    harmony=[@generative.HarmonyBar::new(root="D", quality="Minor")],
  )
  let r : Result[Array[@generative.ExpandedNote], @generative.GenError] = Ok(
    @generative.expand(p),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected BadPitch")
    Err(e) => @debug.assert_eq(err_tag(e), "BadPitch")
  }
  // Unknown phrase in arrangement (total_bars path).
  let p2 = @generative.Project::new(
    title="X",
    bpm=112.0,
    phrases=[],
    arrangement=["ZZ"],
    harmony=[],
  )
  let r2 : Result[Int32, @generative.GenError] = Ok(@generative.total_ticks(p2)) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("expected UnknownPhrase")
    Err(e) => @debug.assert_eq(err_tag(e), "UnknownPhrase")
  }
  // Harmony count mismatch in expand.
  let p3 = @generative.Project::new(
    title="X",
    bpm=112.0,
    phrases=[
      @generative.PhraseDef::new(id="A", bars=[
        [@generative.PhraseNote::new(note="D5", len=8)],
      ]),
    ],
    arrangement=["A"],
    harmony=[],
  )
  let r3 : Result[Array[@generative.ExpandedNote], @generative.GenError] = Ok(
    @generative.expand(p3),
  ) catch {
    e => Err(e)
  }
  match r3 {
    Ok(_) => fail("expected InvalidValue")
    Err(e) => @debug.assert_eq(err_tag(e), "InvalidValue:harmony")
  }
  // A chord whose notes leave the MIDI range (root Cb).
  let p4 = @generative.Project::new(
    title="X",
    bpm=112.0,
    phrases=[
      @generative.PhraseDef::new(id="A", bars=[
        [@generative.PhraseNote::new(note="D5", len=8)],
      ]),
    ],
    arrangement=["A"],
    harmony=[@generative.HarmonyBar::new(root="H", quality="Minor")],
  )
  let r4 : Result[Array[@generative.ExpandedNote], @generative.GenError] = Ok(
    @generative.expand(p4),
  ) catch {
    e => Err(e)
  }
  match r4 {
    Ok(_) => fail("expected an error")
    Err(e) => @debug.assert_eq(err_tag(e), "BadPitch")
  }
}

///|
test "render and exports" {
  let p = @generative.parse_project(DemoJson)
  let buf = @generative.render(p)
  if buf.peak() <= 0.0 {
    fail("silence")
  }
  if @generative.render_wav(p).length() <= 44 {
    fail("wav too small")
  }
  @debug.assert_eq(
    @generative.render_tone(@oscillator.Waveform::Sine, -1.0, 44100, 4).length(),
    4,
  )
  let mid = @generative.export_midi(p)
  @debug.assert_eq(
    @midi.decode(mid).events.length(),
    @generative.midi_events(p).length(),
  )
  let xml = @generative.to_musicxml(p)
  if !xml.contains("<chord/>") {
    fail("pad chords must use chord tags")
  }
  if !xml.contains("Generated bass") {
    fail("missing generated part name")
  }
  if !xml.contains("<step>F</step>") {
    fail("missing F pad tone")
  }
  @debug.assert_eq(@generative.decompose_spelling("Bb4"), ("B", -1, 4))
  @debug.assert_eq(@generative.decompose_spelling("F#3"), ("F", 1, 3))
  @debug.assert_eq(@generative.decompose_spelling("C-1"), ("C", 0, -1))
  @debug.assert_eq(@generative.decompose_spelling("G"), ("G", 0, 4))
  @debug.assert_eq(@generative.note_type(1440), ("half", 1))
  @debug.assert_eq(@generative.note_type(100), ("quarter", 0))
  @debug.assert_eq(@generative.xml_escape("a&b"), "a&amp;b")
}

///|
test "coverage extras: types escapes dotted chord sharps" {
  // WrongType at three different helper depths.
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":5},\"arrangement\":[\"A\"],\"harmony\":[]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":5,\"len\":8}]]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"}]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/generative\",\"title\":\"t\",\"bpm\":112,\"phrases\":{\"A\":[[{\"note\":\"D5\",\"len\":\"8\"}]]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"D\",\"quality\":\"Minor\"}]}",
    ),
    "WrongType",
  )
  // XML escaping of the title, including < and quotes.
  let p = @generative.Project::new(
    title="a<b\"c",
    bpm=112.0,
    phrases=[
      @generative.PhraseDef::new(id="A", bars=[
        [@generative.PhraseNote::new(note="D5", len=8)],
      ]),
    ],
    arrangement=["A"],
    harmony=[@generative.HarmonyBar::new(root="F#", quality="Major")],
  )
  let xml = @generative.to_musicxml(p)
  if !xml.contains("a&lt;b&quot;c") {
    fail("title must be escaped")
  }
  if !xml.contains("<alter>1</alter>") {
    fail("F# major pad must contain sharps")
  }
  // Dotted durations in note_type.
  @debug.assert_eq(@generative.note_type(720), ("quarter", 1))
  @debug.assert_eq(@generative.note_type(360), ("eighth", 1))
  @debug.assert_eq(@generative.note_type(120), ("16th", 0))
  // A len-3 melody note (720 ticks) produces a <dot/>.
  let p2 = @generative.Project::new(
    title="Dots",
    bpm=112.0,
    phrases=[
      @generative.PhraseDef::new(id="A", bars=[
        [
          @generative.PhraseNote::new(note="D5", len=3),
          @generative.PhraseNote::new(note="E5", len=5),
        ],
      ]),
    ],
    arrangement=["A"],
    harmony=[@generative.HarmonyBar::new(root="D", quality="Minor")],
  )
  if !@generative.to_musicxml(p2).contains("<dot/>") {
    fail("len-3 note must be dotted in xml")
  }
}

///|
test "coverage extras 2: escape all" {
  @debug.assert_eq(@generative.xml_escape("a&b'c>d"), "a&amp;b&apos;c&gt;d")
}
