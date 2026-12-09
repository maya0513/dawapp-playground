///|
/// JSON wrapper for the pattern experiment. The JSON only
/// carries title/tempo/track metadata; the music itself is the
/// mini-notation strings in each track's `bars` array.

///|
fn as_object(
  value : @json.Json,
  what : String,
) -> Map[String, @json.Json] raise PatternError {
  match value {
    Object(fields) => fields
    _ => raise PatternError::WrongType(what)
  }
}

///|
fn as_array(
  value : @json.Json,
  what : String,
) -> Array[@json.Json] raise PatternError {
  match value {
    Array(items) => items
    _ => raise PatternError::WrongType(what)
  }
}

///|
fn field(
  fields : Map[String, @json.Json],
  key : String,
) -> @json.Json raise PatternError {
  match fields.get(key) {
    Some(v) => v
    None => raise PatternError::MissingField(key)
  }
}

///|
fn as_string(value : @json.Json, what : String) -> String raise PatternError {
  match value {
    String(s) => s
    _ => raise PatternError::WrongType(what)
  }
}

///|
fn as_double(value : @json.Json, what : String) -> Double raise PatternError {
  match value {
    Number(n, ..) => n
    _ => raise PatternError::WrongType(what)
  }
}

///|
/// Parse a pattern project from JSON text. Bar strings are
/// validated eagerly (a bad token is a load error, not a render
/// surprise).
pub fn parse_project(text : String) -> Project raise PatternError {
  let value = @json.parse(text[:]) catch {
    e => raise PatternError::InvalidJson(e.to_string())
  }
  let f = as_object(value, "project")
  let format = as_string(field(f, "format"), "format")
  if format != "dawapp-playground/pattern" {
    raise PatternError::InvalidValue(name="format", value=format)
  }
  let title = as_string(field(f, "title"), "title")
  let bpm = as_double(field(f, "bpm"), "bpm")
  if bpm <= 0.0 {
    raise PatternError::InvalidValue(name="bpm", value="must be positive")
  }
  let tracks : Array[Track] = []
  for item in as_array(field(f, "tracks"), "tracks") {
    let tf = as_object(item, "track")
    let name = as_string(field(tf, "name"), "track.name")
    let instrument = as_string(field(tf, "instrument"), "track.instrument")
    let bars : Array[String] = []
    for bar_value in as_array(field(tf, "bars"), "track.bars") {
      let bar = as_string(bar_value, "track.bars[]")
      // Validate now; the parsed form is rebuilt on demand.
      let _ = parse_bar(bar)
      bars.push(bar)
    }
    if bars.length() == 0 {
      raise PatternError::InvalidValue(name="track.bars", value="empty")
    }
    tracks.push(Track::new(name~, instrument~, bars~))
  }
  if tracks.length() == 0 {
    raise PatternError::InvalidValue(name="tracks", value="empty")
  }
  Project::new(title~, bpm~, tracks~)
}

///|
/// Serialise back to JSON (round-trips through `parse_project`).
pub fn project_to_json(project : Project) -> String {
  let map : Map[String, @json.Json] = Map([])
  map["format"] = @json.Json::string("dawapp-playground/pattern")
  map["title"] = @json.Json::string(project.title)
  map["bpm"] = @json.Json::number(project.bpm)
  let tracks : Array[@json.Json] = []
  for track in project.tracks {
    let tm : Map[String, @json.Json] = Map([])
    tm["name"] = @json.Json::string(track.name)
    tm["instrument"] = @json.Json::string(track.instrument)
    tm["bars"] = @json.Json::array(
      track.bars.map(fn(b) { @json.Json::string(b) }),
    )
    tracks.push(@json.Json::object(tm))
  }
  map["tracks"] = @json.Json::array(tracks)
  @json.Json::object(map).stringify()
}
