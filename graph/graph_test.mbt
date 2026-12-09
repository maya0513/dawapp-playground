///|
fn err_tag(e : @graph.GraphError) -> String {
  match e {
    InvalidJson(_) => "InvalidJson"
    MissingField(_) => "MissingField"
    WrongType(_) => "WrongType"
    InvalidValue(name~, ..) => "InvalidValue:" + name
    UnknownNode(_) => "UnknownNode"
    Cycle => "Cycle"
    TypeMismatch(_) => "TypeMismatch"
    MissingOutput => "MissingOutput"
    AudioFailed(_) => "AudioFailed"
    MidiFailed(_) => "MidiFailed"
  }
}

///|
fn parse_err(text : String) -> String {
  let r : Result[@graph.Project, @graph.GraphError] = Ok(
    @graph.parse_project(text),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => "ok"
    Err(e) => err_tag(e)
  }
}

///|
fn eval_err(p : @graph.Project) -> String {
  let r : Result[Array[Double], @graph.GraphError] = Ok(@graph.evaluate(p)) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => "ok"
    Err(e) => err_tag(e)
  }
}

///|
fn note(s : Double, d : Double, p : Int32) -> @graph.SeqNote {
  @graph.SeqNote::new(start=s, duration=d, pitch=p, velocity=96)
}

///|
fn demo_project() -> @graph.Project {
  @graph.Project::new(
    title="Demo",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="seq", kind="sequencer", notes=[
        note(0.0, 1.0, 74),
        note(1.0, 2.0, 76),
      ]),
      @graph.Node::new(id="osc", kind="osc", waveform="triangle"),
      @graph.Node::new(id="g", kind="gain", gain=0.8),
      @graph.Node::new(id="lfo", kind="lfo", rate=0.5, depth=0.1),
      @graph.Node::new(id="mix", kind="mixer"),
      @graph.Node::new(id="f", kind="filter", cutoff=3000.0),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="seq", to="osc", is_mod=false),
      @graph.Connection::new(from="osc", to="g", is_mod=false),
      @graph.Connection::new(from="lfo", to="g", is_mod=true),
      @graph.Connection::new(from="g", to="mix", is_mod=false),
      @graph.Connection::new(from="mix", to="f", is_mod=false),
      @graph.Connection::new(from="f", to="out", is_mod=false),
    ],
  )
}

///|
test "evaluate demo graph" {
  let p = demo_project()
  @debug.assert_eq(p.title(), "Demo")
  @debug.assert_eq(p.bpm(), 112.0)
  @debug.assert_eq(p.sample_rate(), 44100)
  @debug.assert_eq(p.nodes().length(), 7)
  @debug.assert_eq(p.connections().length(), 6)
  @graph.validate(p)
  let order = @graph.topo_order(p)
  @debug.assert_eq(order.length(), 7)
  @debug.assert_eq(@graph.total_beats(p), 3.0)
  @debug.assert_eq(@graph.all_notes(p).length(), 2)
  let samples = @graph.evaluate(p)
  if samples.length() == 0 {
    fail("no samples")
  }
  let mut peak = 0.0
  for s in samples {
    if s > peak {
      peak = s
    }
  }
  if peak <= 0.0 {
    fail("silence")
  }
  let buf = @graph.render(p)
  @debug.assert_eq(buf.channels, 1)
  if @graph.render_wav(p).length() <= 44 {
    fail("wav too small")
  }
  // Node accessors.
  let n = p.nodes()[0]
  @debug.assert_eq(n.id(), "seq")
  @debug.assert_eq(n.kind(), "sequencer")
  @debug.assert_eq(n.notes().length(), 2)
  @debug.assert_eq(n.channel(), 0)
  @debug.assert_eq(n.waveform(), "")
  @debug.assert_eq(p.nodes()[2].gain(), 0.8)
  @debug.assert_eq(p.nodes()[5].cutoff(), 3000.0)
  @debug.assert_eq(p.nodes()[3].rate(), 0.5)
  @debug.assert_eq(p.nodes()[3].depth(), 0.1)
  let sn = n.notes()[0]
  @debug.assert_eq(sn.start(), 0.0)
  @debug.assert_eq(sn.duration(), 1.0)
  @debug.assert_eq(sn.pitch(), 74)
  @debug.assert_eq(sn.velocity(), 96)
  let c = p.connections()[2]
  @debug.assert_eq(c.from(), "lfo")
  @debug.assert_eq(c.to(), "g")
  @debug.assert_eq(c.is_mod(), true)
  @debug.assert_eq(@graph.find_node(p, "mix").kind(), "mixer")
}

