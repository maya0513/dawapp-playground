///|
/// The graph experiment: the project IS a modular patch.
///
/// Nodes (sequencer, osc, gain, filter, lfo, mixer, output) and
/// connections between them are the primary data. There is no
/// timeline and no score: the melody exists only as the note
/// list inside a sequencer node, and musical time inside the
/// graph is BEATS converted straight to sample frames (seconds
/// and samples are the graph's native time; ticks appear only
/// in the MIDI export).
///
/// Deliberate simplifications, recorded as debt in the README:
/// nodes are one fat record with a `kind` string and every
/// parameter optional-ish, connections are strings, and there
/// is exactly one output. A real modular system would type its
/// ports; this experiment first asks whether "patch as project"
/// is a good primary format at all.

///|
pub(all) suberror GraphError {
  InvalidJson(String)
  MissingField(String)
  WrongType(String)
  InvalidValue(name~ : String, value~ : String)
  UnknownNode(String)
  Cycle
  TypeMismatch(String)
  MissingOutput
  AudioFailed(String)
  MidiFailed(String)
}

///|
/// One note inside a sequencer node. Times are beats (Double):
/// the graph does not quantise to ticks.
#derive(Eq, Debug)
pub struct SeqNote {
  start : Double
  duration : Double
  pitch : Int32
  velocity : Int32
}

///|
pub fn SeqNote::new(
  start~ : Double,
  duration~ : Double,
  pitch~ : Int32,
  velocity~ : Int32,
) -> SeqNote {
  { start, duration, pitch, velocity, }
}

///|
pub fn SeqNote::start(self : SeqNote) -> Double {
  self.start
}

///|
pub fn SeqNote::duration(self : SeqNote) -> Double {
  self.duration
}

///|
pub fn SeqNote::pitch(self : SeqNote) -> Int32 {
  self.pitch
}

///|
pub fn SeqNote::velocity(self : SeqNote) -> Int32 {
  self.velocity
}

///|
/// One node. Which fields matter depends on `kind`:
/// sequencer: notes, channel. osc: waveform. gain: gain.
/// filter: cutoff. lfo: rate, depth. mixer/output: none.
#derive(Eq, Debug)
pub struct Node {
  id : String
  kind : String
  waveform : String
  gain : Double
  cutoff : Double
  rate : Double
  depth : Double
  channel : Int32
  notes : Array[SeqNote]
}

///|
pub fn Node::new(
  id~ : String,
  kind~ : String,
  waveform~ : String = "",
  gain~ : Double = 1.0,
  cutoff~ : Double = 0.0,
  rate~ : Double = 0.0,
  depth~ : Double = 0.0,
  channel~ : Int32 = 0,
  notes~ : Array[SeqNote] = [],
) -> Node {
  { id, kind, waveform, gain, cutoff, rate, depth, channel, notes, }
}

///|
pub fn Node::id(self : Node) -> String {
  self.id
}

///|
pub fn Node::kind(self : Node) -> String {
  self.kind
}

///|
pub fn Node::waveform(self : Node) -> String {
  self.waveform
}

///|
pub fn Node::gain(self : Node) -> Double {
  self.gain
}

///|
pub fn Node::cutoff(self : Node) -> Double {
  self.cutoff
}

///|
pub fn Node::rate(self : Node) -> Double {
  self.rate
}

///|
pub fn Node::depth(self : Node) -> Double {
  self.depth
}

///|
pub fn Node::channel(self : Node) -> Int32 {
  self.channel
}

///|
pub fn Node::notes(self : Node) -> Array[SeqNote] {
  self.notes
}

///|
/// One connection. `to` is a node id; `is_mod` marks a
/// modulation input (written "nodeId.mod" in JSON).
#derive(Eq, Debug)
pub struct Connection {
  from : String
  to : String
  is_mod : Bool
}

///|
pub fn Connection::new(
  from~ : String,
  to~ : String,
  is_mod~ : Bool,
) -> Connection {
  { from, to, is_mod, }
}

///|
pub fn Connection::from(self : Connection) -> String {
  self.from
}

///|
pub fn Connection::to(self : Connection) -> String {
  self.to
}

///|
pub fn Connection::is_mod(self : Connection) -> Bool {
  self.is_mod
}

