///|
/// The 82 probes. Each item is built in the closest
/// representation the current model offers: typed fields
/// where they exist, a generic entity where they do not,
/// an opaque payload where nothing interprets the data.
/// The predicate states the meaning that must survive;
/// edit, export and interpretation checks state what
/// handling would look like. Defaults: the edit is a
/// transposition, a typed item is expected to survive it
/// with its predicate intact, and a generic or opaque item
/// gets no edit/export/interpretation credit unless the
/// probe supplies a check that actually passes.

///|
fn make_probe(
  group : String,
  name : String,
  repr : Representation,
  build : () -> @ir.Project,
  check : (@ir.Project) -> Bool,
  edit~ : (@ir.Project) -> @ir.Project = fn(p) { @edit.transpose(p, 2) },
  edit_check~ : (@ir.Project) -> Bool = fn(_) { false },
  edit_survives~ : Bool = false,
  export_check~ : (Exported) -> Bool = fn(_) { false },
  interpret~ : (@ir.Project) -> Bool = fn(_) { false },
) -> Probe {
  {
    group,
    name,
    repr,
    build,
    check,
    edit,
    edit_check: if edit_survives {
      check
    } else {
      edit_check
    },
    export_check,
    interpret,
  }
}

///|
fn note_project(note : @ir.Note) -> @ir.Project {
  { ..@ir.Project::empty("Probe"), notes: [note], }
}

///|
fn entity_of(
  plane : @ir.Plane,
  kind : String,
  label : String,
  attrs : Array[(String, String)],
) -> @ir.Entity {
  {
    id: "e1",
    plane,
    kind,
    label,
    start: @ir.Rational::from_int(0),
    duration: @ir.Rational::from_int(4),
    attrs,
  }
}

///|
fn has_entity(
  project : @ir.Project,
  kind : String,
  label : String,
  attrs : Array[(String, String)],
) -> Bool {
  for entity in project.entities {
    if entity.kind == kind && entity.label == label {
      let mut ok = true
      for (key, value) in attrs {
        ok = ok && entity.attr(key) == value
      }
      if ok {
        return true
      }
    }
  }
  false
}

///|
/// The same attached plug-in in VST3 form: class-id
/// descriptor, plain parameter values, two-stream state
/// container as the opaque blob. The catalog checks that
/// it crosses DAWproject the same way the CLAP form does,
/// so the measured verdicts cover both backends.
fn probe_attached_vst3() -> @plugin.Attached {
  {
    ..probe_attached(),
    descriptor: {
      format: @plugin.Format::Vst3,
      id: "2046504473616C633172666400000000",
      name: "Dragonfly Hall Reverb",
      vendor: "Michael Willis and Rob vd Berg",
      version: "3.2.10",
    },
  }
}

///|
fn vst3_attached_roundtrip_ok() -> Bool {
  let project = @plugin.attach(
    @ir.Project::empty("Probe"),
    probe_attached_vst3(),
  )
  let (dawproject, _) = @convert.export_dawproject(project)
  let (back, _) = @convert.import_dawproject(dawproject)
  let attached = @plugin.attached_plugins(back)
  attached.length() == 1 &&
  attached[0].descriptor.format == @plugin.Format::Vst3 &&
  attached[0].descriptor.id == "2046504473616C633172666400000000" &&
  attached[0].state == b"\x00\x01state\xff" &&
  attached[0].parameters.length() == 1 &&
  attached[0].parameters[0].value == 62.5
}

///|
fn probe_attached() -> @plugin.Attached {
  {
    instance_id: "probe1",
    track: "Bass",
    descriptor: {
      format: @plugin.Format::Clap,
      id: "studio.kx.distrho.Nekobi",
      name: "Nekobi",
      vendor: "Sean Bolton, falkTX",
      version: "",
    },
    state: b"\x00\x01state\xff",
    parameters: [
      {
        parameter: {
          id: 2U,
          name: "Cutoff",
          module_path: "cutoff",
          min_value: 0.0,
          max_value: 100.0,
          default_value: 25.0,
          flags: 32U,
        },
        value: 62.5,
      },
    ],
  }
}

///|
/// A generic-entity item: preserved by construction, and
/// nothing more is claimed unless checks are supplied.
fn entity_probe(
  group : String,
  name : String,
  plane : @ir.Plane,
  kind : String,
  label : String,
  attrs : Array[(String, String)],
) -> Probe {
  make_probe(
    group,
    name,
    GenericRepresentation,
    fn() {
      {
        ..@ir.Project::empty("Probe"),
        entities: [entity_of(plane, kind, label, attrs)],
      }
    },
    fn(p) { has_entity(p, kind, label, attrs) },
  )
}

///|
fn opaque_probe(
  group : String,
  name : String,
  format : String,
  payload : String,
) -> Probe {
  make_probe(
    group,
    name,
    OpaqueRepresentation,
    fn() {
      {
        ..@ir.Project::empty("Probe"),
        opaque_items: [{ id: "o1", format, payload, }],
      }
    },
    fn(p) {
      p.opaque_items.length() == 1 &&
      p.opaque_items[0].format == format &&
      p.opaque_items[0].payload == payload
    },
  )
}

///|
/// A registry entry is a typed record, but no subsystem
/// computes with registry contents yet.
fn registry_probe(
  group : String,
  name : String,
  kind : @ir.RegistryKind,
  id : String,
  entry_name : String,
  state : String,
) -> Probe {
  make_probe(
    group,
    name,
    TypedRepresentation,
    fn() {
      {
        ..@ir.Project::empty("Probe"),
        registries: [{ id, kind, name: entry_name, state, }],
      }
    },
    fn(p) {
      p.registries.length() == 1 &&
      p.registries[0].kind == kind &&
      p.registries[0].name == entry_name &&
      p.registries[0].state == state
    },
    edit_survives=true,
  )
}

