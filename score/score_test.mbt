///|
fn err_tag(e : @score.ScoreError) -> String {
  match e {
    InvalidJson(_) => "InvalidJson"
    MissingField(_) => "MissingField"
    WrongType(_) => "WrongType"
    InvalidValue(name~, ..) => "InvalidValue:" + name
    BadDuration(_) => "BadDuration"
    BadPitch(_) => "BadPitch"
    AudioFailed(_) => "AudioFailed"
    MidiFailed(_) => "MidiFailed"
  }
}

///|
fn parse_err(text : String) -> String {
  let r : Result[@score.Project, @score.ScoreError] = Ok(
    @score.parse_project(text),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => "ok"
    Err(e) => err_tag(e)
  }
}

///|
fn dur(text : String) -> @rhythm.Duration raise {
  @score.parse_duration(text)
}

///|
test "durations" {
  @debug.assert_eq(dur("1/4").to_ticks(), 480)
  @debug.assert_eq(dur("1/2").to_ticks(), 960)
  @debug.assert_eq(dur("1/1").to_ticks(), 1920)
  @debug.assert_eq(dur("1/8").to_ticks(), 240)
  @debug.assert_eq(dur("3/8").to_ticks(), 720)
  @debug.assert_eq(@score.duration_text(dur("1/4")), "1/4")
  @debug.assert_eq(@score.duration_text(dur("2/8")), "1/4")
  @debug.assert_eq(@score.duration_text(dur("1/1")), "1/1")
  @debug.assert_eq(@score.duration_text(dur("3/8")), "3/8")
  for bad in ["", "1", "1/", "/4", "1/0", "0/4", "a/b", "1/2/3", "1.5/4"] {
    let r : Result[@rhythm.Duration, @score.ScoreError] = Ok(
      @score.parse_duration(bad),
    ) catch {
      e => Err(e)
    }
    match r {
      Ok(_) => fail("expected BadDuration for \{bad}")
      Err(e) => @debug.assert_eq(err_tag(e), "BadDuration")
    }
  }
}

///|
const DemoJson : String = "{\"format\":\"dawapp-playground/score\",\"title\":\"Demo\",\"bpm\":112,\"fifths\":-1,\"voices\":[{\"name\":\"Melody\",\"instrument\":\"triangle\",\"notes\":[{\"pitch\":\"D5\",\"duration\":\"1/4\"},{\"pitch\":\"Bb4\",\"duration\":\"1/4\"},{\"duration\":\"1/4\",\"rest\":true},{\"pitch\":\"A4\",\"duration\":\"1/2\"}]},{\"name\":\"Drone\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"D3\",\"duration\":\"1/1\"}]}],\"performance\":[{\"index\":3,\"tickOffset\":15,\"velocity\":76}]}"

