///|
/// Plug-in hosting abstraction, format-neutral.
///
/// The internal representation receives a plug-in as three
/// things: an identified descriptor (format, stable id,
/// name, vendor, version), identified parameters with plain
/// values and ranges, and an opaque state blob that only
/// the plug-in itself interprets. That shape is what CLAP
/// offers directly (string id, clap_id parameters with plain
/// values, one state stream). The VST3 backend fits the
/// same shape without changes to this package: class id as
/// hex, ParamID parameters whose normalized values convert
/// through the edit controller (not through the plain
/// range, which VST3 does not publish and whose conversion
/// need not be linear), and component plus controller
/// state in one container blob. Where VST3 does not fit
/// (units, module path, some flags, latency and tail,
/// state interchange with other DAWs) is recorded in
/// docs/findings.md. The backends that actually load a
/// plug-in live behind this package; see mooncakes/clap
/// and mooncakes/vst3.
///
/// In a project, an attached plug-in is stored as:
/// - a device registry entry whose state field holds the
///   plug-in id,
/// - a "plugin" entity on the sound plane carrying format,
///   identity, track and the state reference,
/// - one "plugin-parameter" entity per parameter value,
/// - an opaque item "<format>-state" whose payload is the
///   state blob in base64, so markup and DAWproject carry
///   it byte-for-byte.
/// Attribute values are percent-escaped so names with
/// spaces survive the line-based markup.

///|
#derive(Eq, Debug)
pub(all) enum Format {
  Clap
  Vst3
}

///|
pub fn Format::name(self : Format) -> String {
  match self {
    Clap => "clap"
    Vst3 => "vst3"
  }
}

///|
pub fn format_of_name(name : String) -> Format? {
  match name {
    "clap" => Some(Clap)
    "vst3" => Some(Vst3)
    _ => None
  }
}

///|
/// Opaque payload format name for a plug-in state blob.
pub fn Format::state_format(self : Format) -> String {
  self.name() + "-state"
}

///|
#derive(Eq, Debug)
pub(all) struct Descriptor {
  format : Format
  id : String
  name : String
  vendor : String
  version : String
}

///|
/// One identified parameter. Values are plain (the unit the
/// plug-in itself uses); normalized 0..1 values, as VST3
/// exchanges them, convert through the range.
#derive(Eq, Debug)
pub(all) struct Parameter {
  id : UInt32
  name : String
  module_path : String
  min_value : Double
  max_value : Double
  default_value : Double
  flags : UInt32
}

///|
/// CLAP parameter flag bits, kept raw so no information is
/// lost; a VST3 backend translates its flags into these.
pub fn Parameter::is_stepped(self : Parameter) -> Bool {
  (self.flags & 1U) != 0U
}

///|
pub fn Parameter::is_automatable(self : Parameter) -> Bool {
  (self.flags & 32U) != 0U
}

///|
pub fn Parameter::clamp(self : Parameter, value : Double) -> Double {
  let bounded = if value < self.min_value {
    self.min_value
  } else if value > self.max_value {
    self.max_value
  } else {
    value
  }
  if self.is_stepped() {
    (bounded + 0.5).floor()
  } else {
    bounded
  }
}

///|
pub fn Parameter::to_normalized(self : Parameter, value : Double) -> Double {
  if self.max_value <= self.min_value {
    0.0
  } else {
    (self.clamp(value) - self.min_value) / (self.max_value - self.min_value)
  }
}

///|
pub fn Parameter::from_normalized(
  self : Parameter,
  normalized : Double,
) -> Double {
  let bounded = if normalized < 0.0 {
    0.0
  } else if normalized > 1.0 {
    1.0
  } else {
    normalized
  }
  self.clamp(self.min_value + bounded * (self.max_value - self.min_value))
}

///|
#derive(Eq, Debug)
pub(all) struct ParameterValue {
  parameter : Parameter
  value : Double
}