///|
#derive(Eq, Debug)
pub struct Project {
  title : String
  bpm : Double
  sample_rate : Int32
  nodes : Array[Node]
  connections : Array[Connection]
}

///|
pub fn Project::new(
  title~ : String,
  bpm~ : Double,
  sample_rate~ : Int32,
  nodes~ : Array[Node],
  connections~ : Array[Connection],
) -> Project {
  { title, bpm, sample_rate, nodes, connections, }
}

///|
pub fn Project::title(self : Project) -> String {
  self.title
}

///|
pub fn Project::bpm(self : Project) -> Double {
  self.bpm
}

///|
pub fn Project::sample_rate(self : Project) -> Int32 {
  self.sample_rate
}

///|
pub fn Project::nodes(self : Project) -> Array[Node] {
  self.nodes
}

///|
pub fn Project::connections(self : Project) -> Array[Connection] {
  self.connections
}

///|
/// Find a node by id.
pub fn find_node(project : Project, id : String) -> Node raise GraphError {
  for node in project.nodes {
    if node.id == id {
      return node
    }
  }
  raise GraphError::UnknownNode(id)
}

///|
/// The known node kinds.
pub fn known_kind(kind : String) -> Bool {
  match kind {
    "sequencer" | "osc" | "gain" | "filter" | "lfo" | "mixer" | "output" => true
    _ => false
  }
}

///|
/// Validate the project's static structure: known kinds, no
/// duplicate ids, all connection endpoints exist, exactly one
/// output node. (Cycles and type mismatches are found during
/// evaluation.)
pub fn validate(project : Project) -> Unit raise GraphError {
  let mut outputs = 0
  for node in project.nodes {
    if !known_kind(node.kind) {
      raise GraphError::InvalidValue(name="node.kind", value=node.kind)
    }
    if node.kind == "output" {
      outputs = outputs + 1
    }
    let mut count = 0
    for other in project.nodes {
      if other.id == node.id {
        count = count + 1
      }
    }
    if count > 1 {
      raise GraphError::InvalidValue(name="node.id", value="duplicate")
    }
  }
  if outputs == 0 {
    raise GraphError::MissingOutput
  }
  if outputs > 1 {
    raise GraphError::InvalidValue(name="output", value="more than one")
  }
  for conn in project.connections {
    let _ = find_node(project, conn.from)
    let _ = find_node(project, conn.to)
  }
}

///|
/// Topological order of node ids (dependencies first), by
/// Kahn's algorithm over both signal and modulation edges.
/// Raises `Cycle` when the graph cannot be ordered.
pub fn topo_order(project : Project) -> Array[String] raise GraphError {
  let indegree : Map[String, Int32] = Map([])
  for node in project.nodes {
    indegree[node.id] = 0
  }
  for conn in project.connections {
    indegree[conn.to] = indegree[conn.to] + 1
  }
  let queue : Array[String] = []
  for node in project.nodes {
    if indegree[node.id] == 0 {
      queue.push(node.id)
    }
  }
  let order : Array[String] = []
  let mut head = 0
  while head < queue.length() {
    let id = queue[head]
    head = head + 1
    order.push(id)
    for conn in project.connections {
      if conn.from == id {
        let d = indegree[conn.to] - 1
        indegree[conn.to] = d
        if d == 0 {
          queue.push(conn.to)
        }
      }
    }
  }
  if order.length() != project.nodes.length() {
    raise GraphError::Cycle
  }
  order
}

///|
/// Total duration in beats: the latest sequencer note end.
pub fn total_beats(project : Project) -> Double {
  let mut total = 0.0
  for node in project.nodes {
    if node.kind == "sequencer" {
      for note in node.notes {
        if note.start + note.duration > total {
          total = note.start + note.duration
        }
      }
    }
  }
  total
}

///|
/// All sequencer notes in the project, as (channel, note) pairs:
/// the graph's only note-level view, used by the exports.
pub fn all_notes(project : Project) -> Array[(Int32, SeqNote)] {
  let out : Array[(Int32, SeqNote)] = []
  for node in project.nodes {
    if node.kind == "sequencer" {
      for note in node.notes {
        out.push((node.channel, note))
      }
    }
  }
  out
}
