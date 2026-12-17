///|
/// Counterexample experiment: the nineteen cases that broke
/// simpler models, each constructed as a project in the
/// eleven-plane model. The test checks that every case
/// lints clean and records which planes it needed. Cases
/// that are mainly audible also carry notes, so they render.

///|
fn note(
  id : String,
  at : Int32,
  dur : @ir.Rational,
  spelled : String,
  midi : Int32,
) -> @ir.Note {
  @ir.Note::new(
    id~,
    track="Main",
    start=@ir.Rational::from_int(at),
    duration=dur,
    spelled~,
    midi~,
  )
}

///|
fn entity(
  id : String,
  plane : @ir.Plane,
  kind : String,
  label : String,
  attrs : Array[(String, String)],
) -> @ir.Entity {
  {
    id,
    plane,
    kind,
    label,
    start: @ir.Rational::from_int(0),
    duration: @ir.Rational::from_int(4),
    attrs,
  }
}

///|
fn base(title : String) -> @ir.Project {
  { ..@ir.Project::empty(title), bpm: 96.0, }
}

///|
pub fn fixed_media() -> @ir.Project {
  // The sound file is the work; there is no score behind it.
  {
    ..base("Fixed media"),
    entities: [
      entity("tape", @ir.Plane::Sound, "audio-clip", "tape.wav", [
        ("file", "tape.wav"),
        ("channels", "2"),
      ]),
      entity("diffusion", @ir.Plane::Spatial, "diffusion", "hall", [
        ("speakers", "8"),
      ]),
    ],
    links: [{ from_id: "diffusion", to_id: "tape", kind: "renders", }],
  }
}

///|
pub fn live_coding() -> @ir.Project {
  // The pattern function is the work; notes are its output.
  {
    ..base("Live coding"),
    notes: [note("n1", 0, @ir.Rational::new(1, 2), "C4", 60)],
    entities: [
      entity("pat", @ir.Plane::Process, "pattern-function", "euclid(3,8)", [
        ("code", "euclid(3,8)"),
        ("cycle-beats", "4"),
      ]),
    ],
    links: [{ from_id: "pat", to_id: "n1", kind: "generates", }],
  }
}

///|
pub fn graphic_score() -> @ir.Project {
  // Presentation is the intent; performance interprets it.
  {
    ..base("Graphic score"),
    entities: [
      entity("shape", @ir.Plane::Presentation, "graphic-shape", "arc", [
        ("shape", "rising-arc"),
        ("density", "sparse-to-dense"),
      ]),
      entity(
        "reading",
        @ir.Plane::Annotation,
        "interpretation",
        "first reading",
        [("stance", "performer"), ("confidence", "0.6")],
      ),
    ],
    choices: [{ id: "pitch-choice", options: ["high", "low"], chosen: "", }],
    links: [{ from_id: "reading", to_id: "shape", kind: "interprets", }],
  }
}

///|
pub fn gamaka() -> @ir.Project {
  // Carnatic ornament: the pitch curve is the note.
  let mut p = base("Gamaka")
  p = {
    ..p,
    notes: [
      {
        ..note("n1", 0, @ir.Rational::from_int(2), "E4", 64),
        articulation: "gamaka",
        cents: -35.0,
      },
    ],
    entities: [
      entity("curve", @ir.Plane::Performance, "pitch-curve", "kampita", [
        ("shape", "oscillate"),
        ("depth-cents", "70"),
      ]),
    ],
    registries: [
      {
        id: "raga",
        kind: @ir.RegistryKind::Tuning,
        name: "Mohanam",
        state: "aroha S R2 G3 P D2 S",
      },
    ],
    links: [{ from_id: "curve", to_id: "n1", kind: "realizes", }],
  }
  p
}

///|
pub fn maqam() -> @ir.Project {
  // Quarter tones and a melodic path (seyir), not just a scale.
  let mut p = base("Maqam")
  p = {
    ..p,
    notes: [
      { ..note("n1", 0, @ir.Rational::from_int(1), "E4", 64), cents: -50.0, },
      note("n2", 1, @ir.Rational::from_int(1), "F4", 65),
      note("n3", 2, @ir.Rational::from_int(2), "G4", 67),
    ],
    entities: [
      entity("seyir", @ir.Plane::Structure, "melodic-path", "seyir", [
        ("path", "lower-jins,upper-jins,return"),
      ]),
    ],
    registries: [
      {
        id: "hijaz",
        kind: @ir.RegistryKind::Tuning,
        name: "Maqam Hijaz",
        state: "jins hijaz on D",
      },
    ],
  }
  p
}