///|
#derive(Eq, Debug)
pub(all) struct Attached {
  instance_id : String
  track : String
  descriptor : Descriptor
  state : Bytes
  parameters : Array[ParameterValue]
}

///|
/// Automation points for a plug-in parameter are named
/// "plugin/<instance>/<param-id>" in the project automation
/// list, so they stay distinct from volume and pan.
pub fn automation_name(instance_id : String, param_id : UInt32) -> String {
  "plugin/" + instance_id + "/" + param_id.to_string()
}

///|
pub fn parse_automation_name(name : String) -> (String, UInt32)? {
  let parts : Array[String] = []
  for part in name.split("/") {
    parts.push(part.to_owned())
  }
  if parts.length() != 3 || parts[0] != "plugin" {
    return None
  }
  match @ir.parse_int(parts[2]) {
    Some(id) if id >= 0 => Some((parts[1], id.reinterpret_as_uint()))
    _ => None
  }
}

///|
/// Percent-escape a value so it fits one markup token.
pub fn escape_attr(value : String) -> String {
  let mut out = ""
  for i in 0..<value.length() {
    let c = value[i:i + 1]
    match c {
      "%" => out = out + "%25"
      " " => out = out + "%20"
      "=" => out = out + "%3D"
      "\t" => out = out + "%09"
      "\n" => out = out + "%0A"
      _ => out = out + c.to_owned()
    }
  }
  out
}

///|
pub fn unescape_attr(value : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < value.length() {
    if value[i:i + 1] == "%" && i + 2 < value.length() {
      let code = value[i + 1:i + 3]
      let decoded = match code {
        "25" => "%"
        "20" => " "
        "3D" => "="
        "09" => "\t"
        "0A" => "\n"
        _ => ""
      }
      if decoded != "" {
        out = out + decoded
        i = i + 3
      } else {
        out = out + "%"
        i = i + 1
      }
    } else {
      out = out + value[i:i + 1].to_owned()
      i = i + 1
    }
  }
  out
}

///|
const BASE64 : String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

///|
pub fn base64_encode(data : Bytes) -> String {
  let mut out = ""
  let mut i = 0
  while i < data.length() {
    let a = data[i].to_int()
    let b = if i + 1 < data.length() { data[i + 1].to_int() } else { 0 }
    let c = if i + 2 < data.length() { data[i + 2].to_int() } else { 0 }
    out = out + BASE64[a >> 2:(a >> 2) + 1].to_owned()
    out = out +
      BASE64[((a & 3) << 4) | (b >> 4):(((a & 3) << 4) | (b >> 4)) + 1].to_owned()
    out = out +
      (if i + 1 < data.length() {
        BASE64[((b & 15) << 2) | (c >> 6):(((b & 15) << 2) | (c >> 6)) + 1].to_owned()
      } else {
        "="
      })
    out = out +
      (if i + 2 < data.length() {
        BASE64[c & 63:(c & 63) + 1].to_owned()
      } else {
        "="
      })
    i = i + 3
  }
  out
}

///|
fn base64_value(c : String) -> Int32 {
  for i in 0..<BASE64.length() {
    if BASE64[i:i + 1] == c {
      return i
    }
  }
  -1
}

///|
pub fn base64_decode(text : String) -> Bytes? {
  if text.length() % 4 != 0 {
    return None
  }
  let bytes : Array[Byte] = []
  let mut i = 0
  while i < text.length() {
    let last = i + 4 == text.length()
    let a = base64_value(text[i:i + 1].to_owned())
    let b = base64_value(text[i + 1:i + 2].to_owned())
    let c_text = text[i + 2:i + 3]
    let d_text = text[i + 3:i + 4]
    let c = if c_text == "=" { 0 } else { base64_value(c_text.to_owned()) }
    let d = if d_text == "=" { 0 } else { base64_value(d_text.to_owned()) }
    if a < 0 || b < 0 || c < 0 || d < 0 {
      return None
    }
    if (c_text == "=" || d_text == "=") && !last {
      return None
    }
    bytes.push(((a << 2) | (b >> 4)).to_byte())
    if c_text != "=" {
      bytes.push((((b & 15) << 4) | (c >> 2)).to_byte())
    }
    if d_text != "=" {
      bytes.push((((c & 3) << 6) | d).to_byte())
    }
    i = i + 4
  }
  Some(Bytes::from_array(bytes))
}

