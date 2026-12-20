///|
/// Core internal representation experiment.
///
/// A project is a graph of entities spread over eleven planes.
/// No plane is derived from another by definition: a graphic
/// score (presentation) can be the intent, a fixed-media file
/// (sound) can be the intent, and a performance can be the
/// source from which intent is transcribed. Links between
/// entities carry alignment, derivation and correspondence.
///
/// Notes are the one entity kind with a dedicated record,
/// because every converter and the renderer need them typed.
/// Everything else is a generic entity with string attributes,
/// which is the extension mechanism: unknown kinds survive a
/// round trip through markup unchanged, and opaque payloads
/// survive untouched even when nothing here understands them.

///|
#derive(Eq, Debug)
pub(all) enum Plane {
  Document
  Symbolic
  Body
  Performance
  Sound
  Spatial
  Structure
  Process
  TextVoice
  Presentation
  Annotation
}

///|
pub fn Plane::name(self : Plane) -> String {
  match self {
    Document => "document"
    Symbolic => "symbolic"
    Body => "body"
    Performance => "performance"
    Sound => "sound"
    Spatial => "spatial"
    Structure => "structure"
    Process => "process"
    TextVoice => "text"
    Presentation => "presentation"
    Annotation => "annotation"
  }
}

///|
pub fn plane_of_name(name : String) -> Plane? {
  match name {
    "document" => Some(Document)
    "symbolic" => Some(Symbolic)
    "body" => Some(Body)
    "performance" => Some(Performance)
    "sound" => Some(Sound)
    "spatial" => Some(Spatial)
    "structure" => Some(Structure)
    "process" => Some(Process)
    "text" => Some(TextVoice)
    "presentation" => Some(Presentation)
    "annotation" => Some(Annotation)
    _ => None
  }
}

///|
pub fn all_planes() -> Array[Plane] {
  [
    Document,
    Symbolic,
    Body,
    Performance,
    Sound,
    Spatial,
    Structure,
    Process,
    TextVoice,
    Presentation,
    Annotation,
  ]
}

///|
/// The six registries. Entries are stateful: an instrument
/// entry can record a preparation, a tuning entry can change
/// mid-piece, a device entry records negotiated capabilities.
#derive(Eq, Debug)
pub(all) enum RegistryKind {
  Agent
  Instrument
  Tuning
  Notation
  Device
  Site
}

///|
pub fn RegistryKind::name(self : RegistryKind) -> String {
  match self {
    Agent => "agent"
    Instrument => "instrument"
    Tuning => "tuning"
    Notation => "notation"
    Device => "device"
    Site => "site"
  }
}

///|
pub fn registry_kind_of_name(name : String) -> RegistryKind? {
  match name {
    "agent" => Some(Agent)
    "instrument" => Some(Instrument)
    "tuning" => Some(Tuning)
    "notation" => Some(Notation)
    "device" => Some(Device)
    "site" => Some(Site)
    _ => None
  }
}

///|
/// Exact rational beat time. Tuplets, swing ratios and
/// colotomic cycles stay exact; seconds are derived through
/// the tempo map, never stored as the primary time.
#derive(Eq, Debug)
pub(all) struct Rational {
  num : Int32
  den : Int32
}

///|
fn gcd(a : Int32, b : Int32) -> Int32 {
  let mut x = if a < 0 { -a } else { a }
  let mut y = if b < 0 { -b } else { b }
  while y != 0 {
    let t = x % y
    x = y
    y = t
  }
  // b is never zero here (Rational::new replaces a zero
  // denominator), so x is the gcd and is positive.
  x
}

///|
pub fn Rational::new(num : Int32, den : Int32) -> Rational {
  let d = if den == 0 { 1 } else { den }
  let g = gcd(num, d)
  let sign = if d < 0 { -1 } else { 1 }
  { num: sign * num / g, den: sign * d / g, }
}

///|
pub fn Rational::from_int(n : Int32) -> Rational {
  { num: n, den: 1, }
}

///|
pub fn Rational::to_double(self : Rational) -> Double {
  self.num.to_double() / self.den.to_double()
}

///|
pub fn Rational::add(self : Rational, other : Rational) -> Rational {
  Rational::new(
    self.num * other.den + other.num * self.den,
    self.den * other.den,
  )
}

///|
pub fn Rational::sub(self : Rational, other : Rational) -> Rational {
  Rational::new(
    self.num * other.den - other.num * self.den,
    self.den * other.den,
  )
}

///|
pub fn Rational::cmp(self : Rational, other : Rational) -> Int32 {
  let l = self.num * other.den
  let r = other.num * self.den
  if l < r {
    -1
  } else if l > r {
    1
  } else {
    0
  }
}

///|
pub fn Rational::to_string(self : Rational) -> String {
  if self.den == 1 {
    "\{self.num}"
  } else {
    "\{self.num}/\{self.den}"
  }
}