///|
/// A typed choice: fixing it is a real edit, lint really
/// validates it, and both exporters drop it.
fn choice_probe(
  group : String,
  name : String,
  options : Array[String],
) -> Probe {
  make_probe(
    group,
    name,
    TypedRepresentation,
    fn() {
      {
        ..@ir.Project::empty("Probe"),
        choices: [{ id: "c1", options, chosen: "", }],
      }
    },
    fn(p) {
      p.choices.length() == 1 &&
      p.choices[0].options.length() == options.length() &&
      p.choices[0].chosen == ""
    },
    edit=fn(p) { @edit.fix_choice(p, "c1", options[1]) },
    edit_check=fn(p) { p.choices[0].chosen == options[1] },
    interpret=fn(p) {
      let broken = {
        ..p,
        choices: [{ id: "c1", options, chosen: "not-an-option", }],
      }
      broken.lint().length() > 0
    },
  )
}

///|
/// A typed link between two notes: lint validates its
/// endpoints, both exporters drop it.
fn link_probe(group : String, name : String, kind : String) -> Probe {
  make_probe(
    group,
    name,
    TypedRepresentation,
    fn() {
      {
        ..@ir.Project::empty("Probe"),
        notes: [
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(1),
            spelled="C4",
            midi=60,
          ),
          @ir.Note::new(
            id="n2",
            track="Main",
            start=@ir.Rational::from_int(1),
            duration=@ir.Rational::from_int(1),
            spelled="D4",
            midi=62,
          ),
        ],
        links: [{ from_id: "n1", to_id: "n2", kind, }],
      }
    },
    fn(p) {
      p.links.length() == 1 &&
      p.links[0].from_id == "n1" &&
      p.links[0].to_id == "n2" &&
      p.links[0].kind == kind
    },
    edit_survives=true,
    interpret=fn(p) {
      let broken = { ..p, links: [{ from_id: "n1", to_id: "ghost", kind, }], }
      broken.lint().length() > 0
    },
  )
}

///|
fn contains_text(text : String, needle : String) -> Bool {
  for i in 0..<=(text.length() - needle.length()) {
    if text[i:i + needle.length()] == needle {
      return true
    }
  }
  false
}

///|
fn contains_bytes(bytes : Bytes, pattern : Array[Int32]) -> Bool {
  for i in 0..<=(bytes.length() - pattern.length()) {
    let mut ok = true
    for j in 0..<pattern.length() {
      if bytes[i + j].to_int() != pattern[j] {
        ok = false
      }
    }
    if ok {
      return true
    }
  }
  false
}

///|
fn approx(a : Double, b : Double, tolerance : Double) -> Bool {
  let diff = if a > b { a - b } else { b - a }
  diff < tolerance
}

///|
fn render_config() -> @render.RenderConfig {
  { sample_rate: 8000, reverb_mix: 0.22, master_gain: 0.8, }
}

///|
fn render_peak(project : @ir.Project) -> Double {
  @render.peak(@render.render_samples(project, render_config()))
}

///|
/// True when rendering the two projects audibly differs.
fn renders_differ(a : @ir.Project, b : @ir.Project) -> Bool {
  let sa = @render.render_samples(a, render_config())
  let sb = @render.render_samples(b, render_config())
  // Compare the common prefix only: a longer project is not
  // by itself an audible difference in the feature.
  let n = sa.length().min(sb.length())
  let mut energy_a = 0.0
  let mut energy_b = 0.0
  let mut peak_a = 0.0
  let mut peak_b = 0.0
  for i in 0..<n {
    energy_a = energy_a + sa[i] * sa[i]
    energy_b = energy_b + sb[i] * sb[i]
    let va = if sa[i] < 0.0 { -sa[i] } else { sa[i] }
    let vb = if sb[i] < 0.0 { -sb[i] } else { sb[i] }
    if va > peak_a {
      peak_a = va
    }
    if vb > peak_b {
      peak_b = vb
    }
  }
  approx(energy_a, energy_b, 0.001) == false ||
  approx(peak_a, peak_b, 0.001) == false
}

///|
fn with_automation_value(project : @ir.Project, value : Double) -> @ir.Project {
  let points : Array[@ir.AutomationPoint] = []
  for point in project.automation {
    points.push({ ..point, value, })
  }
  { ..project, automation: points, }
}

///|
fn has_tempo(project : @ir.Project, at : Int32, bpm : Double) -> Bool {
  for point in project.tempo_map {
    if point.at == @ir.Rational::from_int(at) && approx(point.bpm, bpm, 0.01) {
      return true
    }
  }
  false
}