///|
pub fn gamelan() -> @ir.Project {
  // Colotomy: nested gong cycles; tuning belongs to the set.
  let notes : Array[@ir.Note] = []
  for i in 0..<16 {
    notes.push(
      note("n\{i}", i, @ir.Rational::from_int(1), "C5", 72 + i % 5 * 2),
    )
  }
  {
    ..base("Gamelan"),
    notes,
    entities: [
      entity("gong", @ir.Plane::Structure, "colotomy", "gongan", [
        ("cycle-beats", "16"),
        ("irama", "tanggung"),
      ]),
    ],
    registries: [
      {
        id: "pelog-set",
        kind: @ir.RegistryKind::Instrument,
        name: "Pelog set",
        state: "own tuning, measured in cents per key",
      },
      {
        id: "pelog",
        kind: @ir.RegistryKind::Tuning,
        name: "Pelog",
        state: "seven unequal steps",
      },
    ],
  }
}

///|
pub fn lead_sheet() -> @ir.Project {
  // Jazz: a framework plus improvised realization.
  {
    ..base("Lead sheet"),
    notes: [note("n1", 0, @ir.Rational::from_int(4), "F4", 65)],
    entities: [
      entity("changes", @ir.Plane::Structure, "chord-framework", "ii-V-I", [
        ("chords", "Gm7,C7,Fmaj7"),
      ]),
    ],
    choices: [
      {
        id: "solo",
        options: ["chorus-1", "chorus-2", "trade-fours"],
        chosen: "",
      },
    ],
  }
}

///|
pub fn adaptive_game() -> @ir.Project {
  {
    ..base("Adaptive game music"),
    entities: [
      entity("machine", @ir.Plane::Process, "state-machine", "combat", [
        ("states", "calm,tense,combat"),
        ("quantize-beats", "4"),
      ]),
      entity("param", @ir.Plane::Process, "parameter", "intensity", [
        ("range", "0..1"),
      ]),
    ],
    links: [{ from_id: "param", to_id: "machine", kind: "drives", }],
  }
}

///|
pub fn spatial_audio() -> @ir.Project {
  {
    ..base("Spatial audio"),
    notes: [note("n1", 0, @ir.Rational::from_int(4), "A4", 69)],
    entities: [
      entity("obj", @ir.Plane::Spatial, "object", "bird", [
        ("x", "-1"),
        ("y", "0.5"),
        ("z", "2"),
      ]),
    ],
    registries: [
      {
        id: "hall",
        kind: @ir.RegistryKind::Site,
        name: "Concert hall",
        state: "7.1.4 rendering",
      },
    ],
    links: [{ from_id: "obj", to_id: "n1", kind: "places", }],
  }
}

///|
pub fn ai_generated() -> @ir.Project {
  // Model output: tokens are opaque, provenance is the point.
  {
    ..base("AI generated"),
    notes: [note("n1", 0, @ir.Rational::from_int(1), "C4", 60)],
    opaque_items: [{ id: "tokens", format: "codec-tokens", payload: "opaque", }],
    registries: [
      {
        id: "model",
        kind: @ir.RegistryKind::Device,
        name: "generative model",
        state: "capabilities unknown",
      },
    ],
    entities: [
      entity("prov", @ir.Plane::Document, "provenance", "generated", [
        ("prompt", "quiet piano"),
        ("seed", "42"),
      ]),
    ],
  }
}

///|
pub fn dance_cues() -> @ir.Project {
  {
    ..base("Dance cues"),
    notes: [note("n1", 0, @ir.Rational::from_int(4), "D4", 62)],
    entities: [
      entity("cue", @ir.Plane::Body, "dance-cue", "lift", [
        ("at-beat", "4"),
        ("lighting", "warm"),
      ]),
      entity("sync", @ir.Plane::Process, "sync-cue", "video", [
        ("timecode", "00:01:12:00"),
      ]),
    ],
    links: [
      { from_id: "cue", to_id: "n1", kind: "aligns", },
      { from_id: "sync", to_id: "n1", kind: "aligns", },
    ],
  }
}

///|
pub fn sound_art() -> @ir.Project {
  {
    ..base("Sound art"),
    entities: [
      entity("site", @ir.Plane::Spatial, "installation", "gallery", [
        ("form", "open"),
        ("duration", "visitor-determined"),
      ]),
    ],
    registries: [
      {
        id: "gallery",
        kind: @ir.RegistryKind::Site,
        name: "Gallery",
        state: "reverberant, 40 m2",
      },
    ],
    choices: [
      { id: "path", options: ["enter", "linger", "leave"], chosen: "", },
    ],
  }
}

///|
pub fn change_ringing() -> @ir.Project {
  // Permutation rows: structure generates every note.
  let notes : Array[@ir.Note] = []
  let row = [0, 2, 4, 5, 7, 9, 11, 12]
  for i in 0..<8 {
    notes.push(note("n\{i}", i, @ir.Rational::from_int(1), "C5", 72 + row[i]))
  }
  {
    ..base("Change ringing"),
    notes,
    entities: [
      entity(
        "method",
        @ir.Plane::Structure,
        "permutation-method",
        "Plain Bob",
        [("place-notation", "x14x14x14x14")],
      ),
    ],
  }
}