///|
/// Full-precision decimal parse for parameter values; the
/// IR parser reads to thousandths, which is not enough
/// here. Accepts an optional sign, fraction and exponent.
pub fn parse_value(text : String) -> Double? {
  let mut i = 0
  let mut sign = 1.0
  if i < text.length() && text[i:i + 1] == "-" {
    sign = -1.0
    i = i + 1
  } else if i < text.length() && text[i:i + 1] == "+" {
    i = i + 1
  }
  let mut value = 0.0
  let mut digits = 0
  while i < text.length() {
    match @ir.parse_int(text[i:i + 1].to_owned()) {
      Some(d) => {
        value = value * 10.0 + d.to_double()
        digits = digits + 1
        i = i + 1
      }
      None => break
    }
  }
  if i < text.length() && text[i:i + 1] == "." {
    i = i + 1
    let mut scale = 0.1
    while i < text.length() {
      match @ir.parse_int(text[i:i + 1].to_owned()) {
        Some(d) => {
          value = value + d.to_double() * scale
          scale = scale / 10.0
          digits = digits + 1
          i = i + 1
        }
        None => break
      }
    }
  }
  if digits == 0 {
    return None
  }
  if i < text.length() && (text[i:i + 1] == "e" || text[i:i + 1] == "E") {
    i = i + 1
    let mut exp_sign = 1
    if i < text.length() && text[i:i + 1] == "-" {
      exp_sign = -1
      i = i + 1
    } else if i < text.length() && text[i:i + 1] == "+" {
      i = i + 1
    }
    match @ir.parse_int(text[i:].to_owned()) {
      Some(exp) => {
        let mut factor = 1.0
        let count = if exp < 0 { -exp } else { exp }
        for _ in 0..<count {
          factor = factor * 10.0
        }
        value = if exp_sign < 0 { value / factor } else { value * factor }
        i = text.length()
      }
      None => return None
    }
  }
  if i != text.length() {
    return None
  }
  Some(sign * value)
}

///|
fn value_or(text : String, fallback : Double) -> Double {
  match parse_value(text) {
    Some(v) => v
    None => fallback
  }
}

///|
/// Attach (or replace) a plug-in instance in a project.
pub fn attach(project : @ir.Project, attached : Attached) -> @ir.Project {
  let entities : Array[@ir.Entity] = []
  for entity in project.entities {
    let mine = entity.id == attached.instance_id + "-plugin" ||
      (
        entity.kind == "plugin-parameter" &&
        entity.attr("plugin") == attached.instance_id
      )
    if !mine {
      entities.push(entity)
    }
  }
  let registries : Array[@ir.RegistryEntry] = []
  for entry in project.registries {
    if entry.id != attached.instance_id {
      registries.push(entry)
    }
  }
  let opaque_items : Array[@ir.Opaque] = []
  for item in project.opaque_items {
    if item.id != attached.instance_id + "-state" {
      opaque_items.push(item)
    }
  }
  registries.push({
    id: attached.instance_id,
    kind: @ir.RegistryKind::Device,
    name: attached.descriptor.name,
    state: attached.descriptor.id,
  })
  entities.push({
    id: attached.instance_id + "-plugin",
    plane: @ir.Plane::Sound,
    kind: "plugin",
    label: escape_attr(attached.descriptor.name),
    start: @ir.Rational::from_int(0),
    duration: @ir.Rational::from_int(0),
    attrs: [
      ("format", attached.descriptor.format.name()),
      ("plugin-id", escape_attr(attached.descriptor.id)),
      ("vendor", escape_attr(attached.descriptor.vendor)),
      ("version", escape_attr(attached.descriptor.version)),
      ("track", escape_attr(attached.track)),
      ("state", attached.instance_id + "-state"),
    ],
  })
  for pv in attached.parameters {
    let p = pv.parameter
    entities.push({
      id: attached.instance_id + "-param-" + p.id.to_string(),
      plane: @ir.Plane::Sound,
      kind: "plugin-parameter",
      label: escape_attr(p.name),
      start: @ir.Rational::from_int(0),
      duration: @ir.Rational::from_int(0),
      attrs: [
        ("plugin", attached.instance_id),
        ("param-id", p.id.to_string()),
        ("module", escape_attr(p.module_path)),
        ("min", p.min_value.to_string()),
        ("max", p.max_value.to_string()),
        ("default", p.default_value.to_string()),
        ("flags", p.flags.to_string()),
        ("value", pv.value.to_string()),
      ],
    })
  }
  opaque_items.push({
    id: attached.instance_id + "-state",
    format: attached.descriptor.format.state_format(),
    payload: base64_encode(attached.state),
  })
  { ..project, entities, registries, opaque_items, }
}