///|
test "kinds and targets" {
  for k in ["sequencer", "osc", "gain", "filter", "lfo", "mixer", "output"] {
    @debug.assert_eq(@graph.known_kind(k), true)
  }
  @debug.assert_eq(@graph.known_kind("delay"), false)
  @debug.assert_eq(@graph.split_target("gainM.mod"), ("gainM", true))
  @debug.assert_eq(@graph.split_target("mix"), ("mix", false))
  @debug.assert_eq(@graph.split_target("a.mod"), ("a", true))
  @debug.assert_eq(@graph.split_target(".mod"), (".mod", false))
}

///|
test "validation errors" {
  let dup = @graph.Project::new(
    title="D",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="out", kind="output"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[],
  )
  @debug.assert_eq(eval_err(dup), "InvalidValue:node.id")
  let no_out = @graph.Project::new(
    title="D",
    bpm=112.0,
    sample_rate=44100,
    nodes=[@graph.Node::new(id="seq", kind="sequencer")],
    connections=[],
  )
  @debug.assert_eq(eval_err(no_out), "MissingOutput")
  let two_out = @graph.Project::new(
    title="D",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="o1", kind="output"),
      @graph.Node::new(id="o2", kind="output"),
    ],
    connections=[],
  )
  @debug.assert_eq(eval_err(two_out), "InvalidValue:output")
  let bad_kind = @graph.Project::new(
    title="D",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="x", kind="delay"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[],
  )
  @debug.assert_eq(eval_err(bad_kind), "InvalidValue:node.kind")
  let dangling = @graph.Project::new(
    title="D",
    bpm=112.0,
    sample_rate=44100,
    nodes=[@graph.Node::new(id="out", kind="output")],
    connections=[@graph.Connection::new(from="ghost", to="out", is_mod=false)],
  )
  @debug.assert_eq(eval_err(dangling), "UnknownNode")
  let r : Result[@graph.Node, @graph.GraphError] = Ok(
    @graph.find_node(dangling, "nope"),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected UnknownNode")
    Err(e) => @debug.assert_eq(err_tag(e), "UnknownNode")
  }
}

///|
test "cycle detection" {
  let p = @graph.Project::new(
    title="C",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="a", kind="gain"),
      @graph.Node::new(id="b", kind="gain"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="a", to="b", is_mod=false),
      @graph.Connection::new(from="b", to="a", is_mod=false),
      @graph.Connection::new(from="a", to="out", is_mod=false),
    ],
  )
  let r : Result[Array[String], @graph.GraphError] = Ok(@graph.topo_order(p)) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("expected Cycle")
    Err(e) => @debug.assert_eq(err_tag(e), "Cycle")
  }
}