///|
/// Parse "3", "3/2" or "1.5" into a rational. Decimals are
/// read to thousandths, which is exact enough for markup and
/// keeps the notation friendly.
pub fn rational_of_string(s : String) -> Rational? {
  let parts : Array[String] = []
  for p in s.split("/") {
    parts.push(p.to_owned())
  }
  if parts.length() == 2 {
    match (parse_int(parts[0]), parse_int(parts[1])) {
      (Some(a), Some(b)) => Some(Rational::new(a, b))
      _ => None
    }
  } else if parts.length() == 1 {
    let dots : Array[String] = []
    for p in s.split(".") {
      dots.push(p.to_owned())
    }
    if dots.length() == 2 {
      match (parse_int(dots[0]), parse_int(dots[1])) {
        (Some(a), Some(b)) => {
          let mut scale = 1
          for _ in 0..<dots[1].length() {
            scale = scale * 10
          }
          // The sign comes from the text: "-0.15" has a
          // zero integer part but is still negative.
          let sign = if s[0:1] == "-" { -1 } else { 1 }
          Some(Rational::new(a * scale + sign * b, scale))
        }
        _ => None
      }
    } else {
      match parse_int(s) {
        Some(a) => Some(Rational::from_int(a))
        None => None
      }
    }
  } else {
    None
  }
}

///|
pub fn parse_int(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut i = 0
  let mut sign = 1
  if s[0:0 + 1] == "-" {
    sign = -1
    i = 1
  }
  if i >= s.length() {
    return None
  }
  let mut value = 0
  while i < s.length() {
    let c = s[i:i + 1]
    let digit = match c {
      "0" => 0
      "1" => 1
      "2" => 2
      "3" => 3
      "4" => 4
      "5" => 5
      "6" => 6
      "7" => 7
      "8" => 8
      "9" => 9
      _ => -1
    }
    if digit < 0 {
      return None
    }
    value = value * 10 + digit
    i = i + 1
  }
  Some(sign * value)
}

///|
pub fn parse_double(s : String) -> Double? {
  match rational_of_string(s) {
    Some(r) => Some(r.to_double())
    None => None
  }
}

///|
/// One note. Spelling and sounding pitch are separate fields:
/// `spelled` is what a score shows ("Bb4", "F#4", "E+50c"),
/// `midi` plus `cents` is what sounds. Neither is derived
/// from the other inside the model.
#derive(Eq, Debug)
pub(all) struct Note {
  id : String
  track : String
  start : Rational
  duration : Rational
  spelled : String
  midi : Int32
  cents : Double
  velocity : Int32
  articulation : String
  lyric : String
}

///|
pub fn Note::new(
  id~ : String,
  track~ : String,
  start~ : Rational,
  duration~ : Rational,
  spelled~ : String,
  midi~ : Int32,
  cents~ : Double = 0.0,
  velocity~ : Int32 = 96,
  articulation~ : String = "",
  lyric~ : String = "",
) -> Note {
  {
    id,
    track,
    start,
    duration,
    spelled,
    midi,
    cents,
    velocity,
    articulation,
    lyric,
  }
}

///|
pub fn Note::frequency(self : Note) -> Double {
  440.0 *
  @math.pow(2.0, (self.midi.to_double() - 69.0 + self.cents / 100.0) / 12.0)
}

///|
/// A generic entity on one plane. `kind` is an open string:
/// new kinds need no schema change. Attributes are ordered
/// key/value pairs so markup round trips are stable.
#derive(Eq, Debug)
pub(all) struct Entity {
  id : String
  plane : Plane
  kind : String
  label : String
  start : Rational
  duration : Rational
  attrs : Array[(String, String)]
}

///|
pub fn Entity::attr(self : Entity, key : String) -> String {
  for (k, v) in self.attrs {
    if k == key {
      return v
    }
  }
  ""
}

///|
#derive(Eq, Debug)
pub(all) struct Link {
  from_id : String
  to_id : String
  kind : String
}

///|
#derive(Eq, Debug)
pub(all) struct RegistryEntry {
  id : String
  kind : RegistryKind
  name : String
  state : String
}

///|
/// Typed underspecification: a choice the work leaves open,
/// with the options and, once a performance fixes it, the
/// chosen one. Improvisation, aleatoric order and adaptive
/// branches are all this shape.
#derive(Eq, Debug)
pub(all) struct Choice {
  id : String
  options : Array[String]
  chosen : String
}

///|
/// Data in a format this system does not interpret, kept
/// byte-for-byte (as text) so it can be handed back.
#derive(Eq, Debug)
pub(all) struct Opaque {
  id : String
  format : String
  payload : String
}

///|
#derive(Eq, Debug)
pub(all) struct TempoPoint {
  at : Rational
  bpm : Double
}

