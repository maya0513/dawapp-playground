///|
fn assert_close(actual : Double, expected : Double) -> Unit raise {
  if actual - expected > 0.0001 || expected - actual > 0.0001 {
    fail("expected \{expected}, got \{actual}")
  }
}

///|
fn no_bytes() -> Bytes {
  let empty : Array[Byte] = []
  Bytes::from_array(empty[:])
}

///|
fn err_tag(e : @timeline.TimelineError) -> String {
  match e {
    InvalidJson(_) => "InvalidJson"
    MissingField(_) => "MissingField"
    WrongType(_) => "WrongType"
    InvalidValue(name~, ..) => "InvalidValue:" + name
    UnknownClip(_) => "UnknownClip"
    AudioFailed(_) => "AudioFailed"
    MidiFailed(_) => "MidiFailed"
  }
}

///|
fn parse_err(text : String) -> String {
  let r : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.parse_project(text),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => "ok"
    Err(e) => err_tag(e)
  }
}

///|
fn note(s : Int32, d : Int32, p : Int32, v : Int32) -> @timeline.Note {
  @timeline.Note::new(start=s, duration=d, pitch=p, velocity=v)
}

///|
fn sample_project() -> @timeline.Project {
  @timeline.Project::new(
    title="T",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "mel",
        @timeline.ClipData::Notes([note(0, 480, 72, 96), note(480, 480, 76, 90)]),
      ),
      @timeline.Clip::new(
        "chime",
        @timeline.ClipData::Tone(frequency=880.0, duration=960, waveform="sine"),
      ),
      @timeline.Clip::new(
        "loop",
        @timeline.ClipData::Sample(file="s.wav", duration=1920),
      ),
      @timeline.Clip::new("empty", @timeline.ClipData::Notes([])),
    ],
    tracks=[
      @timeline.Track::new(
        name="Melody",
        instrument="triangle",
        volume=0.8,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="mel", start=0, repeat=2)],
        automation=[
          @timeline.AutomationPoint::new(tick=0, param="volume", value=0.5),
          @timeline.AutomationPoint::new(tick=1920, param="volume", value=1.0),
        ],
      ),
      @timeline.Track::new(
        name="Bass",
        instrument="bass",
        volume=0.9,
        pan=-0.5,
        placements=[@timeline.Placement::new(clip="chime", start=0, repeat=1)],
        automation=[],
      ),
      @timeline.Track::new(
        name="Samp",
        instrument="sine",
        volume=0.7,
        pan=0.5,
        placements=[@timeline.Placement::new(clip="loop", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
}

///|
test "clip_length and find_clip" {
  let p = sample_project()
  @debug.assert_eq(@timeline.clip_length(p.clips[0]), 960)
  @debug.assert_eq(@timeline.clip_length(p.clips[1]), 960)
  @debug.assert_eq(@timeline.clip_length(p.clips[2]), 1920)
  @debug.assert_eq(@timeline.clip_length(p.clips[3]), 0)
  @debug.assert_eq(@timeline.find_clip(p, "mel").id, "mel")
  let r : Result[@timeline.Clip, @timeline.TimelineError] = Ok(
    @timeline.find_clip(p, "nope"),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected UnknownClip")
    Err(e) => @debug.assert_eq(err_tag(e), "UnknownClip")
  }
}

///|
test "expand_notes repeats by reference" {
  let p = sample_project()
  let notes = @timeline.expand_notes(p)
  @debug.assert_eq(notes.length(), 4)
  @debug.assert_eq(notes[2].start, 960)
  @debug.assert_eq(notes[2].pitch, 72)
  @debug.assert_eq(@timeline.total_ticks(p), 1920)
  assert_close(@timeline.seconds_per_tick(p), 60.0 / 120.0 / 480.0)
}

///|
test "expand_notes unknown clip" {
  let p = @timeline.Project::new(
    title="X",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="ghost", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let r : Result[Array[@timeline.PlacedNote], @timeline.TimelineError] = Ok(
    @timeline.expand_notes(p),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected UnknownClip")
    Err(e) => @debug.assert_eq(err_tag(e), "UnknownClip")
  }
  let r2 : Result[Int32, @timeline.TimelineError] = Ok(@timeline.total_ticks(p)) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("expected UnknownClip")
    Err(e) => @debug.assert_eq(err_tag(e), "UnknownClip")
  }
}

///|
test "automation_value" {
  let track = sample_project().tracks[0]
  assert_close(@timeline.automation_value(track, "volume", 0, 9.0), 0.5)
  assert_close(@timeline.automation_value(track, "volume", 960, 9.0), 0.75)
  assert_close(@timeline.automation_value(track, "volume", 5000, 9.0), 1.0)
  assert_close(@timeline.automation_value(track, "pan", 960, 0.25), 0.25)
  let bare = @timeline.Track::new(
    name="B",
    instrument="sine",
    volume=1.0,
    pan=0.0,
    placements=[],
    automation=[
      @timeline.AutomationPoint::new(tick=100, param="volume", value=0.3),
    ],
  )
  assert_close(@timeline.automation_value(bare, "volume", 50, 9.0), 0.3)
  assert_close(@timeline.automation_value(bare, "volume", 150, 9.0), 0.3)
  let shuffled = @timeline.Track::new(
    name="S",
    instrument="sine",
    volume=1.0,
    pan=0.0,
    placements=[],
    automation=[
      @timeline.AutomationPoint::new(tick=200, param="volume", value=1.0),
      @timeline.AutomationPoint::new(tick=0, param="volume", value=0.0),
      @timeline.AutomationPoint::new(tick=100, param="volume", value=0.5),
    ],
  )
  assert_close(@timeline.automation_value(shuffled, "volume", 150, 9.0), 0.75)
}

///|
test "pan_gains" {
  // Equal-power pan (Phase 2): centre is 1/sqrt(2) each side.
  let (l, r) = @timeline.pan_gains(-0.5)
  assert_close(l, 0.92388)
  assert_close(r, 0.38268)
  let (l2, r2) = @timeline.pan_gains(0.5)
  assert_close(l2, 0.38268)
  assert_close(r2, 0.92388)
  let (l3, r3) = @timeline.pan_gains(0.0)
  assert_close(l3, 0.70711)
  assert_close(r3, 0.70711)
}

///|
const DemoJson : String = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"Demo\",\"bpm\":120,\"clips\":[{\"id\":\"mel\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]},{\"id\":\"chime\",\"kind\":\"tone\",\"frequency\":880.0,\"duration\":960,\"waveform\":\"sine\"},{\"id\":\"loop\",\"kind\":\"sample\",\"file\":\"s.wav\",\"duration\":1920}],\"tracks\":[{\"name\":\"Melody\",\"instrument\":\"triangle\",\"volume\":0.8,\"pan\":0.0,\"placements\":[{\"clip\":\"mel\",\"start\":0}],\"automation\":[{\"tick\":0,\"param\":\"pan\",\"value\":-0.5}]}]}"

///|
test "parse_project ok and defaults" {
  let p = @timeline.parse_project(DemoJson)
  @debug.assert_eq(p.title, "Demo")
  @debug.assert_eq(p.ppq, 480)
  @debug.assert_eq(p.sample_rate, 44100)
  @debug.assert_eq(p.clips.length(), 3)
  @debug.assert_eq(p.tracks[0].placements[0].repeat, 1)
  @debug.assert_eq(p.tracks[0].automation.length(), 1)
}

///|
test "json roundtrip" {
  let p = @timeline.parse_project(DemoJson)
  let again = @timeline.parse_project(@timeline.project_to_json(p))
  @debug.assert_eq(again, p)
  let p2 = sample_project()
  @debug.assert_eq(@timeline.parse_project(@timeline.project_to_json(p2)), p2)
}

///|
test "parse errors" {
  @debug.assert_eq(parse_err("{"), "InvalidJson")
  @debug.assert_eq(parse_err("[]"), "WrongType")
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"other\",\"title\":\"x\",\"bpm\":120,\"clips\":[],\"tracks\":[]}",
    ),
    "InvalidValue:format",
  )
  @debug.assert_eq(
    parse_err("{\"title\":\"x\",\"bpm\":120,\"clips\":[],\"tracks\":[]}"),
    "MissingField",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/timeline\",\"title\":3,\"bpm\":120,\"clips\":[],\"tracks\":[]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/timeline\",\"title\":\"x\",\"bpm\":-1,\"clips\":[],\"tracks\":[]}",
    ),
    "InvalidValue:bpm",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/timeline\",\"title\":\"x\",\"bpm\":120,\"ppq\":0,\"clips\":[],\"tracks\":[]}",
    ),
    "InvalidValue:ppq",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/timeline\",\"title\":\"x\",\"bpm\":120,\"clips\":{},\"tracks\":[]}",
    ),
    "WrongType",
  )
}