///|
test "parse and expand two layers" {
  let p = @score.parse_project(DemoJson)
  @debug.assert_eq(p.title(), "Demo")
  @debug.assert_eq(p.bpm(), 112.0)
  @debug.assert_eq(p.fifths(), -1)
  @debug.assert_eq(p.voices().length(), 2)
  @debug.assert_eq(p.voices()[0].name(), "Melody")
  @debug.assert_eq(p.voices()[0].instrument(), "triangle")
  @debug.assert_eq(p.performance().length(), 1)
  @debug.assert_eq(p.performance()[0].index(), 3)
  @debug.assert_eq(p.performance()[0].tick_offset(), 15)
  @debug.assert_eq(p.performance()[0].velocity(), 76)
  // Score layer only: A4 at tick 1440 (after a rest), velocity 96.
  let score_only = @score.expand(p, apply_performance=false)
  @debug.assert_eq(score_only.length(), 4)
  @debug.assert_eq(score_only[2].start(), 1440)
  @debug.assert_eq(score_only[2].velocity(), 96)
  @debug.assert_eq(score_only[0].pitch(), 74)
  @debug.assert_eq(score_only[1].pitch(), 70)
  @debug.assert_eq(score_only[3].voice(), 1)
  @debug.assert_eq(score_only[3].velocity(), 72)
  // Performance applied: A4 shifted +15 and softer.
  let perf = @score.expand(p, apply_performance=true)
  @debug.assert_eq(perf[2].start(), 1455)
  @debug.assert_eq(perf[2].velocity(), 76)
  @debug.assert_eq(@score.total_ticks(p), 2400)
  // Accessors on the note types.
  let n = p.voices()[0].notes()[0]
  @debug.assert_eq(n.duration(), dur("1/4"))
  match n.pitch() {
    Some(pitch) => @debug.assert_eq(pitch.to_string(), "D5")
    None => fail("expected pitch")
  }
  let pn = @score.PerfNote::new(
    start=1,
    duration=2,
    pitch=3,
    velocity=4,
    voice=1,
  )
  @debug.assert_eq(pn.start(), 1)
  @debug.assert_eq(pn.duration(), 2)
  @debug.assert_eq(pn.pitch(), 3)
  @debug.assert_eq(pn.velocity(), 4)
  @debug.assert_eq(pn.voice(), 1)
}

///|
test "json roundtrip" {
  let p = @score.parse_project(DemoJson)
  @debug.assert_eq(@score.parse_project(@score.project_to_json(p)), p)
}

///|
test "parse errors" {
  @debug.assert_eq(parse_err("{"), "InvalidJson")
  @debug.assert_eq(parse_err("[]"), "WrongType")
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"x\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[]}]}",
    ),
    "InvalidValue:format",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"bpm\":112,\"voices\":[]}",
    ),
    "MissingField",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":-3,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[]}]}",
    ),
    "InvalidValue:bpm",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"fifths\":9,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[]}]}",
    ),
    "InvalidValue:fifths",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[]}",
    ),
    "InvalidValue:voices",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":\"fast\",\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[]}]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"H4\",\"duration\":\"1/4\"}]}]}",
    ),
    "BadPitch",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"D5\",\"duration\":\"5\"}]}]}",
    ),
    "BadDuration",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"D5\",\"duration\":\"1/4\",\"rest\":\"yes\"}]}]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"D5\",\"duration\":\"1/4\"}]}],\"performance\":[{\"index\":-1}]}",
    ),
    "InvalidValue:performance.index",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"D5\",\"duration\":\"1/4\"}]}],\"performance\":[{\"index\":0,\"velocity\":200}]}",
    ),
    "InvalidValue:performance.velocity",
  )
}

///|
test "render and exports" {
  let p = @score.parse_project(DemoJson)
  let buf = @score.render(p)
  @debug.assert_eq(buf.channels, 1)
  if buf.peak() <= 0.0 {
    fail("silence")
  }
  if @score.render_wav(p).length() <= 44 {
    fail("wav too small")
  }
  @debug.assert_eq(
    @score.render_tone(@oscillator.Waveform::Sine, -1.0, 44100, 4).length(),
    4,
  )
  let mid = @score.export_midi(p)
  let decoded = @midi.decode(mid)
  @debug.assert_eq(decoded.events.length(), @score.midi_events(p).length())
  let xml = @score.to_musicxml(p)
  if !xml.contains("<alter>-1</alter>") {
    fail("Bb must stay flat in MusicXML")
  }
  if !xml.contains("<fifths>-1</fifths>") {
    fail("missing key")
  }
  if !xml.contains("<rest/>") {
    fail("missing rest")
  }
  if !xml.contains("<sign>F</sign>") {
    fail("missing bass clef")
  }
}