///|
#derive(Eq, Debug)
pub(all) struct MeterPoint {
  at : Rational
  beats : Int32
  unit : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct AutomationPoint {
  at : Rational
  param : String
  value : Double
  interp : String
}

///|
#derive(Eq, Debug)
pub(all) struct Project {
  title : String
  bpm : Double
  notes : Array[Note]
  entities : Array[Entity]
  links : Array[Link]
  registries : Array[RegistryEntry]
  choices : Array[Choice]
  opaque_items : Array[Opaque]
  tempo_map : Array[TempoPoint]
  meter_map : Array[MeterPoint]
  automation : Array[AutomationPoint]
}

///|
pub fn Project::empty(title : String) -> Project {
  {
    title,
    bpm: 120.0,
    notes: [],
    entities: [],
    links: [],
    registries: [],
    choices: [],
    opaque_items: [],
    tempo_map: [],
    meter_map: [],
    automation: [],
  }
}

///|
pub fn Project::end_beat(self : Project) -> Rational {
  let mut end = Rational::from_int(0)
  for n in self.notes {
    let e = n.start.add(n.duration)
    if e.cmp(end) > 0 {
      end = e
    }
  }
  for e in self.entities {
    let en = e.start.add(e.duration)
    if en.cmp(end) > 0 {
      end = en
    }
  }
  end
}

///|
/// Seconds at a beat, integrating the tempo map. The headline
/// bpm applies before the first tempo point.
pub fn Project::beat_to_seconds(self : Project, beat : Rational) -> Double {
  let target = beat.to_double()
  let mut seconds = 0.0
  let mut prev_beat = 0.0
  let mut bpm = self.bpm
  for point in self.tempo_map {
    let at = point.at.to_double()
    if at >= target {
      break
    }
    if at > prev_beat {
      seconds = seconds + (at - prev_beat) * 60.0 / bpm
      prev_beat = at
    }
    bpm = point.bpm
  }
  seconds + (target - prev_beat) * 60.0 / bpm
}

///|
pub fn Project::planes_used(self : Project) -> Array[Plane] {
  let used : Array[Plane] = []
  if self.notes.length() > 0 {
    used.push(Symbolic)
    used.push(Performance)
  }
  for e in self.entities {
    let mut seen = false
    for p in used {
      if p == e.plane {
        seen = true
      }
    }
    if !seen {
      used.push(e.plane)
    }
  }
  used
}

///|
/// Structural diagnostics: the music-lint layer. Returns
/// human-readable problems; an empty array means the project
/// is internally consistent.
pub fn Project::lint(self : Project) -> Array[String] {
  let problems : Array[String] = []
  let ids : Array[String] = []
  for n in self.notes {
    ids.push(n.id)
    if n.duration.cmp(Rational::from_int(0)) <= 0 {
      problems.push("note \{n.id}: non-positive duration")
    }
    if n.velocity < 1 || n.velocity > 127 {
      problems.push("note \{n.id}: velocity \{n.velocity} out of 1..127")
    }
    if n.midi < 0 || n.midi > 127 {
      problems.push("note \{n.id}: midi \{n.midi} out of 0..127")
    }
  }
  for e in self.entities {
    ids.push(e.id)
  }
  // Sorted adjacency instead of all pairs: the pairwise
  // scan made lint quadratic in project size (stage 6
  // measurement: it dominated every other operation).
  let sorted_ids = ids.copy()
  sorted_ids.sort()
  for i in 1..<sorted_ids.length() {
    if sorted_ids[i] == sorted_ids[i - 1] {
      problems.push("duplicate id \{sorted_ids[i]}")
    }
  }
  for link in self.links {
    let mut from_ok = false
    let mut to_ok = false
    for id in ids {
      if id == link.from_id {
        from_ok = true
      }
      if id == link.to_id {
        to_ok = true
      }
    }
    if !from_ok {
      problems.push("link from unknown id \{link.from_id}")
    }
    if !to_ok {
      problems.push("link to unknown id \{link.to_id}")
    }
  }
  for choice in self.choices {
    if choice.chosen != "" {
      let mut ok = false
      for option in choice.options {
        if option == choice.chosen {
          ok = true
        }
      }
      if !ok {
        problems.push("choice \{choice.id}: chosen value not in options")
      }
    }
  }
  if self.bpm <= 0.0 {
    problems.push("bpm must be positive")
  }
  problems
}

///|
/// What a converter preserved, transformed and dropped.
/// Loss is data, not a footnote.
#derive(Eq, Debug)
pub(all) struct LossReport {
  format : String
  preserved : Array[String]
  transformed : Array[String]
  dropped : Array[String]
}

///|
pub fn LossReport::to_string(self : LossReport) -> String {
  let mut out = "loss report for \{self.format}\n"
  out = out + "preserved: " + join(self.preserved, ", ") + "\n"
  out = out + "transformed: " + join(self.transformed, ", ") + "\n"
  out = out + "dropped: " + join(self.dropped, ", ") + "\n"
  out
}

///|
pub fn join(items : Array[String], sep : String) -> String {
  let mut out = ""
  for i in 0..<items.length() {
    if i > 0 {
      out = out + sep
    }
    out = out + items[i]
  }
  out
}