///|
fn proj_with_clip(clip : String) -> String {
  "{\"format\":\"dawapp-playground/timeline\",\"title\":\"x\",\"bpm\":120,\"clips\":[" +
  clip +
  "],\"tracks\":[]}"
}

///|
test "clip parse errors" {
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"notes\",\"notes\":[{\"start\":-1,\"duration\":480,\"pitch\":72,\"velocity\":96}]}",
      ),
    ),
    "InvalidValue:note.start",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":0,\"pitch\":72,\"velocity\":96}]}",
      ),
    ),
    "InvalidValue:note.duration",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":128,\"velocity\":96}]}",
      ),
    ),
    "InvalidValue:note.pitch",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":0}]}",
      ),
    ),
    "InvalidValue:note.velocity",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"notes\",\"notes\":[{\"start\":\"x\",\"duration\":480,\"pitch\":72,\"velocity\":96}]}",
      ),
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"tone\",\"frequency\":-1,\"duration\":960,\"waveform\":\"sine\"}",
      ),
    ),
    "InvalidValue:clip.frequency",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"tone\",\"frequency\":440,\"duration\":0,\"waveform\":\"sine\"}",
      ),
    ),
    "InvalidValue:clip.duration",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_clip(
        "{\"id\":\"a\",\"kind\":\"sample\",\"file\":\"s.wav\",\"duration\":0}",
      ),
    ),
    "InvalidValue:clip.duration",
  )
  @debug.assert_eq(
    parse_err(proj_with_clip("{\"id\":\"a\",\"kind\":\"mystery\"}")),
    "InvalidValue:clip.kind",
  )
  @debug.assert_eq(parse_err(proj_with_clip("3")), "WrongType")
  @debug.assert_eq(
    parse_err(proj_with_clip("{\"kind\":\"notes\",\"notes\":[]}")),
    "MissingField",
  )
}