///|
pub fn probes() -> Array[Probe] {
  [
    // Pitch
    make_probe(
      "Pitch",
      "spelled pitch",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(1),
            spelled="Db4",
            midi=61,
          ),
        )
      },
      fn(p) { p.notes[0].spelled == "Db4" },
      // A whole tone above Db is Eb; transposition respells
      // with sharps and produces D# instead.
      edit_check=fn(p) { p.notes[0].spelled == "Eb4" },
      export_check=fn(e) { e.xml_back.notes[0].spelled == "Db4" },
      interpret=fn(p) {
        let (xml, _) = @convert.export_musicxml(p)
        contains_text(xml, "<step>D</step>") &&
        contains_text(xml, "<alter>-1</alter>")
      },
    ),
    make_probe(
      "Pitch",
      "sounding pitch",
      TypedRepresentation,
      fn() {
        // A transposing part: written D4, sounding C4.
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(1),
            spelled="D4",
            midi=60,
          ),
        )
      },
      fn(p) { p.notes[0].spelled == "D4" && p.notes[0].midi == 60 },
      edit_check=fn(p) { p.notes[0].midi == 62 },
      export_check=fn(e) { e.smf_back.notes[0].midi == 60 },
      interpret=fn(p) { approx(p.notes[0].frequency(), 261.63, 0.1) },
    ),
    make_probe(
      "Pitch",
      "microtonal deviation",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(1),
            spelled="E4",
            midi=64,
            cents=50.0,
          ),
        )
      },
      fn(p) { p.notes[0].cents == 50.0 },
      // SMF pitch bend of +2048 (raw 10240) on channel 0.
      edit_survives=true,
      export_check=fn(e) { contains_bytes(e.smf, [0xE0, 0, 80]) },
      // Interpretation is the sounding frequency and the
      // cents reaching a plug-in host as a tuning event;
      // whether a given plug-in honours it is measured
      // against real plug-ins, not decided here.
      interpret=fn(p) {
        let (events, _) = @plugin.plan_events(
          p,
          track="Main",
          instance_id="probe",
          sample_rate=44100,
          tail_seconds=0.0,
        )
        approx(p.notes[0].frequency(), 339.29, 0.5) &&
        events.length() == 2 &&
        events[0].cents == 50.0
      },
    ),
    registry_probe(
      "Pitch",
      "tuning system",
      @ir.RegistryKind::Tuning,
      "edo31",
      "31-EDO",
      "31-equal-divisions",
    ),
    make_probe(
      "Pitch",
      "pitch bend curve",
      TypedRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(4),
              spelled="C4",
              midi=60,
            ),
          ),
          automation: [
            {
              at: @ir.Rational::from_int(0),
              param: "pitch-bend",
              value: 0.0,
              interp: "linear",
            },
            {
              at: @ir.Rational::from_int(2),
              param: "pitch-bend",
              value: 2.0,
              interp: "linear",
            },
          ],
        }
      },
      fn(p) { p.automation.length() == 2 && p.automation[1].value == 2.0 },
      edit_survives=true,
      // DAWproject carries it as pitchBend expression points.
      export_check=fn(e) {
        e.dawproject_back.automation.length() == 2 &&
        e.dawproject_back.automation[1].param == "pitch-bend" &&
        e.dawproject_back.automation[1].value == 2.0
      },
      // The renderer reads only the volume parameter, so a
      // bend curve changes nothing that sounds.
      interpret=fn(p) { renders_differ(p, { ..p, automation: [], }) },
    ),
    entity_probe(
      "Pitch",
      "vibrato",
      @ir.Plane::Performance,
      "vibrato",
      "voice",
      [("rate-hz", "5.2"), ("depth-cents", "35")],
    ),
    entity_probe(
      "Pitch",
      "glissando/portamento",
      @ir.Plane::Performance,
      "glissando",
      "slide",
      [("from", "C4"), ("to", "C5"), ("curve", "exponential")],
    ),
    // Time
    make_probe(
      "Time",
      "beat position",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::new(3, 2),
            duration=@ir.Rational::from_int(1),
            spelled="C4",
            midi=60,
          ),
        )
      },
      fn(p) { p.notes[0].start == @ir.Rational::new(3, 2) },
      edit=fn(p) { @edit.quantize(p, @ir.Rational::new(1, 2)).0 },
      edit_survives=true,
      export_check=fn(e) {
        e.smf_back.notes[0].start == @ir.Rational::new(3, 2)
      },
      interpret=fn(p) {
        approx(p.beat_to_seconds(p.notes[0].start), 0.75, 0.001)
      },
    ),
    make_probe(
      "Time",
      "written duration",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::new(3, 2),
            spelled="C4",
            midi=60,
          ),
        )
      },
      fn(p) { p.notes[0].duration == @ir.Rational::new(3, 2) },
      edit=fn(p) { @edit.split_note(p, "n1", @ir.Rational::new(1, 2)) },
      edit_check=fn(p) {
        p.notes.length() == 2 && approx(@edit.total_duration(p), 1.5, 0.001)
      },
      export_check=fn(e) {
        e.smf_back.notes[0].duration == @ir.Rational::new(3, 2)
      },
      interpret=fn(p) { p.end_beat() == @ir.Rational::new(3, 2) },
    ),
    make_probe(
      "Time",
      "tempo map",
      TypedRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(8),
              spelled="C4",
              midi=60,
            ),
          ),
          tempo_map: [{ at: @ir.Rational::from_int(4), bpm: 60.0, }],
        }
      },
      fn(p) { has_tempo(p, 4, 60.0) },
      edit_survives=true,
      export_check=fn(e) { has_tempo(e.smf_back, 4, 60.0) },
      // 4 beats at 120 bpm plus 4 beats at 60 bpm is 6 s.
      interpret=fn(p) {
        approx(p.beat_to_seconds(@ir.Rational::from_int(8)), 6.0, 0.001)
      },
    ),
    make_probe(
      "Time",
      "meter map",
      TypedRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(3),
              spelled="C4",
              midi=60,
            ),
          ),
          meter_map: [{ at: @ir.Rational::from_int(0), beats: 3, unit: 4, }],
        }
      },
      fn(p) { p.meter_map.length() == 1 && p.meter_map[0].beats == 3 },
      // SMF time-signature meta: FF 58 04 03 02 24 08.
      edit_survives=true,
      export_check=fn(e) { contains_bytes(e.smf, [0xFF, 0x58, 4, 3, 2, 24, 8]) },
      // The MusicXML exporter writes the meter map.
      interpret=fn(p) {
        let (xml, _) = @convert.export_musicxml(p)
        contains_text(xml, "<beats>3</beats>")
      },
    ),
    make_probe(
      "Time",
      "tuplets",
      TypedRepresentation,
      fn() {
        let notes : Array[@ir.Note] = []
        for i in 0..<3 {
          notes.push(
            @ir.Note::new(
              id="n\{i}",
              track="Main",
              start=@ir.Rational::new(i, 3),
              duration=@ir.Rational::new(1, 3),
              spelled="C4",
              midi=60,
            ),
          )
        }
        { ..@ir.Project::empty("Probe"), notes, }
      },
      fn(p) {
        p.notes.length() == 3 &&
        p.notes[1].start == @ir.Rational::new(1, 3) &&
        p.notes[1].duration == @ir.Rational::new(1, 3)
      },
      edit=fn(p) { @edit.quantize(p, @ir.Rational::new(1, 3)).0 },
      edit_survives=true,
      export_check=fn(e) {
        e.smf_back.notes.length() == 3 &&
        e.smf_back.notes[1].start == @ir.Rational::new(1, 3)
      },
      interpret=fn(p) { p.end_beat() == @ir.Rational::from_int(1) },
    ),
    make_probe(
      "Time",
      "grace notes",
      TypedRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          notes: [
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::new(1, 8),
              spelled="D4",
              midi=62,
              articulation="grace",
            ),
            @ir.Note::new(
              id="n2",
              track="Main",
              start=@ir.Rational::new(1, 8),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
          ],
        }
      },
      fn(p) {
        p.notes[0].articulation == "grace" &&
        p.notes[0].duration == @ir.Rational::new(1, 8)
      },
      edit_survives=true,
      export_check=fn(e) {
        e.smf_back.notes.length() == 2 &&
        e.smf_back.notes[0].duration == @ir.Rational::new(1, 8)
      },
      // A grace note steals time from its main note; here
      // it simply extends the piece to 9/8 beats.
      interpret=fn(p) { p.end_beat() == @ir.Rational::from_int(1) },
    ),
    entity_probe(
      "Time",
      "swing/groove",
      @ir.Plane::Structure,
      "swing",
      "groove",
      [("ratio", "2:1"), ("grid", "eighth")],
    ),
    make_probe(
      "Time",
      "fermata and pauses",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(2),
            spelled="C4",
            midi=60,
            articulation="fermata",
          ),
        )
      },
      fn(p) { p.notes[0].articulation == "fermata" },
      edit_survives=true,
      export_check=fn(e) { contains_text(e.xml, "<fermata/>") },
      // Nothing lengthens the note when it sounds.
      interpret=fn(p) {
        let plain = { ..p, notes: [{ ..p.notes[0], articulation: "", }], }
        renders_differ(p, plain)
      },
    ),
    make_probe(
      "Time",
      "microtiming",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::new(1, 100),
            duration=@ir.Rational::from_int(1),
            spelled="C4",
            midi=60,
          ),
        )
      },
      fn(p) { p.notes[0].start == @ir.Rational::new(1, 100) },
      edit=fn(p) { @edit.humanize(p, 42U, 0.01) },
      edit_check=fn(p) {
        let start = p.notes[0].start.to_double()
        start >= 0.0 && start < 0.03
      },
      // The 480-PPQ tick grid rounds 1/100 beat to 5/480;
      // DAWproject decimal beats keep it exact.
      export_check=fn(e) {
        e.dawproject_back.notes[0].start == @ir.Rational::new(1, 100)
      },
      interpret=fn(p) {
        approx(p.beat_to_seconds(p.notes[0].start), 0.005, 0.001)
      },
    ),
    choice_probe("Time", "free/aleatoric timing", ["order-a", "order-b"]),
    // Articulation and dynamics
    make_probe(
      "Articulation and dynamics",
      "velocity",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(1),
            spelled="C4",
            midi=60,
            velocity=127,
          ),
        )
      },
      fn(p) { p.notes[0].velocity == 127 },
      edit_survives=true,
      export_check=fn(e) { e.smf_back.notes[0].velocity == 127 },
      interpret=fn(p) {
        let quiet = { ..p, notes: [{ ..p.notes[0], velocity: 10, }], }
        render_peak(p) > render_peak(quiet) + 0.05
      },
    ),
    make_probe(
      "Articulation and dynamics",
      "articulation marks",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(1),
            spelled="C4",
            midi=60,
            articulation="staccato",
          ),
        )
      },
      fn(p) { p.notes[0].articulation == "staccato" },
      edit_survives=true,
      export_check=fn(e) { contains_text(e.xml, "<staccato/>") },
      // The renderer does not shorten a staccato note.
      interpret=fn(p) {
        let plain = { ..p, notes: [{ ..p.notes[0], articulation: "", }], }
        renders_differ(p, plain)
      },
    ),
    make_probe(
      "Articulation and dynamics",
      "dynamics marks",
      TypedRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
          ),
          automation: [
            {
              at: @ir.Rational::from_int(0),
              param: "volume",
              value: 0.6,
              interp: "step",
            },
          ],
          entities: [
            entity_of(@ir.Plane::Annotation, "dynamics", "mf", [("level", "mf")]),
          ],
        }
      },
      fn(p) {
        p.automation.length() == 1 &&
        p.automation[0].value == 0.6 &&
        has_entity(p, "dynamics", "mf", [("level", "mf")])
      },
      edit_survives=true,
      // The mf mark crosses MusicXML as notation and
      // returns as both the mark and the volume point.
      export_check=fn(e) {
        e.xml_back.automation.length() == 1 &&
        e.xml_back.automation[0].value == 0.6 &&
        has_entity(e.xml_back, "dynamics", "mf", [("level", "mf")])
      },
      interpret=fn(p) {
        render_peak(p) < render_peak(with_automation_value(p, 1.0))
      },
    ),
    make_probe(
      "Articulation and dynamics",
      "hairpins",
      TypedRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          notes: [
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
            @ir.Note::new(
              id="n2",
              track="Main",
              start=@ir.Rational::from_int(4),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
          ],
          automation: [
            {
              at: @ir.Rational::from_int(0),
              param: "volume",
              value: 0.2,
              interp: "linear",
            },
            {
              at: @ir.Rational::from_int(4),
              param: "volume",
              value: 0.9,
              interp: "linear",
            },
          ],
        }
      },
      fn(p) { p.automation.length() == 2 && p.automation[1].value == 0.9 },
      edit_survives=true,
      export_check=fn(e) {
        e.dawproject_back.automation.length() == 2 &&
        e.dawproject_back.automation[1].value == 0.9
      },
      // Volume is read per note start, so the second note
      // sounds louder; the ramp between notes is not read.
      interpret=fn(p) {
        render_peak(p) > render_peak(with_automation_value(p, 0.2)) + 0.05
      },
    ),
    make_probe(
      "Articulation and dynamics",
      "pedal",
      GenericRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
          ),
          entities: [
            entity_of(@ir.Plane::Performance, "pedal", "sustain", [
              ("state", "down"),
            ]),
          ],
        }
      },
      fn(p) { has_entity(p, "pedal", "sustain", [("state", "down")]) },
      edit_check=fn(p) {
        has_entity(p, "pedal", "sustain", [("state", "down")])
      },
      // SMF sustain control change: B0 40 7F.
      export_check=fn(e) { contains_bytes(e.smf, [0xB0, 64, 127]) },
      // The renderer ignores the pedal.
      interpret=fn(p) { renders_differ(p, { ..p, entities: [], }) },
    ),
    entity_probe(
      "Articulation and dynamics",
      "bowing/fingering/position",
      @ir.Plane::Performance,
      "fingering",
      "left-hand",
      [("finger", "3"), ("position", "third")],
    ),
    entity_probe(
      "Articulation and dynamics",
      "extended techniques",
      @ir.Plane::Performance,
      "extended-technique",
      "multiphonic",
      [("technique", "multiphonic"), ("fingering", "fork")],
    ),
    // Timbre and audio
    make_probe(
      "Timbre and audio",
      "instrument identity",
      GenericRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Melody",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
          ),
          entities: [
            entity_of(@ir.Plane::Sound, "track", "Melody", [
              ("instrument", "piano"),
              ("pan", "0"),
            ]),
          ],
        }
      },
      fn(p) { has_entity(p, "track", "Melody", [("instrument", "piano")]) },
      edit_check=fn(p) {
        has_entity(p, "track", "Melody", [("instrument", "piano")])
      },
      // No program change is written; the re-imported track
      // is just a channel number.
      export_check=fn(e) { e.smf_back.notes[0].track == "Melody" },
      interpret=fn(p) {
        let koto = {
          ..p,
          entities: [
            entity_of(@ir.Plane::Sound, "track", "Melody", [
              ("instrument", "koto"),
              ("pan", "0"),
            ]),
          ],
        }
        renders_differ(p, koto)
      },
    ),
    make_probe(
      "Timbre and audio",
      "synthesis parameters",
      GenericRepresentation,
      fn() {
        let project = @plugin.attach(
          note_project(
            @ir.Note::new(
              id="n1",
              track="Bass",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C3",
              midi=48,
            ),
          ),
          probe_attached(),
        )
        {
          ..project,
          automation: [
            {
              at: @ir.Rational::from_int(0),
              param: @plugin.automation_name("probe1", 2U),
              value: 80.0,
              interp: "linear",
            },
          ],
        }
      },
      fn(p) {
        let attached = @plugin.attached_plugins(p)
        attached.length() == 1 &&
        attached[0].parameters.length() == 1 &&
        attached[0].parameters[0].parameter.name == "Cutoff" &&
        attached[0].parameters[0].value == 62.5
      },
      edit_survives=true,
      // DAWproject carries the parameter by name, value and
      // range; the stable parameter id does not cross.
      export_check=fn(e) {
        let attached = @plugin.attached_plugins(e.dawproject_back)
        attached.length() == 1 &&
        attached[0].parameters.length() == 1 &&
        attached[0].parameters[0].parameter.name == "Cutoff" &&
        attached[0].parameters[0].value == 62.5
      },
      // Parameter automation becomes a timed event for the
      // host; the native CLAP and VST3 backends apply it in
      // process. The VST3 form of the same attached plug-in
      // must cross DAWproject identically.
      interpret=fn(p) {
        let (events, _) = @plugin.plan_events(
          p,
          track="Bass",
          instance_id="probe1",
          sample_rate=44100,
          tail_seconds=0.0,
        )
        let mut found = false
        for event in events {
          if event.kind == @plugin.EventKind::ParamValue &&
            event.param_id == 2U &&
            event.value == 80.0 {
            found = true
          }
        }
        found && vst3_attached_roundtrip_ok()
      },
    ),
    make_probe(
      "Timbre and audio",
      "audio clips",
      GenericRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          entities: [
            entity_of(@ir.Plane::Sound, "audio-clip", "tape", [
              ("file", "tape.wav"),
              ("channels", "2"),
            ]),
          ],
        }
      },
      fn(p) { has_entity(p, "audio-clip", "tape", [("file", "tape.wav")]) },
      // DAWproject carries the clip and its file reference;
      // the audio data itself is not embedded by this
      // converter, and nothing plays the clip.
      export_check=fn(e) {
        has_entity(e.dawproject_back, "audio-clip", "tape", [
          ("file", "tape.wav"),
        ])
      },
    ),
    entity_probe(
      "Timbre and audio",
      "warp/time-stretch",
      @ir.Plane::Sound,
      "warp",
      "clip",
      [("ratio", "1.5"), ("preserve-pitch", "true")],
    ),
    entity_probe(
      "Timbre and audio",
      "effects chain",
      @ir.Plane::Sound,
      "effect",
      "reverb",
      [("type", "reverb"), ("mix", "0.3"), ("order", "1")],
    ),
    make_probe(
      "Timbre and audio",
      "automation curves",
      TypedRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
          ),
          automation: [
            {
              at: @ir.Rational::from_int(0),
              param: "volume",
              value: 0.0,
              interp: "linear",
            },
          ],
        }
      },
      fn(p) { p.automation.length() == 1 && p.automation[0].value == 0.0 },
      edit_survives=true,
      export_check=fn(e) {
        e.dawproject_back.automation.length() == 1 &&
        e.dawproject_back.automation[0].param == "volume"
      },
      interpret=fn(p) { render_peak(p) == 0.0 },
    ),
    make_probe(
      "Timbre and audio",
      "plugin state",
      OpaqueRepresentation,
      fn() { @plugin.attach(@ir.Project::empty("Probe"), probe_attached()) },
      fn(p) {
        let attached = @plugin.attached_plugins(p)
        attached.length() == 1 &&
        attached[0].descriptor.id == "studio.kx.distrho.Nekobi" &&
        attached[0].state == b"\x00\x01state\xff"
      },
      edit_survives=true,
      // DAWproject embeds the state file attached to its
      // device and it restores byte-for-byte. The blob
      // itself stays opaque: only the plug-in interprets
      // it, which the native CLAP and VST3 backends verify
      // against real plug-ins outside this catalog. The
      // VST3 blob is a two-stream container of our own.
      export_check=fn(e) {
        let attached = @plugin.attached_plugins(e.dawproject_back)
        attached.length() == 1 &&
        attached[0].descriptor.id == "studio.kx.distrho.Nekobi" &&
        attached[0].state == b"\x00\x01state\xff"
      },
      interpret=fn(p) {
        let attached = @plugin.attached_plugins(p)
        attached.length() == 1 &&
        attached[0].state.length() == 8 &&
        vst3_attached_roundtrip_ok()
      },
    ),
    // Space and environment
    make_probe(
      "Space and environment",
      "stereo pan",
      GenericRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Melody",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
            ),
          ),
          entities: [
            entity_of(@ir.Plane::Sound, "track", "Melody", [
              ("instrument", "piano"),
              ("pan", "-1"),
            ]),
          ],
        }
      },
      fn(p) { has_entity(p, "track", "Melody", [("pan", "-1")]) },
      edit_check=fn(p) { has_entity(p, "track", "Melody", [("pan", "-1")]) },
      // No pan control change (CC 10) is written; the
      // DAWproject channel pan carries it instead.
      export_check=fn(e) {
        has_entity(e.dawproject_back, "track", "Melody", [("pan", "-1")])
      },
      interpret=fn(p) {
        let samples = @render.render_samples(p, render_config())
        let mut left = 0.0
        let mut right = 0.0
        for i in 0..<(samples.length() / 2) {
          left = left + samples[i * 2] * samples[i * 2]
          right = right + samples[i * 2 + 1] * samples[i * 2 + 1]
        }
        left > right * 4.0
      },
    ),
    make_probe(
      "Space and environment",
      "object position",
      GenericRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          entities: [
            entity_of(@ir.Plane::Spatial, "object", "bird", [
              ("x", "-1"),
              ("y", "0.5"),
              ("z", "2"),
            ]),
          ],
        }
      },
      fn(p) { has_entity(p, "object", "bird", [("x", "-1"), ("z", "2")]) },
      edit_check=fn(p) {
        has_entity(p, "object", "bird", [("x", "-1"), ("z", "2")])
      },
      interpret=fn(p) {
        let trajectories = @spatial.trajectories_of(p)
        let position = @spatial.position_at(
          trajectories[0].1,
          @ir.Rational::from_int(0),
        )
        let (left, right, _) = @spatial.stereo_gains(position)
        left > right
      },
    ),
    make_probe(
      "Space and environment",
      "spatial trajectory",
      GenericRepresentation,
      fn() {
        let start = entity_of(@ir.Plane::Spatial, "object", "bird", [
          ("x", "-1"),
          ("y", "0"),
          ("z", "1"),
        ])
        let end = {
          ..entity_of(@ir.Plane::Spatial, "object", "bird", [
            ("x", "1"),
            ("y", "0"),
            ("z", "1"),
          ]),
          id: "e2",
          start: @ir.Rational::from_int(4),
        }
        { ..@ir.Project::empty("Probe"), entities: [start, end], }
      },
      fn(p) { p.entities.length() == 2 },
      edit_check=fn(p) { p.entities.length() == 2 },
      interpret=fn(p) {
        let trajectories = @spatial.trajectories_of(p)
        let middle = @spatial.position_at(
          trajectories[0].1,
          @ir.Rational::from_int(2),
        )
        approx(middle.x, 0.0, 0.001)
      },
    ),
    entity_probe(
      "Space and environment",
      "reverb environment",
      @ir.Plane::Spatial,
      "reverb-environment",
      "hall",
      [("rt60-s", "2.4"), ("size", "large")],
    ),
    entity_probe(
      "Space and environment",
      "channel configuration",
      @ir.Plane::Spatial,
      "channel-configuration",
      "layout",
      [("layout", "7.1.4"), ("speakers", "12")],
    ),
    // Text and voice
    make_probe(
      "Text and voice",
      "lyrics",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(1),
            spelled="C4",
            midi=60,
            lyric="sa",
          ),
        )
      },
      fn(p) { p.notes[0].lyric == "sa" },
      edit_survives=true,
      export_check=fn(e) { e.xml_back.notes[0].lyric == "sa" },
      // SMF lyric meta: FF 05 02 's' 'a'.
      interpret=fn(p) {
        let (bytes, _) = @convert.export_smf(p)
        contains_bytes(bytes, [0xFF, 0x05, 2, 115, 97])
      },
    ),
    make_probe(
      "Text and voice",
      "syllable alignment",
      TypedRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          notes: [
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="C4",
              midi=60,
              lyric="sa",
            ),
            @ir.Note::new(
              id="n2",
              track="Main",
              start=@ir.Rational::from_int(1),
              duration=@ir.Rational::from_int(1),
              spelled="D4",
              midi=62,
              lyric="ku",
            ),
          ],
        }
      },
      fn(p) {
        p.notes[0].lyric == "sa" &&
        p.notes[1].lyric == "ku" &&
        p.notes[1].start == @ir.Rational::from_int(1)
      },
      edit_survives=true,
      export_check=fn(e) {
        e.xml_back.notes.length() == 2 &&
        e.xml_back.notes[0].lyric == "sa" &&
        e.xml_back.notes[1].lyric == "ku"
      },
      interpret=fn(p) {
        let (bytes, _) = @convert.export_smf(p)
        contains_bytes(bytes, [0xFF, 0x05, 2, 115, 97]) &&
        contains_bytes(bytes, [0xFF, 0x05, 2, 107, 117])
      },
    ),
    entity_probe(
      "Text and voice",
      "spoken text",
      @ir.Plane::TextVoice,
      "spoken-text",
      "narration",
      [("text", "once-upon-a-time"), ("voice", "narrator")],
    ),
    entity_probe(
      "Text and voice",
      "vocal articulation",
      @ir.Plane::TextVoice,
      "vocal-articulation",
      "kick",
      [("articulator", "lips"), ("sound", "bilabial-plosive")],
    ),
    // Structure
    make_probe(
      "Structure",
      "sections and form",
      GenericRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          entities: [
            entity_of(@ir.Plane::Structure, "section", "chorus", [
              ("form", "AABA"),
              ("bars", "8"),
            ]),
          ],
        }
      },
      fn(p) { has_entity(p, "section", "chorus", [("form", "AABA")]) },
      // DAWproject carries it as a marker; the form and bar
      // count do not cross.
      export_check=fn(e) {
        has_entity(e.dawproject_back, "section", "chorus", [])
      },
    ),
    make_probe(
      "Structure",
      "repetition by reference",
      GenericRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          entities: [
            entity_of(@ir.Plane::Structure, "repeat", "chorus-again", [
              ("ref", "chorus"),
              ("times", "2"),
            ]),
          ],
        }
      },
      fn(p) {
        has_entity(p, "repeat", "chorus-again", [
          ("ref", "chorus"),
          ("times", "2"),
        ])
      },
      // MusicXML writes a repeat barline with the count;
      // the reference to a named section does not cross.
      export_check=fn(e) {
        contains_text(e.xml, "<repeat direction=\"backward\" times=\"2\"/>")
      },
    ),
    entity_probe(
      "Structure",
      "variation",
      @ir.Plane::Structure,
      "variation",
      "var-1",
      [("of", "theme"), ("change", "inversion")],
    ),
    make_probe(
      "Structure",
      "harmony/chord labels",
      GenericRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          entities: [
            entity_of(@ir.Plane::Structure, "chord", "Gm7", [
              ("chord", "Gm7"),
              ("function", "ii"),
            ]),
          ],
        }
      },
      fn(p) {
        has_entity(p, "chord", "Gm7", [("chord", "Gm7"), ("function", "ii")])
      },
      // MusicXML harmony carries the chord label; the
      // roman-numeral function does not cross with it.
      export_check=fn(e) {
        has_entity(e.xml_back, "chord", "Gm7", [("chord", "Gm7")])
      },
    ),
    link_probe("Structure", "motif relations", "motif-of"),
    // Notation and presentation
    make_probe(
      "Notation and presentation",
      "staff notation",
      GenericRepresentation,
      fn() {
        {
          ..note_project(
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::from_int(1),
              spelled="Bb4",
              midi=70,
            ),
          ),
          entities: [
            entity_of(@ir.Plane::Presentation, "staff", "treble", [
              ("clef", "G"),
              ("lines", "5"),
            ]),
          ],
        }
      },
      fn(p) {
        has_entity(p, "staff", "treble", [("clef", "G")]) &&
        p.notes[0].spelled == "Bb4"
      },
      edit_check=fn(p) { has_entity(p, "staff", "treble", [("clef", "G")]) },
      export_check=fn(e) { e.xml_back.notes[0].spelled == "Bb4" },
      interpret=fn(p) {
        let (xml, _) = @convert.export_musicxml(p)
        contains_text(xml, "<clef>")
      },
    ),
    make_probe(
      "Notation and presentation",
      "beaming",
      GenericRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          notes: [
            @ir.Note::new(
              id="n1",
              track="Main",
              start=@ir.Rational::from_int(0),
              duration=@ir.Rational::new(1, 2),
              spelled="C4",
              midi=60,
            ),
            @ir.Note::new(
              id="n2",
              track="Main",
              start=@ir.Rational::new(1, 2),
              duration=@ir.Rational::new(1, 2),
              spelled="D4",
              midi=62,
            ),
          ],
          entities: [
            entity_of(@ir.Plane::Presentation, "beam", "group-1", [
              ("notes", "n1,n2"),
              ("direction", "up"),
            ]),
          ],
        }
      },
      fn(p) { has_entity(p, "beam", "group-1", [("notes", "n1,n2")]) },
      // The MusicXML exporter writes beam elements for the listed notes.
      export_check=fn(e) { contains_text(e.xml, "<beam ") },
    ),
    make_probe(
      "Notation and presentation",
      "clefs and key signatures",
      GenericRepresentation,
      fn() {
        {
          ..@ir.Project::empty("Probe"),
          entities: [
            entity_of(@ir.Plane::Presentation, "clef-key", "bass", [
              ("clef", "F"),
              ("fifths", "-1"),
            ]),
          ],
        }
      },
      fn(p) {
        has_entity(p, "clef-key", "bass", [("clef", "F"), ("fifths", "-1")])
      },
      // The exporter writes the clef and key signature entities.
      export_check=fn(e) { contains_text(e.xml, "<fifths>-1</fifths>") },
      interpret=fn(p) {
        let (xml, _) = @convert.export_musicxml(p)
        contains_text(xml, "<sign>F</sign>")
      },
    ),
    entity_probe(
      "Notation and presentation",
      "layout/engraving",
      @ir.Plane::Presentation,
      "layout",
      "page-1",
      [("systems", "4"), ("page-size", "A4")],
    ),
    entity_probe(
      "Notation and presentation",
      "graphic notation",
      @ir.Plane::Presentation,
      "graphic-shape",
      "arc",
      [("shape", "rising-arc"), ("density", "sparse-to-dense")],
    ),
    entity_probe(
      "Notation and presentation",
      "braille notation",
      @ir.Plane::Presentation,
      "braille",
      "score",
      [("cells", "⠁⠃"), ("octave-marks", "explicit")],
    ),
    registry_probe(
      "Notation and presentation",
      "alternative notation systems",
      @ir.RegistryKind::Notation,
      "jianpu",
      "Jianpu",
      "numbered-notation",
    ),
    // Body and gesture
    entity_probe(
      "Body and gesture",
      "gesture trajectory",
      @ir.Plane::Body,
      "gesture",
      "right-hand",
      [("path", "arc"), ("speed", "fast")],
    ),
    entity_probe(
      "Body and gesture",
      "breath",
      @ir.Plane::Body,
      "breath",
      "phrase",
      [("pattern", "in-in-out"), ("depth", "deep")],
    ),
    entity_probe(
      "Body and gesture",
      "dance movement",
      @ir.Plane::Body,
      "dance",
      "step",
      [("step", "turn"), ("count", "4")],
    ),
    entity_probe(
      "Body and gesture",
      "conductor cues",
      @ir.Plane::Body,
      "conductor-cue",
      "downbeat",
      [("gesture", "downbeat"), ("tempo", "112")],
    ),
    entity_probe(
      "Body and gesture",
      "coupled hands/instrument state",
      @ir.Plane::Body,
      "coupled-hands",
      "scratch",
      [("left", "record"), ("right", "crossfader"), ("coupling", "chirp")],
    ),
    // Process and interaction
    entity_probe(
      "Process and interaction",
      "generative rules",
      @ir.Plane::Process,
      "generative-rule",
      "cellular",
      [("rule", "30"), ("seed", "7")],
    ),
    entity_probe(
      "Process and interaction",
      "adaptive states",
      @ir.Plane::Process,
      "state-machine",
      "combat",
      [("states", "calm,tense,combat"), ("quantize-beats", "4")],
    ),
    entity_probe(
      "Process and interaction",
      "live coding patterns",
      @ir.Plane::Process,
      "pattern-function",
      "euclid",
      [("code", "euclid(3,8)"), ("cycle-beats", "4")],
    ),
    choice_probe("Process and interaction", "choice/underspecification", [
      "chorus-1", "chorus-2",
    ]),
    entity_probe(
      "Process and interaction",
      "audience participation",
      @ir.Plane::Process,
      "audience",
      "clap",
      [("input", "clapping"), ("threshold", "0.5")],
    ),
    entity_probe(
      "Process and interaction",
      "sync cues",
      @ir.Plane::Process,
      "sync-cue",
      "video",
      [("timecode", "00:01:12:00"), ("target", "video")],
    ),
    // Document and provenance
    registry_probe(
      "Document and provenance",
      "authorship",
      @ir.RegistryKind::Agent,
      "composer",
      "Composer",
      "author",
    ),
    entity_probe(
      "Document and provenance",
      "version history",
      @ir.Plane::Document,
      "version",
      "v3",
      [("version", "3"), ("parent", "v2")],
    ),
    choice_probe("Document and provenance", "takes and comping", [
      "take-1", "take-2",
    ]),
    choice_probe("Document and provenance", "editorial alternatives", [
      "reading-a", "reading-b",
    ]),
    opaque_probe(
      "Document and provenance", "rights metadata", "rights-xml", "all-rights-reserved",
    ),
    entity_probe(
      "Document and provenance",
      "source provenance",
      @ir.Plane::Document,
      "provenance",
      "generated",
      [("prompt", "quiet-piano"), ("seed", "42")],
    ),
    // Annotation and reception
    entity_probe(
      "Annotation and reception",
      "analysis labels",
      @ir.Plane::Annotation,
      "analysis",
      "phrase",
      [("term", "antecedent"), ("method", "schenker")],
    ),
    entity_probe(
      "Annotation and reception",
      "performance commentary",
      @ir.Plane::Annotation,
      "commentary",
      "note",
      [("stance", "performer"), ("topic", "tempo")],
    ),
    entity_probe(
      "Annotation and reception",
      "affect tags",
      @ir.Plane::Annotation,
      "affect",
      "tag",
      [("affect", "tense"), ("valence", "negative")],
    ),
    entity_probe(
      "Annotation and reception",
      "genre attribution",
      @ir.Plane::Annotation,
      "genre",
      "tag",
      [("genre", "chorale"), ("source", "catalog")],
    ),
    entity_probe(
      "Annotation and reception",
      "confidence/evidence",
      @ir.Plane::Annotation,
      "confidence",
      "label",
      [("confidence", "0.6"), ("evidence", "transcription")],
    ),
    // Relations and identity
    make_probe(
      "Relations and identity",
      "stable note identity",
      TypedRepresentation,
      fn() {
        note_project(
          @ir.Note::new(
            id="n1",
            track="Main",
            start=@ir.Rational::from_int(0),
            duration=@ir.Rational::from_int(2),
            spelled="C4",
            midi=60,
          ),
        )
      },
      fn(p) { p.notes[0].id == "n1" },
      edit=fn(p) { @edit.split_note(p, "n1", @ir.Rational::from_int(1)) },
      edit_check=fn(p) {
        p.notes.length() == 2 &&
        p.notes[0].id == "n1a" &&
        p.links.length() == 2 &&
        p.links[0].to_id == "n1"
      },
      // MusicXML carries the note id attribute.
      export_check=fn(e) { e.xml_back.notes[0].id == "n1" },
      interpret=fn(p) {
        let duplicated = { ..p, notes: [p.notes[0], p.notes[0]], }
        duplicated.lint().length() > 0
      },
    ),
    link_probe("Relations and identity", "alignment between planes", "aligns"),
    link_probe("Relations and identity", "derivation links", "derived-from"),
    link_probe(
      "Relations and identity", "correspondence links", "corresponds-to",
    ),
    link_probe(
      "Relations and identity", "transformation history", "transformed-from",
    ),
    // Extension
    entity_probe(
      "Extension",
      "unknown entity kinds",
      @ir.Plane::Presentation,
      "unknown-kind-xyz",
      "mystery",
      [("payload", "kept"), ("version", "1")],
    ),
    opaque_probe("Extension", "opaque payloads", "codec-tokens", "opaque"),
    entity_probe(
      "Extension",
      "custom attributes",
      @ir.Plane::Annotation,
      "custom",
      "thing",
      [("my-attr", "my-value"), ("other-attr", "other-value")],
    ),
  ]
}