///|
test "type mismatches" {
  // osc fed by another osc (audio, not events)
  let p1 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="o1", kind="osc"),
      @graph.Node::new(id="o2", kind="osc"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="o1", to="o2", is_mod=false),
      @graph.Connection::new(from="o2", to="out", is_mod=false),
    ],
  )
  @debug.assert_eq(eval_err(p1), "TypeMismatch")
  // gain with no input
  let p2 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="g", kind="gain"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[@graph.Connection::new(from="g", to="out", is_mod=false)],
  )
  @debug.assert_eq(eval_err(p2), "TypeMismatch")
  // gain whose input is a sequencer (events, not audio)
  let p3 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="seq", kind="sequencer", notes=[note(0.0, 1.0, 60)]),
      @graph.Node::new(id="g", kind="gain"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="seq", to="g", is_mod=false),
      @graph.Connection::new(from="g", to="out", is_mod=false),
    ],
  )
  @debug.assert_eq(eval_err(p3), "TypeMismatch")
  // gain with a non-control mod input (osc audio as mod)
  let p4 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="seq", kind="sequencer", notes=[note(0.0, 1.0, 60)]),
      @graph.Node::new(id="o1", kind="osc"),
      @graph.Node::new(id="o2", kind="osc"),
      @graph.Node::new(id="g", kind="gain"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="seq", to="o1", is_mod=false),
      @graph.Connection::new(from="seq", to="o2", is_mod=false),
      @graph.Connection::new(from="o1", to="g", is_mod=false),
      @graph.Connection::new(from="o2", to="g", is_mod=true),
      @graph.Connection::new(from="g", to="out", is_mod=false),
    ],
  )
  @debug.assert_eq(eval_err(p4), "TypeMismatch")
  // mixer with no inputs; filter with event input; output with
  // event input.
  let p5 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="mix", kind="mixer"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[@graph.Connection::new(from="mix", to="out", is_mod=false)],
  )
  @debug.assert_eq(eval_err(p5), "TypeMismatch")
  let p6 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="seq", kind="sequencer", notes=[note(0.0, 1.0, 60)]),
      @graph.Node::new(id="f", kind="filter", cutoff=1000.0),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="seq", to="f", is_mod=false),
      @graph.Connection::new(from="f", to="out", is_mod=false),
    ],
  )
  @debug.assert_eq(eval_err(p6), "TypeMismatch")
  let p7 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="seq", kind="sequencer", notes=[note(0.0, 1.0, 60)]),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[@graph.Connection::new(from="seq", to="out", is_mod=false)],
  )
  @debug.assert_eq(eval_err(p7), "TypeMismatch")
  // mixer fed by a sequencer directly
  let p8 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="seq", kind="sequencer", notes=[note(0.0, 1.0, 60)]),
      @graph.Node::new(id="mix", kind="mixer"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="seq", to="mix", is_mod=false),
      @graph.Connection::new(from="mix", to="out", is_mod=false),
    ],
  )
  @debug.assert_eq(eval_err(p8), "TypeMismatch")
  // osc with two event inputs; output with no input
  let p9 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="s1", kind="sequencer", notes=[note(0.0, 1.0, 60)]),
      @graph.Node::new(id="s2", kind="sequencer", notes=[note(0.0, 1.0, 62)]),
      @graph.Node::new(id="o", kind="osc"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="s1", to="o", is_mod=false),
      @graph.Connection::new(from="s2", to="o", is_mod=false),
      @graph.Connection::new(from="o", to="out", is_mod=false),
    ],
  )
  @debug.assert_eq(eval_err(p9), "TypeMismatch")
  let p10 = @graph.Project::new(
    title="T",
    bpm=112.0,
    sample_rate=44100,
    nodes=[@graph.Node::new(id="out", kind="output")],
    connections=[],
  )
  @debug.assert_eq(eval_err(p10), "TypeMismatch")
}

///|
const DemoJson : String = "{\"format\":\"dawapp-playground/graph\",\"title\":\"Demo\",\"bpm\":112,\"nodes\":[{\"id\":\"seq\",\"type\":\"sequencer\",\"notes\":[{\"start\":0,\"duration\":1,\"pitch\":74,\"velocity\":96}]},{\"id\":\"osc\",\"type\":\"osc\",\"waveform\":\"saw\"},{\"id\":\"out\",\"type\":\"output\"}],\"connections\":[{\"from\":\"seq\",\"to\":\"osc\"},{\"from\":\"osc\",\"to\":\"out\"}]}"