///|
/// Every attached plug-in instance in a project, in entity
/// order. A state payload that is not valid base64 reads
/// as empty rather than failing the whole project.
pub fn attached_plugins(project : @ir.Project) -> Array[Attached] {
  let out : Array[Attached] = []
  for entity in project.entities {
    if entity.kind != "plugin" {
      continue
    }
    let format = match format_of_name(entity.attr("format")) {
      Some(f) => f
      None => continue
    }
    let instance_id = if entity.id.length() > 7 &&
      entity.id[entity.id.length() - 7:] == "-plugin" {
      entity.id[0:entity.id.length() - 7].to_owned()
    } else {
      entity.id
    }
    let mut state = b""
    for item in project.opaque_items {
      if item.id == entity.attr("state") {
        state = match base64_decode(item.payload) {
          Some(bytes) => bytes
          None => b""
        }
      }
    }
    let parameters : Array[ParameterValue] = []
    for param_entity in project.entities {
      if param_entity.kind == "plugin-parameter" &&
        param_entity.attr("plugin") == instance_id {
        let param_id = match @ir.parse_int(param_entity.attr("param-id")) {
          Some(id) => id.reinterpret_as_uint()
          None => 0U
        }
        let flags = match @ir.parse_int(param_entity.attr("flags")) {
          Some(f) => f.reinterpret_as_uint()
          None => 0U
        }
        parameters.push({
          parameter: {
            id: param_id,
            name: unescape_attr(param_entity.label),
            module_path: unescape_attr(param_entity.attr("module")),
            min_value: value_or(param_entity.attr("min"), 0.0),
            max_value: value_or(param_entity.attr("max"), 1.0),
            default_value: value_or(param_entity.attr("default"), 0.0),
            flags,
          },
          value: value_or(param_entity.attr("value"), 0.0),
        })
      }
    }
    out.push({
      instance_id,
      track: unescape_attr(entity.attr("track")),
      descriptor: {
        format,
        id: unescape_attr(entity.attr("plugin-id")),
        name: unescape_attr(entity.label),
        vendor: unescape_attr(entity.attr("vendor")),
        version: unescape_attr(entity.attr("version")),
      },
      state,
      parameters,
    })
  }
  out
}

///|
#derive(Eq, Debug)
pub(all) enum EventKind {
  NoteOn
  NoteOff
  ParamValue
}

///|
#derive(Eq, Debug)
pub(all) struct Event {
  sample : Int32
  kind : EventKind
  key : Int32
  param_id : UInt32
  value : Double
  /// Microtonal deviation of the note, in cents. Zero for
  /// parameter events and for notes at equal temperament.
  cents : Double
}

///|
fn event_order(kind : EventKind) -> Int32 {
  match kind {
    ParamValue => 0
    NoteOff => 1
    NoteOn => 2
  }
}