///|
fn proj_with_track(track : String) -> String {
  "{\"format\":\"dawapp-playground/timeline\",\"title\":\"x\",\"bpm\":120,\"clips\":[],\"tracks\":[" +
  track +
  "]}"
}

///|
test "track parse errors" {
  @debug.assert_eq(
    parse_err(
      proj_with_track(
        "{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":-0.5,\"pan\":0,\"placements\":[]}",
      ),
    ),
    "InvalidValue:track.volume",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_track(
        "{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":2,\"placements\":[]}",
      ),
    ),
    "InvalidValue:track.pan",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_track(
        "{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"c\",\"start\":-1}]}",
      ),
    ),
    "InvalidValue:placement.start",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_track(
        "{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"c\",\"start\":0,\"repeat\":0}]}",
      ),
    ),
    "InvalidValue:placement.repeat",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_track(
        "{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[],\"automation\":[{\"tick\":0,\"param\":\"resonance\",\"value\":1}]}",
      ),
    ),
    "InvalidValue:automation.param",
  )
  @debug.assert_eq(
    parse_err(
      proj_with_track(
        "{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[],\"automation\":[{\"tick\":-5,\"param\":\"pan\",\"value\":1}]}",
      ),
    ),
    "InvalidValue:automation.tick",
  )
}