///|
test "json roundtrip and exports" {
  let p = @graph.parse_project(DemoJson)
  @debug.assert_eq(p.nodes().length(), 3)
  @debug.assert_eq(@graph.parse_project(@graph.project_to_json(p)), p)
  let flat = @graph.flatten(p)
  @debug.assert_eq(flat.length(), 1)
  @debug.assert_eq(flat[0].start(), 0)
  @debug.assert_eq(flat[0].duration(), 480)
  @debug.assert_eq(flat[0].pitch(), 74)
  @debug.assert_eq(flat[0].velocity(), 96)
  @debug.assert_eq(flat[0].channel(), 0)
  let mid = @graph.export_midi(p)
  @debug.assert_eq(
    @midi.decode(mid).events.length(),
    @graph.midi_events(p).length(),
  )
  let xml = @graph.to_musicxml(p)
  if !xml.contains("<fifths>0</fifths>") {
    fail("graph xml uses key 0")
  }
  // Empty project: no sequencers.
  let empty = @graph.Project::new(
    title="E",
    bpm=112.0,
    sample_rate=44100,
    nodes=[@graph.Node::new(id="out", kind="output")],
    connections=[],
  )
  let xml2 = @graph.to_musicxml(empty)
  if !xml2.contains("<measure number=\"1\">") {
    fail("missing measure")
  }
  @debug.assert_eq(@graph.pitch_spelling(61), ("C", 1, 4))
  @debug.assert_eq(@graph.pitch_spelling(-1), ("B", 0, -2))
  @debug.assert_eq(@graph.note_type(720), ("quarter", 1))
  @debug.assert_eq(@graph.note_type(100), ("quarter", 0))
  @debug.assert_eq(@graph.xml_escape("a<b"), "a&lt;b")
  @debug.assert_eq(
    @graph.render_tone(@oscillator.Waveform::Sine, -1.0, 44100, 4).length(),
    4,
  )
}

///|
test "json parse errors" {
  @debug.assert_eq(parse_err("{"), "InvalidJson")
  @debug.assert_eq(parse_err("[]"), "WrongType")
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"x\",\"title\":\"t\",\"bpm\":112,\"nodes\":[],\"connections\":[]}",
    ),
    "InvalidValue:format",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"bpm\":112,\"nodes\":[],\"connections\":[]}",
    ),
    "MissingField",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":0,\"nodes\":[],\"connections\":[]}",
    ),
    "InvalidValue:bpm",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":\"fast\",\"nodes\":[],\"connections\":[]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":112,\"nodes\":{},\"connections\":[]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":112,\"nodes\":[{\"id\":\"s\",\"type\":\"sequencer\",\"notes\":[{\"start\":-1,\"duration\":1,\"pitch\":60,\"velocity\":90}]},{\"id\":\"o\",\"type\":\"output\"}],\"connections\":[]}",
    ),
    "InvalidValue:note",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":112,\"nodes\":[{\"id\":\"s\",\"type\":\"sequencer\",\"notes\":[{\"start\":0,\"duration\":1,\"pitch\":200,\"velocity\":90}]},{\"id\":\"o\",\"type\":\"output\"}],\"connections\":[]}",
    ),
    "InvalidValue:note",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":112,\"nodes\":[{\"id\":\"o\",\"type\":\"output\"}],\"connections\":[{\"from\":\"x\",\"to\":\"o\"}]}",
    ),
    "UnknownNode",
  )
}