///|
/// Plan an offline render: the notes of one track (or all
/// tracks when track is empty) plus this instance's
/// parameter automation, as sample-timed events, and the
/// total frame count including a tail for the release.
/// The note key is the sounding MIDI number and the
/// microtonal deviation travels in the cents field; each
/// backend turns it into its own tuning event (a CLAP note
/// expression, a VST3 note expression and note-on tuning).
/// Whether the plug-in honours it is the plug-in's choice,
/// which the tuning check in plugin_cli measures.
pub fn plan_events(
  project : @ir.Project,
  track~ : String,
  instance_id~ : String,
  sample_rate~ : Int32,
  tail_seconds~ : Double,
) -> (Array[Event], Int32) {
  let events : Array[Event] = []
  for note in project.notes {
    if track != "" && note.track != track {
      continue
    }
    let start = (project.beat_to_seconds(note.start) * sample_rate.to_double()).to_int()
    let end = (project.beat_to_seconds(note.start.add(note.duration)) *
    sample_rate.to_double()).to_int()
    events.push({
      sample: start,
      kind: NoteOn,
      key: note.midi,
      param_id: 0U,
      value: note.velocity.to_double() / 127.0,
      cents: note.cents,
    })
    events.push({
      sample: end,
      kind: NoteOff,
      key: note.midi,
      param_id: 0U,
      value: 0.0,
      cents: note.cents,
    })
  }
  for point in project.automation {
    match parse_automation_name(point.param) {
      Some((instance, param_id)) if instance == instance_id =>
        events.push({
          sample: (project.beat_to_seconds(point.at) * sample_rate.to_double()).to_int(),
          kind: ParamValue,
          key: -1,
          param_id,
          value: point.value,
          cents: 0.0,
        })
      _ => ()
    }
  }
  // Insertion sort: event counts here are small, and a
  // stable order at one sample (parameter, off, on) is
  // what retriggering a key needs.
  for i in 1..<events.length() {
    let mut j = i
    while j > 0 {
      let a = events[j - 1]
      let b = events[j]
      let before = a.sample < b.sample ||
        (a.sample == b.sample && event_order(a.kind) <= event_order(b.kind))
      if before {
        break
      }
      events[j - 1] = b
      events[j] = a
      j = j - 1
    }
  }
  let frames = ((project.beat_to_seconds(project.end_beat()) + tail_seconds) *
  sample_rate.to_double()).to_int()
  (events, frames)
}

///|
fn push_u32(bytes : Array[Byte], value : UInt32) -> Unit {
  bytes.push((value & 255U).reinterpret_as_int().to_byte())
  bytes.push(((value >> 8) & 255U).reinterpret_as_int().to_byte())
  bytes.push(((value >> 16) & 255U).reinterpret_as_int().to_byte())
  bytes.push(((value >> 24) & 255U).reinterpret_as_int().to_byte())
}

///|
/// Encode events as fixed 32-byte little-endian records,
/// the wire format of the C boundary (see daw_clap.h).
/// The value and the cents cross as float32, which is the
/// precision the audio path itself uses.
pub fn encode_events(events : Array[Event]) -> Bytes {
  let bytes : Array[Byte] = []
  for event in events {
    push_u32(bytes, event.sample.reinterpret_as_uint())
    push_u32(
      bytes,
      match event.kind {
        NoteOn => 0U
        NoteOff => 1U
        ParamValue => 2U
      },
    )
    push_u32(bytes, event.key.reinterpret_as_uint())
    push_u32(bytes, event.param_id)
    push_u32(
      bytes,
      Float::reinterpret_as_int(Float::from_double(event.value)).reinterpret_as_uint(),
    )
    push_u32(
      bytes,
      Float::reinterpret_as_int(Float::from_double(event.cents)).reinterpret_as_uint(),
    )
    push_u32(bytes, 0U)
    push_u32(bytes, 0U)
  }
  Bytes::from_array(bytes)
}

