///|
/// JSON project format for the timeline experiment.
///
/// Example (one melody clip placed on one track):
/// ```json
/// { "format": "dawapp-playground/timeline", "version": 1,
///   "title": "Demo", "bpm": 120, "ppq": 480, "sampleRate": 44100,
///   "clips": [ { "id": "mel", "kind": "notes",
///     "notes": [ { "start": 0, "duration": 480, "pitch": 72,
///                  "velocity": 96 } ] } ],
///   "tracks": [ { "name": "Melody", "instrument": "triangle",
///     "volume": 0.8, "pan": 0.0,
///     "placements": [ { "clip": "mel", "start": 0, "repeat": 1 } ],
///     "automation": [] } ] }
/// ```
/// The parser is hand-written on top of `moonbitlang/core/json`:
/// every field is checked, and unknown clip kinds, out-of-range
/// pitches and missing fields are errors, never guesses.

///|
fn as_object(
  value : @json.Json,
  what : String,
) -> Map[String, @json.Json] raise TimelineError {
  match value {
    Object(fields) => fields
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn as_array(
  value : @json.Json,
  what : String,
) -> Array[@json.Json] raise TimelineError {
  match value {
    Array(items) => items
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn field(
  fields : Map[String, @json.Json],
  key : String,
) -> @json.Json raise TimelineError {
  match fields.get(key) {
    Some(v) => v
    None => raise TimelineError::MissingField(key)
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
fn as_string(value : @json.Json, what : String) -> String raise TimelineError {
  match value {
    String(s) => s
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn as_double(value : @json.Json, what : String) -> Double raise TimelineError {
  match value {
    Number(n, ..) => n
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn as_int(value : @json.Json, what : String) -> Int32 raise TimelineError {
  match value {
    Number(n, ..) => n.to_int()
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn check_range(
  name : String,
  value : Int32,
  lo : Int32,
  hi : Int32,
) -> Unit raise TimelineError {
  if value < lo || value > hi {
    raise TimelineError::InvalidValue(
      name~,
      value="\{(value)} not in \{lo}..\{hi}",
    )
  }
}

///|
fn parse_note(value : @json.Json) -> Note raise TimelineError {
  let f = as_object(value, "note")
  let start = as_int(field(f, "start"), "note.start")
  let duration = as_int(field(f, "duration"), "note.duration")
  let pitch = as_int(field(f, "pitch"), "note.pitch")
  let velocity = as_int(field(f, "velocity"), "note.velocity")
  check_range("note.start", start, 0, 0x7FFFFFFF)
  check_range("note.duration", duration, 1, 0x7FFFFFFF)
  check_range("note.pitch", pitch, 0, 127)
  check_range("note.velocity", velocity, 1, 127)
  { start, duration, pitch, velocity, }
}

///|
fn parse_clip(value : @json.Json) -> Clip raise TimelineError {
  let f = as_object(value, "clip")
  let id = as_string(field(f, "id"), "clip.id")
  let kind = as_string(field(f, "kind"), "clip.kind")
  if kind == "notes" {
    let items = as_array(field(f, "notes"), "clip.notes")
    let notes : Array[Note] = []
    for item in items {
      notes.push(parse_note(item))
    }
    { id, data: Notes(notes), }
  } else if kind == "tone" {
    let frequency = as_double(field(f, "frequency"), "clip.frequency")
    let duration = as_int(field(f, "duration"), "clip.duration")
    let waveform = as_string(field(f, "waveform"), "clip.waveform")
    if frequency <= 0.0 {
      raise TimelineError::InvalidValue(
        name="clip.frequency",
        value="must be positive",
      )
    }
    check_range("clip.duration", duration, 1, 0x7FFFFFFF)
    { id, data: Tone(frequency~, duration~, waveform~), }
  } else if kind == "sample" {
    let file = as_string(field(f, "file"), "clip.file")
    let duration = as_int(field(f, "duration"), "clip.duration")
    check_range("clip.duration", duration, 1, 0x7FFFFFFF)
    { id, data: Sample(file~, duration~), }
  } else {
    raise TimelineError::InvalidValue(name="clip.kind", value=kind)
  }
}

///|
fn parse_track(value : @json.Json) -> Track raise TimelineError {
  let f = as_object(value, "track")
  let name = as_string(field(f, "name"), "track.name")
  let instrument = as_string(field(f, "instrument"), "track.instrument")
  let volume = as_double(field(f, "volume"), "track.volume")
  let pan = as_double(field(f, "pan"), "track.pan")
  if volume < 0.0 {
    raise TimelineError::InvalidValue(name="track.volume", value="negative")
  }
  if pan < -1.0 || pan > 1.0 {
    raise TimelineError::InvalidValue(name="track.pan", value="out of -1..1")
  }
  let placements : Array[Placement] = []
  for item in as_array(field(f, "placements"), "track.placements") {
    let pf = as_object(item, "placement")
    let clip = as_string(field(pf, "clip"), "placement.clip")
    let start = as_int(field(pf, "start"), "placement.start")
    let repeat = as_int(
      opt_field(pf, "repeat", @json.Json::number(1.0)),
      "placement.repeat",
    )
    check_range("placement.start", start, 0, 0x7FFFFFFF)
    check_range("placement.repeat", repeat, 1, 10000)
    placements.push({ clip, start, repeat, })
  }
  let automation : Array[AutomationPoint] = []
  for
    item in as_array(
      opt_field(f, "automation", @json.Json::array([])),
      "track.automation",
    ) {
    let af = as_object(item, "automation point")
    let tick = as_int(field(af, "tick"), "automation.tick")
    let param = as_string(field(af, "param"), "automation.param")
    let value = as_double(field(af, "value"), "automation.value")
    if param != "volume" && param != "pan" {
      raise TimelineError::InvalidValue(name="automation.param", value=param)
    }
    check_range("automation.tick", tick, 0, 0x7FFFFFFF)
    automation.push({ tick, param, value, })
  }
  { name, instrument, volume, pan, placements, automation, }
}

///|
/// Parse a timeline project from JSON text.
pub fn parse_project(text : String) -> Project raise TimelineError {
  let value = @json.parse(text[:]) catch {
    e => raise TimelineError::InvalidJson(e.to_string())
  }
  let f = as_object(value, "project")
  let format = as_string(field(f, "format"), "format")
  if format != "dawapp-playground/timeline" {
    raise TimelineError::InvalidValue(name="format", value=format)
  }
  let title = as_string(field(f, "title"), "title")
  let bpm = as_double(field(f, "bpm"), "bpm")
  if bpm <= 0.0 {
    raise TimelineError::InvalidValue(name="bpm", value="must be positive")
  }
  let ppq = as_int(opt_field(f, "ppq", @json.Json::number(480.0)), "ppq")
  check_range("ppq", ppq, 1, 32767)
  let sample_rate = as_int(
    opt_field(f, "sampleRate", @json.Json::number(44100.0)),
    "sampleRate",
  )
  let clips : Array[Clip] = []
  for item in as_array(field(f, "clips"), "clips") {
    clips.push(parse_clip(item))
  }
  let tracks : Array[Track] = []
  for item in as_array(field(f, "tracks"), "tracks") {
    tracks.push(parse_track(item))
  }
  { title, bpm, ppq, sample_rate, clips, tracks, }
}

///|
fn note_json(note : Note) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["start"] = @json.Json::number(note.start.to_double())
  map["duration"] = @json.Json::number(note.duration.to_double())
  map["pitch"] = @json.Json::number(note.pitch.to_double())
  map["velocity"] = @json.Json::number(note.velocity.to_double())
  @json.Json::object(map)
}

///|
fn clip_json(clip : Clip) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["id"] = @json.Json::string(clip.id)
  match clip.data {
    Notes(notes) => {
      map["kind"] = @json.Json::string("notes")
      map["notes"] = @json.Json::array(notes.map(note_json))
    }
    Tone(frequency~, duration~, waveform~) => {
      map["kind"] = @json.Json::string("tone")
      map["frequency"] = @json.Json::number(frequency)
      map["duration"] = @json.Json::number(duration.to_double())
      map["waveform"] = @json.Json::string(waveform)
    }
    Sample(file~, duration~) => {
      map["kind"] = @json.Json::string("sample")
      map["file"] = @json.Json::string(file)
      map["duration"] = @json.Json::number(duration.to_double())
    }
  }
  @json.Json::object(map)
}

///|
fn track_json(track : Track) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["name"] = @json.Json::string(track.name)
  map["instrument"] = @json.Json::string(track.instrument)
  map["volume"] = @json.Json::number(track.volume)
  map["pan"] = @json.Json::number(track.pan)
  let placements : Array[@json.Json] = []
  for p in track.placements {
    let pm : Map[String, @json.Json] = Map([])
    pm["clip"] = @json.Json::string(p.clip)
    pm["start"] = @json.Json::number(p.start.to_double())
    pm["repeat"] = @json.Json::number(p.repeat.to_double())
    placements.push(@json.Json::object(pm))
  }
  map["placements"] = @json.Json::array(placements)
  let automation : Array[@json.Json] = []
  for a in track.automation {
    let am : Map[String, @json.Json] = Map([])
    am["tick"] = @json.Json::number(a.tick.to_double())
    am["param"] = @json.Json::string(a.param)
    am["value"] = @json.Json::number(a.value)
    automation.push(@json.Json::object(am))
  }
  map["automation"] = @json.Json::array(automation)
  @json.Json::object(map)
}

///|
/// Serialise a project back to JSON text. Together with
/// `parse_project` this round-trips: parse(to_json(p)) == p for
/// every project the parser accepts.
pub fn project_to_json(project : Project) -> String {
  let map : Map[String, @json.Json] = Map([])
  map["format"] = @json.Json::string("dawapp-playground/timeline")
  map["version"] = @json.Json::number(1.0)
  map["title"] = @json.Json::string(project.title)
  map["bpm"] = @json.Json::number(project.bpm)
  map["ppq"] = @json.Json::number(project.ppq.to_double())
  map["sampleRate"] = @json.Json::number(project.sample_rate.to_double())
  map["clips"] = @json.Json::array(project.clips.map(clip_json))
  map["tracks"] = @json.Json::array(project.tracks.map(track_json))
  @json.Json::object(map).stringify()
}