///|
test "spelling decomposition" {
  @debug.assert_eq(@score.decompose_spelling("Bb4"), ("B", -1, 4))
  @debug.assert_eq(@score.decompose_spelling("F#3"), ("F", 1, 3))
  @debug.assert_eq(@score.decompose_spelling("D5"), ("D", 0, 5))
  @debug.assert_eq(@score.decompose_spelling("C-1"), ("C", 0, -1))
  @debug.assert_eq(@score.decompose_spelling("Ebb4"), ("E", -2, 4))
  @debug.assert_eq(@score.decompose_spelling("G"), ("G", 0, 4))
  @debug.assert_eq(
    @score.xml_escape("<a>\"b\"'c'&"),
    "&lt;a&gt;&quot;b&quot;&apos;c&apos;&amp;",
  )
  @debug.assert_eq(@score.note_type(720), ("quarter", 1))
  @debug.assert_eq(@score.note_type(1920), ("whole", 0))
  @debug.assert_eq(@score.note_type(100), ("quarter", 0))
}

///|
test "expand errors and empty project xml" {
  // Pitch out of MIDI range: C9 is fine to spell but its
  // midi_number is in range; use a pitch below 0 instead.
  let p = @score.Project::new(
    title="X",
    bpm=112.0,
    fifths=0,
    voices=[
      @score.Voice::new(name="V", instrument="sine", notes=[
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("Cb-1")),
          duration=dur("1/4"),
        ),
      ]),
    ],
    performance=[],
  )
  let r : Result[Array[@score.PerfNote], @score.ScoreError] = Ok(
    @score.expand(p, apply_performance=false),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected BadPitch")
    Err(e) => @debug.assert_eq(err_tag(e), "BadPitch")
  }
  // Empty voices: total 0, MusicXML still has one measure.
  let empty = @score.Project::new(
    title="E",
    bpm=112.0,
    fifths=0,
    voices=[@score.Voice::new(name="V", instrument="sine", notes=[])],
    performance=[],
  )
  @debug.assert_eq(@score.total_ticks(empty), 0)
  let xml = @score.to_musicxml(empty)
  if !xml.contains("<measure number=\"1\">") {
    fail("missing measure")
  }
}

///|
test "midi encode failure" {
  let p = @score.Project::new(
    title="F",
    bpm=112.0,
    fifths=0,
    voices=[
      @score.Voice::new(name="V", instrument="sine", notes=[
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("D5")),
          duration=dur("1/4"),
        ),
      ]),
    ],
    performance=[
      @score.PerformanceEntry::new(index=0, tick_offset=0, velocity=200),
    ],
  )
  let r : Result[Bytes, @score.ScoreError] = Ok(@score.export_midi(p)) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected MidiFailed")
    Err(e) => @debug.assert_eq(err_tag(e), "MidiFailed")
  }
}

///|
test "non-integer tick durations are errors" {
  let p = @score.parse_project(
    "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"D5\",\"duration\":\"1/28\"}]}]}",
  )
  let r : Result[Array[@score.PerfNote], @score.ScoreError] = Ok(
    @score.expand(p, apply_performance=false),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected BadDuration")
    Err(e) => @debug.assert_eq(err_tag(e), "BadDuration")
  }
  let r2 : Result[Int32, @score.ScoreError] = Ok(@score.total_ticks(p)) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("expected BadDuration")
    Err(e) => @debug.assert_eq(err_tag(e), "BadDuration")
  }
  let r3 : Result[String, @score.ScoreError] = Ok(@score.to_musicxml(p)) catch {
    e => Err(e)
  }
  match r3 {
    Ok(_) => fail("expected BadDuration")
    Err(e) => @debug.assert_eq(err_tag(e), "BadDuration")
  }
}