///|
test "render produces sound" {
  let p = sample_project()
  let buf = @timeline.render(p, no_bytes())
  @debug.assert_eq(buf.channels, 2)
  @debug.assert_eq(buf.sample_rate, 44100)
  if buf.peak() <= 0.0 {
    fail("rendered silence")
  }
  let wav = @timeline.render_wav(p, no_bytes())
  if wav.length() <= 44 {
    fail("wav too small")
  }
  let decoded = @wav.decode(wav)
  @debug.assert_eq(decoded.frames(), buf.frames())
}

///|
test "render with sample clip data" {
  let p = sample_project()
  let mono = @buffer.AudioBuffer::new(
    Array::make(4410, 0.5),
    channels=1,
    sample_rate=44100,
  )
  let buf = @timeline.render(p, @wav.encode(mono))
  if buf.peak() <= 0.0 {
    fail("rendered silence")
  }
  let stereo = @buffer.AudioBuffer::new(
    Array::make(8820, 0.25),
    channels=2,
    sample_rate=44100,
  )
  let buf2 = @timeline.render(p, @wav.encode(stereo))
  if buf2.peak() <= 0.0 {
    fail("rendered silence")
  }
  let r : Result[@buffer.AudioBuffer, @timeline.TimelineError] = Ok(
    @timeline.render(p, Bytes::from_array([b'\x01', b'\x02', b'\x03'][:])),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected AudioFailed")
    Err(e) => @debug.assert_eq(err_tag(e), "AudioFailed")
  }
}

///|
test "render drums and odd notes" {
  let weird = @timeline.Clip::new(
    "weird",
    @timeline.ClipData::Notes([
      note(0, 0, 60, 90),
      note(0, 480, 200, 90),
      note(480, 480, 60, 90),
    ]),
  )
  let drums = @timeline.Clip::new(
    "d",
    @timeline.ClipData::Notes([
      note(0, 120, 36, 120),
      note(480, 120, 38, 110),
      note(960, 120, 42, 80),
      note(1440, 120, 45, 80),
    ]),
  )
  fn trk(
    name : String,
    inst : String,
    clip : String,
    start : Int32,
  ) -> @timeline.Track {
    @timeline.Track::new(
      name~,
      instrument=inst,
      volume=0.5,
      pan=0.0,
      placements=[@timeline.Placement::new(clip~, start~, repeat=1)],
      automation=[],
    )
  }
  let p = @timeline.Project::new(
    title="D",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[drums, weird],
    tracks=[
      @timeline.Track::new(
        name="Drums",
        instrument="drums",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="d", start=0, repeat=1)],
        automation=[],
      ),
      trk("Pad", "pad", "weird", 0),
      trk("Square", "square", "weird", 1920),
      trk("Saw", "saw", "weird", 3840),
      trk("Other", "flute", "weird", 5760),
    ],
  )
  let buf = @timeline.render(p, no_bytes())
  if buf.peak() <= 0.0 {
    fail("rendered silence")
  }
  // A tone clip with an invalid frequency renders as silence
  // through the public render path (the oscillator error is
  // contained, not propagated).
  let tone_bad = @timeline.Project::new(
    title="TB",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "bad",
        @timeline.ClipData::Tone(
          frequency=-1.0,
          duration=480,
          waveform="square",
        ),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="bad", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let silent = @timeline.render(tone_bad, no_bytes())
  @debug.assert_eq(silent.peak(), 0.0)
}

