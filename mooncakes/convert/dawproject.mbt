///|
/// DAWproject 1.0 converter: a ZIP container holding
/// project.xml and metadata.xml, as exchanged by Bitwig
/// Studio, Studio One (Fender Studio Pro), Cubase and
/// others. The format is MIT licensed and specified at
/// https://github.com/bitwig/dawproject
///
/// This is the project-exchange boundary, wider than SMF:
/// tracks with volume and pan, note clips, tempo and meter
/// maps, volume/pan/pitch-bend automation, markers, audio
/// clip references and plug-in devices with their
/// parameters and attached state files all cross it.
/// Spelling, lyrics, articulation, choices,
/// links and the non-performance planes do not; the loss
/// report names them.
///
/// The ZIP writer stores entries uncompressed, which every
/// ZIP reader accepts. The reader parses the central
/// directory and reads stored entries; deflated entries
/// (what other DAWs usually write) are named in the loss
/// report instead of being silently skipped. Plug-in state
/// payloads are embedded as files under plugins/ and
/// referenced from the device element when the project
/// knows which device they belong to; an unattributed
/// state file is recorded as a transformation, because
/// another DAW will not load a state file it cannot
/// attribute. Plug-in parameters cross by name, value and
/// range; DAWproject carries no stable parameter id, so
/// that identity is named as transformed.

///|
fn fmt_double(value : Double) -> String {
  let sign = if value < 0.0 { "-" } else { "" }
  let magnitude = if value < 0.0 { -value } else { value }
  let scaled = (magnitude * 1000000.0 + 0.5).to_int()
  let whole = scaled / 1000000
  let mut fraction = scaled % 1000000
  if fraction == 0 {
    return sign + "\{whole}"
  }
  let mut digits = ""
  let mut divisor = 100000
  while divisor > 0 {
    digits = digits + "\{fraction / divisor}"
    fraction = fraction % divisor
    divisor = divisor / 10
  }
  // Trim trailing zeros: 0.500000 reads as 0.5.
  let mut end = digits.length()
  while end > 0 && digits[end - 1:end] == "0" {
    end = end - 1
  }
  sign + "\{whole}." + digits[0:end].to_owned()
}

///|
fn fmt_beat(beat : @ir.Rational) -> String {
  fmt_double(beat.to_double())
}

///|
fn xml_attr_escape(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    // Astral characters are surrogate pairs; slicing one
    // half at a time would lose them.
    let cp = s[i].to_int()
    if cp >= 0xD800 && cp < 0xDC00 && i + 1 < s.length() {
      out = out + s[i:i + 2].to_owned()
      i = i + 2
    } else {
      match s[i:i + 1] {
        "&" => out = out + "&amp;"
        "<" => out = out + "&lt;"
        ">" => out = out + "&gt;"
        "\"" => out = out + "&quot;"
        c => out = out + c.to_owned()
      }
      i = i + 1
    }
  }
  out
}

///|
fn xml_unescape(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    if s[i:i + 1] == "&" {
      let semi = find_sub(s, ";", i)
      if semi > i && semi - i <= 5 {
        let entity = s[i + 1:semi].to_owned()
        let replacement = match entity {
          "amp" => "&"
          "lt" => "<"
          "gt" => ">"
          "quot" => "\""
          "apos" => "'"
          _ => ""
        }
        if replacement != "" {
          out = out + replacement
          i = semi + 1
        } else {
          out = out + "&"
          i = i + 1
        }
      } else {
        out = out + "&"
        i = i + 1
      }
    } else if s[i].to_int() >= 0xD800 &&
      s[i].to_int() < 0xDC00 &&
      i + 1 < s.length() {
      out = out + s[i:i + 2].to_owned()
      i = i + 2
    } else {
      out = out + s[i:i + 1].to_owned()
      i = i + 1
    }
  }
  out
}

///|
fn find_sub(text : String, needle : String, from : Int32) -> Int32 {
  let mut i = if from < 0 { 0 } else { from }
  while i + needle.length() <= text.length() {
    if text[i:i + needle.length()] == needle {
      return i
    }
    i = i + 1
  }
  -1
}

///|
/// Attribute value inside one tag's text, unescaped.
fn attr_of(tag : String, name : String) -> String {
  let needle = " " + name + "=\""
  let start = find_sub(tag, needle, 0)
  if start < 0 {
    return ""
  }
  let value_start = start + needle.length()
  let end = find_sub(tag, "\"", value_start)
  if end < 0 {
    return ""
  }
  xml_unescape(tag[value_start:end].to_owned())
}

///|
fn attr_double(tag : String, name : String, fallback : Double) -> Double {
  match @ir.parse_double(attr_of(tag, name)) {
    Some(v) => v
    None => fallback
  }
}

///|
fn attr_int(tag : String, name : String, fallback : Int32) -> Int32 {
  match @ir.parse_int(attr_of(tag, name)) {
    Some(v) => v
    None => fallback
  }
}

///|
/// The tag text starting at `at`, up to and including `>`.
fn tag_at(text : String, at : Int32) -> String {
  let end = find_sub(text, ">", at)
  if end < 0 {
    text[at:].to_owned()
  } else {
    text[at:end + 1].to_owned()
  }
}

///|
fn is_plugin_state_format(format : String) -> Bool {
  format == "vst3-state" ||
  format == "clap-state" ||
  format == "vst2-state" ||
  format == "au-state"
}

///|
fn track_names(project : @ir.Project) -> Array[String] {
  let names : Array[String] = []
  let add = fn(name : String) {
    let mut seen = false
    for existing in names {
      if existing == name {
        seen = true
      }
    }
    if !seen && name != "" {
      names.push(name)
    }
  }
  for note in project.notes {
    add(note.track)
  }
  for entity in project.entities {
    if entity.kind == "track" {
      add(entity.label)
    } else if entity.kind == "audio-clip" {
      add(entity.label)
    } else if entity.kind == "plugin" {
      add(@plugin.unescape_attr(entity.attr("track")))
    }
  }
  names
}

///|
fn track_entity(project : @ir.Project, name : String) -> @ir.Entity? {
  for entity in project.entities {
    if entity.kind == "track" && entity.label == name {
      return Some(entity)
    }
  }
  None
}

