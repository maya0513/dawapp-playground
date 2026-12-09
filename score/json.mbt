///|
/// JSON format for the score experiment. Notes are sequential
/// per voice (position is accumulated, never stored), pitches
/// are spelled strings parsed by music.mbt ("Bb4"), durations
/// are whole-note fractions ("1/4"). The performance layer is a
/// separate top-level array.

///|
fn as_object(
  value : @json.Json,
  what : String,
) -> Map[String, @json.Json] raise ScoreError {
  match value {
    Object(fields) => fields
    _ => raise ScoreError::WrongType(what)
  }
}

///|
fn as_array(
  value : @json.Json,
  what : String,
) -> Array[@json.Json] raise ScoreError {
  match value {
    Array(items) => items
    _ => raise ScoreError::WrongType(what)
  }
}

///|
fn field(
  fields : Map[String, @json.Json],
  key : String,
) -> @json.Json raise ScoreError {
  match fields.get(key) {
    Some(v) => v
    None => raise ScoreError::MissingField(key)
  }
}

///|
fn opt_field(
  fields : Map[String, @json.Json],
  key : String,
  default : @json.Json,
) -> @json.Json {
  match fields.get(key) {
    Some(v) => v
    None => default
  }
}

///|
fn as_string(value : @json.Json, what : String) -> String raise ScoreError {
  match value {
    String(s) => s
    _ => raise ScoreError::WrongType(what)
  }
}

///|
fn as_double(value : @json.Json, what : String) -> Double raise ScoreError {
  match value {
    Number(n, ..) => n
    _ => raise ScoreError::WrongType(what)
  }
}

///|
fn as_int(value : @json.Json, what : String) -> Int32 raise ScoreError {
  match value {
    Number(n, ..) => n.to_int()
    _ => raise ScoreError::WrongType(what)
  }
}

///|
fn as_bool(value : @json.Json, what : String) -> Bool raise ScoreError {
  match value {
    True => true
    False => false
    _ => raise ScoreError::WrongType(what)
  }
}

///|
fn parse_note(value : @json.Json) -> ScoreNote raise ScoreError {
  let f = as_object(value, "note")
  let duration = parse_duration(
    as_string(field(f, "duration"), "note.duration"),
  )
  let is_rest = as_bool(
    opt_field(f, "rest", @json.Json::boolean(false)),
    "note.rest",
  )
  if is_rest {
    ScoreNote::new(pitch=None, duration~)
  } else {
    let text = as_string(field(f, "pitch"), "note.pitch")
    let pitch = @pitch.Pitch::parse(text) catch {
      _ => raise ScoreError::BadPitch(text)
    }
    ScoreNote::new(pitch=Some(pitch), duration~)
  }
}

///|
fn parse_voice(value : @json.Json) -> Voice raise ScoreError {
  let f = as_object(value, "voice")
  let name = as_string(field(f, "name"), "voice.name")
  let instrument = as_string(field(f, "instrument"), "voice.instrument")
  let notes : Array[ScoreNote] = []
  for item in as_array(field(f, "notes"), "voice.notes") {
    notes.push(parse_note(item))
  }
  Voice::new(name~, instrument~, notes~)
}

///|
/// Parse a score project from JSON text.
pub fn parse_project(text : String) -> Project raise ScoreError {
  let value = @json.parse(text[:]) catch {
    e => raise ScoreError::InvalidJson(e.to_string())
  }
  let f = as_object(value, "project")
  let format = as_string(field(f, "format"), "format")
  if format != "dawapp-playground/score" {
    raise ScoreError::InvalidValue(name="format", value=format)
  }
  let title = as_string(field(f, "title"), "title")
  let bpm = as_double(field(f, "bpm"), "bpm")
  if bpm <= 0.0 {
    raise ScoreError::InvalidValue(name="bpm", value="must be positive")
  }
  let fifths = as_int(opt_field(f, "fifths", @json.Json::number(0.0)), "fifths")
  if fifths < -7 || fifths > 7 {
    raise ScoreError::InvalidValue(name="fifths", value="out of -7..7")
  }
  let voices : Array[Voice] = []
  for item in as_array(field(f, "voices"), "voices") {
    voices.push(parse_voice(item))
  }
  if voices.length() == 0 {
    raise ScoreError::InvalidValue(name="voices", value="empty")
  }
  let performance : Array[PerformanceEntry] = []
  for
    item in as_array(
      opt_field(f, "performance", @json.Json::array([])),
      "performance",
    ) {
    let pf = as_object(item, "performance entry")
    let index = as_int(field(pf, "index"), "performance.index")
    let tick_offset = as_int(
      opt_field(pf, "tickOffset", @json.Json::number(0.0)),
      "performance.tickOffset",
    )
    let velocity = as_int(
      opt_field(pf, "velocity", @json.Json::number(0.0)),
      "performance.velocity",
    )
    if index < 0 {
      raise ScoreError::InvalidValue(name="performance.index", value="negative")
    }
    if velocity < 0 || velocity > 127 {
      raise ScoreError::InvalidValue(
        name="performance.velocity",
        value="out of 0..127",
      )
    }
    performance.push(PerformanceEntry::new(index~, tick_offset~, velocity~))
  }
  Project::new(title~, bpm~, fifths~, voices~, performance~)
}

///|
fn note_json(note : ScoreNote) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  match note.pitch {
    Some(p) => map["pitch"] = @json.Json::string(p.to_string())
    None => map["rest"] = @json.Json::boolean(true)
  }
  map["duration"] = @json.Json::string(duration_text(note.duration))
  @json.Json::object(map)
}

///|
/// Serialise back to JSON (round-trips through `parse_project`).
pub fn project_to_json(project : Project) -> String {
  let map : Map[String, @json.Json] = Map([])
  map["format"] = @json.Json::string("dawapp-playground/score")
  map["title"] = @json.Json::string(project.title)
  map["bpm"] = @json.Json::number(project.bpm)
  map["fifths"] = @json.Json::number(project.fifths.to_double())
  let voices : Array[@json.Json] = []
  for voice in project.voices {
    let vm : Map[String, @json.Json] = Map([])
    vm["name"] = @json.Json::string(voice.name)
    vm["instrument"] = @json.Json::string(voice.instrument)
    vm["notes"] = @json.Json::array(voice.notes.map(note_json))
    voices.push(@json.Json::object(vm))
  }
  map["voices"] = @json.Json::array(voices)
  let perf : Array[@json.Json] = []
  for entry in project.performance {
    let pm : Map[String, @json.Json] = Map([])
    pm["index"] = @json.Json::number(entry.index.to_double())
    pm["tickOffset"] = @json.Json::number(entry.tick_offset.to_double())
    pm["velocity"] = @json.Json::number(entry.velocity.to_double())
    perf.push(@json.Json::object(pm))
  }
  map["performance"] = @json.Json::array(perf)
  @json.Json::object(map).stringify()
}
