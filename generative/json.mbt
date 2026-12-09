///|
/// JSON format for the generative experiment: phrases (object
/// keyed by phrase id), arrangement (array of phrase ids) and
/// harmony (array of {root, quality}). Phrase bars must sum to
/// 8 eighth-steps each; that is checked at load time.

///|
fn as_object(
  value : @json.Json,
  what : String,
) -> Map[String, @json.Json] raise GenError {
  match value {
    Object(fields) => fields
    _ => raise GenError::WrongType(what)
  }
}

///|
fn as_array(
  value : @json.Json,
  what : String,
) -> Array[@json.Json] raise GenError {
  match value {
    Array(items) => items
    _ => raise GenError::WrongType(what)
  }
}

///|
fn field(
  fields : Map[String, @json.Json],
  key : String,
) -> @json.Json raise GenError {
  match fields.get(key) {
    Some(v) => v
    None => raise GenError::MissingField(key)
  }
}

///|
fn as_string(value : @json.Json, what : String) -> String raise GenError {
  match value {
    String(s) => s
    _ => raise GenError::WrongType(what)
  }
}

///|
fn as_double(value : @json.Json, what : String) -> Double raise GenError {
  match value {
    Number(n, ..) => n
    _ => raise GenError::WrongType(what)
  }
}

///|
fn as_int(value : @json.Json, what : String) -> Int32 raise GenError {
  match value {
    Number(n, ..) => n.to_int()
    _ => raise GenError::WrongType(what)
  }
}

///|
fn parse_phrase_note(value : @json.Json) -> PhraseNote raise GenError {
  let f = as_object(value, "phrase note")
  let note = as_string(field(f, "note"), "note.note")
  let len = as_int(field(f, "len"), "note.len")
  if len <= 0 {
    raise GenError::InvalidValue(name="note.len", value="must be positive")
  }
  // Validate the spelling now, not at render time.
  let _ = parse_pitch(note)
  PhraseNote::new(note~, len~)
}

///|
/// Parse a project from JSON text.
pub fn parse_project(text : String) -> Project raise GenError {
  let value = @json.parse(text[:]) catch {
    e => raise GenError::InvalidJson(e.to_string())
  }
  let f = as_object(value, "project")
  let format = as_string(field(f, "format"), "format")
  if format != "dawapp-playground/generative" {
    raise GenError::InvalidValue(name="format", value=format)
  }
  let title = as_string(field(f, "title"), "title")
  let bpm = as_double(field(f, "bpm"), "bpm")
  if bpm <= 0.0 {
    raise GenError::InvalidValue(name="bpm", value="must be positive")
  }
  let phrase_fields = as_object(field(f, "phrases"), "phrases")
  let phrases : Array[PhraseDef] = []
  for (id, phrase_value) in phrase_fields {
    let bars : Array[Array[PhraseNote]] = []
    for bar_value in as_array(phrase_value, "phrase") {
      let bar : Array[PhraseNote] = []
      let mut sum = 0
      for item in as_array(bar_value, "phrase bar") {
        let pn = parse_phrase_note(item)
        sum = sum + pn.len
        bar.push(pn)
      }
      if sum != 8 {
        raise GenError::PhraseLength(id)
      }
      bars.push(bar)
    }
    if bars.length() == 0 {
      raise GenError::InvalidValue(name="phrase", value="empty phrase " + id)
    }
    phrases.push(PhraseDef::new(id~, bars~))
  }
  if phrases.length() == 0 {
    raise GenError::InvalidValue(name="phrases", value="empty")
  }
  let arrangement : Array[String] = []
  for item in as_array(field(f, "arrangement"), "arrangement") {
    arrangement.push(as_string(item, "arrangement[]"))
  }
  if arrangement.length() == 0 {
    raise GenError::InvalidValue(name="arrangement", value="empty")
  }
  let harmony : Array[HarmonyBar] = []
  for item in as_array(field(f, "harmony"), "harmony") {
    let hf = as_object(item, "harmony bar")
    let root = as_string(field(hf, "root"), "harmony.root")
    let quality = as_string(field(hf, "quality"), "harmony.quality")
    let _ = parse_quality(quality)
    let _ = parse_pitch(root + "4")
    harmony.push(HarmonyBar::new(root~, quality~))
  }
  let project = Project::new(title~, bpm~, phrases~, arrangement~, harmony~)
  // The arrangement must resolve and match the harmony length.
  let bars = total_bars(project)
  if bars != harmony.length() {
    raise GenError::InvalidValue(
      name="harmony",
      value="bar count does not match arrangement",
    )
  }
  project
}

///|
/// Serialise back to JSON (round-trips through `parse_project`).
pub fn project_to_json(project : Project) -> String {
  let map : Map[String, @json.Json] = Map([])
  map["format"] = @json.Json::string("dawapp-playground/generative")
  map["title"] = @json.Json::string(project.title)
  map["bpm"] = @json.Json::number(project.bpm)
  let phrases_map : Map[String, @json.Json] = Map([])
  for phrase in project.phrases {
    let bars_json : Array[@json.Json] = []
    for bar in phrase.bars {
      let notes_json : Array[@json.Json] = []
      for pn in bar {
        let nm : Map[String, @json.Json] = Map([])
        nm["note"] = @json.Json::string(pn.note)
        nm["len"] = @json.Json::number(pn.len.to_double())
        notes_json.push(@json.Json::object(nm))
      }
      bars_json.push(@json.Json::array(notes_json))
    }
    phrases_map[phrase.id] = @json.Json::array(bars_json)
  }
  map["phrases"] = @json.Json::object(phrases_map)
  map["arrangement"] = @json.Json::array(
    project.arrangement.map(fn(id) { @json.Json::string(id) }),
  )
  let harmony_json : Array[@json.Json] = []
  for bar in project.harmony {
    let hm : Map[String, @json.Json] = Map([])
    hm["root"] = @json.Json::string(bar.root)
    hm["quality"] = @json.Json::string(bar.quality)
    harmony_json.push(@json.Json::object(hm))
  }
  map["harmony"] = @json.Json::array(harmony_json)
  @json.Json::object(map).stringify()
}