///|
fn points_xml(
  target : String,
  points : Array[(@ir.Rational, Double, String)],
) -> String {
  let mut out = "<Points><Target " + target + "/>"
  for (at, value, interp) in points {
    let mode = if interp == "linear" { "linear" } else { "hold" }
    out = out +
      "<RealPoint time=\"\{fmt_beat(at)}\" value=\"\{fmt_double(value)}\" interpolation=\"\{mode}\"/>"
  }
  out + "</Points>"
}

///|
/// Export project.xml. The ZIP container is built by
/// export_dawproject; this string form is what other DAWs
/// read inside the container, and what tests inspect.
pub fn export_dawproject_xml(project : @ir.Project) -> (String, @ir.LossReport) {
  let tracks = track_names(project)
  let (first_meter_beats, first_meter_unit) = if project.meter_map.length() > 0 {
    (project.meter_map[0].beats, project.meter_map[0].unit)
  } else {
    (4, 4)
  }
  let out = StringBuilder()
  out.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  out.write_string("<Project version=\"1.0\">\n")
  out.write_string(
    "<Application name=\"dawapp-playground\" version=\"0.2\"/>\n",
  )
  out.write_string("<Transport>")
  out.write_string(
    "<Tempo max=\"666\" min=\"20\" unit=\"bpm\" value=\"\{fmt_double(project.bpm)}\" id=\"id0\" name=\"Tempo\"/>",
  )
  out.write_string(
    "<TimeSignature denominator=\"\{first_meter_unit}\" numerator=\"\{first_meter_beats}\" id=\"id1\"/>",
  )
  out.write_string("</Transport>\n<Structure>\n")
  let mut device_seq = 0
  for i in 0..<tracks.length() {
    let base = 10 + i * 10
    let mut volume = 1.0
    let mut pan = 0.5
    match track_entity(project, tracks[i]) {
      Some(entity) => {
        volume = match @ir.parse_double(entity.attr("volume")) {
          Some(v) => v
          None => 1.0
        }
        pan = match @ir.parse_double(entity.attr("pan")) {
          Some(v) => (v + 1.0) / 2.0
          None => 0.5
        }
      }
      None => ()
    }
    let mut has_audio = false
    for entity in project.entities {
      if entity.kind == "audio-clip" && entity.label == tracks[i] {
        has_audio = true
      }
    }
    let content = if has_audio { "audio" } else { "notes" }
    out.write_string(
      "<Track contentType=\"\{content}\" loaded=\"true\" id=\"id\{base}\" name=\"\{xml_attr_escape(tracks[i])}\">",
    )
    out.write_string(
      "<Channel audioChannels=\"2\" destination=\"id10001\" role=\"regular\" solo=\"false\" id=\"id\{base + 1}\">",
    )
    // Attached plug-ins cross as devices on their track,
    // with parameters and a state file reference. Device
    // registry entries with no attached plug-in cross as
    // bare CLAP devices on the first track.
    {
      let devices : Array[String] = []
      for attached in @plugin.attached_plugins(project) {
        let mut track_known = false
        for name in tracks {
          if name == attached.track {
            track_known = true
          }
        }
        if attached.track == tracks[i] || (i == 0 && !track_known) {
          let tag = match attached.descriptor.format {
            @plugin.Format::Clap => "ClapPlugin"
            @plugin.Format::Vst3 => "Vst3Plugin"
          }
          let mut parameters = "<Parameters>"
          let mut param_index = 0
          for pv in attached.parameters {
            parameters = parameters +
              "<RealParameter value=\"\{fmt_double(pv.value)}\" min=\"\{fmt_double(pv.parameter.min_value)}\" max=\"\{fmt_double(pv.parameter.max_value)}\" id=\"id\{7000 + device_seq * 1000 + param_index}\" name=\"\{xml_attr_escape(pv.parameter.name)}\"/>"
            param_index = param_index + 1
          }
          parameters = parameters + "</Parameters>"
          devices.push(
            "<\{tag} deviceID=\"\{xml_attr_escape(attached.descriptor.id)}\" deviceName=\"\{xml_attr_escape(attached.descriptor.name)}\" deviceRole=\"instrument\" loaded=\"true\" id=\"id\{5000 + device_seq}\" name=\"\{xml_attr_escape(attached.descriptor.name)}\">\{parameters}<Enabled value=\"true\" id=\"id\{6000 + device_seq}\" name=\"On/Off\"/><State path=\"plugins/\{attached.instance_id}-state.\{attached.descriptor.format.state_format()}\"/></\{tag}>",
          )
          device_seq = device_seq + 1
        }
      }
      if i == 0 {
        for entry in project.registries {
          if entry.kind == @ir.RegistryKind::Device {
            let mut attached_known = false
            for attached in @plugin.attached_plugins(project) {
              if attached.instance_id == entry.id {
                attached_known = true
              }
            }
            if !attached_known {
              let name = @plugin.unescape_attr(entry.name)
              devices.push(
                "<ClapPlugin deviceID=\"\{xml_attr_escape(entry.state)}\" deviceName=\"\{xml_attr_escape(name)}\" deviceRole=\"instrument\" loaded=\"true\" id=\"id\{5000 + device_seq}\" name=\"\{xml_attr_escape(name)}\"><Parameters/><Enabled value=\"true\" id=\"id\{6000 + device_seq}\" name=\"On/Off\"/></ClapPlugin>",
              )
              device_seq = device_seq + 1
            }
          }
        }
      }
      if devices.length() > 0 {
        out.write_string("<Devices>")
        for device in devices {
          out.write_string(device)
        }
        out.write_string("</Devices>")
      }
    }
    out.write_string(
      "<Mute value=\"false\" id=\"id\{base + 2}\" name=\"Mute\"/>" +
      "<Pan max=\"1\" min=\"0\" unit=\"normalized\" value=\"\{fmt_double(pan)}\" id=\"id\{base + 3}\" name=\"Pan\"/>" +
      "<Volume max=\"2\" min=\"0\" unit=\"linear\" value=\"\{fmt_double(volume)}\" id=\"id\{base + 4}\" name=\"Volume\"/>" +
      "</Channel></Track>\n",
    )
  }
  out.write_string(
    "<Track contentType=\"audio notes\" loaded=\"true\" id=\"id10000\" name=\"Master\">" +
    "<Channel audioChannels=\"2\" role=\"master\" solo=\"false\" id=\"id10001\">" +
    "<Mute value=\"false\" id=\"id10002\" name=\"Mute\"/>" +
    "<Pan max=\"1\" min=\"0\" unit=\"normalized\" value=\"0.5\" id=\"id10003\" name=\"Pan\"/>" +
    "<Volume max=\"2\" min=\"0\" unit=\"linear\" value=\"1\" id=\"id10004\" name=\"Volume\"/>" +
    "</Channel></Track>\n</Structure>\n",
  )
  out.write_string(
    "<Arrangement id=\"id20000\"><Lanes timeUnit=\"beats\" id=\"id20001\">",
  )
  for i in 0..<tracks.length() {
    let base = 10 + i * 10
    out.write_string("<Lanes track=\"id\{base}\" id=\"id\{base + 5}\">")
    let mut end = @ir.Rational::from_int(0)
    for note in project.notes {
      if note.track == tracks[i] {
        let note_end = note.start.add(note.duration)
        if note_end.cmp(end) > 0 {
          end = note_end
        }
      }
    }
    for entity in project.entities {
      if entity.kind == "audio-clip" && entity.label == tracks[i] {
        let entity_end = entity.start.add(entity.duration)
        if entity_end.cmp(end) > 0 {
          end = entity_end
        }
      }
    }
    out.write_string("<Clips id=\"id\{base + 6}\">")
    out.write_string(
      "<Clip time=\"0\" duration=\"\{fmt_beat(end)}\" playStart=\"0\" name=\"\{xml_attr_escape(tracks[i])}\"><Notes id=\"id\{base + 7}\">",
    )
    for note in project.notes {
      if note.track == tracks[i] {
        let vel = note.velocity.to_double() / 127.0
        out.write_string(
          "<Note time=\"\{fmt_beat(note.start)}\" duration=\"\{fmt_beat(note.duration)}\" channel=\"0\" key=\"\{note.midi}\" vel=\"\{fmt_double(vel)}\" rel=\"\{fmt_double(vel)}\"/>",
        )
      }
    }
    out.write_string("</Notes></Clip>")
    for entity in project.entities {
      if entity.kind == "audio-clip" && entity.label == tracks[i] {
        let channels = match @ir.parse_int(entity.attr("channels")) {
          Some(v) => v
          None => 2
        }
        out.write_string(
          "<Clip time=\"\{fmt_beat(entity.start)}\" duration=\"\{fmt_beat(entity.duration)}\" playStart=\"0\" name=\"\{xml_attr_escape(entity.label)}\">" +
          "<Audio channels=\"\{channels}\" duration=\"\{fmt_beat(entity.duration)}\" id=\"id\{base + 8}\">" +
          "<File path=\"audio/\{xml_attr_escape(entity.attr("file"))}\"/>" +
          "</Audio></Clip>",
        )
      }
    }
    out.write_string("</Clips></Lanes>")
  }
  // Master lane: tempo, meter, volume, pan, pitch bend and
  // pedal automation.
  out.write_string("<Lanes track=\"id10000\" id=\"id20002\">")
  if project.tempo_map.length() > 0 {
    let points : Array[(@ir.Rational, Double, String)] = []
    for point in project.tempo_map {
      points.push((point.at, point.bpm, "hold"))
    }
    out.write_string(points_xml("parameter=\"id0\"", points))
  }
  if project.meter_map.length() > 1 {
    out.write_string("<Points><Target parameter=\"id1\"/>")
    for point in project.meter_map {
      out.write_string(
        "<TimeSignaturePoint time=\"\{fmt_beat(point.at)}\" numerator=\"\{point.beats}\" denominator=\"\{point.unit}\"/>",
      )
    }
    out.write_string("</Points>")
  }
  let volume_points : Array[(@ir.Rational, Double, String)] = []
  let pan_points : Array[(@ir.Rational, Double, String)] = []
  let bend_points : Array[(@ir.Rational, Double, String)] = []
  for point in project.automation {
    if point.param == "volume" {
      volume_points.push((point.at, point.value, point.interp))
    } else if point.param == "pan" {
      pan_points.push((point.at, (point.value + 1.0) / 2.0, point.interp))
    } else if point.param == "pitch-bend" {
      bend_points.push((point.at, point.value, point.interp))
    }
  }
  if volume_points.length() > 0 {
    out.write_string(points_xml("parameter=\"id10004\"", volume_points))
  }
  if pan_points.length() > 0 {
    out.write_string(points_xml("parameter=\"id10003\"", pan_points))
  }
  if bend_points.length() > 0 {
    out.write_string(points_xml("expression=\"pitchBend\"", bend_points))
  }
  let pedal_points : Array[(@ir.Rational, Double, String)] = []
  for entity in project.entities {
    if entity.kind == "pedal" {
      let value = if entity.attr("state") == "up" { 0.0 } else { 1.0 }
      pedal_points.push((entity.start, value, "hold"))
    }
  }
  if pedal_points.length() > 0 {
    out.write_string(
      points_xml(
        "expression=\"channelController\" channel=\"0\" controller=\"64\"", pedal_points,
      ),
    )
  }
  out.write_string("</Lanes></Lanes>")
  let markers : Array[String] = []
  for entity in project.entities {
    if entity.kind == "section" || entity.kind == "marker" {
      markers.push(
        "<Marker time=\"\{fmt_beat(entity.start)}\" name=\"\{xml_attr_escape(entity.label)}\"/>",
      )
    }
  }
  if markers.length() > 0 {
    out.write_string("<Markers id=\"id20003\">")
    for marker in markers {
      out.write_string(marker)
    }
    out.write_string("</Markers>")
  }
  out.write_string("</Arrangement><Scenes/></Project>\n")
  (out.to_string(), dawproject_export_report(project))
}