///|
test "coverage extras: waveforms, plain gain, bad wiring" {
  // Sine waveform arm + unmodulated gain.
  let p = @graph.parse_project(
    "{\"format\":\"dawapp-playground/graph\",\"title\":\"S\",\"bpm\":120,\"sampleRate\":44100,\"nodes\":[{\"id\":\"s\",\"type\":\"sequencer\",\"notes\":[{\"start\":0,\"duration\":0.5,\"pitch\":69,\"velocity\":100,\"channel\":0}]},{\"id\":\"o\",\"type\":\"osc\",\"waveform\":\"sine\"},{\"id\":\"g\",\"type\":\"gain\",\"gain\":0.5},{\"id\":\"out\",\"type\":\"output\"}],\"connections\":[{\"from\":\"s\",\"to\":\"o\"},{\"from\":\"o\",\"to\":\"g\"},{\"from\":\"g\",\"to\":\"out\"}]}",
  )
  if @graph.render(p).peak() <= 0.0 {
    fail("sine render silent")
  }
  // Osc fed by an audio signal instead of events.
  let bad1 = @graph.Project::new(
    title="B",
    bpm=120.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="s", kind="sequencer"),
      @graph.Node::new(id="o1", kind="osc", waveform="sine"),
      @graph.Node::new(id="g", kind="gain", gain=0.5),
      @graph.Node::new(id="o2", kind="osc", waveform="sine"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="s", to="o1", is_mod=false),
      @graph.Connection::new(from="o1", to="g", is_mod=false),
      @graph.Connection::new(from="g", to="o2", is_mod=false),
      @graph.Connection::new(from="o2", to="out", is_mod=false),
    ],
  )
  let r1 : Result[@buffer.AudioBuffer, @graph.GraphError] = Ok(
    @graph.render(bad1),
  ) catch {
    e => Err(e)
  }
  match r1 {
    Ok(_) => fail("expected TypeMismatch")
    Err(e) => @debug.assert_eq(err_tag(e), "TypeMismatch")
  }
  // Filter with two audio inputs.
  let bad2 = @graph.Project::new(
    title="B",
    bpm=120.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="s", kind="sequencer"),
      @graph.Node::new(id="o1", kind="osc", waveform="sine"),
      @graph.Node::new(id="o2", kind="osc", waveform="square"),
      @graph.Node::new(id="f", kind="filter", cutoff=1000.0),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="s", to="o1", is_mod=false),
      @graph.Connection::new(from="s", to="o2", is_mod=false),
      @graph.Connection::new(from="o1", to="f", is_mod=false),
      @graph.Connection::new(from="o2", to="f", is_mod=false),
      @graph.Connection::new(from="f", to="out", is_mod=false),
    ],
  )
  let r2 : Result[@buffer.AudioBuffer, @graph.GraphError] = Ok(
    @graph.render(bad2),
  ) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("expected TypeMismatch")
    Err(e) => @debug.assert_eq(err_tag(e), "TypeMismatch")
  }
  // LFO wired without a ".mod" suffix in JSON (plain target id).
  let p2 = @graph.parse_project(
    "{\"format\":\"dawapp-playground/graph\",\"title\":\"L\",\"bpm\":120,\"sampleRate\":44100,\"nodes\":[{\"id\":\"s\",\"type\":\"sequencer\",\"notes\":[{\"start\":0,\"duration\":0.5,\"pitch\":69,\"velocity\":100,\"channel\":0}]},{\"id\":\"o\",\"type\":\"osc\",\"waveform\":\"sine\"},{\"id\":\"l\",\"type\":\"lfo\",\"rate\":2.0,\"depth\":0.1},{\"id\":\"out\",\"type\":\"output\"}],\"connections\":[{\"from\":\"s\",\"to\":\"o\"},{\"from\":\"l\",\"to\":\"o\"},{\"from\":\"o\",\"to\":\"out\"}]}",
  )
  @debug.assert_eq(p2.connections()[1].is_mod(), false)
  // A modulation connection serialises with the .mod suffix.
  let modp = @graph.Project::new(
    title="M",
    bpm=120.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="o", kind="osc", waveform="sine"),
      @graph.Node::new(id="l", kind="lfo", rate=2.0, depth=0.1),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="l", to="o", is_mod=true),
      @graph.Connection::new(from="o", to="out", is_mod=false),
    ],
  )
  let mod_json = @graph.project_to_json(modp)
  if !mod_json.contains("o.mod") {
    fail("mod connection must serialise with .mod")
  }
  @debug.assert_eq(@graph.parse_project(mod_json), modp)
  // JSON type errors.
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":120,\"sampleRate\":44100,\"nodes\":{},\"connections\":[]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":120,\"sampleRate\":44100,\"nodes\":[5],\"connections\":[]}",
    ),
    "WrongType",
  )
}

