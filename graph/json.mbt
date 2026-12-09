///|
/// JSON format for the graph experiment: nodes and connections.
/// Node parameters are flat fields; missing parameters take the
/// defaults of `Node::new`. Connections write a modulation
/// target as "nodeId.mod".

///|
fn as_object(
  value : @json.Json,
  what : String,
) -> Map[String, @json.Json] raise GraphError {
  match value {
    Object(fields) => fields
    _ => raise GraphError::WrongType(what)
  }
}

///|
fn as_array(
  value : @json.Json,
  what : String,
) -> Array[@json.Json] raise GraphError {
  match value {
    Array(items) => items
    _ => raise GraphError::WrongType(what)
  }
}

///|
fn field(
  fields : Map[String, @json.Json],
  key : String,
) -> @json.Json raise GraphError {
  match fields.get(key) {
    Some(v) => v
    None => raise GraphError::MissingField(key)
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
fn as_string(value : @json.Json, what : String) -> String raise GraphError {
  match value {
    String(s) => s
    _ => raise GraphError::WrongType(what)
  }
}

///|
fn as_double(value : @json.Json, what : String) -> Double raise GraphError {
  match value {
    Number(n, ..) => n
    _ => raise GraphError::WrongType(what)
  }
}

///|
fn as_int(value : @json.Json, what : String) -> Int32 raise GraphError {
  match value {
    Number(n, ..) => n.to_int()
    _ => raise GraphError::WrongType(what)
  }
}

///|
fn parse_note(value : @json.Json) -> SeqNote raise GraphError {
  let f = as_object(value, "sequencer note")
  let start = as_double(field(f, "start"), "note.start")
  let duration = as_double(field(f, "duration"), "note.duration")
  let pitch = as_int(field(f, "pitch"), "note.pitch")
  let velocity = as_int(field(f, "velocity"), "note.velocity")
  if start < 0.0 || duration <= 0.0 {
    raise GraphError::InvalidValue(name="note", value="bad time")
  }
  if pitch < 0 || pitch > 127 || velocity < 1 || velocity > 127 {
    raise GraphError::InvalidValue(name="note", value="out of range")
  }
  SeqNote::new(start~, duration~, pitch~, velocity~)
}

///|
fn parse_node(value : @json.Json) -> Node raise GraphError {
  let f = as_object(value, "node")
  let id = as_string(field(f, "id"), "node.id")
  let kind = as_string(field(f, "type"), "node.type")
  let waveform = as_string(
    opt_field(f, "waveform", @json.Json::string("")),
    "node.waveform",
  )
  let gain = as_double(
    opt_field(f, "gain", @json.Json::number(1.0)),
    "node.gain",
  )
  let cutoff = as_double(
    opt_field(f, "cutoff", @json.Json::number(0.0)),
    "node.cutoff",
  )
  let rate = as_double(
    opt_field(f, "rate", @json.Json::number(0.0)),
    "node.rate",
  )
  let depth = as_double(
    opt_field(f, "depth", @json.Json::number(0.0)),
    "node.depth",
  )
  let channel = as_int(
    opt_field(f, "channel", @json.Json::number(0.0)),
    "node.channel",
  )
  let notes : Array[SeqNote] = []
  for
    item in as_array(opt_field(f, "notes", @json.Json::array([])), "node.notes") {
    notes.push(parse_note(item))
  }
  Node::new(
    id~,
    kind~,
    waveform~,
    gain~,
    cutoff~,
    rate~,
    depth~,
    channel~,
    notes~,
  )
}

///|
/// Split "id.mod" into (id, true); a plain id gives (id, false).
pub fn split_target(text : String) -> (String, Bool) {
  let chars = text.to_array()
  if chars.length() > 4 && text[chars.length() - 4:].to_owned() == ".mod" {
    (text[:chars.length() - 4].to_owned(), true)
  } else {
    (text, false)
  }
}

///|
fn parse_connection(value : @json.Json) -> Connection raise GraphError {
  let f = as_object(value, "connection")
  let from = as_string(field(f, "from"), "connection.from")
  let to_raw = as_string(field(f, "to"), "connection.to")
  let (to, is_mod) = split_target(to_raw)
  Connection::new(from~, to~, is_mod~)
}

///|
/// Parse a graph project from JSON text, including static
/// validation (`validate`).
pub fn parse_project(text : String) -> Project raise GraphError {
  let value = @json.parse(text[:]) catch {
    e => raise GraphError::InvalidJson(e.to_string())
  }
  let f = as_object(value, "project")
  let format = as_string(field(f, "format"), "format")
  if format != "dawapp-playground/graph" {
    raise GraphError::InvalidValue(name="format", value=format)
  }
  let title = as_string(field(f, "title"), "title")
  let bpm = as_double(field(f, "bpm"), "bpm")
  if bpm <= 0.0 {
    raise GraphError::InvalidValue(name="bpm", value="must be positive")
  }
  let sample_rate = as_int(
    opt_field(f, "sampleRate", @json.Json::number(44100.0)),
    "sampleRate",
  )
  let nodes : Array[Node] = []
  for item in as_array(field(f, "nodes"), "nodes") {
    nodes.push(parse_node(item))
  }
  let connections : Array[Connection] = []
  for item in as_array(field(f, "connections"), "connections") {
    connections.push(parse_connection(item))
  }
  let project = Project::new(title~, bpm~, sample_rate~, nodes~, connections~)
  validate(project)
  project
}

///|
fn note_json(note : SeqNote) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["start"] = @json.Json::number(note.start)
  map["duration"] = @json.Json::number(note.duration)
  map["pitch"] = @json.Json::number(note.pitch.to_double())
  map["velocity"] = @json.Json::number(note.velocity.to_double())
  @json.Json::object(map)
}

///|
fn node_json(node : Node) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["id"] = @json.Json::string(node.id)
  map["type"] = @json.Json::string(node.kind)
  map["waveform"] = @json.Json::string(node.waveform)
  map["gain"] = @json.Json::number(node.gain)
  map["cutoff"] = @json.Json::number(node.cutoff)
  map["rate"] = @json.Json::number(node.rate)
  map["depth"] = @json.Json::number(node.depth)
  map["channel"] = @json.Json::number(node.channel.to_double())
  map["notes"] = @json.Json::array(node.notes.map(note_json))
  @json.Json::object(map)
}

///|
/// Serialise back to JSON (round-trips through `parse_project`
/// for valid projects).
pub fn project_to_json(project : Project) -> String {
  let map : Map[String, @json.Json] = Map([])
  map["format"] = @json.Json::string("dawapp-playground/graph")
  map["title"] = @json.Json::string(project.title)
  map["bpm"] = @json.Json::number(project.bpm)
  map["sampleRate"] = @json.Json::number(project.sample_rate.to_double())
  map["nodes"] = @json.Json::array(project.nodes.map(node_json))
  let conns : Array[@json.Json] = []
  for conn in project.connections {
    let cm : Map[String, @json.Json] = Map([])
    cm["from"] = @json.Json::string(conn.from)
    cm["to"] = @json.Json::string(
      if conn.is_mod {
        conn.to + ".mod"
      } else {
        conn.to
      },
    )
    conns.push(@json.Json::object(cm))
  }
  map["connections"] = @json.Json::array(conns)
  @json.Json::object(map).stringify()
}