///|
fn dawproject_export_report(project : @ir.Project) -> @ir.LossReport {
  let dropped : Array[String] = []
  let transformed : Array[String] = [
    "spelling to midi key", "velocity to normalized", "rational beats to decimal",
    "pan -1..1 to normalized",
  ]
  let mut other_entities = false
  let mut instrument = false
  let mut section = false
  let mut audio = false
  for entity in project.entities {
    match entity.kind {
      "track" => if entity.attr("instrument") != "" { instrument = true }
      "section" | "marker" => section = true
      "audio-clip" => audio = true
      "pedal" | "plugin" | "plugin-parameter" => ()
      _ => other_entities = true
    }
  }
  if section {
    transformed.push("section to marker (form and bars dropped)")
  }
  if audio {
    transformed.push("audio clip file referenced, not embedded")
  }
  if instrument {
    dropped.push("instrument identity")
  }
  if other_entities {
    dropped.push(
      "entities other than track, section, audio clip, pedal and plug-in",
    )
  }
  if project.choices.length() > 0 {
    dropped.push("choices")
  }
  if project.links.length() > 0 {
    dropped.push("links")
  }
  let mut other_registries = false
  let mut devices = false
  for entry in project.registries {
    if entry.kind == @ir.RegistryKind::Device {
      devices = true
    } else {
      other_registries = true
    }
  }
  let attached = @plugin.attached_plugins(project)
  if attached.length() > 0 {
    transformed.push(
      "plug-in parameters by name and value (stable parameter id not carried)",
    )
    transformed.push("plug-in state attached to its device")
  } else if devices {
    transformed.push("device registry to CLAP device on first track")
  }
  if other_registries {
    dropped.push("registries other than device")
  }
  let mut plugin_state = false
  let mut other_opaque = false
  for item in project.opaque_items {
    if is_plugin_state_format(item.format) {
      plugin_state = true
    } else {
      other_opaque = true
    }
  }
  if plugin_state && attached.length() == 0 {
    transformed.push("plug-in state embedded as file without device identity")
  }
  if other_opaque {
    dropped.push("opaque payloads other than plug-in state")
  }
  let mut unknown_automation = false
  let mut plugin_automation = false
  for point in project.automation {
    if point.param != "volume" &&
      point.param != "pan" &&
      point.param != "pitch-bend" {
      match @plugin.parse_automation_name(point.param) {
        Some(_) => plugin_automation = true
        None => unknown_automation = true
      }
    }
  }
  if plugin_automation {
    dropped.push("plug-in parameter automation")
  }
  if unknown_automation {
    dropped.push("automation for parameters other than volume, pan, pitch-bend")
  }
  let mut lyric = false
  let mut articulation = false
  let mut cents = false
  for note in project.notes {
    if note.lyric != "" {
      lyric = true
    }
    if note.articulation != "" {
      articulation = true
    }
    if note.cents != 0.0 {
      cents = true
    }
  }
  if lyric {
    dropped.push("lyrics")
  }
  if articulation {
    dropped.push("articulation")
  }
  if cents {
    dropped.push("microtonal cents")
  }
  {
    format: "DAWproject",
    preserved: [
      "tracks", "notes", "tempo map", "meter map", "volume and pan", "automation",
      "markers",
    ],
    transformed,
    dropped,
  }
}