///|
test "coverage extras: export helpers" {
  @debug.assert_eq(@graph.xml_escape("a>b"), "a&gt;b")
  // All twelve pitch classes, via pitch_spelling.
  let classes = [
    (60, ("C", 0, 4)),
    (61, ("C", 1, 4)),
    (62, ("D", 0, 4)),
    (63, ("D", 1, 4)),
    (64, ("E", 0, 4)),
    (65, ("F", 0, 4)),
    (66, ("F", 1, 4)),
    (67, ("G", 0, 4)),
    (68, ("G", 1, 4)),
    (69, ("A", 0, 4)),
    (70, ("A", 1, 4)),
    (71, ("B", 0, 4)),
  ]
  for (midi, want) in classes {
    @debug.assert_eq(@graph.pitch_spelling(midi), want)
  }
  @debug.assert_eq(@graph.note_type(1920), ("whole", 0))
  @debug.assert_eq(@graph.note_type(960), ("half", 0))
  @debug.assert_eq(@graph.note_type(720), ("quarter", 1))
  @debug.assert_eq(@graph.note_type(360), ("eighth", 1))
  @debug.assert_eq(@graph.note_type(240), ("eighth", 0))
  @debug.assert_eq(@graph.note_type(120), ("16th", 0))
  // MusicXML: a gap becomes a rest, a note crossing the bar
  // line is clamped, a sharp gets an <alter>.
  let p = @graph.Project::new(
    title="Gaps",
    bpm=120.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="s", kind="sequencer", notes=[
        @graph.SeqNote::new(start=1.0, duration=0.5, pitch=63, velocity=90),
        @graph.SeqNote::new(start=3.5, duration=1.0, pitch=62, velocity=90),
        @graph.SeqNote::new(start=0.0, duration=0.5, pitch=65, velocity=90),
      ]),
      @graph.Node::new(id="o", kind="osc", waveform="sine"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="s", to="o", is_mod=false),
      @graph.Connection::new(from="o", to="out", is_mod=false),
    ],
  )
  let xml = @graph.to_musicxml(p)
  if !xml.contains("<rest/>") {
    fail("gap must become a rest")
  }
  if !xml.contains("<alter>1</alter>") {
    fail("D# must carry an alter")
  }
}

///|
test "coverage extras 2: square wave, sort swap, ampersand" {
  let p = @graph.Project::new(
    title="Sq",
    bpm=120.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="s", kind="sequencer", notes=[
        @graph.SeqNote::new(start=1.0, duration=0.5, pitch=69, velocity=100),
        @graph.SeqNote::new(start=0.0, duration=0.5, pitch=62, velocity=100),
      ]),
      @graph.Node::new(id="o", kind="osc", waveform="square"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="s", to="o", is_mod=false),
      @graph.Connection::new(from="o", to="out", is_mod=false),
    ],
  )
  if @graph.render(p).peak() <= 0.0 {
    fail("square render silent")
  }
  // Unsorted sequencer notes force the event sort to swap.
  let mid = @graph.export_midi(p)
  if mid.length() <= 14 {
    fail("midi too small")
  }
  @debug.assert_eq(@graph.xml_escape("a&b"), "a&amp;b")
  // as_string / as_int WrongType via JSON.
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":5,\"bpm\":120,\"nodes\":[],\"connections\":[]}",
    ),
    "WrongType",
  )
  @debug.assert_eq(
    parse_err(
      "{\"format\":\"dawapp-playground/graph\",\"title\":\"t\",\"bpm\":120,\"nodes\":[{\"id\":\"o\",\"type\":\"osc\",\"channel\":\"x\"}],\"connections\":[]}",
    ),
    "WrongType",
  )
}

///|
test "coverage extras 3: saw, overlapping events, quoted title" {
  let p = @graph.Project::new(
    title="a\"b",
    bpm=120.0,
    sample_rate=44100,
    nodes=[
      @graph.Node::new(id="s", kind="sequencer", notes=[
        @graph.SeqNote::new(start=0.0, duration=4.0, pitch=62, velocity=100),
        @graph.SeqNote::new(start=1.0, duration=0.5, pitch=69, velocity=100),
      ]),
      @graph.Node::new(id="o", kind="osc", waveform="saw"),
      @graph.Node::new(id="out", kind="output"),
    ],
    connections=[
      @graph.Connection::new(from="s", to="o", is_mod=false),
      @graph.Connection::new(from="o", to="out", is_mod=false),
    ],
  )
  if @graph.render(p).peak() <= 0.0 {
    fail("saw render silent")
  }
  // The long note's NoteOff comes after the short note's
  // NoteOn: the event sort must swap.
  let events = @graph.midi_events(p)
  @debug.assert_eq(events[1].tick(), 0)
  if !@graph.to_musicxml(p).contains("a&quot;b") {
    fail("quoted title must be escaped")
  }
}

///|
test "coverage extras 4: apostrophe escape" {
  @debug.assert_eq(@graph.xml_escape("a'b"), "a&apos;b")
}