///|
pub fn algorithmic() -> @ir.Project {
  {
    ..base("Algorithmic"),
    notes: [note("n1", 0, @ir.Rational::from_int(1), "E4", 64)],
    entities: [
      entity("rule", @ir.Plane::Process, "generative-rule", "cellular", [
        ("rule", "30"),
        ("seed", "7"),
      ]),
    ],
    links: [{ from_id: "rule", to_id: "n1", kind: "generates", }],
  }
}

///|
pub fn microtonal() -> @ir.Project {
  // Spelling and cents disagree on purpose.
  let mut p = base("Microtonal")
  p = {
    ..p,
    notes: [
      { ..note("n1", 0, @ir.Rational::from_int(2), "E4", 64), cents: 50.0, },
      { ..note("n2", 2, @ir.Rational::from_int(2), "F4", 65), cents: -50.0, },
    ],
    registries: [
      {
        id: "edo31",
        kind: @ir.RegistryKind::Tuning,
        name: "31-EDO",
        state: "31 equal divisions",
      },
    ],
  }
  p
}

///|
pub fn prepared_piano() -> @ir.Project {
  {
    ..base("Prepared piano"),
    notes: [note("n1", 0, @ir.Rational::from_int(2), "C4", 60)],
    registries: [
      {
        id: "piano-1",
        kind: @ir.RegistryKind::Instrument,
        name: "Grand piano, this one",
        state: "screws between strings C4-F4, rubber wedge G4",
      },
    ],
    entities: [
      entity("prep", @ir.Plane::Body, "preparation", "screws", [
        ("strings", "C4-F4"),
      ]),
    ],
  }
}

///|
pub fn turntablism() -> @ir.Project {
  {
    ..base("Turntablism"),
    entities: [
      entity("hands", @ir.Plane::Body, "coupled-hands", "scratch", [
        ("left", "record"),
        ("right", "crossfader"),
        ("coupling", "chirp"),
      ]),
      entity("deck", @ir.Plane::Sound, "audio-clip", "break.wav", [
        ("file", "break.wav"),
      ]),
    ],
    links: [{ from_id: "hands", to_id: "deck", kind: "controls", }],
  }
}

///|
pub fn beatbox() -> @ir.Project {
  {
    ..base("Beatbox"),
    entities: [
      entity("voice", @ir.Plane::TextVoice, "vocal-articulation", "kick", [
        ("articulator", "lips"),
        ("sound", "bilabial plosive"),
      ]),
      entity("body", @ir.Plane::Body, "gesture", "breath", [
        ("pattern", "in-in-out"),
      ]),
    ],
    links: [{ from_id: "body", to_id: "voice", kind: "aligns", }],
  }
}

///|
pub fn modular_patch() -> @ir.Project {
  // The patch graph is the instrument and the score.
  {
    ..base("Modular patch"),
    entities: [
      entity("osc", @ir.Plane::Sound, "module", "oscillator", [
        ("waveform", "saw"),
      ]),
      entity("filter", @ir.Plane::Sound, "module", "filter", [("cutoff", "800")]),
      entity("seq", @ir.Plane::Process, "sequencer", "steps", [("steps", "8")]),
    ],
    links: [
      { from_id: "osc", to_id: "filter", kind: "audio-to", },
      { from_id: "seq", to_id: "osc", kind: "cv-to", },
    ],
  }
}

///|
pub fn all() -> Array[(String, @ir.Project)] {
  [
    ("fixed-media", fixed_media()),
    ("live-coding", live_coding()),
    ("graphic-score", graphic_score()),
    ("gamaka", gamaka()),
    ("maqam", maqam()),
    ("gamelan", gamelan()),
    ("lead-sheet", lead_sheet()),
    ("adaptive-game", adaptive_game()),
    ("spatial-audio", spatial_audio()),
    ("ai-generated", ai_generated()),
    ("dance-cues", dance_cues()),
    ("sound-art", sound_art()),
    ("change-ringing", change_ringing()),
    ("algorithmic", algorithmic()),
    ("microtonal", microtonal()),
    ("prepared-piano", prepared_piano()),
    ("turntablism", turntablism()),
    ("beatbox", beatbox()),
    ("modular-patch", modular_patch()),
  ]
}

///|
pub fn report() -> String {
  let mut out = ""
  for (name, project) in all() {
    let planes : Array[String] = []
    for plane in project.planes_used() {
      planes.push(plane.name())
    }
    out = out +
      name +
      ": planes=" +
      @ir.join(planes, ",") +
      " notes=\{project.notes.length()} entities=\{project.entities.length()} lint=\{project.lint().length()}\n"
  }
  out
}