///|
/// Decode interleaved stereo float32 audio from the C
/// boundary into samples.
pub fn decode_f32_stereo(data : Bytes) -> Array[Double] {
  let out : Array[Double] = []
  let mut i = 0
  while i + 4 <= data.length() {
    let bits = data[i].to_int() |
      (data[i + 1].to_int() << 8) |
      (data[i + 2].to_int() << 16) |
      (data[i + 3].to_int() << 24)
    out.push(Float::reinterpret_from_int(bits).to_double())
    i = i + 4
  }
  out
}

///|
/// Encode interleaved stereo samples as float32, the
/// audio input format of the C boundary.
pub fn encode_f32_stereo(samples : Array[Double]) -> Bytes {
  let bytes : Array[Byte] = []
  for sample in samples {
    push_u32(
      bytes,
      Float::reinterpret_as_int(Float::from_double(sample)).reinterpret_as_uint(),
    )
  }
  Bytes::from_array(bytes)
}

///|
/// RMS of the difference between two renders; zero means
/// sample-identical, which is what a state round trip
/// should produce.
pub fn difference_rms(a : Array[Double], b : Array[Double]) -> Double {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  if n == 0 {
    return 0.0
  }
  let mut sum = 0.0
  for i in 0..<n {
    let d = a[i] - b[i]
    sum = sum + d * d
  }
  (sum / n.to_double()).sqrt()
}

///|
/// Estimate the fundamental frequency of interleaved
/// stereo samples by normalized autocorrelation, searching
/// between min_freq and max_freq. The first strong local
/// maximum wins, so a harmonic series reports its
/// fundamental rather than a multiple of the period, and
/// parabolic interpolation around that maximum gives
/// sub-sample resolution. Returns 0 when there is nothing
/// periodic to report: silence, too few samples, or an
/// invalid search range. This is the measurement behind
/// the plug-in tuning check: render a note with cents and
/// see whether the fundamental actually moved.
pub fn estimate_fundamental(
  samples : Array[Double],
  sample_rate : Int32,
  min_freq : Double,
  max_freq : Double,
) -> Double {
  let frames = samples.length() / 2
  if sample_rate <= 0 || min_freq <= 0.0 || max_freq <= min_freq {
    return 0.0
  }
  let min_lag = (sample_rate.to_double() / max_freq).to_int()
  let max_lag = (sample_rate.to_double() / min_freq).to_int()
  if min_lag < 2 || frames <= max_lag * 2 {
    return 0.0
  }
  let mono : Array[Double] = Array::make(frames, 0.0)
  let mut energy = 0.0
  for i in 0..<frames {
    mono[i] = (samples[i * 2] + samples[i * 2 + 1]) * 0.5
    energy = energy + mono[i] * mono[i]
  }
  if energy <= 0.0 {
    return 0.0
  }
  let count = frames - max_lag - 1
  let scores : Array[Double] = Array::make(max_lag + 2, 0.0)
  for lag in (min_lag - 1)..<=(max_lag + 1) {
    let mut sum = 0.0
    let mut left = 0.0
    let mut right = 0.0
    for i in 0..<count {
      sum = sum + mono[i] * mono[i + lag]
      left = left + mono[i] * mono[i]
      right = right + mono[i + lag] * mono[i + lag]
    }
    scores[lag] = sum / (left * right).sqrt()
  }
  let mut best_lag = 0
  for lag in min_lag..<=max_lag {
    if best_lag == 0 &&
      scores[lag] > 0.5 &&
      scores[lag] >= scores[lag - 1] &&
      scores[lag] >= scores[lag + 1] {
      best_lag = lag
    }
  }
  if best_lag == 0 {
    return 0.0
  }
  let before = scores[best_lag - 1]
  let peak = scores[best_lag]
  let after = scores[best_lag + 1]
  let shift = 0.5 * (before - after) / (before - 2.0 * peak + after)
  sample_rate.to_double() / (best_lag.to_double() + shift)
}
