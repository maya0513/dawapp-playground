///|
/// Compressed MusicXML (.mxl): a ZIP container whose
/// META-INF/container.xml names the MusicXML root file.
/// The container is read with the same ZIP reader as
/// DAWproject, including DEFLATE decompression, and the
/// root file then goes through the MusicXML reader. A
/// container without a usable container.xml falls back
/// to the first MusicXML-looking entry, and the report
/// records that it did.

///|
fn percent_decode(text : String) -> String {
  let chars : Array[Char] = []
  let mut i = 0
  while i < text.length() {
    if text[i:i + 1] == "%" && i + 2 < text.length() {
      match parse_hex(text[i + 1:i + 3].to_owned()) {
        Some(value) => {
          chars.push(value.unsafe_to_char())
          i = i + 3
        }
        None => {
          chars.push(text[i].to_int().unsafe_to_char())
          i = i + 1
        }
      }
    } else {
      chars.push(text[i].to_int().unsafe_to_char())
      i = i + 1
    }
  }
  String::from_array(chars)
}

///|
/// The root file named by container.xml: the first
/// rootfile whose media type names MusicXML, or the
/// first rootfile when none does.
fn container_root_path(container : String) -> String {
  let mut first = ""
  let mut search = 0
  while true {
    let at = find_sub(container, "<rootfile", search)
    if at < 0 {
      break
    }
    let tag = tag_at(container, at)
    let path = attr_of(tag, "full-path")
    if path != "" && find_sub(attr_of(tag, "media-type"), "musicxml", 0) >= 0 {
      return percent_decode(path)
    }
    if first == "" {
      first = path
    }
    search = at + 9
  }
  percent_decode(first)
}

///|
fn has_suffix(text : String, suffix : String) -> Bool {
  text.length() >= suffix.length() &&
  text[text.length() - suffix.length():] == suffix
}

///|
fn strip_bom(text : String) -> String {
  if text.length() > 0 && text[0].to_int() == 0xFEFF {
    text[1:].to_owned()
  } else {
    text
  }
}

///|
fn mxl_unreadable(dropped : Array[String]) -> (@ir.Project, @ir.LossReport) {
  (
    @ir.Project::empty("Imported MusicXML"),
    { format: "MusicXML", preserved: [], transformed: [], dropped, },
  )
}

///|
/// Import MusicXML from bytes: a compressed MusicXML
/// (.mxl) container when the bytes are a ZIP archive,
/// and plain MusicXML text otherwise.
pub fn import_musicxml_bytes(bytes : Bytes) -> (@ir.Project, @ir.LossReport) {
  let is_container = bytes.length() >= 4 &&
    bytes[0] == b'P' &&
    bytes[1] == b'K' &&
    bytes[2] == 3 &&
    bytes[3] == 4
  if !is_container {
    let data : Array[Byte] = []
    for i in 0..<bytes.length() {
      data.push(bytes[i])
    }
    return import_musicxml(strip_bom(utf8_decode(data)))
  }
  let (entries, problems) = zip_read(bytes, true)
  let root = container_root_path(entry_text(entries, "META-INF/container.xml"))
  let transformed : Array[String] = ["compressed MusicXML (.mxl) container"]
  let mut score : Array[Byte] = []
  if root != "" {
    match entry_data(entries, root) {
      Some(data) => score = data
      None => {
        let dropped = problems
        dropped.push("MusicXML root file \{root} not readable")
        return mxl_unreadable(dropped)
      }
    }
  } else {
    let mut found = false
    for (name, data) in entries {
      if !found &&
        name != "META-INF/container.xml" &&
        (has_suffix(name, ".musicxml") || has_suffix(name, ".xml")) {
        score = data
        found = true
      }
    }
    if !found {
      let dropped = problems
      dropped.push("no MusicXML root file in container")
      return mxl_unreadable(dropped)
    }
    transformed.push("MusicXML root file found without a container entry")
  }
  let (project, report) = import_musicxml(strip_bom(utf8_decode(score)))
  let dropped = report.dropped
  for problem in problems {
    dropped.push(problem)
  }
  let all_transformed = report.transformed
  for item in transformed {
    all_transformed.push(item)
  }
  (project, { ..report, transformed: all_transformed, dropped, })
}