///|
test "more coverage" {
  @debug.assert_eq(@score.note_type(1440), ("half", 1))
  @debug.assert_eq(@score.note_type(960), ("half", 0))
  @debug.assert_eq(@score.note_type(480), ("quarter", 0))
  @debug.assert_eq(@score.note_type(360), ("eighth", 1))
  @debug.assert_eq(@score.note_type(240), ("eighth", 0))
  @debug.assert_eq(@score.note_type(120), ("16th", 0))
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":{}}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[3]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"fifths\":\"x\",\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[]}]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[3]}]}",
    ),
    "WrongType",
  )
  // Dotted note in MusicXML, and a gap rest after a note that
  // was truncated at a measure boundary.
  let p = @score.Project::new(
    title="G",
    bpm=112.0,
    fifths=0,
    voices=[
      @score.Voice::new(name="V", instrument="sine", notes=[
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("D5")),
          duration=dur("3/8"),
        ),
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("E5")),
          duration=dur("7/8"),
        ),
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("F5")),
          duration=dur("1/4"),
        ),
      ]),
    ],
    performance=[],
  )
  let xml = @score.to_musicxml(p)
  if !xml.contains("<dot/>") {
    fail("missing dot")
  }
  if !xml.contains("<rest/>") {
    fail("missing gap rest")
  }
}

///|
test "coverage extras: durations and sorting" {
  // A duration that cannot become whole ticks PARSES fine
  // (music.mbt Duration is a rational); it only fails when
  // ticks are demanded, e.g. at MIDI export. Documented in
  // the score README as an unreachable parse-catch.
  let d = @score.parse_duration("1/7")
  let rt : Result[Int32, @rhythm.RhythmError] = Ok(d.to_ticks()) catch {
    e => Err(e)
  }
  match rt {
    Ok(_) => fail("expected to_ticks to raise")
    Err(_) => ()
  }
  let p7 = @score.Project::new(
    title="Seven",
    bpm=112.0,
    fifths=0,
    voices=[
      @score.Voice::new(name="V", instrument="piano", notes=[
        @score.ScoreNote::new(pitch=None, duration=d),
      ]),
    ],
    performance=[],
  )
  let r7 : Result[Array[@midi.MidiEvent], @score.ScoreError] = Ok(
    @score.midi_events(p7),
  ) catch {
    e => Err(e)
  }
  match r7 {
    Ok(_) => fail("expected BadDuration at export")
    Err(e) => @debug.assert_eq(err_tag(e), "BadDuration")
  }
  // Empty numerator / denominator parts.
  for text in ["1/", "/4", "x"] {
    let r : Result[@rhythm.Duration, @score.ScoreError] = Ok(
      @score.parse_duration(text),
    ) catch {
      e => Err(e)
    }
    match r {
      Ok(_) => fail("expected BadDuration for " + text)
      Err(e) => @debug.assert_eq(err_tag(e), "BadDuration")
    }
  }
  // Voices listed latest-first: the MIDI sort must swap.
  let p = @score.Project::new(
    title="Order",
    bpm=112.0,
    fifths=-1,
    voices=[
      @score.Voice::new(name="Late", instrument="piano", notes=[
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("D5")),
          duration=@score.parse_duration("1/4"),
        ),
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("E5")),
          duration=@score.parse_duration("1/4"),
        ),
      ]),
      @score.Voice::new(name="Early", instrument="piano", notes=[
        @score.ScoreNote::new(
          pitch=Some(@pitch.Pitch::parse("D3")),
          duration=@score.parse_duration("1/1"),
        ),
      ]),
    ],
    performance=[],
  )
  let events = @score.midi_events(p)
  // Both voices start at tick 0 after flattening; the sort
  // must at least run its swap path on the unsorted input.
  if events.length() < 4 {
    fail("expected tempo + note events")
  }
  // WrongType from a non-object voice field type.
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":\"t\",\"bpm\":112,\"fifths\":-1,\"voices\":[{\"name\":\"v\",\"instrument\":\"piano\",\"notes\":5}],\"performance\":[]}",
    ),
    "WrongType",
  )
}

///|
test "coverage extras 2: title type" {
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/score\",\"title\":5,\"bpm\":112,\"fifths\":0,\"voices\":[],\"performance\":[]}",
    ),
    "WrongType",
  )
}