///|
fn metadata_xml(project : @ir.Project) -> String {
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<MetaData><Title>" +
  xml_attr_escape(project.title) +
  "</Title></MetaData>\n"
}

///|
fn utf8_encode(text : String) -> Array[Byte] {
  let bytes : Array[Byte] = []
  let mut i = 0
  while i < text.length() {
    let mut cp = text[i].to_int()
    // Astral characters arrive as a surrogate pair.
    if cp >= 0xD800 && cp < 0xDC00 && i + 1 < text.length() {
      let low = text[i + 1].to_int()
      if low >= 0xDC00 && low < 0xE000 {
        cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
        i = i + 1
      }
    }
    i = i + 1
    if cp < 0x80 {
      bytes.push(cp.to_byte())
    } else if cp < 0x800 {
      bytes.push((0xC0 | (cp >> 6)).to_byte())
      bytes.push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp < 0x10000 {
      bytes.push((0xE0 | (cp >> 12)).to_byte())
      bytes.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      bytes.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      bytes.push((0xF0 | (cp >> 18)).to_byte())
      bytes.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      bytes.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      bytes.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  bytes
}

///|
fn utf8_decode(bytes : Array[Byte]) -> String {
  let chars : Array[Char] = []
  let mut i = 0
  while i < bytes.length() {
    let first = bytes[i].to_int()
    if first < 0x80 {
      chars.push(first.unsafe_to_char())
      i = i + 1
    } else if first >= 0xC0 && first < 0xE0 && i + 1 < bytes.length() {
      let cp = ((first & 0x1F) << 6) | (bytes[i + 1].to_int() & 0x3F)
      chars.push(cp.unsafe_to_char())
      i = i + 2
    } else if first >= 0xE0 && first < 0xF0 && i + 2 < bytes.length() {
      let cp = ((first & 0x0F) << 12) |
        ((bytes[i + 1].to_int() & 0x3F) << 6) |
        (bytes[i + 2].to_int() & 0x3F)
      chars.push(cp.unsafe_to_char())
      i = i + 3
    } else if first >= 0xF0 && i + 3 < bytes.length() {
      let cp = ((first & 0x07) << 18) |
        ((bytes[i + 1].to_int() & 0x3F) << 12) |
        ((bytes[i + 2].to_int() & 0x3F) << 6) |
        (bytes[i + 3].to_int() & 0x3F)
      let rest = cp - 0x10000
      chars.push((0xD800 + (rest >> 10)).unsafe_to_char())
      chars.push((0xDC00 + (rest & 0x3FF)).unsafe_to_char())
      i = i + 4
    } else {
      // Invalid or truncated sequence: keep the byte as a
      // code point so nothing is silently lost.
      chars.push(first.unsafe_to_char())
      i = i + 1
    }
  }
  String::from_array(chars)
}

///|
fn crc32(bytes : Array[Byte]) -> UInt32 {
  let mut crc : UInt32 = 4294967295U
  for byte in bytes {
    crc = crc ^ byte.to_int().reinterpret_as_uint()
    for _ in 0..<8 {
      crc = if (crc & 1U) != 0U { (crc >> 1) ^ 3988292384U } else { crc >> 1 }
    }
  }
  crc ^ 4294967295U
}

///|
fn push_u16(bytes : Array[Byte], value : Int32) -> Unit {
  bytes.push((value & 0xFF).to_byte())
  bytes.push(((value >> 8) & 0xFF).to_byte())
}

///|
fn push_u32(bytes : Array[Byte], value : UInt32) -> Unit {
  bytes.push((value & 255U).reinterpret_as_int().to_byte())
  bytes.push(((value >> 8) & 255U).reinterpret_as_int().to_byte())
  bytes.push(((value >> 16) & 255U).reinterpret_as_int().to_byte())
  bytes.push(((value >> 24) & 255U).reinterpret_as_int().to_byte())
}

///|
/// ZIP container with stored (uncompressed) entries.
fn zip_store(entries : Array[(String, Array[Byte])]) -> Bytes {
  let out : Array[Byte] = []
  let central : Array[Byte] = []
  for (name, data) in entries {
    let name_bytes = utf8_encode(name)
    let crc = crc32(data)
    let offset = out.length()
    push_u32(out, 0x04034B50U)
    push_u16(out, 20)
    push_u16(out, 0x0800) // UTF-8 names
    push_u16(out, 0) // stored
    push_u16(out, 0) // time
    push_u16(out, 0x21) // date: 1980-01-01
    push_u32(out, crc)
    push_u32(out, data.length().reinterpret_as_uint())
    push_u32(out, data.length().reinterpret_as_uint())
    push_u16(out, name_bytes.length())
    push_u16(out, 0)
    for byte in name_bytes {
      out.push(byte)
    }
    for byte in data {
      out.push(byte)
    }
    push_u32(central, 0x02014B50U)
    push_u16(central, 20)
    push_u16(central, 20)
    push_u16(central, 0x0800)
    push_u16(central, 0)
    push_u16(central, 0)
    push_u16(central, 0x21)
    push_u32(central, crc)
    push_u32(central, data.length().reinterpret_as_uint())
    push_u32(central, data.length().reinterpret_as_uint())
    push_u16(central, name_bytes.length())
    push_u16(central, 0)
    push_u16(central, 0)
    push_u16(central, 0)
    push_u16(central, 0)
    push_u32(central, 0U)
    push_u32(central, offset.reinterpret_as_uint())
    for byte in name_bytes {
      central.push(byte)
    }
  }
  let central_offset = out.length()
  for byte in central {
    out.push(byte)
  }
  push_u32(out, 0x06054B50U)
  push_u16(out, 0)
  push_u16(out, 0)
  push_u16(out, entries.length())
  push_u16(out, entries.length())
  push_u32(out, central.length().reinterpret_as_uint())
  push_u32(out, central_offset.reinterpret_as_uint())
  push_u16(out, 0)
  Bytes::from_array(out)
}

///|
pub fn export_dawproject(project : @ir.Project) -> (Bytes, @ir.LossReport) {
  let (xml, report) = export_dawproject_xml(project)
  let entries : Array[(String, Array[Byte])] = [
    ("project.xml", utf8_encode(xml)),
    ("metadata.xml", utf8_encode(metadata_xml(project))),
  ]
  for item in project.opaque_items {
    if is_plugin_state_format(item.format) {
      entries.push(
        ("plugins/" + item.id + "." + item.format, utf8_encode(item.payload)),
      )
    }
  }
  (zip_store(entries), report)
}

///|
fn read_u16(bytes : Bytes, at : Int32) -> Int32 {
  bytes[at].to_int() | (bytes[at + 1].to_int() << 8)
}

///|
fn read_u32(bytes : Bytes, at : Int32) -> UInt32 {
  bytes[at].to_int().reinterpret_as_uint() |
  (bytes[at + 1].to_int().reinterpret_as_uint() << 8) |
  (bytes[at + 2].to_int().reinterpret_as_uint() << 16) |
  (bytes[at + 3].to_int().reinterpret_as_uint() << 24)
}

///|
/// Entries from the central directory, plus the names of
/// entries that could not be read and why. Stored entries
/// are read as they are; deflated entries are inflated
/// when `decompress` is set and named otherwise. Other
/// compression methods, encrypted entries and ZIP64
/// entries are named rather than guessed at. Every entry
/// that is read is checked against its recorded size and
/// CRC.
fn zip_read(
  bytes : Bytes,
  decompress : Bool,
) -> (Array[(String, Array[Byte])], Array[String]) {
  let entries : Array[(String, Array[Byte])] = []
  let problems : Array[String] = []
  if bytes.length() < 22 {
    return (entries, ["unreadable file"])
  }
  let mut eocd = -1
  let mut i = bytes.length() - 22
  while i >= 0 && eocd < 0 {
    if read_u32(bytes, i) == 0x06054B50U {
      eocd = i
    } else {
      i = i - 1
    }
  }
  if eocd < 0 {
    return (entries, ["unreadable file"])
  }
  let count = read_u16(bytes, eocd + 10)
  let mut at = read_u32(bytes, eocd + 16).reinterpret_as_int()
  for _ in 0..<count {
    if at < 0 || at + 46 > bytes.length() || read_u32(bytes, at) != 0x02014B50U {
      problems.push("unreadable central directory")
      return (entries, problems)
    }
    let flags = read_u16(bytes, at + 8)
    let compression = read_u16(bytes, at + 10)
    let crc = read_u32(bytes, at + 16)
    let compressed_size = read_u32(bytes, at + 20).reinterpret_as_int()
    let size = read_u32(bytes, at + 24).reinterpret_as_int()
    let name_length = read_u16(bytes, at + 28)
    let extra_length = read_u16(bytes, at + 30)
    let comment_length = read_u16(bytes, at + 32)
    let local_offset = read_u32(bytes, at + 42).reinterpret_as_int()
    if at + 46 + name_length > bytes.length() {
      problems.push("unreadable central directory")
      return (entries, problems)
    }
    let name_bytes : Array[Byte] = []
    for j in 0..<name_length {
      name_bytes.push(bytes[at + 46 + j])
    }
    let name = utf8_decode(name_bytes)
    if (flags & 1) != 0 {
      problems.push("encrypted zip entry \{name}")
    } else if compressed_size < 0 || size < 0 || local_offset < 0 {
      problems.push("zip64 entry \{name} not read")
    } else if compression != 0 && !(decompress && compression == 8) {
      if compression == 8 {
        problems.push("deflated zip entry \{name}")
      } else {
        problems.push(
          "unsupported zip compression method \{compression} in entry \{name}",
        )
      }
    } else if local_offset + 30 > bytes.length() ||
      read_u32(bytes, local_offset) != 0x04034B50U {
      problems.push("unreadable zip entry \{name}")
    } else {
      let local_name = read_u16(bytes, local_offset + 26)
      let local_extra = read_u16(bytes, local_offset + 28)
      let data_start = local_offset + 30 + local_name + local_extra
      if data_start + compressed_size > bytes.length() {
        problems.push("truncated zip entry \{name}")
      } else {
        let raw : Array[Byte] = []
        for j in 0..<compressed_size {
          raw.push(bytes[data_start + j])
        }
        let data = if compression == 0 { Some(raw) } else { inflate(raw, size) }
        match data {
          None => problems.push("unreadable deflated zip entry \{name}")
          Some(data) =>
            if data.length() != size {
              problems.push("size mismatch in zip entry \{name}")
            } else if crc32(data) != crc {
              problems.push("crc mismatch in zip entry \{name}")
            } else {
              entries.push((name, data))
            }
        }
      }
    }
    at = at + 46 + name_length + extra_length + comment_length
  }
  (entries, problems)
}

///|
fn entry_data(
  entries : Array[(String, Array[Byte])],
  name : String,
) -> Array[Byte]? {
  for (entry_name, data) in entries {
    if entry_name == name {
      return Some(data)
    }
  }
  None
}

///|
fn entry_text(entries : Array[(String, Array[Byte])], name : String) -> String {
  match entry_data(entries, name) {
    Some(data) => utf8_decode(data)
    None => ""
  }
}

///|
fn rational_of_double(value : Double) -> @ir.Rational {
  // Decimal times in DAWproject carry at most six places
  // in practice; thousandths keep the rational small and
  // microtiming at 1/100 beat exact.
  @ir.Rational::new(
    (value * 1000.0 + (if value < 0.0 { -0.5 } else { 0.5 })).to_int(),
    1000,
  )
}

///|
/// Import project.xml text. Plug-in state files and the
/// title live outside project.xml; import_dawproject adds
/// them from the container.
pub fn import_dawproject_xml(text : String) -> (@ir.Project, @ir.LossReport) {
  let mut project = @ir.Project::empty("Imported DAWproject")
  let dropped : Array[String] = []
  if find_sub(text, "<Project", 0) < 0 {
    return (
      project,
      {
        format: "DAWproject",
        preserved: [],
        transformed: [],
        dropped: ["unreadable file"],
      },
    )
  }
  // Transport.
  let tempo_at = find_sub(text, "<Tempo ", 0)
  let mut tempo_id = ""
  if tempo_at >= 0 {
    let tag = tag_at(text, tempo_at)
    tempo_id = attr_of(tag, "id")
    project = { ..project, bpm: attr_double(tag, "value", 120.0), }
  }
  let signature_at = find_sub(text, "<TimeSignature ", 0)
  let mut signature_id = ""
  let meter_map : Array[@ir.MeterPoint] = []
  if signature_at >= 0 {
    let tag = tag_at(text, signature_at)
    signature_id = attr_of(tag, "id")
    meter_map.push({
      at: @ir.Rational::from_int(0),
      beats: attr_int(tag, "numerator", 4),
      unit: attr_int(tag, "denominator", 4),
    })
  }
  // Tracks and channels.
  let track_names_by_id : Array[(String, String)] = []
  let entities : Array[@ir.Entity] = []
  let registries : Array[@ir.RegistryEntry] = []
  let mut master_volume_id = ""
  let mut master_pan_id = ""
  let mut search = 0
  let mut track_seq = 0
  while true {
    let at = find_sub(text, "<Track ", search)
    if at < 0 {
      break
    }
    let tag = tag_at(text, at)
    let next = find_sub(text, "<Track ", at + 1)
    let chunk_end = if next < 0 { text.length() } else { next }
    let chunk = text[at:chunk_end].to_owned()
    let name = attr_of(tag, "name")
    let id = attr_of(tag, "id")
    let is_master = find_sub(chunk, "role=\"master\"", 0) >= 0
    track_names_by_id.push((id, name))
    let volume_at = find_sub(chunk, "<Volume ", 0)
    let pan_at = find_sub(chunk, "<Pan ", 0)
    let mut volume = 1.0
    let mut pan = 0.5
    if volume_at >= 0 {
      let volume_tag = tag_at(chunk, volume_at)
      volume = attr_double(volume_tag, "value", 1.0)
      if is_master {
        master_volume_id = attr_of(volume_tag, "id")
      }
    }
    if pan_at >= 0 {
      let pan_tag = tag_at(chunk, pan_at)
      pan = attr_double(pan_tag, "value", 0.5)
      if is_master {
        master_pan_id = attr_of(pan_tag, "id")
      }
    }
    // Every track becomes a track entity, even at default
    // volume and pan, so the track declaration itself
    // survives into markup.
    if !is_master {
      track_seq = track_seq + 1
      entities.push({
        id: "track\{track_seq}",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: name,
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("volume", fmt_double(volume)),
          ("pan", fmt_double(pan * 2.0 - 1.0)),
        ],
      })
    }
    search = at + 1
  }
  // Plug-in devices become device registry entries plus a
  // plugin entity and parameter entities, so the attached
  // plug-in can be reconstructed; state files are restored
  // by the container reader. DAWproject parameters carry
  // name, value and range but no stable parameter id.
  let mut plugin_parameters = false
  for
    (device_tag, format) in [
      ("<ClapPlugin ", "clap"),
      ("<Vst3Plugin ", "vst3"),
      ("<Vst2Plugin ", "vst2"),
      ("<AuPlugin ", "au"),
    ] {
    let mut device_search = 0
    while true {
      let at = find_sub(text, device_tag, device_search)
      if at < 0 {
        break
      }
      let tag = tag_at(text, at)
      let device_id = attr_of(tag, "id")
      let device_name = attr_of(tag, "deviceName")
      registries.push({
        id: device_id,
        kind: @ir.RegistryKind::Device,
        name: device_name,
        state: attr_of(tag, "deviceID"),
      })
      // The device element runs to its closing tag; state
      // path and parameters live inside it.
      let close_tag = "</" +
        device_tag[1:device_tag.length() - 1].to_owned() +
        ">"
      let close_at = find_sub(text, close_tag, at)
      let chunk_end = if close_at < 0 { text.length() } else { close_at }
      let chunk = text[at:chunk_end].to_owned()
      let mut state_ref = device_id + "-state"
      let state_at = find_sub(chunk, "<State ", 0)
      if state_at >= 0 {
        let path = attr_of(tag_at(chunk, state_at), "path")
        let mut file = path
        let mut slash = -1
        for i in 0..<path.length() {
          if path[i:i + 1] == "/" {
            slash = i
          }
        }
        if slash >= 0 {
          file = path[slash + 1:].to_owned()
        }
        let mut dot = -1
        for i in 0..<file.length() {
          if file[i:i + 1] == "." {
            dot = i
          }
        }
        if dot > 0 {
          state_ref = file[0:dot].to_owned()
        }
      }
      let instance_id = if state_ref.length() > 6 &&
        state_ref[state_ref.length() - 6:] == "-state" {
        state_ref[0:state_ref.length() - 6].to_owned()
      } else {
        device_id
      }
      if format == "clap" || format == "vst3" {
        entities.push({
          id: instance_id + "-plugin",
          plane: @ir.Plane::Sound,
          kind: "plugin",
          label: @plugin.escape_attr(device_name),
          start: @ir.Rational::from_int(0),
          duration: @ir.Rational::from_int(0),
          attrs: [
            ("format", format),
            ("plugin-id", @plugin.escape_attr(attr_of(tag, "deviceID"))),
            ("vendor", ""),
            ("version", ""),
            ("track", ""),
            ("state", state_ref),
          ],
        })
        let mut param_search = 0
        let mut param_seq = 0
        while true {
          let param_at = find_sub(chunk, "<RealParameter ", param_search)
          if param_at < 0 {
            break
          }
          let param_tag = tag_at(chunk, param_at)
          param_seq = param_seq + 1
          plugin_parameters = true
          entities.push({
            id: instance_id + "-param-" + param_seq.to_string(),
            plane: @ir.Plane::Sound,
            kind: "plugin-parameter",
            label: @plugin.escape_attr(attr_of(param_tag, "name")),
            start: @ir.Rational::from_int(0),
            duration: @ir.Rational::from_int(0),
            attrs: [
              ("plugin", instance_id),
              ("param-id", ""),
              ("module", ""),
              ("min", fmt_double(attr_double(param_tag, "min", 0.0))),
              ("max", fmt_double(attr_double(param_tag, "max", 1.0))),
              ("default", fmt_double(attr_double(param_tag, "value", 0.0))),
              ("flags", "32"),
              ("value", fmt_double(attr_double(param_tag, "value", 0.0))),
            ],
          })
          param_search = param_at + 1
        }
      }
      device_search = at + 1
    }
  }
  // Arrangement lanes: notes and audio clips per track.
  let notes : Array[@ir.Note] = []
  let mut note_seq = 0
  let mut clip_seq = 0
  let mut lane_search = 0
  while true {
    let at = find_sub(text, "<Lanes ", lane_search)
    if at < 0 {
      break
    }
    let tag = tag_at(text, at)
    let track_id = attr_of(tag, "track")
    let next = find_sub(text, "<Lanes ", at + 1)
    let chunk_end = if next < 0 { text.length() } else { next }
    let chunk = text[at:chunk_end].to_owned()
    if track_id != "" {
      let mut track_name = "Main"
      for (id, name) in track_names_by_id {
        if id == track_id {
          track_name = name
        }
      }
      // Clip segments carry the offset notes are relative to.
      let mut clip_search = 0
      while true {
        let clip_at = find_sub(chunk, "<Clip ", clip_search)
        if clip_at < 0 {
          break
        }
        let clip_tag = tag_at(chunk, clip_at)
        let next_clip = find_sub(chunk, "<Clip ", clip_at + 1)
        let clip_end = if next_clip < 0 { chunk.length() } else { next_clip }
        let clip_chunk = chunk[clip_at:clip_end].to_owned()
        let offset = attr_double(clip_tag, "time", 0.0) -
          attr_double(clip_tag, "playStart", 0.0)
        let mut note_search = 0
        while true {
          let note_at = find_sub(clip_chunk, "<Note ", note_search)
          if note_at < 0 {
            break
          }
          let note_tag = tag_at(clip_chunk, note_at)
          let key = attr_int(note_tag, "key", 60)
          let vel = attr_double(note_tag, "vel", 0.787402)
          note_seq = note_seq + 1
          notes.push(
            @ir.Note::new(
              id="d\{note_seq}",
              track=track_name,
              start=rational_of_double(
                offset + attr_double(note_tag, "time", 0.0),
              ),
              duration=rational_of_double(
                attr_double(note_tag, "duration", 1.0),
              ),
              spelled=spelled_of_midi(key),
              midi=key,
              velocity=(vel * 127.0 + 0.5).to_int(),
            ),
          )
          note_search = note_at + 1
        }
        let audio_at = find_sub(clip_chunk, "<Audio ", 0)
        if audio_at >= 0 {
          let audio_tag = tag_at(clip_chunk, audio_at)
          let file_at = find_sub(clip_chunk, "<File ", 0)
          let mut path = ""
          if file_at >= 0 {
            path = attr_of(tag_at(clip_chunk, file_at), "path")
          }
          let mut file = path
          let mut slash = -1
          for i in 0..<path.length() {
            if path[i:i + 1] == "/" {
              slash = i
            }
          }
          if slash >= 0 {
            file = path[slash + 1:].to_owned()
          }
          clip_seq = clip_seq + 1
          let label = attr_of(clip_tag, "name")
          entities.push({
            id: "clip\{clip_seq}",
            plane: @ir.Plane::Sound,
            kind: "audio-clip",
            label: if label == "" {
              file
            } else {
              label
            },
            start: rational_of_double(attr_double(clip_tag, "time", 0.0)),
            duration: rational_of_double(attr_double(clip_tag, "duration", 0.0)),
            attrs: [
              ("file", file),
              ("channels", "\{attr_int(audio_tag, "channels", 2)}"),
            ],
          })
        }
        clip_search = clip_at + 1
      }
    }
    lane_search = at + 1
  }
  // Automation points.
  let tempo_map : Array[@ir.TempoPoint] = []
  let automation : Array[@ir.AutomationPoint] = []
  let mut points_search = 0
  while true {
    let at = find_sub(text, "<Points>", points_search)
    if at < 0 {
      break
    }
    let next = find_sub(text, "</Points>", at)
    let chunk_end = if next < 0 { text.length() } else { next }
    let chunk = text[at:chunk_end].to_owned()
    let target_at = find_sub(chunk, "<Target ", 0)
    let mut parameter = ""
    let mut expression = ""
    let mut controller = -1
    if target_at >= 0 {
      let target_tag = tag_at(chunk, target_at)
      parameter = attr_of(target_tag, "parameter")
      expression = attr_of(target_tag, "expression")
      controller = attr_int(target_tag, "controller", -1)
    }
    let mut point_search = 0
    while true {
      let point_at = find_sub(chunk, "<RealPoint ", point_search)
      if point_at < 0 {
        break
      }
      let point_tag = tag_at(chunk, point_at)
      let at_beat = rational_of_double(attr_double(point_tag, "time", 0.0))
      let value = attr_double(point_tag, "value", 0.0)
      let interp = if attr_of(point_tag, "interpolation") == "linear" {
        "linear"
      } else {
        "step"
      }
      if parameter == tempo_id && tempo_id != "" {
        tempo_map.push({ at: at_beat, bpm: value, })
      } else if parameter == master_volume_id && master_volume_id != "" {
        automation.push({ at: at_beat, param: "volume", value, interp, })
      } else if parameter == master_pan_id && master_pan_id != "" {
        automation.push({
          at: at_beat,
          param: "pan",
          value: value * 2.0 - 1.0,
          interp,
        })
      } else if expression == "pitchBend" {
        automation.push({ at: at_beat, param: "pitch-bend", value, interp, })
      } else if expression == "channelController" && controller == 64 {
        entities.push({
          id: "pedal\{entities.length() + 1}",
          plane: @ir.Plane::Performance,
          kind: "pedal",
          label: "sustain",
          start: at_beat,
          duration: @ir.Rational::from_int(0),
          attrs: [("state", if value > 0.5 { "down" } else { "up" })],
        })
      } else {
        dropped.push("automation for an unmapped parameter")
      }
      point_search = point_at + 1
    }
    let mut signature_search = 0
    while true {
      let point_at = find_sub(chunk, "<TimeSignaturePoint ", signature_search)
      if point_at < 0 {
        break
      }
      let point_tag = tag_at(chunk, point_at)
      if parameter == signature_id && signature_id != "" {
        let at_beat = rational_of_double(attr_double(point_tag, "time", 0.0))
        let beats = attr_int(point_tag, "numerator", 4)
        let unit = attr_int(point_tag, "denominator", 4)
        let mut duplicate = false
        for existing in meter_map {
          if existing.at == at_beat &&
            existing.beats == beats &&
            existing.unit == unit {
            duplicate = true
          }
        }
        if !duplicate {
          meter_map.push({ at: at_beat, beats, unit, })
        }
      }
      signature_search = point_at + 1
    }
    points_search = at + 1
  }
  // Markers become sections.
  let mut marker_search = 0
  let mut marker_seq = 0
  while true {
    let at = find_sub(text, "<Marker ", marker_search)
    if at < 0 {
      break
    }
    let tag = tag_at(text, at)
    marker_seq = marker_seq + 1
    entities.push({
      id: "marker\{marker_seq}",
      plane: @ir.Plane::Structure,
      kind: "section",
      label: attr_of(tag, "name"),
      start: rational_of_double(attr_double(tag, "time", 0.0)),
      duration: @ir.Rational::from_int(0),
      attrs: [],
    })
    marker_search = at + 1
  }
  if find_sub(text, "<Scene", 0) >= 0 && find_sub(text, "<ClipSlot", 0) >= 0 {
    dropped.push("clip launcher scenes")
  }
  if find_sub(text, "<Warps", 0) >= 0 {
    dropped.push("audio warping")
  }
  project = {
    ..project,
    notes,
    entities,
    registries,
    tempo_map,
    meter_map,
    automation,
  }
  let transformed = [
    "midi key to invented spelling", "normalized velocity to 1..127", "decimal beats to rational",
    "marker to section",
  ]
  if plugin_parameters {
    transformed.push(
      "plug-in parameters by name and value (stable parameter id not carried)",
    )
  }
  (
    project,
    {
      format: "DAWproject",
      preserved: [
        "tracks", "notes", "tempo map", "meter map", "volume and pan", "automation",
        "markers",
      ],
      transformed,
      dropped,
    },
  )
}

///|
pub fn import_dawproject(bytes : Bytes) -> (@ir.Project, @ir.LossReport) {
  let (entries, problems) = zip_read(bytes, false)
  let xml = entry_text(entries, "project.xml")
  if xml == "" {
    let dropped = problems
    dropped.push("project.xml not readable")
    return (
      @ir.Project::empty("Imported DAWproject"),
      { format: "DAWproject", preserved: [], transformed: [], dropped, },
    )
  }
  let (imported, report) = import_dawproject_xml(xml)
  let mut project = imported
  let metadata = entry_text(entries, "metadata.xml")
  let title = tag_text(metadata, "Title", "")
  if title != "" {
    project = { ..project, title: xml_unescape(title), }
  }
  // Plug-in state files: our own plugins/<id>.<format>
  // entries restore exactly; state files referenced by a
  // device element in another DAW's file restore as opaque
  // payloads named by their path.
  let opaque_items : Array[@ir.Opaque] = []
  for (name, data) in entries {
    if find_sub(name, "plugins/", 0) == 0 {
      let rest = name[8:].to_owned()
      let mut dot = -1
      for i in 0..<rest.length() {
        if rest[i:i + 1] == "." {
          dot = i
        }
      }
      if dot > 0 {
        let extension = rest[dot + 1:].to_owned()
        // Our own entries carry base64 text; a foreign
        // state file is binary and is base64-encoded here
        // so it survives markup byte-for-byte.
        let (format, payload) = if is_plugin_state_format(extension) {
          (extension, utf8_decode(data))
        } else if find_sub(extension, "clap", 0) >= 0 {
          ("clap-state", @plugin.base64_encode(Bytes::from_array(data)))
        } else if find_sub(extension, "vst3", 0) >= 0 {
          ("vst3-state", @plugin.base64_encode(Bytes::from_array(data)))
        } else {
          (extension, @plugin.base64_encode(Bytes::from_array(data)))
        }
        opaque_items.push({ id: rest[0:dot].to_owned(), format, payload, })
      }
    }
  }
  project = { ..project, opaque_items, }
  let dropped = report.dropped
  for problem in problems {
    dropped.push(problem)
  }
  (project, { ..report, dropped, })
}