///|
test "render bad sample rate" {
  let p = @timeline.Project::new(
    title="B",
    bpm=120.0,
    ppq=480,
    sample_rate=0,
    clips=[
      @timeline.Clip::new(
        "n",
        @timeline.ClipData::Notes([note(0, 480, 60, 90)]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="n", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let r : Result[@buffer.AudioBuffer, @timeline.TimelineError] = Ok(
    @timeline.render(p, no_bytes()),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected AudioFailed")
    Err(e) => @debug.assert_eq(err_tag(e), "AudioFailed")
  }
}

///|
test "midi export" {
  let p = sample_project()
  let bytes = @timeline.export_midi(p)
  let decoded = @midi.decode(bytes)
  @debug.assert_eq(decoded.ppq, 480)
  let events = @timeline.midi_events(p)
  @debug.assert_eq(events.length(), 9)
  @debug.assert_eq(decoded.events.length(), 9)
}

///|
test "midi events are sorted with offs before ons" {
  // Notes stored out of order in the clip; a velocity-0 note is
  // included to exercise the event builder.
  let p = @timeline.Project::new(
    title="S",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "n",
        @timeline.ClipData::Notes([
          note(480, 480, 64, 90),
          note(0, 480, 60, 90),
          note(960, 480, 62, 0),
        ]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="n", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let events = @timeline.midi_events(p)
  @debug.assert_eq(events.length(), 7)
  for i in 1..<events.length() {
    if events[i].tick() < events[i - 1].tick() {
      fail("events not sorted by tick")
    }
  }
  // At tick 480 the note-off of pitch 60 precedes the note-on
  // of pitch 64.
  @debug.assert_eq(events[2].tick(), 480)
  match events[2] {
    @midi.MidiEvent::NoteOff(note~, ..) => @debug.assert_eq(note, 60)
    _ => fail("expected note-off at index 2")
  }
  match events[3] {
    @midi.MidiEvent::NoteOn(note~, ..) => @debug.assert_eq(note, 64)
    _ => fail("expected note-on at index 3")
  }
}

///|
test "midi encode failure" {
  let p = @timeline.Project::new(
    title="F",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "n",
        @timeline.ClipData::Notes([note(0, 480, 60, 200)]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="n", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let r : Result[Bytes, @timeline.TimelineError] = Ok(@timeline.export_midi(p)) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected MidiFailed")
    Err(e) => @debug.assert_eq(err_tag(e), "MidiFailed")
  }
}

///|
test "xml escape and spelling" {
  @debug.assert_eq(
    @timeline.xml_escape("a<b>&\"'"),
    "a&lt;b&gt;&amp;&quot;&apos;",
  )
  @debug.assert_eq(@timeline.xml_escape("plain"), "plain")
  let (s, a, o) = @timeline.pitch_spelling(60)
  @debug.assert_eq(s, "C")
  @debug.assert_eq(a, 0)
  @debug.assert_eq(o, 4)
  let (s2, a2, o2) = @timeline.pitch_spelling(61)
  @debug.assert_eq(s2, "C")
  @debug.assert_eq(a2, 1)
  @debug.assert_eq(o2, 4)
  let (_, _, o3) = @timeline.pitch_spelling(-1)
  @debug.assert_eq(o3, -2)
  let (s5, _, _) = @timeline.pitch_spelling(62)
  @debug.assert_eq(s5, "D")
  let (s6, a6, _) = @timeline.pitch_spelling(66)
  @debug.assert_eq(s6, "F")
  @debug.assert_eq(a6, 1)
  let placed = @timeline.PlacedNote::new(
    track=1,
    start=2,
    duration=3,
    pitch=4,
    velocity=5,
  )
  @debug.assert_eq(placed.track, 1)
  @debug.assert_eq(placed.velocity, 5)
  let (s4, _, _) = @timeline.pitch_spelling(71)
  @debug.assert_eq(s4, "B")
}

///|
test "note types" {
  @debug.assert_eq(@timeline.note_type(1920, 480), ("whole", 0))
  @debug.assert_eq(@timeline.note_type(1440, 480), ("half", 1))
  @debug.assert_eq(@timeline.note_type(960, 480), ("half", 0))
  @debug.assert_eq(@timeline.note_type(720, 480), ("quarter", 1))
  @debug.assert_eq(@timeline.note_type(480, 480), ("quarter", 0))
  @debug.assert_eq(@timeline.note_type(360, 480), ("eighth", 1))
  @debug.assert_eq(@timeline.note_type(240, 480), ("eighth", 0))
  @debug.assert_eq(@timeline.note_type(120, 480), ("16th", 0))
  @debug.assert_eq(@timeline.note_type(100, 480), ("quarter", 0))
}

///|
test "musicxml export" {
  let p = sample_project()
  let xml = @timeline.to_musicxml(p)
  if !xml.contains("<score-partwise") {
    fail("missing root")
  }
  if !xml.contains("<part id=\"P2\">") {
    fail("missing second part")
  }
  if !xml.contains("<rest/>") {
    fail("missing rests")
  }
  if !xml.contains("<sign>F</sign>") {
    fail("missing bass clef")
  }
}

///|
test "musicxml edge cases" {
  let empty = @timeline.Project::new(
    title="E<x>",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[],
        automation=[],
      ),
    ],
  )
  let xml = @timeline.to_musicxml(empty)
  if !xml.contains("E&lt;x&gt;") {
    fail("title not escaped")
  }
  let cross = @timeline.Project::new(
    title="C",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "n",
        @timeline.ClipData::Notes([
          note(1440, 960, 65, 90),
          note(2400, 720, 61, 90),
        ]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="n", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let xml2 = @timeline.to_musicxml(cross)
  if !xml2.contains("<dot/>") {
    fail("missing dot")
  }
  if !xml2.contains("<alter>1</alter>") {
    fail("missing alter")
  }
}

///|
test "midi sort moves later on before earlier off" {
  let p = @timeline.Project::new(
    title="O",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "n",
        @timeline.ClipData::Notes([
          note(0, 1920, 60, 90),
          note(480, 120, 64, 90),
        ]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="n", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let events = @timeline.midi_events(p)
  // meta, on60@0, on64@480, off64@600, off60@1920
  @debug.assert_eq(events.length(), 5)
  @debug.assert_eq(events[2].tick(), 480)
  @debug.assert_eq(events[4].tick(), 1920)
}

///|
test "musicxml sorts unsorted notes" {
  let p = @timeline.Project::new(
    title="U",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "n",
        @timeline.ClipData::Notes([
          note(1920, 480, 62, 90),
          note(0, 480, 60, 90),
        ]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="n", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let xml = @timeline.to_musicxml(p)
  if !xml.contains("<step>D</step>") {
    fail("missing D note")
  }
}

///|
test "more spelling and double type errors" {
  let (s7, a7, _) = @timeline.pitch_spelling(63)
  @debug.assert_eq(s7, "D")
  @debug.assert_eq(a7, 1)
  let (s8, a8, _) = @timeline.pitch_spelling(67)
  @debug.assert_eq(s8, "G")
  @debug.assert_eq(a8, 0)
  @debug.assert_eq(
    parse_err(
      proj_with_track(
        "{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":\"loud\",\"pan\":0,\"placements\":[]}",
      ),
    ),
    "WrongType",
  )
}

///|
test "spelling g sharp" {
  let (s, a, o) = @timeline.pitch_spelling(68)
  @debug.assert_eq(s, "G")
  @debug.assert_eq(a, 1)
  @debug.assert_eq(o, 4)
}

///|
test "spelling all pitch classes" {
  let steps = ["C", "C", "D", "D", "E", "F", "F", "G", "G", "A", "A", "B"]
  let alters = [0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 1, 0]
  for pc in 0..<12 {
    let (s, a, o) = @timeline.pitch_spelling(60 + pc)
    @debug.assert_eq(s, steps[pc])
    @debug.assert_eq(a, alters[pc])
    @debug.assert_eq(o, 4)
  }
}
