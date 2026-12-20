///|
/// MusicXML 4.0 (score-partwise, and score-timewise on
/// import) reader and writer.
///
/// The internal model has one typed record (the note) and
/// generic entities for everything else, so notation that
/// is not a note crosses the boundary as an entity whose
/// kind names the MusicXML concept:
///
/// - `track`: one part. Label is the part name; attrs carry
///   instrument, abbreviation, program, channel, pan,
///   volume and staves.
/// - `measure`: one measure of one part (attr track,
///   number, implicit). Its start and duration are beats.
/// - `key-signature`, `time-signature`, `clef`,
///   `transpose`, `staff-details`, `measure-style`:
///   attributes elements, with attr track (and staff where
///   MusicXML numbers the staff).
/// - `dynamics`, `wedge`, `words`, `pedal`, `section`
///   (rehearsal marks), `segno`, `coda`, `tempo-mark`,
///   `chord` (harmony), `figured-bass`, `barline`
///   (including repeat and ending), `print` (page/system
///   breaks) and `part-group`: directions and their kin.
/// - `note-notation`: everything about one note that the
///   note record has no field for (voice, staff, type,
///   dots, accidental, stem, beam, tie, slur, tuplet and
///   time-modification, articulations, ornaments,
///   technical marks, fermata, arpeggiate, glissando,
///   grace/cue/chord, extra lyric verses). Attr `note`
///   holds the note id. The first articulation and the
///   first lyric verse also land in the note fields, so
///   the rest of the system sees them without entities.
/// - `rest`: an explicit rest with its voice, staff and
///   type, so a rest is notation and not just a gap.
///
/// Written spelling and sounding pitch stay separate: a
/// transposing part writes the spelled pitch, the
/// transpose entity records the interval, and the note's
/// midi number is the sounding pitch. A fractional alter
/// becomes cents. Dynamics marks also become volume
/// automation points (mf is 0.6; see dynamics_value), so
/// the renderer hears them, and a direction's sound
/// dynamics percentage becomes note velocity.
///
/// What does not cross is named in the loss report:
/// layout and engraving elements (credit, defaults,
/// page/system/staff layout, appearance, fonts, colours,
/// positions), elements this reader does not know, and
/// the non-notation planes on export. Loss is data.

///|
priv struct Xml {
  name : String
  attrs : Array[(String, String)]
  children : Array[Xml]
  text : String
}

///|
fn xml_attr(node : Xml, key : String) -> String {
  for (k, v) in node.attrs {
    if k == key {
      return v
    }
  }
  ""
}

///|
fn xml_child(node : Xml, name : String) -> Xml? {
  for child in node.children {
    if child.name == name {
      return Some(child)
    }
  }
  None
}

///|
fn xml_has(node : Xml, name : String) -> Bool {
  match xml_child(node, name) {
    Some(_) => true
    None => false
  }
}

///|
fn trim(s : String) -> String {
  let mut start = 0
  let mut end = s.length()
  while start < end &&
        (
          s[start:start + 1] == " " ||
          s[start:start + 1] == "\n" ||
          s[start:start + 1] == "\t" ||
          s[start:start + 1] == "\r"
        ) {
    start = start + 1
  }
  while end > start &&
        (
          s[end - 1:end] == " " ||
          s[end - 1:end] == "\n" ||
          s[end - 1:end] == "\t" ||
          s[end - 1:end] == "\r"
        ) {
    end = end - 1
  }
  s[start:end].to_owned()
}

///|
fn xml_text(node : Xml) -> String {
  trim(node.text)
}

///|
fn xml_child_text(node : Xml, name : String, fallback : String) -> String {
  match xml_child(node, name) {
    Some(child) => xml_text(child)
    None => fallback
  }
}

///|
fn xml_child_int(node : Xml, name : String, fallback : Int32) -> Int32 {
  match @ir.parse_int(xml_child_text(node, name, "")) {
    Some(v) => v
    None => fallback
  }
}

///|
fn add_unique(items : Array[String], item : String) -> Unit {
  let mut seen = false
  for existing in items {
    if existing == item {
      seen = true
    }
  }
  if !seen {
    items.push(item)
  }
}

///|
fn push_attr(
  attrs : Array[(String, String)],
  key : String,
  value : String,
) -> Unit {
  if value != "" && attr_value(attrs, key) == "" {
    attrs.push((key, value))
  }
}

///|
fn attr_value(attrs : Array[(String, String)], key : String) -> String {
  for (k, v) in attrs {
    if k == key {
      return v
    }
  }
  ""
}

///|
/// Numeric character references and the five predefined
/// entities. An unknown entity is kept as written, so
/// nothing vanishes silently.
fn xml_unescape_full(s : String) -> String {
  // Most text and attribute values carry no entity; the
  // per-character copy below is the common case's cost.
  if find_sub(s, "&", 0) < 0 {
    return s
  }
  let out = StringBuilder()
  let mut i = 0
  while i < s.length() {
    if s[i:i + 1] == "&" {
      let semi = find_sub(s, ";", i)
      if semi > i && semi - i <= 12 {
        let entity = s[i + 1:semi].to_owned()
        let named = match entity {
          "amp" => "&"
          "lt" => "<"
          "gt" => ">"
          "quot" => "\""
          "apos" => "'"
          _ => ""
        }
        if named != "" {
          out.write_string(named)
          i = semi + 1
          continue
        }
        if entity.length() > 2 && entity[0:2] == "#x" {
          match parse_hex(entity[2:].to_owned()) {
            Some(cp) =>
              match cp.to_char() {
                Some(c) => out.write_char(c)
                None => out.write_string(s[i:semi + 1].to_owned())
              }
            None => out.write_string(s[i:semi + 1].to_owned())
          }
          i = semi + 1
          continue
        }
        if entity.length() > 1 && entity[0:1] == "#" {
          match @ir.parse_int(entity[1:].to_owned()) {
            Some(cp) =>
              match cp.to_char() {
                Some(c) => out.write_char(c)
                None => out.write_string(s[i:semi + 1].to_owned())
              }
            None => out.write_string(s[i:semi + 1].to_owned())
          }
          i = semi + 1
          continue
        }
      }
      out.write_string("&")
      i = i + 1
    } else {
      // Copy one UTF-16 code unit at a time; surrogate
      // pairs reassemble because both halves are copied.
      out.write_string(s[i:i + 1].to_owned())
      i = i + 1
    }
  }
  out.to_string()
}

///|
fn parse_hex(s : String) -> Int32? {
  let mut value = 0
  for i in 0..<s.length() {
    let digit = match s[i:i + 1] {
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
      "a" | "A" => 10
      "b" | "B" => 11
      "c" | "C" => 12
      "d" | "D" => 13
      "e" | "E" => 14
      "f" | "F" => 15
      _ => -1
    }
    if digit < 0 {
      return None
    }
    value = value * 16 + digit
  }
  Some(value)
}

///|
/// A small XML reader: elements, attributes, text, CDATA,
/// comments, processing instructions and DOCTYPE. It is
/// not a validating parser; malformed input yields None
/// or a partial tree, never a crash.
fn parse_xml(text : String) -> Xml? {
  let pos = [0]
  skip_misc(text, pos)
  if starts_with_at(text, pos[0], "<") && !starts_with_at(text, pos[0], "</") {
    Some(parse_element(text, pos))
  } else {
    None
  }
}

///|
fn skip_misc(text : String, pos : Array[Int32]) -> Unit {
  let mut again = true
  while again {
    again = false
    while pos[0] < text.length() && is_space(text[pos[0]].to_int()) {
      pos[0] = pos[0] + 1
    }
    if starts_with_at(text, pos[0], "<?") {
      let end = find_sub(text, "?>", pos[0])
      pos[0] = if end < 0 { text.length() } else { end + 2 }
      again = true
    } else if starts_with_at(text, pos[0], "<!--") {
      let end = find_sub(text, "-->", pos[0])
      pos[0] = if end < 0 { text.length() } else { end + 3 }
      again = true
    } else if starts_with_at(text, pos[0], "<!DOCTYPE") {
      // A DOCTYPE may carry an internal subset in brackets.
      let mut i = pos[0]
      let mut depth = 0
      while i < text.length() {
        let c = text[i:i + 1]
        if c == "[" {
          depth = depth + 1
        } else if c == "]" {
          depth = depth - 1
        } else if c == ">" && depth <= 0 {
          break
        }
        i = i + 1
      }
      pos[0] = if i < text.length() { i + 1 } else { i }
      again = true
    }
  }
}

///|
fn starts_with_at(text : String, at : Int32, prefix : String) -> Bool {
  text[at:].has_prefix(prefix)
}

///|
fn is_name_char(c : Int32) -> Bool {
  // Space, tab, newline, carriage return, and the markup
  // delimiters end a name.
  c != 32 &&
  c != 10 &&
  c != 9 &&
  c != 13 &&
  c != 62 &&
  c != 47 &&
  c != 61 &&
  c != 63 &&
  c != 60
}

///|
fn is_space(c : Int32) -> Bool {
  c == 32 || c == 10 || c == 9 || c == 13
}

///|
fn parse_element(text : String, pos : Array[Int32]) -> Xml {
  pos[0] = pos[0] + 1
  let name_start = pos[0]
  while pos[0] < text.length() && is_name_char(text[pos[0]].to_int()) {
    pos[0] = pos[0] + 1
  }
  let name = text[name_start:pos[0]].to_owned()
  let attrs : Array[(String, String)] = []
  let mut self_closing = false
  let mut open = true
  while open && pos[0] < text.length() {
    while pos[0] < text.length() && is_space(text[pos[0]].to_int()) {
      pos[0] = pos[0] + 1
    }
    if starts_with_at(text, pos[0], "/>") {
      pos[0] = pos[0] + 2
      self_closing = true
      open = false
    } else if starts_with_at(text, pos[0], ">") {
      pos[0] = pos[0] + 1
      open = false
    } else {
      let attr_start = pos[0]
      while pos[0] < text.length() && is_name_char(text[pos[0]].to_int()) {
        pos[0] = pos[0] + 1
      }
      let attr_name = text[attr_start:pos[0]].to_owned()
      while pos[0] < text.length() &&
            (text[pos[0]:pos[0] + 1] == " " || text[pos[0]:pos[0] + 1] == "\t") {
        pos[0] = pos[0] + 1
      }
      let mut attr_val = ""
      if starts_with_at(text, pos[0], "=") {
        pos[0] = pos[0] + 1
        while pos[0] < text.length() &&
              (
                text[pos[0]:pos[0] + 1] == " " ||
                text[pos[0]:pos[0] + 1] == "\t"
              ) {
          pos[0] = pos[0] + 1
        }
        let quote = text[pos[0]:pos[0] + 1]
        if quote == "\"" || quote == "'" {
          pos[0] = pos[0] + 1
          let value_start = pos[0]
          let end = find_sub(text, quote.to_owned(), pos[0])
          pos[0] = if end < 0 { text.length() } else { end }
          attr_val = xml_unescape_full(text[value_start:pos[0]].to_owned())
          pos[0] = pos[0] + 1
        }
      }
      if attr_name != "" {
        attrs.push((attr_name, attr_val))
      } else if pos[0] < text.length() {
        // Stray character inside a tag: skip it rather
        // than loop forever on malformed input.
        pos[0] = pos[0] + 1
      }
    }
  }
  if self_closing {
    return { name, attrs, children: [], text: "", }
  }
  let children : Array[Xml] = []
  let text_out = StringBuilder()
  let mut done = false
  while !done && pos[0] < text.length() {
    if starts_with_at(text, pos[0], "</") {
      let end = find_sub(text, ">", pos[0])
      pos[0] = if end < 0 { text.length() } else { end + 1 }
      done = true
    } else if starts_with_at(text, pos[0], "<!--") {
      let end = find_sub(text, "-->", pos[0])
      pos[0] = if end < 0 { text.length() } else { end + 3 }
    } else if starts_with_at(text, pos[0], "<![CDATA[") {
      let start = pos[0] + 9
      let end = find_sub(text, "]]>", start)
      if end < 0 {
        text_out.write_string(text[start:].to_owned())
        pos[0] = text.length()
      } else {
        text_out.write_string(text[start:end].to_owned())
        pos[0] = end + 3
      }
    } else if starts_with_at(text, pos[0], "<?") {
      let end = find_sub(text, "?>", pos[0])
      pos[0] = if end < 0 { text.length() } else { end + 2 }
    } else if starts_with_at(text, pos[0], "<") {
      children.push(parse_element(text, pos))
    } else {
      let start = pos[0]
      let end = find_sub(text, "<", start)
      pos[0] = if end < 0 { text.length() } else { end }
      text_out.write_string(xml_unescape_full(text[start:pos[0]].to_owned()))
    }
  }
  { name, attrs, children, text: text_out.to_string(), }
}

///|
/// Dynamics mark to volume automation value. The scale is
/// this system's own; mf at 0.6 keeps a mark and a volume
/// point interchangeable in the catalog probe.
fn dynamics_value(mark : String) -> Double {
  match mark {
    "pppp" => 0.1
    "ppp" => 0.18
    "pp" => 0.28
    "p" => 0.4
    "mp" => 0.5
    "mf" => 0.6
    "f" => 0.72
    "ff" => 0.85
    "fff" => 0.95
    "ffff" => 1.0
    "sf" | "sfz" | "sffz" | "rf" | "rfz" | "fz" => 0.85
    "fp" | "sfp" | "sfpp" => 0.72
    _ => 0.6
  }
}

///|
fn dynamics_mark_of_value(value : Double) -> String {
  let marks = [
    ("pppp", 0.1),
    ("ppp", 0.18),
    ("pp", 0.28),
    ("p", 0.4),
    ("mp", 0.5),
    ("mf", 0.6),
    ("f", 0.72),
    ("ff", 0.85),
    ("fff", 0.95),
    ("ffff", 1.0),
  ]
  let mut best = "mf"
  let mut best_diff = 10.0
  for (mark, level) in marks {
    let diff = if value > level { value - level } else { level - value }
    if diff < best_diff {
      best_diff = diff
      best = mark
    }
  }
  best
}

///|
/// Written note type to length in quarter-note beats.
fn type_beats(note_type : String) -> @ir.Rational {
  match note_type {
    "maxima" => @ir.Rational::from_int(32)
    "long" => @ir.Rational::from_int(16)
    "breve" => @ir.Rational::from_int(8)
    "whole" => @ir.Rational::from_int(4)
    "half" => @ir.Rational::from_int(2)
    "quarter" => @ir.Rational::from_int(1)
    "eighth" => @ir.Rational::new(1, 2)
    "16th" => @ir.Rational::new(1, 4)
    "32nd" => @ir.Rational::new(1, 8)
    "64th" => @ir.Rational::new(1, 16)
    "128th" => @ir.Rational::new(1, 32)
    "256th" => @ir.Rational::new(1, 64)
    "512th" => @ir.Rational::new(1, 128)
    "1024th" => @ir.Rational::new(1, 256)
    _ => @ir.Rational::from_int(1)
  }
}

///|
/// Duration to written type and dots, when the duration is
/// a plain or dotted value. None means the duration needs
/// a tuplet or is off the written grid.
fn type_of_duration(duration : @ir.Rational) -> (String, Int32)? {
  let types = [
    "maxima", "long", "breve", "whole", "half", "quarter", "eighth", "16th", "32nd",
    "64th", "128th", "256th", "512th", "1024th",
  ]
  for note_type in types {
    let base = type_beats(note_type)
    if duration == base {
      return Some((note_type, 0))
    }
    if duration == base.add(@ir.Rational::new(base.num, base.den * 2)) {
      return Some((note_type, 1))
    }
    if duration == base.add(@ir.Rational::new(base.num * 3, base.den * 4)) {
      return Some((note_type, 2))
    }
  }
  None
}

///|
/// Elements the reader handles. Anything else in a file is
/// named in the loss report, layout first.
fn known_element(name : String) -> Bool {
  let known = [
    "score-partwise", "score-timewise", "work", "work-number", "work-title", "movement-number",
    "movement-title", "identification", "creator", "rights", "encoding", "software",
    "encoding-date", "encoder", "supports", "source", "relation", "miscellaneous",
    "miscellaneous-field", "part-list", "part-group", "group-number", "group-name",
    "group-name-display", "group-abbreviation", "group-symbol", "group-barline",
    "group-time", "score-part", "part-name", "part-name-display", "part-abbreviation",
    "part-abbreviation-display", "score-instrument", "instrument-name", "instrument-abbreviation",
    "instrument-sound", "solo", "ensemble", "virtual-instrument", "virtual-library",
    "virtual-name", "midi-device", "midi-instrument", "midi-channel", "midi-name",
    "midi-bank", "midi-program", "volume", "pan", "elevation", "part", "measure",
    "note", "grace", "chord", "cue", "pitch", "step", "alter", "octave", "unpitched",
    "display-step", "display-octave", "rest", "duration", "tie", "voice", "type",
    "dot", "accidental", "time-modification", "actual-notes", "normal-notes", "normal-type",
    "normal-dot", "stem", "notehead", "staff", "beam", "notations", "tied", "slur",
    "tuplet", "tuplet-actual", "tuplet-normal", "tuplet-number", "tuplet-type", "tuplet-dot",
    "articulations", "ornaments", "technical", "fermata", "arpeggiate", "non-arpeggiate",
    "accidental-mark", "glissando", "slide", "other-notation", "lyric", "syllabic",
    "text", "extend", "elision", "backup", "forward", "direction", "direction-type",
    "offset", "footnote", "level", "sound", "listening", "dynamics", "wedge", "words",
    "metronome", "beat-unit", "beat-unit-dot", "per-minute", "pedal", "rehearsal",
    "segno", "coda", "octave-shift", "harp-pedals", "pedal-step", "pedal-alter",
    "damp", "damp-all", "eyeglasses", "string-mute", "scordatura", "accord", "tuning-step",
    "tuning-alter", "tuning-octave", "image", "principal-voice", "accordion-registration",
    "accordion-high", "accordion-middle", "accordion-low", "staff-divide", "other-direction",
    "harmony", "root", "root-step", "root-alter", "numeral", "numeral-root", "numeral-alter",
    "numeral-key", "function", "kind", "inversion", "bass", "bass-step", "bass-alter",
    "degree", "degree-value", "degree-alter", "degree-type", "frame", "figured-bass",
    "figure", "prefix", "figure-number", "suffix", "attributes", "divisions", "key",
    "cancel", "fifths", "mode", "key-step", "key-alter", "key-accidental", "time",
    "beats", "beat-type", "senza-misura", "staves", "part-symbol", "instruments",
    "clef", "sign", "line", "clef-octave-change", "staff-details", "staff-type",
    "staff-lines", "staff-tuning", "capo", "transpose", "diatonic", "chromatic",
    "octave-change", "double", "directive", "measure-style", "multiple-rest", "measure-repeat",
    "beat-repeat", "slash", "barline", "bar-style", "wavy-line", "ending", "repeat",
    "print", "play", "ipa", "mute", "semi-pitched", "listen", "grouping", "link",
    "bookmark", "other-dynamics", "credit", "credit-type", "credit-words", "defaults",
    "scaling", "millimeters", "tenths", "page-layout", "page-height", "page-width",
    "page-margins", "left-margin", "right-margin", "top-margin", "bottom-margin",
    "system-layout", "system-margins", "system-distance", "top-system-distance",
    "staff-layout", "staff-distance", "appearance", "line-width", "note-size", "distance",
    "glyph", "other-appearance", "music-font", "word-font", "lyric-font", "lyric-language",
    "display-text", "accidental-text", "metronome-note", "metronome-type", "metronome-dot",
    "metronome-beam", "metronome-tied", "metronome-tuplet", "tuplet-actual", "tuplet-normal",
    "notehead-text", "laughing", "humming", "assess", "other-listening", "sync",
    "other-play", "staff-size", "measure-numbering", "measure-distance", "system-dividers",
    "left-divider", "right-divider",
    // Dynamics marks, articulations, ornaments and
    // technical marks are handled through their parents.
     "pppp", "ppp", "pp", "p", "mp", "mf", "f", "ff", "fff", "ffff", "sf", "sfz",
    "sffz", "rf", "rfz", "fz", "fp", "sfp", "sfpp", "accent", "strong-accent", "staccato",
    "tenuto", "detached-legato", "spiccato", "scoop", "plop", "doit", "falloff",
    "breath-mark", "caesura", "stress", "unstress", "soft-accent", "bend", "trill-mark",
    "turn", "delayed-turn", "inverted-turn", "vertical-turn", "shake", "mordent",
    "inverted-mordent", "schleifer", "tremolo", "haydn", "other-ornament", "up-bow",
    "down-bow", "harmonic", "open-string", "thumb-position", "fingering", "pluck",
    "double-tongue", "triple-tongue", "stopped", "snap-pizzicato", "fret", "string",
    "hammer-on", "pull-off", "tap", "heel", "toe", "fingernails", "hole", "arrow",
    "handbell", "brass-bend", "flip", "smear", "open", "half-muted", "harmon-mute",
    "golpe", "other-technical", "other-articulation", "dashes",
  ]
  for item in known {
    if item == name {
      return true
    }
  }
  false
}

///|
fn layout_element(name : String) -> Bool {
  let layout = [
    "credit", "credit-type", "credit-words", "defaults", "scaling", "millimeters",
    "tenths", "page-layout", "page-height", "page-width", "page-margins", "left-margin",
    "right-margin", "top-margin", "bottom-margin", "system-layout", "system-margins",
    "system-distance", "top-system-distance", "staff-layout", "staff-distance", "appearance",
    "line-width", "note-size", "distance", "glyph", "other-appearance", "music-font",
    "word-font", "lyric-font", "lyric-language", "display-text", "accidental-text",
    "part-name-display", "part-abbreviation-display", "group-name-display", "measure-numbering",
    "measure-distance", "system-dividers", "left-divider", "right-divider", "staff-size",
    "footnote", "level", "image",
  ]
  for item in layout {
    if item == name {
      return true
    }
  }
  false
}

///|
/// Walk the tree once and name what will not be kept:
/// layout elements, unknown elements and presentation
/// attributes. The report is the contract.
fn collect_dropped(
  node : Xml,
  dropped : Array[String],
  names : @hashmap.HashMap[String, Int32],
  attr_keys : @hashmap.HashMap[String, Bool],
) -> Unit {
  // Element and attribute names repeat across a score, so
  // classify each distinct name once; the known-element
  // list is long and a scan per element dominates import.
  let class = match names.get(node.name) {
    Some(class) => class
    None => {
      let class = if layout_element(node.name) {
        1
      } else if known_element(node.name) {
        0
      } else {
        2
      }
      names[node.name] = class
      class
    }
  }
  if class == 1 {
    add_unique(dropped, "layout/engraving: " + node.name)
  } else if class == 2 {
    add_unique(dropped, "unknown element: " + node.name)
  }
  for (key, _) in node.attrs {
    let presentation = match attr_keys.get(key) {
      Some(presentation) => presentation
      None => {
        let mut presentation = false
        for
          item in [
            "color", "font-family", "font-size", "font-style", "font-weight", "default-x",
            "default-y", "relative-x", "relative-y", "halign", "valign", "justify",
            "enclosure", "width", "text-x", "text-y", "bezier-offset", "bezier-x",
            "bezier-y", "bezier-offset2", "bezier-x2", "bezier-y2", "rotation", "letter-spacing",
            "line-height", "underline", "overline", "line-through", "dir", "xml:lang",
          ] {
          if item == key {
            presentation = true
          }
        }
        attr_keys[key] = presentation
        presentation
      }
    }
    if presentation {
      add_unique(dropped, "presentation attribute: " + key)
    }
  }
  for child in node.children {
    collect_dropped(child, dropped, names, attr_keys)
  }
}

///|
priv struct ImportState {
  notes : Array[@ir.Note]
  entities : Array[@ir.Entity]
  registries : Array[@ir.RegistryEntry]
  opaque_items : Array[@ir.Opaque]
  tempo_map : Array[@ir.TempoPoint]
  meter_map : Array[@ir.MeterPoint]
  automation : Array[@ir.AutomationPoint]
  dropped : Array[String]
  transformed : Array[String]
  seq : Array[Int32]
  note_ids : @hashmap.HashMap[String, Unit]
}

///|
fn next_id(state : ImportState, prefix : String) -> String {
  state.seq[0] = state.seq[0] + 1
  prefix + "\{state.seq[0]}"
}

///|
fn push_entity(
  state : ImportState,
  plane : @ir.Plane,
  kind : String,
  label : String,
  start : @ir.Rational,
  duration : @ir.Rational,
  attrs : Array[(String, String)],
) -> Unit {
  state.entities.push({
    id: next_id(state, kind + "-"),
    plane,
    kind,
    label,
    start,
    duration,
    attrs,
  })
}

///|
fn add_tempo(state : ImportState, at : @ir.Rational, bpm : Double) -> Unit {
  let mut seen = false
  for point in state.tempo_map {
    if point.at == at {
      seen = true
      if point.bpm != bpm {
        add_unique(
          state.transformed,
          "conflicting tempo at same beat: first kept",
        )
      }
    }
  }
  if !seen && bpm > 0.0 {
    state.tempo_map.push({ at, bpm, })
  }
}

///|
fn add_meter(
  state : ImportState,
  at : @ir.Rational,
  beats : Int32,
  unit : Int32,
) -> Unit {
  let mut seen = false
  for point in state.meter_map {
    if point.at == at {
      seen = true
    }
  }
  if !seen && beats > 0 && unit > 0 {
    state.meter_map.push({ at, beats, unit, })
  }
}

///|
fn volume_param(track : String, first_part : Bool) -> String {
  if first_part {
    "volume"
  } else {
    "volume/" + track
  }
}

///|
/// Import MusicXML. See the file header for how notation
/// maps onto notes and entities, and what is named as
/// dropped instead of silently lost.
pub fn import_musicxml(text : String) -> (@ir.Project, @ir.LossReport) {
  let state : ImportState = {
    notes: [],
    entities: [],
    registries: [],
    opaque_items: [],
    tempo_map: [],
    meter_map: [],
    automation: [],
    dropped: [],
    transformed: [],
    seq: [0],
    note_ids: @hashmap.HashMap([]),
  }
  let root = match parse_xml(text) {
    Some(node) => node
    None =>
      return (
        @ir.Project::empty("Imported MusicXML"),
        {
          format: "MusicXML",
          preserved: [],
          transformed: [],
          dropped: ["unreadable file"],
        },
      )
  }
  if root.name != "score-partwise" && root.name != "score-timewise" {
    return (
      @ir.Project::empty("Imported MusicXML"),
      {
        format: "MusicXML",
        preserved: [],
        transformed: [],
        dropped: ["unreadable file: root is " + root.name],
      },
    )
  }
  collect_dropped(
    root,
    state.dropped,
    @hashmap.HashMap([]),
    @hashmap.HashMap([]),
  )
  let mut title = "Imported MusicXML"
  match xml_child(root, "work") {
    Some(work) => {
      let work_title = xml_child_text(work, "work-title", "")
      if work_title != "" {
        title = work_title
      }
    }
    None => ()
  }
  let movement_title = xml_child_text(root, "movement-title", "")
  if movement_title != "" {
    title = movement_title
  }
  match xml_child(root, "identification") {
    Some(identification) =>
      for child in identification.children {
        if child.name == "creator" {
          let creator_type = xml_attr(child, "type")
          state.registries.push({
            id: if creator_type == "" {
              next_id(state, "creator-")
            } else {
              creator_type
            },
            kind: @ir.RegistryKind::Agent,
            name: xml_text(child),
            state: creator_type,
          })
        } else if child.name == "rights" {
          state.opaque_items.push({
            id: next_id(state, "rights-"),
            format: "musicxml-rights",
            payload: xml_text(child),
          })
        } else {
          add_unique(state.dropped, "identification: " + child.name)
        }
      }
    None => ()
  }
  // Part list: names, instruments, groups.
  let part_ids : Array[String] = []
  let part_names : Array[String] = []
  match xml_child(root, "part-list") {
    Some(part_list) => {
      let mut group_number = ""
      for child in part_list.children {
        if child.name == "part-group" {
          let group_type = xml_attr(child, "type")
          if group_type == "start" {
            group_number = xml_attr(child, "number")
            let attrs : Array[(String, String)] = []
            push_attr(attrs, "number", group_number)
            push_attr(
              attrs,
              "symbol",
              xml_child_text(child, "group-symbol", ""),
            )
            push_attr(
              attrs,
              "barline",
              xml_child_text(child, "group-barline", ""),
            )
            push_attr(
              attrs,
              "abbreviation",
              xml_child_text(child, "group-abbreviation", ""),
            )
            // The parts in the group are the ones that
            // follow until the matching stop; record the
            // first part index now and patch the last
            // when the stop is seen.
            push_attr(attrs, "first-index", "\{part_ids.length()}")
            push_attr(attrs, "last-index", "\{part_ids.length()}")
            push_entity(
              state,
              @ir.Plane::Presentation,
              "part-group",
              xml_child_text(child, "group-name", ""),
              @ir.Rational::from_int(0),
              @ir.Rational::from_int(0),
              attrs,
            )
          } else if group_type == "stop" {
            patch_group_end(
              state,
              xml_attr(child, "number"),
              part_ids.length() - 1,
            )
          }
        } else if child.name == "score-part" {
          let part_id = xml_attr(child, "id")
          let mut part_name = xml_child_text(child, "part-name", part_id)
          if part_name == "" {
            part_name = part_id
          }
          let mut renamed = false
          for existing in part_names {
            if existing == part_name {
              renamed = true
            }
          }
          if renamed {
            part_name = part_name + " (" + part_id + ")"
            add_unique(
              state.transformed,
              "duplicate part name made unique: " + part_name,
            )
          }
          part_ids.push(part_id)
          part_names.push(part_name)
          let attrs : Array[(String, String)] = []
          push_attr(attrs, "part-id", part_id)
          push_attr(
            attrs,
            "abbreviation",
            xml_child_text(child, "part-abbreviation", ""),
          )
          match xml_child(child, "score-instrument") {
            Some(instrument) => {
              push_attr(
                attrs,
                "instrument",
                xml_child_text(instrument, "instrument-name", ""),
              )
              push_attr(
                attrs,
                "instrument-sound",
                xml_child_text(instrument, "instrument-sound", ""),
              )
            }
            None => ()
          }
          match xml_child(child, "midi-instrument") {
            Some(midi) => {
              push_attr(
                attrs,
                "channel",
                xml_child_text(midi, "midi-channel", ""),
              )
              push_attr(
                attrs,
                "program",
                xml_child_text(midi, "midi-program", ""),
              )
              push_attr(attrs, "volume", xml_child_text(midi, "volume", ""))
              push_attr(attrs, "pan", xml_child_text(midi, "pan", ""))
            }
            None => ()
          }
          state.entities.push({
            id: "track-" + part_name,
            plane: @ir.Plane::Sound,
            kind: "track",
            label: part_name,
            start: @ir.Rational::from_int(0),
            duration: @ir.Rational::from_int(0),
            attrs,
          })
        }
      }
    }
    None => ()
  }
  // Measures grouped by part, in document order per part.
  let part_measures : Array[Array[Xml]] = []
  let measure_numbers : Array[Array[String]] = []
  for _ in part_ids {
    part_measures.push([])
    measure_numbers.push([])
  }
  let ensure_part = fn(part_id : String) -> Int32 {
    let mut index = -1
    for i in 0..<part_ids.length() {
      if part_ids[i] == part_id {
        index = i
      }
    }
    if index < 0 {
      part_ids.push(part_id)
      part_names.push(part_id)
      part_measures.push([])
      measure_numbers.push([])
      state.entities.push({
        id: "track-" + part_id,
        plane: @ir.Plane::Sound,
        kind: "track",
        label: part_id,
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("part-id", part_id)],
      })
      index = part_ids.length() - 1
    }
    index
  }
  if root.name == "score-partwise" {
    for part in root.children {
      if part.name == "part" {
        let index = ensure_part(xml_attr(part, "id"))
        for measure in part.children {
          if measure.name == "measure" {
            part_measures[index].push(measure)
            measure_numbers[index].push(xml_attr(measure, "number"))
          }
        }
      }
    }
  } else {
    add_unique(state.transformed, "score-timewise read as partwise")
    for measure in root.children {
      if measure.name == "measure" {
        for part in measure.children {
          if part.name == "part" {
            let index = ensure_part(xml_attr(part, "id"))
            part_measures[index].push(part)
            measure_numbers[index].push(xml_attr(measure, "number"))
          }
        }
      }
    }
  }
  for index in 0..<part_ids.length() {
    import_part(
      state,
      part_names[index],
      index == 0,
      part_measures[index],
      measure_numbers[index],
    )
  }
  state.tempo_map.sort_by(fn(a, b) { a.at.cmp(b.at) })
  state.meter_map.sort_by(fn(a, b) { a.at.cmp(b.at) })
  let mut project = @ir.Project::empty(title)
  project = {
    ..project,
    notes: state.notes,
    entities: state.entities,
    registries: state.registries,
    opaque_items: state.opaque_items,
    tempo_map: state.tempo_map,
    meter_map: state.meter_map,
    automation: state.automation,
  }
  if state.tempo_map.length() > 0 {
    project = { ..project, bpm: state.tempo_map[0].bpm, }
  }
  (
    project,
    {
      format: "MusicXML",
      preserved: [
        "parts and voices", "spelling and sounding pitch", "durations", "chords",
        "tuplets and grace notes", "ties and slurs", "articulations and ornaments",
        "dynamics and wedges", "lyrics", "harmony", "key/time/clef/transpose", "repeats and endings",
        "tempo and meter maps", "note ids",
      ],
      transformed: state.transformed,
      dropped: state.dropped,
    },
  )
}

///|
fn patch_group_end(state : ImportState, number : String, last : Int32) -> Unit {
  for i in 0..<state.entities.length() {
    let entity = state.entities[i]
    if entity.kind == "part-group" && entity.attr("number") == number {
      let attrs : Array[(String, String)] = []
      for (k, v) in entity.attrs {
        attrs.push((k, if k == "last-index" { "\{last}" } else { v }))
      }
      state.entities[i] = { ..entity, attrs, }
    }
  }
}

///|
priv struct PartCursor {
  pos : Array[@ir.Rational]
  max_end : Array[@ir.Rational]
  divisions : Array[Int32]
  chromatic : Array[Int32]
  octave_change : Array[Int32]
  velocity : Array[Int32]
  last_start : Array[@ir.Rational]
  meter : Array[Int32]
}

///|
fn pc_advance(pc : PartCursor, duration : @ir.Rational) -> Unit {
  pc.pos[0] = pc.pos[0].add(duration)
  if pc.pos[0].cmp(pc.max_end[0]) > 0 {
    pc.max_end[0] = pc.pos[0]
  }
}

///|
fn patch_track_attr(
  state : ImportState,
  track : String,
  key : String,
  value : String,
) -> Unit {
  for i in 0..<state.entities.length() {
    let entity = state.entities[i]
    if entity.kind == "track" && entity.label == track {
      let attrs : Array[(String, String)] = []
      let mut replaced = false
      for (k, v) in entity.attrs {
        if k == key {
          attrs.push((k, value))
          replaced = true
        } else {
          attrs.push((k, v))
        }
      }
      if !replaced {
        attrs.push((key, value))
      }
      state.entities[i] = { ..entity, attrs, }
    }
  }
}

///|
fn import_part(
  state : ImportState,
  track : String,
  first_part : Bool,
  measures : Array[Xml],
  numbers : Array[String],
) -> Unit {
  let pc : PartCursor = {
    pos: [@ir.Rational::from_int(0)],
    max_end: [@ir.Rational::from_int(0)],
    divisions: [480],
    chromatic: [0],
    octave_change: [0],
    velocity: [96],
    last_start: [@ir.Rational::from_int(0)],
    meter: [4, 4],
  }
  for measure_index in 0..<measures.length() {
    let measure = measures[measure_index]
    let measure_start = pc.pos[0]
    pc.max_end[0] = measure_start
    for child in measure.children {
      match child.name {
        "note" => import_note(state, pc, track, child)
        "backup" => {
          let ticks = xml_child_int(child, "duration", 0)
          pc.pos[0] = pc.pos[0].sub(@ir.Rational::new(ticks, pc.divisions[0]))
        }
        "forward" => {
          let ticks = xml_child_int(child, "duration", 0)
          pc_advance(pc, @ir.Rational::new(ticks, pc.divisions[0]))
        }
        "attributes" => import_attributes(state, pc, track, child, pc.pos[0])
        "direction" => import_direction(state, pc, track, first_part, child)
        "harmony" => import_harmony(state, pc, track, child)
        "figured-bass" => {
          let figures : Array[String] = []
          for figure in child.children {
            if figure.name == "figure" {
              figures.push(
                xml_child_text(figure, "prefix", "") +
                xml_child_text(figure, "figure-number", "") +
                xml_child_text(figure, "suffix", ""),
              )
            }
          }
          let attrs : Array[(String, String)] = [("track", track)]
          push_attr(attrs, "parentheses", xml_attr(child, "parentheses"))
          push_entity(
            state,
            @ir.Plane::Annotation,
            "figured-bass",
            @ir.join(figures, ","),
            pc.pos[0],
            @ir.Rational::from_int(0),
            attrs,
          )
        }
        "barline" => import_barline(state, pc, track, child, measure_start)
        "print" => {
          let attrs : Array[(String, String)] = [("track", track)]
          push_attr(attrs, "new-page", xml_attr(child, "new-page"))
          push_attr(attrs, "new-system", xml_attr(child, "new-system"))
          push_attr(attrs, "blank-page", xml_attr(child, "blank-page"))
          if attrs.length() > 1 {
            push_entity(
              state,
              @ir.Plane::Presentation,
              "print",
              if xml_attr(child, "new-page") == "yes" {
                "page"
              } else {
                "system"
              },
              measure_start,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          if child.children.length() > 0 {
            add_unique(state.dropped, "print layout details")
          }
        }
        "sound" => {
          import_sound(state, pc, track, first_part, child, pc.pos[0])
          let extra = sound_attrs(child)
          if extra.length() > 0 {
            let attrs : Array[(String, String)] = [("track", track)]
            for (key, value) in extra {
              push_attr(attrs, key, value)
            }
            push_entity(
              state,
              @ir.Plane::Annotation,
              "words",
              "",
              pc.pos[0],
              @ir.Rational::from_int(0),
              attrs,
            )
          }
        }
        "listening" | "grouping" | "link" | "bookmark" =>
          add_unique(state.dropped, "element: " + child.name)
        _ => add_unique(state.dropped, "measure element: " + child.name)
      }
    }
    let mut measure_end = pc.max_end[0]
    // A measure lasts its nominal meter length unless it
    // is marked implicit (pickup, incomplete) or its
    // contents run longer (cadenza). Source files round
    // some durations to the divisions grid, so a measure
    // can sum to a tick less than its meter; taking the
    // sum would shift every later measure off the grid.
    let nominal_end = measure_start.add(
      @ir.Rational::new(pc.meter[0] * 4, pc.meter[1]),
    )
    if xml_attr(measure, "implicit") != "yes" &&
      measure_end.cmp(nominal_end) < 0 {
      measure_end = nominal_end
    }
    if measure_end.cmp(measure_start) <= 0 {
      measure_end = nominal_end
    }
    pc.pos[0] = measure_end
    let number = if numbers[measure_index] != "" {
      numbers[measure_index]
    } else {
      "\{measure_index + 1}"
    }
    let attrs : Array[(String, String)] = [("track", track), ("number", number)]
    push_attr(attrs, "implicit", xml_attr(measure, "implicit"))
    push_entity(
      state,
      @ir.Plane::Presentation,
      "measure",
      number,
      measure_start,
      measure_end.sub(measure_start),
      attrs,
    )
  }
}

///|
fn import_attributes(
  state : ImportState,
  pc : PartCursor,
  track : String,
  node : Xml,
  at : @ir.Rational,
) -> Unit {
  for child in node.children {
    match child.name {
      "divisions" => {
        let divisions = match @ir.parse_int(xml_text(child)) {
          Some(v) => v
          None => pc.divisions[0]
        }
        if divisions > 0 {
          pc.divisions[0] = divisions
        }
      }
      "key" => {
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "fifths", xml_child_text(child, "fifths", "0"))
        push_attr(attrs, "mode", xml_child_text(child, "mode", ""))
        push_attr(attrs, "cancel", xml_child_text(child, "cancel", ""))
        push_attr(attrs, "staff", xml_attr(child, "number"))
        let steps : Array[String] = []
        for step in child.children {
          if step.name == "key-step" {
            steps.push(xml_text(step))
          }
        }
        // Non-traditional key signatures keep their steps;
        // the alters are named as dropped rather than
        // guessed into a fifths value.
        if steps.length() > 0 {
          push_attr(attrs, "key-steps", @ir.join(steps, ","))
          add_unique(state.dropped, "non-traditional key signature alters")
        }
        push_entity(
          state,
          @ir.Plane::Presentation,
          "key-signature",
          xml_child_text(child, "fifths", "0"),
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
      }
      "time" => {
        let beats_list : Array[String] = []
        let unit_list : Array[String] = []
        for item in child.children {
          if item.name == "beats" {
            beats_list.push(xml_text(item))
          } else if item.name == "beat-type" {
            unit_list.push(xml_text(item))
          }
        }
        let beats_text = if beats_list.length() > 0 {
          beats_list[0]
        } else {
          "4"
        }
        let unit_text = if unit_list.length() > 0 { unit_list[0] } else { "4" }
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "beats", beats_text)
        push_attr(attrs, "beat-type", unit_text)
        push_attr(attrs, "symbol", xml_attr(child, "symbol"))
        push_attr(attrs, "staff", xml_attr(child, "number"))
        if beats_list.length() > 1 {
          let pairs : Array[String] = []
          for i in 0..<beats_list.length() {
            pairs.push(beats_list[i] + "/" + unit_list[i])
          }
          push_attr(attrs, "pairs", @ir.join(pairs, "+"))
        }
        if xml_has(child, "senza-misura") {
          push_attr(attrs, "senza-misura", "yes")
        }
        push_entity(
          state,
          @ir.Plane::Presentation,
          "time-signature",
          beats_text + "/" + unit_text,
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
        match (@ir.parse_int(beats_text), @ir.parse_int(unit_text)) {
          (Some(beats), Some(unit)) => {
            pc.meter[0] = beats
            pc.meter[1] = unit
            add_meter(state, at, beats, unit)
          }
          _ =>
            add_unique(
              state.transformed,
              "composite meter kept as notation, not meter map",
            )
        }
      }
      "staves" => patch_track_attr(state, track, "staves", xml_text(child))
      "part-symbol" => {
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "top-staff", xml_attr(child, "top-staff"))
        push_attr(attrs, "bottom-staff", xml_attr(child, "bottom-staff"))
        push_entity(
          state,
          @ir.Plane::Presentation,
          "part-symbol",
          xml_text(child),
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
      }
      "instruments" =>
        patch_track_attr(state, track, "instruments", xml_text(child))
      "clef" => {
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "sign", xml_child_text(child, "sign", "G"))
        push_attr(attrs, "line", xml_child_text(child, "line", ""))
        push_attr(
          attrs,
          "octave-change",
          xml_child_text(child, "clef-octave-change", ""),
        )
        push_attr(attrs, "staff", xml_attr(child, "number"))
        push_entity(
          state,
          @ir.Plane::Presentation,
          "clef",
          xml_child_text(child, "sign", "G"),
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
      }
      "staff-details" => {
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "staff", xml_attr(child, "number"))
        push_attr(attrs, "staff-type", xml_child_text(child, "staff-type", ""))
        push_attr(
          attrs,
          "staff-lines",
          xml_child_text(child, "staff-lines", ""),
        )
        push_attr(attrs, "capo", xml_child_text(child, "capo", ""))
        push_entity(
          state,
          @ir.Plane::Presentation,
          "staff-details",
          xml_child_text(child, "staff-type", ""),
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
        for tuning in child.children {
          if tuning.name == "staff-tuning" {
            let tuning_attrs : Array[(String, String)] = [("track", track)]
            push_attr(tuning_attrs, "staff", xml_attr(child, "number"))
            push_attr(tuning_attrs, "line", xml_attr(tuning, "line"))
            push_attr(
              tuning_attrs,
              "tuning-step",
              xml_child_text(tuning, "tuning-step", ""),
            )
            push_attr(
              tuning_attrs,
              "tuning-alter",
              xml_child_text(tuning, "tuning-alter", ""),
            )
            push_attr(
              tuning_attrs,
              "tuning-octave",
              xml_child_text(tuning, "tuning-octave", ""),
            )
            push_entity(
              state,
              @ir.Plane::Presentation,
              "staff-tuning",
              xml_child_text(tuning, "tuning-step", ""),
              at,
              @ir.Rational::from_int(0),
              tuning_attrs,
            )
          }
        }
      }
      "transpose" => {
        let chromatic = xml_child_int(child, "chromatic", 0)
        let octave_change = xml_child_int(child, "octave-change", 0)
        pc.chromatic[0] = chromatic
        pc.octave_change[0] = octave_change
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "diatonic", xml_child_text(child, "diatonic", ""))
        push_attr(attrs, "chromatic", "\{chromatic}")
        push_attr(
          attrs,
          "octave-change",
          xml_child_text(child, "octave-change", ""),
        )
        push_attr(attrs, "staff", xml_attr(child, "number"))
        if xml_has(child, "double") {
          push_attr(attrs, "double", "yes")
        }
        push_entity(
          state,
          @ir.Plane::Presentation,
          "transpose",
          "\{chromatic}",
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
      }
      "directive" => {
        let attrs : Array[(String, String)] = [
          ("track", track),
          ("directive", "yes"),
        ]
        push_entity(
          state,
          @ir.Plane::Annotation,
          "words",
          xml_text(child),
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
      }
      "measure-style" =>
        for style in child.children {
          let attrs : Array[(String, String)] = [("track", track)]
          push_attr(attrs, "type", xml_attr(style, "type"))
          push_attr(attrs, "slashes", xml_attr(style, "slashes"))
          push_attr(attrs, "use-dots", xml_attr(style, "use-dots"))
          push_attr(attrs, "use-stems", xml_attr(style, "use-stems"))
          push_attr(attrs, "value", xml_text(style))
          push_entity(
            state,
            @ir.Plane::Presentation,
            "measure-style",
            style.name,
            at,
            @ir.Rational::from_int(0),
            attrs,
          )
        }
      _ => add_unique(state.dropped, "attributes element: " + child.name)
    }
  }
}

///|
fn offset_beats(pc : PartCursor, node : Xml) -> @ir.Rational {
  let offset = xml_child_int(node, "offset", 0)
  pc.pos[0].add(@ir.Rational::new(offset, pc.divisions[0]))
}

///|
/// Sound attributes other than tempo/dynamics/pan
/// (fine, dacapo, dalsegno, tocoda, segno, coda,
/// forward-repeat, pizzicato, pedals, ...) are kept as
/// sound-* attributes on the direction entity, so
/// playback jumps survive a round trip.
fn sound_attrs(node : Xml) -> Array[(String, String)] {
  let attrs : Array[(String, String)] = []
  for (key, value) in node.attrs {
    match key {
      "tempo"
      | "dynamics"
      | "pan"
      | "default-x"
      | "default-y"
      | "relative-x"
      | "relative-y"
      | "font-family"
      | "font-size"
      | "font-weight"
      | "font-style"
      | "color"
      | "placement" => ()
      _ => attrs.push(("sound-" + key, value))
    }
  }
  attrs
}

///|
fn import_sound(
  state : ImportState,
  pc : PartCursor,
  track : String,
  first_part : Bool,
  node : Xml,
  at : @ir.Rational,
) -> Unit {
  let tempo = xml_attr(node, "tempo")
  if tempo != "" {
    match @ir.parse_double(tempo) {
      Some(bpm) => add_tempo(state, at, bpm)
      None => add_unique(state.dropped, "sound tempo not a number")
    }
  }
  let dynamics = xml_attr(node, "dynamics")
  if dynamics != "" {
    match @ir.parse_double(dynamics) {
      Some(percent) => {
        let velocity = (percent * 127.0 / 100.0 + 0.5).to_int()
        pc.velocity[0] = if velocity < 1 {
          1
        } else if velocity > 127 {
          127
        } else {
          velocity
        }
      }
      None => add_unique(state.dropped, "sound dynamics not a number")
    }
  }
  let pan = xml_attr(node, "pan")
  if pan != "" {
    match @ir.parse_double(pan) {
      Some(value) =>
        state.automation.push({
          at,
          param: if first_part {
            "pan"
          } else {
            "pan/" + track
          },
          value: value / 90.0,
          interp: "step",
        })
      None => add_unique(state.dropped, "sound pan not a number")
    }
  }
  if xml_has(node, "midi-instrument") || xml_has(node, "play") {
    add_unique(state.dropped, "sound midi-instrument/play details")
  }
}

///|
fn import_direction(
  state : ImportState,
  pc : PartCursor,
  track : String,
  first_part : Bool,
  node : Xml,
) -> Unit {
  let at = offset_beats(pc, node)
  let staff = xml_child_text(node, "staff", "")
  let voice = xml_child_text(node, "voice", "")
  let placement = xml_attr(node, "placement")
  let mut saw_metronome = false
  let entity_start = state.entities.length()
  let extra_sound : Array[(String, String)] = []
  for child in node.children {
    if child.name == "direction-type" {
      for item in child.children {
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "staff", staff)
        push_attr(attrs, "voice", voice)
        push_attr(attrs, "placement", placement)
        match item.name {
          "dynamics" => {
            // A dynamics element can hold several marks,
            // e.g. <p/><other-dynamics>[</other-dynamics>.
            // Keep the whole sequence in marks; level is
            // the first standard mark for automation.
            let mut mark = ""
            let mut other = ""
            let mut marks = ""
            for mark_node in item.children {
              let entry = if mark_node.name == "other-dynamics" {
                other = xml_text(mark_node)
                "other:" + other
              } else {
                if mark == "" {
                  mark = mark_node.name
                }
                mark_node.name
              }
              marks = if marks == "" { entry } else { marks + "," + entry }
            }
            if mark == "" {
              mark = other
            }
            push_attr(attrs, "level", mark)
            push_attr(attrs, "other", other)
            push_attr(attrs, "marks", marks)
            push_entity(
              state,
              @ir.Plane::Annotation,
              "dynamics",
              mark,
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
            let param = volume_param(track, first_part)
            let value = dynamics_value(mark)
            let mut duplicate = false
            for point in state.automation {
              if point.at == at && point.param == param && point.value == value {
                duplicate = true
              }
            }
            if !duplicate {
              state.automation.push({ at, param, value, interp: "step", })
            }
          }
          "wedge" => {
            push_attr(attrs, "number", xml_attr(item, "number"))
            push_attr(attrs, "spread", xml_attr(item, "spread"))
            push_entity(
              state,
              @ir.Plane::Annotation,
              "wedge",
              xml_attr(item, "type"),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "words" =>
            push_entity(
              state,
              @ir.Plane::Annotation,
              "words",
              xml_text(item),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          "metronome" => {
            saw_metronome = true
            let beat_unit = xml_child_text(item, "beat-unit", "quarter")
            let mut dots = 0
            for unit_child in item.children {
              if unit_child.name == "beat-unit-dot" {
                dots = dots + 1
              }
            }
            let per_minute = xml_child_text(item, "per-minute", "")
            push_attr(attrs, "beat-unit", beat_unit)
            push_attr(attrs, "per-minute", per_minute)
            push_attr(attrs, "dots", if dots > 0 { "\{dots}" } else { "" })
            push_attr(attrs, "parentheses", xml_attr(item, "parentheses"))
            let bpm = match @ir.parse_double(per_minute) {
              Some(rate) => {
                let unit_beats = type_beats(beat_unit).to_double()
                let dot_factor = if dots == 1 {
                  1.5
                } else if dots >= 2 {
                  1.75
                } else {
                  1.0
                }
                rate * unit_beats * dot_factor
              }
              None => 0.0
            }
            if bpm > 0.0 {
              add_tempo(state, at, bpm)
            }
            if xml_has(item, "metronome-note") {
              add_unique(state.dropped, "metronome note relation")
            }
            push_entity(
              state,
              @ir.Plane::Annotation,
              "tempo-mark",
              fmt_double(bpm),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "pedal" => {
            let pedal_type = xml_attr(item, "type")
            push_attr(
              attrs,
              "state",
              match pedal_type {
                "start" => "down"
                "stop" => "up"
                other => other
              },
            )
            push_attr(attrs, "line", xml_attr(item, "line"))
            push_attr(attrs, "sign", xml_attr(item, "sign"))
            push_entity(
              state,
              @ir.Plane::Performance,
              "pedal",
              "sustain",
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "rehearsal" => {
            push_attr(attrs, "rehearsal", "yes")
            push_entity(
              state,
              @ir.Plane::Structure,
              "section",
              xml_text(item),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "segno" | "coda" =>
            push_entity(
              state,
              @ir.Plane::Structure,
              item.name,
              if xml_text(item) == "" {
                item.name
              } else {
                xml_text(item)
              },
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          "octave-shift" => {
            push_attr(attrs, "number", xml_attr(item, "number"))
            push_attr(attrs, "size", xml_attr(item, "size"))
            push_entity(
              state,
              @ir.Plane::Presentation,
              "octave-shift",
              xml_attr(item, "type"),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "harp-pedals" => {
            let pedals : Array[String] = []
            for pedal in item.children {
              pedals.push(
                xml_child_text(pedal, "pedal-step", "") +
                xml_child_text(pedal, "pedal-alter", ""),
              )
            }
            push_entity(
              state,
              @ir.Plane::Performance,
              "harp-pedals",
              @ir.join(pedals, ","),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "scordatura" => {
            let strings : Array[String] = []
            for accord in item.children {
              strings.push(
                xml_child_text(accord, "tuning-step", "") +
                xml_child_text(accord, "tuning-octave", ""),
              )
            }
            push_entity(
              state,
              @ir.Plane::Performance,
              "scordatura",
              @ir.join(strings, ","),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "damp" | "damp-all" | "eyeglasses" | "string-mute" | "staff-divide" => {
            push_attr(attrs, "type", xml_attr(item, "type"))
            push_entity(
              state,
              @ir.Plane::Performance,
              "direction-mark",
              item.name,
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "principal-voice" => {
            push_attr(attrs, "symbol", xml_attr(item, "symbol"))
            push_entity(
              state,
              @ir.Plane::Performance,
              "principal-voice",
              xml_attr(item, "type"),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "accordion-registration" => {
            push_attr(attrs, "high", xml_child_text(item, "accordion-high", ""))
            push_attr(
              attrs,
              "middle",
              xml_child_text(item, "accordion-middle", ""),
            )
            push_attr(attrs, "low", xml_child_text(item, "accordion-low", ""))
            push_entity(
              state,
              @ir.Plane::Performance,
              "accordion-registration",
              "",
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "other-direction" =>
            push_entity(
              state,
              @ir.Plane::Annotation,
              "other-direction",
              xml_text(item),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          "dashes" => {
            push_attr(attrs, "number", xml_attr(item, "number"))
            push_entity(
              state,
              @ir.Plane::Annotation,
              "dashes",
              xml_attr(item, "type"),
              at,
              @ir.Rational::from_int(0),
              attrs,
            )
          }
          "image" => add_unique(state.dropped, "layout/engraving: image")
          _ => add_unique(state.dropped, "direction-type: " + item.name)
        }
      }
    } else if child.name == "sound" {
      import_sound(state, pc, track, first_part, child, at)
      for pair in sound_attrs(child) {
        extra_sound.push(pair)
      }
      if xml_attr(child, "tempo") != "" && !saw_metronome {
        let attrs : Array[(String, String)] = [("track", track)]
        push_attr(attrs, "beat-unit", "quarter")
        push_attr(attrs, "per-minute", xml_attr(child, "tempo"))
        push_entity(
          state,
          @ir.Plane::Annotation,
          "tempo-mark",
          xml_attr(child, "tempo"),
          at,
          @ir.Rational::from_int(0),
          attrs,
        )
      }
    } else if child.name == "listening" {
      add_unique(state.dropped, "element: listening")
    }
  }
  if extra_sound.length() > 0 {
    // Attach to the first entity this direction made, so
    // the jump is written once, on that direction.
    let mut attached = false
    for i in entity_start..<state.entities.length() {
      if !attached && state.entities[i].kind != "tempo-mark" {
        let entity = state.entities[i]
        let attrs = entity.attrs.copy()
        for (key, value) in extra_sound {
          push_attr(attrs, key, value)
        }
        state.entities[i] = { ..entity, attrs, }
        attached = true
      }
    }
    if !attached {
      let attrs : Array[(String, String)] = [("track", track)]
      for (key, value) in extra_sound {
        push_attr(attrs, key, value)
      }
      push_entity(
        state,
        @ir.Plane::Annotation,
        "words",
        "",
        at,
        @ir.Rational::from_int(0),
        attrs,
      )
    }
  }
}

///|
fn kind_suffix(kind : String) -> String {
  match kind {
    "major" => ""
    "minor" => "m"
    "augmented" => "aug"
    "diminished" => "dim"
    "dominant" => "7"
    "major-seventh" => "maj7"
    "minor-seventh" => "m7"
    "diminished-seventh" => "dim7"
    "augmented-seventh" => "aug7"
    "half-diminished" => "m7b5"
    "major-minor" => "mMaj7"
    "major-sixth" => "6"
    "minor-sixth" => "m6"
    "dominant-ninth" => "9"
    "major-ninth" => "maj9"
    "minor-ninth" => "m9"
    "dominant-11th" => "11"
    "major-11th" => "maj11"
    "minor-11th" => "m11"
    "dominant-13th" => "13"
    "major-13th" => "maj13"
    "minor-13th" => "m13"
    "suspended-second" => "sus2"
    "suspended-fourth" => "sus4"
    "Neapolitan" => "N"
    "Italian" => "It"
    "French" => "Fr"
    "German" => "Ger"
    "pedal" => "ped"
    "power" => "5"
    "Tristan" => "Tr"
    "other" => ""
    other => other
  }
}

///|
fn spelled_step(step : String, alter : Int32) -> String {
  let mut out = step
  if alter > 0 {
    for _ in 0..<alter {
      out = out + "#"
    }
  } else if alter < 0 {
    for _ in 0..<-alter {
      out = out + "b"
    }
  }
  out
}

///|
fn import_harmony(
  state : ImportState,
  pc : PartCursor,
  track : String,
  node : Xml,
) -> Unit {
  let at = offset_beats(pc, node)
  let attrs : Array[(String, String)] = [("track", track)]
  push_attr(attrs, "staff", xml_child_text(node, "staff", ""))
  let mut root_name = ""
  match xml_child(node, "root") {
    Some(root) => {
      let step = xml_child_text(root, "root-step", "C")
      let alter = xml_child_int(root, "root-alter", 0)
      root_name = spelled_step(step, alter)
      push_attr(attrs, "root", step)
      push_attr(attrs, "root-alter", if alter != 0 { "\{alter}" } else { "" })
    }
    None => ()
  }
  match xml_child(node, "numeral") {
    Some(numeral) => {
      root_name = xml_child_text(numeral, "numeral-root", "")
      push_attr(attrs, "numeral-root", root_name)
      push_attr(
        attrs,
        "numeral-alter",
        xml_child_text(numeral, "numeral-alter", ""),
      )
    }
    None => ()
  }
  push_attr(attrs, "function", xml_child_text(node, "function", ""))
  let mut kind = ""
  let mut kind_text = ""
  match xml_child(node, "kind") {
    Some(kind_node) => {
      kind = xml_text(kind_node)
      kind_text = xml_attr(kind_node, "text")
      push_attr(attrs, "harmony-kind", kind)
      push_attr(attrs, "kind-text", kind_text)
      push_attr(attrs, "kind-use-symbols", xml_attr(kind_node, "use-symbols"))
    }
    None => ()
  }
  push_attr(attrs, "inversion", xml_child_text(node, "inversion", ""))
  let mut bass_name = ""
  match xml_child(node, "bass") {
    Some(bass) => {
      let step = xml_child_text(bass, "bass-step", "C")
      let alter = xml_child_int(bass, "bass-alter", 0)
      bass_name = spelled_step(step, alter)
      push_attr(attrs, "bass", step)
      push_attr(attrs, "bass-alter", if alter != 0 { "\{alter}" } else { "" })
    }
    None => ()
  }
  let degrees : Array[String] = []
  for child in node.children {
    if child.name == "degree" {
      degrees.push(
        xml_child_text(child, "degree-value", "") +
        ":" +
        xml_child_text(child, "degree-alter", "0") +
        ":" +
        xml_child_text(child, "degree-type", ""),
      )
    }
  }
  push_attr(attrs, "degrees", @ir.join(degrees, ";"))
  if xml_has(node, "frame") {
    add_unique(state.dropped, "harmony frame diagram")
  }
  let suffix = if kind_text != "" { kind_text } else { kind_suffix(kind) }
  let mut label = root_name + suffix
  if bass_name != "" {
    label = label + "/" + bass_name
  }
  push_attr(attrs, "chord", label)
  push_entity(
    state,
    @ir.Plane::Structure,
    "chord",
    label,
    at,
    @ir.Rational::from_int(0),
    attrs,
  )
}

///|
fn import_barline(
  state : ImportState,
  pc : PartCursor,
  track : String,
  node : Xml,
  measure_start : @ir.Rational,
) -> Unit {
  let location = xml_attr(node, "location")
  let at = if location == "left" {
    measure_start
  } else if location == "middle" {
    pc.pos[0]
  } else {
    pc.max_end[0]
  }
  let attrs : Array[(String, String)] = [("track", track)]
  push_attr(attrs, "location", if location == "" { "right" } else { location })
  let style = xml_child_text(node, "bar-style", "")
  push_attr(attrs, "style", style)
  match xml_child(node, "ending") {
    Some(ending) => {
      push_attr(attrs, "ending-number", xml_attr(ending, "number"))
      push_attr(attrs, "ending-type", xml_attr(ending, "type"))
      push_attr(attrs, "ending-text", xml_text(ending))
    }
    None => ()
  }
  match xml_child(node, "repeat") {
    Some(repeat) => {
      push_attr(attrs, "repeat", xml_attr(repeat, "direction"))
      push_attr(attrs, "times", xml_attr(repeat, "times"))
      push_attr(attrs, "after-jump", xml_attr(repeat, "after-jump"))
    }
    None => ()
  }
  if xml_has(node, "fermata") {
    push_attr(attrs, "fermata", "yes")
  }
  if xml_has(node, "segno") {
    push_attr(attrs, "segno", "yes")
  }
  if xml_has(node, "coda") {
    push_attr(attrs, "coda", "yes")
  }
  if xml_has(node, "wavy-line") {
    push_attr(attrs, "wavy-line", "yes")
  }
  push_entity(
    state,
    @ir.Plane::Presentation,
    "barline",
    if style == "" {
      "regular"
    } else {
      style
    },
    at,
    @ir.Rational::from_int(0),
    attrs,
  )
}

///|
fn notation_list(node : Xml) -> String {
  let items : Array[String] = []
  for child in node.children {
    if child.name == "accidental-mark" {
      items.push("accidental-mark:" + xml_text(child))
    } else if child.name == "wavy-line" {
      items.push("wavy-line:" + xml_attr(child, "type"))
    } else if child.name == "tremolo" {
      items.push("tremolo:" + xml_attr(child, "type") + ":" + xml_text(child))
    } else if xml_text(child) != "" {
      items.push(child.name + ":" + xml_text(child))
    } else {
      items.push(child.name)
    }
  }
  @ir.join(items, ",")
}

///|
fn import_note(
  state : ImportState,
  pc : PartCursor,
  track : String,
  node : Xml,
) -> Unit {
  let grace_slash = match xml_child(node, "grace") {
    Some(grace) => xml_attr(grace, "slash")
    None => ""
  }
  let is_grace = xml_has(node, "grace")
  let is_chord = xml_has(node, "chord")
  let is_cue = xml_has(node, "cue")
  let note_type = xml_child_text(node, "type", "")
  let mut dots = 0
  for child in node.children {
    if child.name == "dot" {
      dots = dots + 1
    }
  }
  let ticks = xml_child_int(node, "duration", 0)
  let mut duration = @ir.Rational::new(ticks, pc.divisions[0])
  if is_grace && ticks == 0 {
    let base = type_beats(if note_type == "" { "eighth" } else { note_type })
    duration = if dots == 1 {
      base.add(@ir.Rational::new(base.num, base.den * 2))
    } else {
      base
    }
  }
  if duration.cmp(@ir.Rational::from_int(0)) <= 0 {
    duration = type_beats(if note_type == "" { "quarter" } else { note_type })
    add_unique(state.transformed, "note without duration given its type length")
  }
  let start = if is_chord { pc.last_start[0] } else { pc.pos[0] }
  if !is_chord {
    pc.last_start[0] = start
  }
  let voice = xml_child_text(node, "voice", "1")
  let staff = xml_child_text(node, "staff", "1")
  // Rests are notation entities, not notes.
  match xml_child(node, "rest") {
    Some(rest) => {
      let attrs : Array[(String, String)] = [("track", track)]
      push_attr(attrs, "voice", voice)
      push_attr(attrs, "staff", staff)
      push_attr(attrs, "type", note_type)
      push_attr(attrs, "dots", if dots > 0 { "\{dots}" } else { "" })
      push_attr(attrs, "measure-rest", xml_attr(rest, "measure"))
      push_attr(attrs, "display-step", xml_child_text(rest, "display-step", ""))
      push_attr(
        attrs,
        "display-octave",
        xml_child_text(rest, "display-octave", ""),
      )
      push_entity(
        state,
        @ir.Plane::Presentation,
        "rest",
        note_type,
        start,
        duration,
        attrs,
      )
      if !is_grace && !is_chord {
        pc_advance(pc, duration)
      }
      return
    }
    None => ()
  }
  let mut step = "C"
  let mut alter = 0.0
  let mut octave = 4
  let mut unpitched = false
  match xml_child(node, "pitch") {
    Some(pitch) => {
      step = xml_child_text(pitch, "step", "C")
      alter = match @ir.parse_double(xml_child_text(pitch, "alter", "0")) {
        Some(v) => v
        None => 0.0
      }
      octave = xml_child_int(pitch, "octave", 4)
    }
    None =>
      match xml_child(node, "unpitched") {
        Some(display) => {
          unpitched = true
          step = xml_child_text(display, "display-step", "C")
          octave = xml_child_int(display, "display-octave", 4)
        }
        None => add_unique(state.dropped, "note without pitch or rest")
      }
  }
  // Spelled alter is the nearest integer, with cents in
  // (-50, 50]: alter -0.7 is Bb plus 30 cents, not B
  // minus 70.
  let shifted = alter - 0.5
  let alter_int = if shifted >= 0.0 {
    let truncated = shifted.to_int()
    if shifted == truncated.to_double() {
      truncated
    } else {
      truncated + 1
    }
  } else {
    -(-shifted).to_int()
  }
  let cents = (alter - alter_int.to_double()) * 100.0
  let spelled = spelled_step(step, alter_int) + "\{octave}"
  let midi = midi_of(step, alter_int, octave) +
    (if unpitched { 0 } else { pc.chromatic[0] + 12 * pc.octave_change[0] })
  // Notation attributes.
  let attrs : Array[(String, String)] = [("track", track)]
  push_attr(attrs, "voice", voice)
  push_attr(attrs, "staff", staff)
  let expected = type_of_duration(duration)
  let type_matches = match expected {
    Some((expected_type, expected_dots)) =>
      expected_type == note_type && expected_dots == dots
    None => false
  }
  if !type_matches && note_type != "" {
    push_attr(attrs, "type", note_type)
    push_attr(attrs, "dots", if dots > 0 { "\{dots}" } else { "" })
  }
  match xml_child(node, "type") {
    Some(type_node) =>
      push_attr(attrs, "type-size", xml_attr(type_node, "size"))
    None => ()
  }
  if xml_attr(node, "print-object") == "no" {
    push_attr(attrs, "print-object", "no")
  }
  push_attr(attrs, "attack", xml_attr(node, "attack"))
  push_attr(attrs, "release", xml_attr(node, "release"))
  if is_grace {
    push_attr(
      attrs,
      "grace",
      if grace_slash == "yes" {
        "slash"
      } else {
        "yes"
      },
    )
    if note_type != "" {
      push_attr(attrs, "type", note_type)
    }
  }
  if is_cue {
    push_attr(attrs, "cue", "yes")
  }
  if is_chord {
    push_attr(attrs, "chord", "yes")
  }
  if unpitched {
    push_attr(attrs, "unpitched", "yes")
  }
  match xml_child(node, "accidental") {
    Some(accidental) => {
      push_attr(attrs, "accidental", xml_text(accidental))
      push_attr(
        attrs,
        "accidental-cautionary",
        xml_attr(accidental, "cautionary"),
      )
      push_attr(
        attrs,
        "accidental-editorial",
        xml_attr(accidental, "editorial"),
      )
    }
    None => ()
  }
  match xml_child(node, "time-modification") {
    Some(modification) => {
      push_attr(
        attrs,
        "tuplet-actual",
        xml_child_text(modification, "actual-notes", ""),
      )
      push_attr(
        attrs,
        "tuplet-normal",
        xml_child_text(modification, "normal-notes", ""),
      )
      push_attr(
        attrs,
        "tuplet-normal-type",
        xml_child_text(modification, "normal-type", ""),
      )
      let mut normal_dots = 0
      for item in modification.children {
        if item.name == "normal-dot" {
          normal_dots = normal_dots + 1
        }
      }
      push_attr(
        attrs,
        "tuplet-normal-dots",
        if normal_dots > 0 {
          "\{normal_dots}"
        } else {
          ""
        },
      )
    }
    None => ()
  }
  push_attr(attrs, "stem", xml_child_text(node, "stem", ""))
  match xml_child(node, "notehead") {
    Some(notehead) => {
      push_attr(attrs, "notehead", xml_text(notehead))
      push_attr(attrs, "notehead-filled", xml_attr(notehead, "filled"))
      push_attr(
        attrs,
        "notehead-parentheses",
        xml_attr(notehead, "parentheses"),
      )
    }
    None => ()
  }
  let beams : Array[String] = []
  for child in node.children {
    if child.name == "beam" {
      let number = xml_attr(child, "number")
      beams.push(
        (if number == "" { "1" } else { number }) + ":" + xml_text(child),
      )
    }
  }
  push_attr(attrs, "beam", @ir.join(beams, ","))
  let ties : Array[String] = []
  for child in node.children {
    if child.name == "tie" {
      ties.push(xml_attr(child, "type"))
    }
  }
  push_attr(attrs, "tie", @ir.join(ties, ","))
  let mut articulation = ""
  match xml_child(node, "notations") {
    Some(notations) =>
      for item in notations.children {
        match item.name {
          "tied" => {
            let existing = attr_value(attrs, "tie")
            let tied_type = xml_attr(item, "type")
            if existing == "" {
              push_attr(attrs, "tie", tied_type)
            }
          }
          "slur" => {
            let slurs = attr_value(attrs, "slur")
            let entry = (if xml_attr(item, "number") == "" {
                "1"
              } else {
                xml_attr(item, "number")
              }) +
              ":" +
              xml_attr(item, "type")
            if slurs == "" {
              push_attr(attrs, "slur", entry)
            } else {
              replace_attr(attrs, "slur", slurs + "," + entry)
            }
          }
          "tuplet" => {
            push_attr(attrs, "tuplet", xml_attr(item, "type"))
            push_attr(attrs, "tuplet-number", xml_attr(item, "number"))
            push_attr(attrs, "tuplet-bracket", xml_attr(item, "bracket"))
            push_attr(
              attrs,
              "tuplet-show-number",
              xml_attr(item, "show-number"),
            )
            match xml_child(item, "tuplet-actual") {
              Some(actual) => {
                push_attr(
                  attrs,
                  "tuplet-actual-number",
                  xml_child_text(actual, "tuplet-number", ""),
                )
                push_attr(
                  attrs,
                  "tuplet-actual-type",
                  xml_child_text(actual, "tuplet-type", ""),
                )
              }
              None => ()
            }
            match xml_child(item, "tuplet-normal") {
              Some(normal) => {
                push_attr(
                  attrs,
                  "tuplet-normal-number",
                  xml_child_text(normal, "tuplet-number", ""),
                )
                push_attr(
                  attrs,
                  "tuplet-normal-type-name",
                  xml_child_text(normal, "tuplet-type", ""),
                )
              }
              None => ()
            }
          }
          "articulations" => {
            let list = notation_list(item)
            push_attr(attrs, "articulations", list)
            if item.children.length() > 0 {
              articulation = item.children[0].name
            }
          }
          "ornaments" => push_attr(attrs, "ornaments", notation_list(item))
          "technical" => push_attr(attrs, "technical", notation_list(item))
          "fermata" => {
            push_attr(
              attrs,
              "fermata",
              if xml_attr(item, "type") == "" {
                "normal"
              } else {
                xml_attr(item, "type")
              },
            )
            if articulation == "" {
              articulation = "fermata"
            }
          }
          "arpeggiate" => {
            push_attr(attrs, "arpeggiate", "yes")
            push_attr(attrs, "arpeggiate-number", xml_attr(item, "number"))
            push_attr(
              attrs,
              "arpeggiate-direction",
              xml_attr(item, "direction"),
            )
          }
          "non-arpeggiate" => {
            push_attr(attrs, "non-arpeggiate", xml_attr(item, "type"))
            push_attr(attrs, "non-arpeggiate-number", xml_attr(item, "number"))
          }
          "accidental-mark" =>
            push_attr(attrs, "accidental-mark", xml_text(item))
          "glissando" | "slide" => {
            push_attr(
              attrs,
              item.name,
              (if xml_attr(item, "number") == "" {
                "1"
              } else {
                xml_attr(item, "number")
              }) +
              ":" +
              xml_attr(item, "type"),
            )
            push_attr(attrs, item.name + "-text", xml_text(item))
          }
          "other-notation" => push_attr(attrs, "other-notation", xml_text(item))
          "dynamics" => {
            let mut mark = ""
            for mark_node in item.children {
              if mark == "" {
                mark = mark_node.name
              }
            }
            push_attr(attrs, "dynamics", mark)
          }
          _ => add_unique(state.dropped, "notations element: " + item.name)
        }
      }
    None => ()
  }
  if is_grace && articulation == "" {
    articulation = "grace"
  }
  // Lyrics: first verse in the note field, the rest and
  // the syllable joins in the notation entity.
  let mut lyric = ""
  let mut verse_index = 0
  for child in node.children {
    if child.name == "lyric" {
      verse_index = verse_index + 1
      let number = xml_attr(child, "number")
      let verse = if number == "" { "\{verse_index}" } else { number }
      let text = xml_child_text(child, "text", "")
      let syllabic = xml_child_text(child, "syllabic", "")
      let extend_value = match xml_child(child, "extend") {
        Some(extend_node) =>
          if xml_attr(extend_node, "type") == "" {
            "start"
          } else {
            xml_attr(extend_node, "type")
          }
        None => ""
      }
      let elision = xml_child_text(child, "elision", "")
      if verse == "1" && lyric == "" {
        lyric = text
        if syllabic != "" && syllabic != "single" {
          push_attr(attrs, "lyric-syllabic", syllabic)
        }
        push_attr(attrs, "lyric-extend", extend_value)
        push_attr(attrs, "lyric-elision", elision)
      } else {
        push_attr(attrs, "lyric" + verse, text)
        push_attr(attrs, "lyric" + verse + "-syllabic", syllabic)
        push_attr(attrs, "lyric" + verse + "-extend", extend_value)
      }
      if xml_has(child, "laughing") || xml_has(child, "humming") {
        add_unique(state.dropped, "lyric laughing/humming")
      }
    }
  }
  match xml_child(node, "play") {
    Some(play) => {
      push_attr(attrs, "play-ipa", xml_child_text(play, "ipa", ""))
      push_attr(attrs, "play-mute", xml_child_text(play, "mute", ""))
      push_attr(
        attrs,
        "play-semi-pitched",
        xml_child_text(play, "semi-pitched", ""),
      )
    }
    None => ()
  }
  if xml_has(node, "listen") {
    add_unique(state.dropped, "element: listen")
  }
  let mut velocity = pc.velocity[0]
  let note_dynamics = xml_attr(node, "dynamics")
  if note_dynamics != "" {
    match @ir.parse_double(note_dynamics) {
      Some(percent) => velocity = (percent * 127.0 / 100.0 + 0.5).to_int()
      None => add_unique(state.dropped, "note dynamics not a number")
    }
  }
  let mut note_id = xml_attr(node, "id")
  if note_id == "" {
    note_id = next_id(state, "x")
  }
  // Hash set, not a scan: checking every earlier id made
  // import quadratic in note count (stage 6 measurement).
  if state.note_ids.contains(note_id) {
    note_id = next_id(state, note_id + "-")
    add_unique(state.transformed, "duplicate note id made unique")
  }
  state.note_ids[note_id] = ()
  state.notes.push(
    @ir.Note::new(
      id=note_id,
      track~,
      start~,
      duration~,
      spelled~,
      midi~,
      cents~,
      velocity~,
      articulation~,
      lyric~,
    ),
  )
  // Keep the notation entity only when it says more than
  // voice 1 on staff 1 with the expected written type.
  let mut meaningful = voice != "1" || staff != "1"
  for (key, _) in attrs {
    if key != "track" && key != "voice" && key != "staff" {
      meaningful = true
    }
  }
  if meaningful {
    let notation_attrs : Array[(String, String)] = [("note", note_id)]
    for pair in attrs {
      notation_attrs.push(pair)
    }
    push_entity(
      state,
      @ir.Plane::Presentation,
      "note-notation",
      "",
      start,
      duration,
      notation_attrs,
    )
  }
  if is_chord {
    let end = start.add(duration)
    if end.cmp(pc.max_end[0]) > 0 {
      pc.max_end[0] = end
    }
  } else if !is_grace {
    pc_advance(pc, duration)
  }
}

///|
fn replace_attr(
  attrs : Array[(String, String)],
  key : String,
  value : String,
) -> Unit {
  for i in 0..<attrs.length() {
    if attrs[i].0 == key {
      attrs[i] = (key, value)
    }
  }
}

///|
priv struct Segment {
  note : @ir.Note
  start : @ir.Rational
  duration : @ir.Rational
  tie_start : Bool
  tie_stop : Bool
  first : Bool
}

///|
priv struct ExportEvent {
  at : @ir.Rational
  order : Int32
  xml : String
}

///|
priv struct MeasureSpan {
  start : @ir.Rational
  end : @ir.Rational
  number : String
  implicit : String
}

///|
priv struct ExportCtx {
  project : @ir.Project
  divisions : Int32
  notation : Array[(String, @ir.Entity)]
  flags : Array[String]
}

///|
fn notation_of(ctx : ExportCtx, note_id : String) -> @ir.Entity? {
  // Binary search over the sorted notation index, so a
  // large score does not degrade to a scan per note.
  let mut low = 0
  let mut high = ctx.notation.length() - 1
  while low <= high {
    let mid = (low + high) / 2
    if ctx.notation[mid].0 == note_id {
      return Some(ctx.notation[mid].1)
    } else if ctx.notation[mid].0 < note_id {
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  None
}

///|
fn notation_attr(ctx : ExportCtx, note_id : String, key : String) -> String {
  match notation_of(ctx, note_id) {
    Some(entity) => entity.attr(key)
    None => ""
  }
}

///|
fn ticks_of(ctx : ExportCtx, beat : @ir.Rational) -> Int32 {
  let scaled = beat.num * ctx.divisions
  let den = beat.den
  // Callers pass lengths, never negative beats.
  let rounded = (2 * scaled + den) / (2 * den)
  if scaled % den != 0 {
    add_unique(ctx.flags, "times rounded to the divisions grid")
  }
  rounded
}

///|
fn gcd_int(a : Int32, b : Int32) -> Int32 {
  let mut x = if a < 0 { -a } else { a }
  let mut y = if b < 0 { -b } else { b }
  while y != 0 {
    let t = x % y
    x = y
    y = t
  }
  x
}

///|
fn divisions_of(project : @ir.Project) -> Int32 {
  let mut divisions = 480
  let consider = fn(beat : @ir.Rational) {
    let den = beat.den
    let next = divisions / gcd_int(divisions, den) * den
    if next <= 20160 {
      divisions = next
    }
  }
  for note in project.notes {
    consider(note.start)
    consider(note.duration)
  }
  for entity in project.entities {
    consider(entity.start)
    consider(entity.duration)
  }
  divisions
}

///|
fn measure_spans(
  project : @ir.Project,
  tracks : Array[String],
) -> Array[MeasureSpan] {
  let spans : Array[MeasureSpan] = []
  // Prefer the measure entities of the first part that
  // has them; they are the score's own barlines.
  for track in tracks {
    if spans.length() == 0 {
      for entity in project.entities {
        if entity.kind == "measure" && entity.attr("track") == track {
          spans.push({
            start: entity.start,
            end: entity.start.add(entity.duration),
            number: entity.attr("number"),
            implicit: entity.attr("implicit"),
          })
        }
      }
    }
  }
  spans.sort_by(fn(a, b) { a.start.cmp(b.start) })
  let total_end = project.end_beat()
  if spans.length() > 0 {
    let mut cursor = spans[spans.length() - 1].end
    let mut number = spans.length() + 1
    while cursor.cmp(total_end) < 0 {
      let length = meter_length_at(project, cursor)
      spans.push({
        start: cursor,
        end: cursor.add(length),
        number: "\{number}",
        implicit: "",
      })
      cursor = cursor.add(length)
      number = number + 1
    }
    return spans
  }
  let mut cursor = @ir.Rational::from_int(0)
  let mut number = 1
  while cursor.cmp(total_end) < 0 || spans.length() == 0 {
    let length = meter_length_at(project, cursor)
    spans.push({
      start: cursor,
      end: cursor.add(length),
      number: "\{number}",
      implicit: "",
    })
    cursor = cursor.add(length)
    number = number + 1
  }
  spans
}

///|
fn meter_length_at(project : @ir.Project, at : @ir.Rational) -> @ir.Rational {
  let mut beats = 4
  let mut unit = 4
  for point in project.meter_map {
    if point.at.cmp(at) <= 0 {
      beats = point.beats
      unit = point.unit
    }
  }
  @ir.Rational::new(beats * 4, unit)
}

///|
fn export_tracks(project : @ir.Project) -> Array[String] {
  let tracks : Array[String] = []
  for entity in project.entities {
    if entity.kind == "track" {
      add_unique(tracks, entity.label)
    }
  }
  for note in project.notes {
    add_unique(tracks, note.track)
  }
  if tracks.length() == 0 {
    tracks.push("Main")
  }
  tracks
}

///|
fn handled_entity_kind(kind : String) -> Bool {
  let handled = [
    "track", "measure", "key-signature", "time-signature", "clef", "transpose", "staff-details",
    "staff-tuning", "measure-style", "part-symbol", "dynamics", "wedge", "words",
    "pedal", "section", "segno", "coda", "tempo-mark", "chord", "figured-bass", "barline",
    "print", "part-group", "note-notation", "rest", "octave-shift", "harp-pedals",
    "scordatura", "direction-mark", "principal-voice", "accordion-registration",
    "other-direction", "beam", "repeat", "dashes", "clef-key", "staff",
  ]
  for item in handled {
    if item == kind {
      return true
    }
  }
  false
}

///|
/// Export MusicXML 4.0 score-partwise. See the file
/// header for the entity schema this reads.
pub fn export_musicxml(project : @ir.Project) -> (String, @ir.LossReport) {
  let notation : Array[(String, @ir.Entity)] = []
  for entity in project.entities {
    if entity.kind == "note-notation" {
      notation.push((entity.attr("note"), entity))
    }
  }
  notation.sort_by(fn(a, b) {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else {
      0
    }
  })
  let ctx : ExportCtx = {
    project,
    divisions: divisions_of(project),
    notation,
    flags: [],
  }
  let tracks = export_tracks(project)
  let spans = measure_spans(project, tracks)
  let out = StringBuilder()
  out.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  out.write_string(
    "<!DOCTYPE score-partwise PUBLIC \"-//Recordare//DTD MusicXML 4.0 Partwise//EN\" \"http://www.musicxml.org/dtds/partwise.dtd\">\n",
  )
  out.write_string("<score-partwise version=\"4.0\">\n")
  out.write_string(
    "<work><work-title>" + xml_escape(project.title) + "</work-title></work>\n",
  )
  out.write_string("<identification>\n")
  for entry in project.registries {
    if entry.kind == @ir.RegistryKind::Agent {
      let creator_type = if entry.state != "" { entry.state } else { entry.id }
      out.write_string(
        "<creator type=\"" +
        xml_attr_escape(creator_type) +
        "\">" +
        xml_escape(entry.name) +
        "</creator>\n",
      )
    }
  }
  for item in project.opaque_items {
    if item.format == "musicxml-rights" {
      out.write_string("<rights>" + xml_escape(item.payload) + "</rights>\n")
    }
  }
  out.write_string(
    "<encoding><software>dawapp-playground</software></encoding>\n</identification>\n",
  )
  out.write_string("<part-list>\n")
  for i in 0..<tracks.length() {
    for entity in project.entities {
      if entity.kind == "part-group" && entity.attr("first-index") == "\{i}" {
        out.write_string(
          "<part-group type=\"start\" number=\"" +
          xml_attr_escape(
            if entity.attr("number") == "" {
              "1"
            } else {
              entity.attr("number")
            },
          ) +
          "\">",
        )
        if entity.label != "" {
          out.write_string(
            "<group-name>" + xml_escape(entity.label) + "</group-name>",
          )
        }
        if entity.attr("abbreviation") != "" {
          out.write_string(
            "<group-abbreviation>" +
            xml_escape(entity.attr("abbreviation")) +
            "</group-abbreviation>",
          )
        }
        if entity.attr("symbol") != "" {
          out.write_string(
            "<group-symbol>" +
            xml_escape(entity.attr("symbol")) +
            "</group-symbol>",
          )
        }
        if entity.attr("barline") != "" {
          out.write_string(
            "<group-barline>" +
            xml_escape(entity.attr("barline")) +
            "</group-barline>",
          )
        }
        out.write_string("</part-group>\n")
      }
    }
    let track_entity = track_entity(project, tracks[i])
    let instrument = match track_entity {
      Some(entity) => entity.attr("instrument")
      None => ""
    }
    out.write_string("<score-part id=\"P\{i + 1}\">")
    out.write_string("<part-name>" + xml_escape(tracks[i]) + "</part-name>")
    match track_entity {
      Some(entity) => {
        if entity.attr("abbreviation") != "" {
          out.write_string(
            "<part-abbreviation>" +
            xml_escape(entity.attr("abbreviation")) +
            "</part-abbreviation>",
          )
        }
        if instrument != "" {
          out.write_string(
            "<score-instrument id=\"P\{i + 1}-I1\"><instrument-name>" +
            xml_escape(instrument) +
            "</instrument-name>",
          )
        }
        if instrument != "" {
          if entity.attr("instrument-sound") != "" {
            out.write_string(
              "<instrument-sound>" +
              xml_escape(entity.attr("instrument-sound")) +
              "</instrument-sound>",
            )
          }
          out.write_string("</score-instrument>")
        }
        let has_midi = entity.attr("channel") != "" ||
          entity.attr("program") != "" ||
          entity.attr("volume") != "" ||
          entity.attr("pan") != ""
        if has_midi {
          out.write_string("<midi-instrument id=\"P\{i + 1}-I1\">")
        }
        if entity.attr("channel") != "" {
          out.write_string(
            "<midi-channel>" +
            xml_escape(entity.attr("channel")) +
            "</midi-channel>",
          )
        }
        if entity.attr("program") != "" {
          out.write_string(
            "<midi-program>" +
            xml_escape(entity.attr("program")) +
            "</midi-program>",
          )
        }
        if entity.attr("volume") != "" {
          out.write_string(
            "<volume>" + xml_escape(entity.attr("volume")) + "</volume>",
          )
        }
        if entity.attr("pan") != "" {
          let pan = match @ir.parse_double(entity.attr("pan")) {
            Some(value) =>
              if value >= -1.0 && value <= 1.0 {
                fmt_double(value * 90.0)
              } else {
                entity.attr("pan")
              }
            None => entity.attr("pan")
          }
          out.write_string("<pan>" + pan + "</pan>")
        }
        if has_midi {
          out.write_string("</midi-instrument>")
        }
      }
      None => ()
    }
    out.write_string("</score-part>\n")
    for entity in project.entities {
      if entity.kind == "part-group" && entity.attr("last-index") == "\{i}" {
        out.write_string(
          "<part-group type=\"stop\" number=\"" +
          xml_attr_escape(
            if entity.attr("number") == "" {
              "1"
            } else {
              entity.attr("number")
            },
          ) +
          "\"/>\n",
        )
      }
    }
  }
  out.write_string("</part-list>\n")
  for i in 0..<tracks.length() {
    export_part(ctx, out, tracks[i], i, spans)
  }
  out.write_string("</score-partwise>\n")
  let dropped : Array[String] = []
  for entity in project.entities {
    if !handled_entity_kind(entity.kind) {
      add_unique(dropped, "entity kind: " + entity.kind)
    }
  }
  if project.choices.length() > 0 {
    dropped.push("choices")
  }
  if project.links.length() > 0 {
    dropped.push("links")
  }
  let mut opaque_dropped = false
  for item in project.opaque_items {
    if item.format != "musicxml-rights" {
      opaque_dropped = true
    }
  }
  if opaque_dropped {
    dropped.push("opaque payloads")
  }
  let mut registry_dropped = false
  for entry in project.registries {
    if entry.kind != @ir.RegistryKind::Agent {
      registry_dropped = true
    }
  }
  if registry_dropped {
    dropped.push("registries other than agents")
  }
  for point in project.automation {
    if point.param != "volume" &&
      point.param != "pan" &&
      !starts_with_at(point.param, 0, "volume/") &&
      !starts_with_at(point.param, 0, "pan/") {
      add_unique(dropped, "automation: " + point.param)
    }
  }
  let transformed : Array[String] = ["velocity to note dynamics attribute"]
  for flag in ctx.flags {
    add_unique(transformed, flag)
  }
  (
    out.to_string(),
    {
      format: "MusicXML",
      preserved: [
        "parts and voices", "spelling and sounding pitch", "durations", "chords",
        "tuplets and grace notes", "ties and slurs", "articulations and ornaments",
        "dynamics and wedges", "lyrics", "harmony", "key/time/clef/transpose", "repeats and endings",
        "tempo and meter maps", "note ids",
      ],
      transformed,
      dropped,
    },
  )
}

///|
fn note_voice(ctx : ExportCtx, note : @ir.Note) -> String {
  let voice = notation_attr(ctx, note.id, "voice")
  if voice == "" {
    "1"
  } else {
    voice
  }
}

///|
fn note_staff(ctx : ExportCtx, note : @ir.Note) -> String {
  let staff = notation_attr(ctx, note.id, "staff")
  if staff == "" {
    "1"
  } else {
    staff
  }
}

///|
fn is_grace_note(ctx : ExportCtx, note : @ir.Note) -> Bool {
  notation_attr(ctx, note.id, "grace") != "" || note.articulation == "grace"
}

///|
fn bool_rank(value : Bool) -> Int32 {
  if value {
    1
  } else {
    0
  }
}

///|
/// Measure spans normally partition the timeline: each
/// ends where the next begins. Overlapping measure
/// entities keep the scan-based paths below, so their
/// output is unchanged; partitioned spans are searched
/// by bisection instead of scanned per measure.
fn spans_partitioned(spans : Array[MeasureSpan]) -> Bool {
  for i in 0..<spans.length() {
    if spans[i].end.cmp(spans[i].start) < 0 {
      return false
    }
    if i > 0 && spans[i].start.cmp(spans[i - 1].end) < 0 {
      return false
    }
  }
  true
}

///|
/// Call f for each span selected by at: mode 0 selects
/// spans containing at, mode 1 spans starting at at, and
/// mode 2 spans ending at at.
fn for_each_span(
  spans : Array[MeasureSpan],
  partitioned : Bool,
  at : @ir.Rational,
  mode : Int32,
  f : (Int32) -> Unit,
) -> Unit {
  if partitioned {
    if mode == 0 {
      let mut low = 0
      let mut high = spans.length()
      while low < high {
        let mid = (low + high) / 2
        if spans[mid].start.cmp(at) <= 0 {
          low = mid + 1
        } else {
          high = mid
        }
      }
      let index = low - 1
      if index >= 0 && at.cmp(spans[index].end) < 0 {
        f(index)
      }
    } else {
      let mut low = 0
      let mut high = spans.length()
      while low < high {
        let mid = (low + high) / 2
        let bound = if mode == 1 { spans[mid].start } else { spans[mid].end }
        if bound.cmp(at) < 0 {
          low = mid + 1
        } else {
          high = mid
        }
      }
      let mut index = low
      while index < spans.length() &&
            (if mode == 1 { spans[index].start } else { spans[index].end }) ==
            at {
        f(index)
        index = index + 1
      }
    }
  } else {
    for i in 0..<spans.length() {
      let span = spans[i]
      if (mode == 0 && at.cmp(span.start) >= 0 && at.cmp(span.end) < 0) ||
        (mode == 1 && at == span.start) ||
        (mode == 2 && at == span.end) {
        f(i)
      }
    }
  }
}

///|
fn segments_of(
  ctx : ExportCtx,
  track : String,
  spans : Array[MeasureSpan],
) -> Array[Segment] {
  let indexed : Array[(Int32, @ir.Note)] = []
  for i in 0..<ctx.project.notes.length() {
    let note = ctx.project.notes[i]
    if note.track == track {
      indexed.push((i, note))
    }
  }
  indexed.sort_by(fn(a, b) {
    let by_start = a.1.start.cmp(b.1.start)
    if by_start != 0 {
      by_start
    } else {
      let a_grace = if is_grace_note(ctx, a.1) { 0 } else { 1 }
      let b_grace = if is_grace_note(ctx, b.1) { 0 } else { 1 }
      let a_chord = bool_rank(notation_attr(ctx, a.1.id, "chord") == "yes")
      let b_chord = bool_rank(notation_attr(ctx, b.1.id, "chord") == "yes")
      if a_grace != b_grace {
        a_grace - b_grace
      } else if note_voice(ctx, a.1) != note_voice(ctx, b.1) {
        if note_voice(ctx, a.1) < note_voice(ctx, b.1) {
          -1
        } else {
          1
        }
      } else if a_chord != b_chord {
        a_chord - b_chord
      } else {
        a.0 - b.0
      }
    }
  })
  let notes : Array[@ir.Note] = []
  for (_, note) in indexed {
    notes.push(note)
  }
  let partitioned = spans_partitioned(spans)
  let segments : Array[Segment] = []
  for note in notes {
    if is_grace_note(ctx, note) {
      segments.push({
        note,
        start: note.start,
        duration: note.duration,
        tie_start: false,
        tie_stop: false,
        first: true,
      })
    } else {
      // Split at barlines, tied, as notation requires.
      let end = note.start.add(note.duration)
      let splits : Array[@ir.Rational] = []
      if partitioned {
        // The first span ending after the note starts,
        // then each barline before the note ends.
        let mut low = 0
        let mut high = spans.length()
        while low < high {
          let mid = (low + high) / 2
          if spans[mid].end.cmp(note.start) <= 0 {
            low = mid + 1
          } else {
            high = mid
          }
        }
        let mut index = low
        let mut cursor = note.start
        while index < spans.length() && spans[index].end.cmp(end) < 0 {
          if spans[index].end.cmp(cursor) > 0 {
            splits.push(spans[index].end)
            cursor = spans[index].end
          }
          index = index + 1
        }
      } else {
        let mut cursor = note.start
        for span in spans {
          if span.end.cmp(cursor) > 0 && span.end.cmp(end) < 0 {
            splits.push(span.end)
            cursor = span.end
          }
        }
      }
      let mut start = note.start
      let mut first = true
      let mut tie_stop = false
      for split in splits {
        segments.push({
          note,
          start,
          duration: split.sub(start),
          tie_start: true,
          tie_stop,
          first,
        })
        add_unique(ctx.flags, "notes crossing barlines split and tied")
        start = split
        first = false
        tie_stop = true
      }
      segments.push({
        note,
        start,
        duration: end.sub(start),
        tie_start: false,
        tie_stop,
        first,
      })
    }
  }
  segments
}

///|
fn staff_count(ctx : ExportCtx, track : String) -> Int32 {
  let mut count = 1
  match track_entity(ctx.project, track) {
    Some(entity) =>
      match @ir.parse_int(entity.attr("staves")) {
        Some(value) => count = value
        None => ()
      }
    None => ()
  }
  for entity in ctx.project.entities {
    if entity.attr("track") == track {
      match @ir.parse_int(entity.attr("staff")) {
        Some(value) => if value > count { count = value }
        None => ()
      }
    }
  }
  count
}

///|
fn entity_for_track(
  entity : @ir.Entity,
  track : String,
  first_part : Bool,
) -> Bool {
  entity.attr("track") == track || (entity.attr("track") == "" && first_part)
}

///|
fn export_part(
  ctx : ExportCtx,
  out : StringBuilder,
  track : String,
  index : Int32,
  spans : Array[MeasureSpan],
) -> Unit {
  let first_part = index == 0
  let staves = staff_count(ctx, track)
  let segments = segments_of(ctx, track, spans)
  let events = export_events(ctx, track, first_part, segments)
  let attributes = attribute_events(ctx, track, first_part)
  // Split segments, rests and events by measure once, so
  // a long score does not rescan them for every measure.
  // Bucket order matches the order the scans below used
  // to visit them, so the output is unchanged.
  let partitioned = spans_partitioned(spans)
  let segment_buckets : Array[Array[Segment]] = []
  let rest_buckets : Array[Array[@ir.Entity]] = []
  let start_buckets : Array[Array[ExportEvent]] = []
  let left_buckets : Array[Array[ExportEvent]] = []
  let direction_buckets : Array[Array[ExportEvent]] = []
  let barline_inside_buckets : Array[Array[ExportEvent]] = []
  let barline_end_buckets : Array[Array[ExportEvent]] = []
  for _ in spans {
    segment_buckets.push([])
    rest_buckets.push([])
    start_buckets.push([])
    left_buckets.push([])
    direction_buckets.push([])
    barline_inside_buckets.push([])
    barline_end_buckets.push([])
  }
  for segment in segments {
    for_each_span(spans, partitioned, segment.start, 0, fn(i) {
      segment_buckets[i].push(segment)
    })
  }
  for entity in ctx.project.entities {
    if entity.kind == "rest" && entity.attr("track") == track {
      for_each_span(spans, partitioned, entity.start, 0, fn(i) {
        rest_buckets[i].push(entity)
      })
    }
  }
  for event in events {
    if event.order == 0 {
      for_each_span(spans, partitioned, event.at, 1, fn(i) {
        start_buckets[i].push(event)
      })
    } else if event.order == 2 {
      for_each_span(spans, partitioned, event.at, 1, fn(i) {
        left_buckets[i].push(event)
      })
    } else if event.order == 3 {
      // Directions at the very end (a wedge stop on the
      // final barline) belong to the last measure.
      let in_last = [false]
      for_each_span(spans, partitioned, event.at, 0, fn(i) {
        direction_buckets[i].push(event)
        if i == spans.length() - 1 {
          in_last[0] = true
        }
      })
      if !in_last[0] &&
        spans.length() > 0 &&
        event.at == spans[spans.length() - 1].end {
        direction_buckets[spans.length() - 1].push(event)
      }
    } else if event.order == 6 {
      for_each_span(spans, partitioned, event.at, 0, fn(i) {
        if event.at.cmp(spans[i].start) > 0 {
          barline_inside_buckets[i].push(event)
        }
      })
      for_each_span(spans, partitioned, event.at, 2, fn(i) {
        barline_end_buckets[i].push(event)
      })
    }
  }
  out.write_string("<part id=\"P\{index + 1}\">\n")
  let mut attributes_done = 0
  for span_index in 0..<spans.length() {
    let span = spans[span_index]
    out.write_string("<measure number=\"" + xml_attr_escape(span.number) + "\"")
    if span.implicit != "" {
      out.write_string(" implicit=\"" + xml_attr_escape(span.implicit) + "\"")
    }
    out.write_string(">\n")
    for event in start_buckets[span_index] {
      out.write_string(event.xml)
    }
    // Attributes at or before this measure start, plus
    // the defaults a score needs in its first measure.
    let initial : Array[String] = []
    if span_index == 0 {
      initial.push("<divisions>\{ctx.divisions}</divisions>")
    }
    while attributes_done < attributes.length() &&
          attributes[attributes_done].at.cmp(span.start) <= 0 {
      initial.push(attributes[attributes_done].xml)
      attributes_done = attributes_done + 1
    }
    if span_index == 0 {
      let mut has_key = false
      let mut has_time = false
      let mut has_clef = false
      for item in initial {
        if find_sub(item, "<key>", 0) >= 0 {
          has_key = true
        }
        if find_sub(item, "<time", 0) >= 0 {
          has_time = true
        }
        if find_sub(item, "<clef", 0) >= 0 {
          has_clef = true
        }
      }
      if !has_key {
        initial.push("<key><fifths>0</fifths></key>")
      }
      if !has_time {
        initial.push("<time><beats>4</beats><beat-type>4</beat-type></time>")
      }
      if staves > 1 {
        initial.push("<staves>\{staves}</staves>")
      }
      if !has_clef {
        initial.push("<clef><sign>G</sign><line>2</line></clef>")
        if staves > 1 {
          initial.push("<clef number=\"2\"><sign>F</sign><line>4</line></clef>")
        }
      }
    }
    // MusicXML fixes the order inside attributes:
    // divisions, key, time, staves, part-symbol,
    // instruments, clef, staff-details, transpose,
    // directive, measure-style.
    let ranked : Array[(Int32, Int32, String)] = []
    for i in 0..<initial.length() {
      let item = initial[i]
      let rank = if starts_with_at(item, 0, "<divisions>") {
        0
      } else if starts_with_at(item, 0, "<key") {
        1
      } else if starts_with_at(item, 0, "<time") {
        2
      } else if starts_with_at(item, 0, "<staves>") {
        3
      } else if starts_with_at(item, 0, "<part-symbol") {
        4
      } else if starts_with_at(item, 0, "<clef") {
        6
      } else if starts_with_at(item, 0, "<staff-details") {
        7
      } else if starts_with_at(item, 0, "<transpose") {
        8
      } else {
        9
      }
      ranked.push((rank, i, item))
    }
    ranked.sort_by(fn(a, b) { if a.0 != b.0 { a.0 - b.0 } else { a.1 - b.1 } })
    if initial.length() > 0 {
      out.write_string("<attributes>")
      for (_, _, item) in ranked {
        out.write_string(item)
      }
      out.write_string("</attributes>\n")
    }
    for event in left_buckets[span_index] {
      out.write_string(event.xml)
    }
    // Voices present in this measure.
    let voices : Array[String] = []
    for segment in segment_buckets[span_index] {
      add_unique(voices, note_voice(ctx, segment.note))
    }
    for entity in rest_buckets[span_index] {
      let voice = entity.attr("voice")
      add_unique(voices, if voice == "" { "1" } else { voice })
    }
    if voices.length() == 0 {
      voices.push("1")
    }
    voices.sort()
    for voice_index in 0..<voices.length() {
      let voice = voices[voice_index]
      if voice_index > 0 {
        out.write_string(
          "<backup><duration>\{ticks_of(ctx, span.end.sub(span.start))}</duration></backup>\n",
        )
      }
      export_voice(
        ctx,
        out,
        span,
        voice,
        voice_index == 0,
        segment_buckets[span_index],
        rest_buckets[span_index],
        direction_buckets[span_index],
        barline_inside_buckets[span_index],
        attributes,
        attributes_done,
      )
    }
    // Advance the attribute cursor past mid-measure
    // attributes emitted inside the first voice.
    while attributes_done < attributes.length() &&
          attributes[attributes_done].at.cmp(span.end) < 0 {
      attributes_done = attributes_done + 1
    }
    for event in barline_end_buckets[span_index] {
      out.write_string(event.xml)
    }
    out.write_string("</measure>\n")
  }
  out.write_string("</part>\n")
}

///|
priv struct StreamItem {
  at : @ir.Rational
  order : Int32
  end : @ir.Rational
  grace : Bool
  xml : String
}

///|
fn export_voice(
  ctx : ExportCtx,
  out : StringBuilder,
  span : MeasureSpan,
  voice : String,
  first_voice : Bool,
  segments : Array[Segment],
  rests : Array[@ir.Entity],
  direction_events : Array[ExportEvent],
  barline_events : Array[ExportEvent],
  attributes : Array[ExportEvent],
  attributes_done : Int32,
) -> Unit {
  let items : Array[StreamItem] = []
  // Note groups: chord tones share one item.
  let mut i = 0
  let measure_segments : Array[Segment] = []
  let mut voice_staff = "1"
  for segment in segments {
    if note_voice(ctx, segment.note) == voice {
      measure_segments.push(segment)
      voice_staff = note_staff(ctx, segment.note)
    }
  }
  while i < measure_segments.length() {
    let first = measure_segments[i]
    let group : Array[Segment] = [first]
    let mut j = i + 1
    while j < measure_segments.length() {
      let candidate = measure_segments[j]
      let same_chord = candidate.start == first.start &&
        note_staff(ctx, candidate.note) == note_staff(ctx, first.note) &&
        (
          notation_attr(ctx, candidate.note.id, "chord") == "yes" ||
          candidate.duration == first.duration
        ) &&
        !is_grace_note(ctx, candidate.note) &&
        !is_grace_note(ctx, first.note)
      if same_chord {
        group.push(candidate)
        j = j + 1
      } else {
        break
      }
    }
    let xml = StringBuilder()
    let mut end = first.start
    for k in 0..<group.length() {
      xml.write_string(segment_xml(ctx, group[k], k > 0))
      let segment_end = group[k].start.add(group[k].duration)
      if segment_end.cmp(end) > 0 {
        end = segment_end
      }
    }
    items.push({
      at: first.start,
      order: if is_grace_note(ctx, first.note) {
        4
      } else {
        5
      },
      end: if is_grace_note(ctx, first.note) {
        first.start
      } else {
        end
      },
      grace: is_grace_note(ctx, first.note),
      xml: xml.to_string(),
    })
    i = j
  }
  for entity in rests {
    let rest_voice = entity.attr("voice")
    if (if rest_voice == "" { "1" } else { rest_voice }) == voice {
      items.push({
        at: entity.start,
        order: 5,
        end: entity.start.add(entity.duration),
        grace: false,
        xml: rest_xml(ctx, entity, span),
      })
    }
  }
  if first_voice {
    for event in direction_events {
      items.push({
        at: event.at,
        order: 3,
        end: event.at,
        grace: false,
        xml: event.xml,
      })
    }
    let mut attribute_index = attributes_done
    while attribute_index < attributes.length() &&
          attributes[attribute_index].at.cmp(span.end) < 0 {
      if attributes[attribute_index].at.cmp(span.start) > 0 {
        items.push({
          at: attributes[attribute_index].at,
          order: 1,
          end: attributes[attribute_index].at,
          grace: false,
          xml: "<attributes>" +
          attributes[attribute_index].xml +
          "</attributes>\n",
        })
      }
      attribute_index = attribute_index + 1
    }
    for event in barline_events {
      items.push({
        at: event.at,
        order: 6,
        end: event.at,
        grace: false,
        xml: event.xml,
      })
    }
  }
  items.sort_by(fn(a, b) {
    let by_at = a.at.cmp(b.at)
    if by_at != 0 {
      by_at
    } else {
      a.order - b.order
    }
  })
  let mut cursor = span.start
  for item in items {
    if item.at.cmp(cursor) > 0 {
      if item.order == 5 || item.grace {
        out.write_string(
          gap_rests_xml(ctx, cursor, item.at, voice, voice_staff),
        )
        cursor = item.at
      } else {
        // Direction at a beat the voice has not reached:
        // forward to it and back, which readers honour.
        let forward = ticks_of(ctx, item.at.sub(cursor))
        out.write_string(
          "<forward><duration>\{forward}</duration><voice>\{voice}</voice></forward>\n",
        )
        out.write_string(item.xml)
        out.write_string("<backup><duration>\{forward}</duration></backup>\n")
        continue
      }
    } else if item.at.cmp(cursor) < 0 && item.order == 5 && !item.grace {
      let back = ticks_of(ctx, cursor.sub(item.at))
      out.write_string("<backup><duration>\{back}</duration></backup>\n")
      cursor = item.at
    }
    out.write_string(item.xml)
    if item.end.cmp(cursor) > 0 {
      cursor = item.end
    }
  }
  if cursor.cmp(span.end) < 0 {
    out.write_string(gap_rests_xml(ctx, cursor, span.end, voice, voice_staff))
  }
}

///|
fn gap_rests_xml(
  ctx : ExportCtx,
  from : @ir.Rational,
  to : @ir.Rational,
  voice : String,
  staff : String,
) -> String {
  let out = StringBuilder()
  let mut remaining = to.sub(from)
  let types = [
    "breve", "whole", "half", "quarter", "eighth", "16th", "32nd", "64th", "128th",
  ]
  while remaining.cmp(@ir.Rational::from_int(0)) > 0 {
    let mut chosen = "128th"
    let mut chosen_duration = type_beats("128th")
    for note_type in types {
      let base = type_beats(note_type)
      if base.cmp(remaining) <= 0 {
        chosen = note_type
        chosen_duration = base
        break
      }
    }
    if chosen_duration.cmp(remaining) > 0 {
      chosen_duration = remaining
    }
    out.write_string("<note><rest/>")
    out.write_string("<duration>\{ticks_of(ctx, chosen_duration)}</duration>")
    out.write_string("<voice>" + voice + "</voice>")
    out.write_string("<type>" + chosen + "</type>")
    if staff != "1" {
      out.write_string("<staff>" + staff + "</staff>")
    }
    out.write_string("</note>\n")
    remaining = remaining.sub(chosen_duration)
  }
  out.to_string()
}

///|
fn rest_xml(ctx : ExportCtx, entity : @ir.Entity, span : MeasureSpan) -> String {
  let out = StringBuilder()
  let measure_rest = entity.attr("measure-rest") == "yes" ||
    (
      entity.start == span.start &&
      entity.duration == span.end.sub(span.start) &&
      entity.attr("type") == ""
    )
  out.write_string("<note>")
  if measure_rest {
    out.write_string("<rest measure=\"yes\"/>")
  } else if entity.attr("display-step") == "" &&
    entity.attr("display-octave") == "" {
    out.write_string("<rest/>")
  } else {
    out.write_string("<rest>")
    if entity.attr("display-step") != "" {
      out.write_string(
        "<display-step>" +
        xml_escape(entity.attr("display-step")) +
        "</display-step>",
      )
    }
    if entity.attr("display-octave") != "" {
      out.write_string(
        "<display-octave>" +
        xml_escape(entity.attr("display-octave")) +
        "</display-octave>",
      )
    }
    out.write_string("</rest>")
  }
  out.write_string("<duration>\{ticks_of(ctx, entity.duration)}</duration>")
  let voice = entity.attr("voice")
  out.write_string(
    "<voice>" + (if voice == "" { "1" } else { voice }) + "</voice>",
  )
  if entity.attr("type") != "" {
    out.write_string("<type>" + xml_escape(entity.attr("type")) + "</type>")
  }
  match @ir.parse_int(entity.attr("dots")) {
    Some(dots) =>
      for _ in 0..<dots {
        out.write_string("<dot/>")
      }
    None => ()
  }
  let staff = entity.attr("staff")
  if staff != "" && staff != "1" {
    out.write_string("<staff>" + staff + "</staff>")
  }
  out.write_string("</note>\n")
  out.to_string()
}

///|
fn split_list(value : String) -> Array[String] {
  let items : Array[String] = []
  if value != "" {
    for item in value.split(",") {
      if item.length() > 0 {
        items.push(item.to_owned())
      }
    }
  }
  items
}

///|
fn segment_xml(ctx : ExportCtx, segment : Segment, chord : Bool) -> String {
  let note = segment.note
  let notation = notation_of(ctx, note.id)
  let attr = fn(key : String) {
    match notation {
      Some(entity) => entity.attr(key)
      None => ""
    }
  }
  let grace = is_grace_note(ctx, note)
  let out = StringBuilder()
  out.write_string("<note")
  if segment.first {
    out.write_string(" id=\"" + xml_attr_escape(note.id) + "\"")
  }
  if attr("print-object") == "no" {
    out.write_string(" print-object=\"no\"")
  }
  if attr("attack") != "" {
    out.write_string(" attack=\"" + xml_attr_escape(attr("attack")) + "\"")
  }
  if attr("release") != "" {
    out.write_string(" release=\"" + xml_attr_escape(attr("release")) + "\"")
  }
  if note.velocity != 96 {
    let percent = fmt_double(note.velocity.to_double() * 100.0 / 127.0)
    out.write_string(" dynamics=\"" + percent + "\"")
  }
  out.write_string(">")
  if grace && segment.first {
    if attr("grace") == "slash" {
      out.write_string("<grace slash=\"yes\"/>")
    } else {
      out.write_string("<grace/>")
    }
  }
  if chord {
    out.write_string("<chord/>")
  }
  if attr("cue") == "yes" {
    out.write_string("<cue/>")
  }
  let (step, alter_int, octave) = split_spelled(note.spelled)
  if attr("unpitched") == "yes" {
    out.write_string(
      "<unpitched><display-step>" +
      step +
      "</display-step>" +
      "<display-octave>\{octave}</display-octave></unpitched>",
    )
  } else {
    out.write_string("<pitch><step>" + step + "</step>")
    let alter = alter_int.to_double() + note.cents / 100.0
    if alter != 0.0 {
      out.write_string("<alter>" + fmt_double(alter) + "</alter>")
    }
    out.write_string("<octave>\{octave}</octave></pitch>")
  }
  if !grace {
    let ticks = ticks_of(ctx, segment.duration)
    out.write_string(
      "<duration>\{if ticks < 1 { 1 } else { ticks }}</duration>",
    )
  }
  // Ties: notation list plus barline-split ties.
  let tie_types : Array[String] = []
  if segment.first {
    for tie_type in split_list(attr("tie")) {
      add_unique(tie_types, tie_type)
    }
  }
  if segment.tie_stop {
    add_unique(tie_types, "stop")
  }
  if segment.tie_start {
    add_unique(tie_types, "start")
  }
  for tie_type in tie_types {
    out.write_string("<tie type=\"" + xml_attr_escape(tie_type) + "\"/>")
  }
  out.write_string("<voice>" + note_voice(ctx, note) + "</voice>")
  // Written type.
  let mut note_type = attr("type")
  let mut dots = match @ir.parse_int(attr("dots")) {
    Some(value) => value
    None => 0
  }
  if note_type == "" {
    let written_duration = if attr("tuplet-actual") != "" {
      match
        (
          @ir.parse_int(attr("tuplet-actual")),
          @ir.parse_int(attr("tuplet-normal")),
        ) {
        (Some(actual), Some(normal)) =>
          @ir.Rational::new(
            segment.duration.num * actual,
            segment.duration.den * normal,
          )
        _ => segment.duration
      }
    } else {
      segment.duration
    }
    match type_of_duration(written_duration) {
      Some((found_type, found_dots)) => {
        note_type = found_type
        dots = found_dots
      }
      None => {
        // Off the written grid: nearest type, exact
        // duration element, named in the report.
        let types = [
          "whole", "half", "quarter", "eighth", "16th", "32nd", "64th", "128th",
        ]
        note_type = "quarter"
        let mut best_diff = 100.0
        for candidate in types {
          let diff = type_beats(candidate).to_double() -
            written_duration.to_double()
          let magnitude = if diff < 0.0 { -diff } else { diff }
          if magnitude < best_diff {
            best_diff = magnitude
            note_type = candidate
          }
        }
        add_unique(
          ctx.flags,
          "durations off the written grid given nearest type",
        )
      }
    }
  }
  out.write_string("<type")
  if attr("type-size") != "" {
    out.write_string(" size=\"" + xml_attr_escape(attr("type-size")) + "\"")
  }
  out.write_string(">" + note_type + "</type>")
  for _ in 0..<dots {
    out.write_string("<dot/>")
  }
  if attr("accidental") != "" && segment.first {
    out.write_string("<accidental")
    if attr("accidental-cautionary") != "" {
      out.write_string(
        " cautionary=\"" + xml_attr_escape(attr("accidental-cautionary")) + "\"",
      )
    }
    if attr("accidental-editorial") != "" {
      out.write_string(
        " editorial=\"" + xml_attr_escape(attr("accidental-editorial")) + "\"",
      )
    }
    out.write_string(">" + xml_escape(attr("accidental")) + "</accidental>")
  }
  if attr("tuplet-actual") != "" && segment.first {
    out.write_string("<time-modification>")
    out.write_string(
      "<actual-notes>" + xml_escape(attr("tuplet-actual")) + "</actual-notes>",
    )
    out.write_string(
      "<normal-notes>" + xml_escape(attr("tuplet-normal")) + "</normal-notes>",
    )
    if attr("tuplet-normal-type") != "" {
      out.write_string(
        "<normal-type>" +
        xml_escape(attr("tuplet-normal-type")) +
        "</normal-type>",
      )
    }
    match @ir.parse_int(attr("tuplet-normal-dots")) {
      Some(normal_dots) =>
        for _ in 0..<normal_dots {
          out.write_string("<normal-dot/>")
        }
      None => ()
    }
    out.write_string("</time-modification>")
  }
  if attr("stem") != "" {
    out.write_string("<stem>" + xml_escape(attr("stem")) + "</stem>")
  }
  if attr("notehead") != "" {
    out.write_string("<notehead")
    if attr("notehead-filled") != "" {
      out.write_string(
        " filled=\"" + xml_attr_escape(attr("notehead-filled")) + "\"",
      )
    }
    if attr("notehead-parentheses") != "" {
      out.write_string(
        " parentheses=\"" + xml_attr_escape(attr("notehead-parentheses")) + "\"",
      )
    }
    out.write_string(">" + xml_escape(attr("notehead")) + "</notehead>")
  }
  let staff = note_staff(ctx, note)
  if staff != "1" {
    out.write_string("<staff>" + staff + "</staff>")
  }
  // Beams from the notation entity, or from a beam
  // entity listing note ids.
  let mut beam = attr("beam")
  if beam == "" {
    for entity in ctx.project.entities {
      if entity.kind == "beam" {
        let ids = split_list(entity.attr("notes"))
        for k in 0..<ids.length() {
          if ids[k] == note.id {
            beam = "1:" +
              (if ids.length() == 1 {
                "begin"
              } else if k == 0 {
                "begin"
              } else if k == ids.length() - 1 {
                "end"
              } else {
                "continue"
              })
          }
        }
      }
    }
  }
  if beam != "" && segment.first {
    for entry in split_list(beam) {
      let parts : Array[String] = []
      for part in entry.split(":") {
        parts.push(part.to_owned())
      }
      if parts.length() == 2 {
        out.write_string(
          "<beam number=\"" +
          xml_attr_escape(parts[0]) +
          "\">" +
          xml_escape(parts[1]) +
          "</beam>",
        )
      }
    }
  }
  // Notations.
  let notations = StringBuilder()
  for tie_type in tie_types {
    notations.write_string("<tied type=\"" + xml_attr_escape(tie_type) + "\"/>")
  }
  if segment.first {
    for entry in split_list(attr("slur")) {
      let parts : Array[String] = []
      for part in entry.split(":") {
        parts.push(part.to_owned())
      }
      if parts.length() == 2 {
        notations.write_string(
          "<slur type=\"" +
          xml_attr_escape(parts[1]) +
          "\" number=\"" +
          xml_attr_escape(parts[0]) +
          "\"/>",
        )
      }
    }
    if attr("tuplet") != "" {
      notations.write_string(
        "<tuplet type=\"" + xml_attr_escape(attr("tuplet")) + "\"",
      )
      if attr("tuplet-number") != "" {
        notations.write_string(
          " number=\"" + xml_attr_escape(attr("tuplet-number")) + "\"",
        )
      }
      if attr("tuplet-bracket") != "" {
        notations.write_string(
          " bracket=\"" + xml_attr_escape(attr("tuplet-bracket")) + "\"",
        )
      }
      if attr("tuplet-show-number") != "" {
        notations.write_string(
          " show-number=\"" + xml_attr_escape(attr("tuplet-show-number")) + "\"",
        )
      }
      notations.write_string(">")
      if attr("tuplet-actual-number") != "" {
        notations.write_string(
          "<tuplet-actual><tuplet-number>" +
          xml_escape(attr("tuplet-actual-number")) +
          "</tuplet-number>",
        )
        if attr("tuplet-actual-type") != "" {
          notations.write_string(
            "<tuplet-type>" +
            xml_escape(attr("tuplet-actual-type")) +
            "</tuplet-type>",
          )
        }
        notations.write_string("</tuplet-actual>")
      }
      if attr("tuplet-normal-number") != "" {
        notations.write_string(
          "<tuplet-normal><tuplet-number>" +
          xml_escape(attr("tuplet-normal-number")) +
          "</tuplet-number>",
        )
        if attr("tuplet-normal-type-name") != "" {
          notations.write_string(
            "<tuplet-type>" +
            xml_escape(attr("tuplet-normal-type-name")) +
            "</tuplet-type>",
          )
        }
        notations.write_string("</tuplet-normal>")
      }
      notations.write_string("</tuplet>")
    }
    let articulations = if attr("articulations") != "" {
      attr("articulations")
    } else if note.articulation != "" &&
      note.articulation != "grace" &&
      note.articulation != "fermata" {
      note.articulation
    } else {
      ""
    }
    if articulations != "" {
      // Whitespace inside these containers: MuseScore
      // 3.2.3 asserts on compact ornaments such as
      // <ornaments><inverted-mordent/></ornaments>.
      notations.write_string("<articulations>\n")
      for entry in split_list(articulations) {
        notations.write_string(list_entry_xml(entry))
      }
      notations.write_string("\n</articulations>")
    }
    if attr("ornaments") != "" {
      // Whitespace inside these containers: MuseScore
      // 3.2.3 asserts on compact ornaments such as
      // <ornaments><inverted-mordent/></ornaments>.
      notations.write_string("<ornaments>\n")
      for entry in split_list(attr("ornaments")) {
        notations.write_string(list_entry_xml(entry))
      }
      notations.write_string("\n</ornaments>")
    }
    if attr("technical") != "" {
      // Whitespace inside these containers: MuseScore
      // 3.2.3 asserts on compact ornaments such as
      // <ornaments><inverted-mordent/></ornaments>.
      notations.write_string("<technical>\n")
      for entry in split_list(attr("technical")) {
        notations.write_string(list_entry_xml(entry))
      }
      notations.write_string("\n</technical>")
    }
    if attr("fermata") != "" || note.articulation == "fermata" {
      let fermata_type = if attr("fermata") == "" || attr("fermata") == "normal" {
        ""
      } else {
        " type=\"" + xml_attr_escape(attr("fermata")) + "\""
      }
      notations.write_string("<fermata" + fermata_type + "/>")
    }
    if attr("arpeggiate") == "yes" {
      notations.write_string("<arpeggiate")
      if attr("arpeggiate-number") != "" {
        notations.write_string(
          " number=\"" + xml_attr_escape(attr("arpeggiate-number")) + "\"",
        )
      }
      if attr("arpeggiate-direction") != "" {
        notations.write_string(
          " direction=\"" + xml_attr_escape(attr("arpeggiate-direction")) + "\"",
        )
      }
      notations.write_string("/>")
    }
    if attr("non-arpeggiate") != "" {
      notations.write_string(
        "<non-arpeggiate type=\"" +
        xml_attr_escape(attr("non-arpeggiate")) +
        "\"",
      )
      if attr("non-arpeggiate-number") != "" {
        notations.write_string(
          " number=\"" + xml_attr_escape(attr("non-arpeggiate-number")) + "\"",
        )
      }
      notations.write_string("/>")
    }
    if attr("accidental-mark") != "" {
      notations.write_string(
        "<accidental-mark>" +
        xml_escape(attr("accidental-mark")) +
        "</accidental-mark>",
      )
    }
    for kind in ["glissando", "slide"] {
      if attr(kind) != "" {
        let parts : Array[String] = []
        for part in attr(kind).split(":") {
          parts.push(part.to_owned())
        }
        if parts.length() == 2 {
          notations.write_string(
            "<" +
            kind +
            " type=\"" +
            xml_attr_escape(parts[1]) +
            "\" number=\"" +
            xml_attr_escape(parts[0]) +
            "\">" +
            xml_escape(attr(kind + "-text")) +
            "</" +
            kind +
            ">",
          )
        }
      }
    }
    if attr("other-notation") != "" {
      notations.write_string(
        "<other-notation>" +
        xml_escape(attr("other-notation")) +
        "</other-notation>",
      )
    }
    if attr("dynamics") != "" {
      notations.write_string("<dynamics><" + attr("dynamics") + "/></dynamics>")
    }
  }
  let notations_text = notations.to_string()
  if notations_text != "" {
    out.write_string("<notations>" + notations_text + "</notations>")
  }
  if segment.first && note.lyric != "" {
    out.write_string("<lyric number=\"1\">")
    if attr("lyric-syllabic") != "" {
      out.write_string(
        "<syllabic>" + xml_escape(attr("lyric-syllabic")) + "</syllabic>",
      )
    }
    out.write_string("<text>" + xml_escape(note.lyric) + "</text>")
    if attr("lyric-elision") != "" {
      out.write_string(
        "<elision>" + xml_escape(attr("lyric-elision")) + "</elision>",
      )
    }
    if attr("lyric-extend") != "" {
      out.write_string(
        "<extend type=\"" + xml_attr_escape(attr("lyric-extend")) + "\"/>",
      )
    }
    out.write_string("</lyric>")
  }
  if segment.first {
    match notation {
      Some(entity) =>
        for (key, value) in entity.attrs {
          if starts_with_at(key, 0, "lyric") &&
            key.length() > 5 &&
            !starts_with_at(key, 0, "lyric-") &&
            find_sub(key, "-", 0) < 0 {
            let verse = key[5:].to_owned()
            out.write_string(
              "<lyric number=\"" + xml_attr_escape(verse) + "\">",
            )
            let syllabic = entity.attr(key + "-syllabic")
            if syllabic != "" {
              out.write_string(
                "<syllabic>" + xml_escape(syllabic) + "</syllabic>",
              )
            }
            out.write_string("<text>" + xml_escape(value) + "</text>")
            let extend_value = entity.attr(key + "-extend")
            if extend_value != "" {
              out.write_string(
                "<extend type=\"" + xml_attr_escape(extend_value) + "\"/>",
              )
            }
            out.write_string("</lyric>")
          }
        }
      None => ()
    }
  }
  if attr("play-ipa") != "" ||
    attr("play-mute") != "" ||
    attr("play-semi-pitched") != "" {
    out.write_string("<play>")
    if attr("play-ipa") != "" {
      out.write_string("<ipa>" + xml_escape(attr("play-ipa")) + "</ipa>")
    }
    if attr("play-mute") != "" {
      out.write_string("<mute>" + xml_escape(attr("play-mute")) + "</mute>")
    }
    if attr("play-semi-pitched") != "" {
      out.write_string(
        "<semi-pitched>" +
        xml_escape(attr("play-semi-pitched")) +
        "</semi-pitched>",
      )
    }
    out.write_string("</play>")
  }
  out.write_string("</note>\n")
  out.to_string()
}

///|
/// One entry of a comma list as an element: "name" is an
/// empty element, "name:value" carries text, and the
/// wavy-line/tremolo forms carry their type attribute.
fn list_entry_xml(entry : String) -> String {
  let parts : Array[String] = []
  for part in entry.split(":") {
    parts.push(part.to_owned())
  }
  if parts[0] == "wavy-line" && parts.length() >= 2 {
    "<wavy-line type=\"" + xml_attr_escape(parts[1]) + "\"/>"
  } else if parts[0] == "tremolo" && parts.length() >= 3 {
    "<tremolo type=\"" +
    xml_attr_escape(parts[1]) +
    "\">" +
    xml_escape(parts[2]) +
    "</tremolo>"
  } else if parts.length() >= 2 {
    let mut text = parts[1]
    for i in 2..<parts.length() {
      text = text + ":" + parts[i]
    }
    "<" + parts[0] + ">" + xml_escape(text) + "</" + parts[0] + ">"
  } else {
    "<" + parts[0] + "/>"
  }
}

///|
fn staff_number_attr(entity : @ir.Entity) -> String {
  let staff = entity.attr("staff")
  if staff == "" || staff == "1" {
    ""
  } else {
    " number=\"" + xml_attr_escape(staff) + "\""
  }
}

///|
fn attribute_events(
  ctx : ExportCtx,
  track : String,
  first_part : Bool,
) -> Array[ExportEvent] {
  let events : Array[ExportEvent] = []
  let mut has_time_entity = false
  for entity in ctx.project.entities {
    if entity.kind == "time-signature" &&
      entity_for_track(entity, track, first_part) {
      has_time_entity = true
    }
  }
  for entity in ctx.project.entities {
    if !entity_for_track(entity, track, first_part) {
      continue
    }
    match entity.kind {
      "key-signature" => {
        let xml = StringBuilder()
        xml.write_string("<key" + staff_number_attr(entity) + ">")
        if entity.attr("cancel") != "" {
          xml.write_string(
            "<cancel>" + xml_escape(entity.attr("cancel")) + "</cancel>",
          )
        }
        xml.write_string(
          "<fifths>" + xml_escape(entity.attr("fifths")) + "</fifths>",
        )
        if entity.attr("mode") != "" {
          xml.write_string(
            "<mode>" + xml_escape(entity.attr("mode")) + "</mode>",
          )
        }
        xml.write_string("</key>")
        events.push({ at: entity.start, order: 1, xml: xml.to_string(), })
      }
      "clef-key" => {
        events.push({
          at: entity.start,
          order: 1,
          xml: "<key><fifths>" +
          xml_escape(entity.attr("fifths")) +
          "</fifths></key>",
        })
        let line = match entity.attr("clef") {
          "F" => "4"
          "C" => "3"
          _ => "2"
        }
        events.push({
          at: entity.start,
          order: 1,
          xml: "<clef><sign>" +
          xml_escape(entity.attr("clef")) +
          "</sign><line>" +
          line +
          "</line></clef>",
        })
      }
      "staff" =>
        if entity.attr("clef") != "" {
          let line = match entity.attr("clef") {
            "F" => "4"
            "C" => "3"
            _ => "2"
          }
          events.push({
            at: entity.start,
            order: 1,
            xml: "<clef><sign>" +
            xml_escape(entity.attr("clef")) +
            "</sign><line>" +
            line +
            "</line></clef>",
          })
        }
      "time-signature" => {
        let xml = StringBuilder()
        xml.write_string("<time" + staff_number_attr(entity))
        if entity.attr("symbol") != "" {
          xml.write_string(
            " symbol=\"" + xml_attr_escape(entity.attr("symbol")) + "\"",
          )
        }
        xml.write_string(">")
        if entity.attr("pairs") != "" {
          for pair in entity.attr("pairs").split("+") {
            let parts : Array[String] = []
            for part in pair.split("/") {
              parts.push(part.to_owned())
            }
            if parts.length() == 2 {
              xml.write_string(
                "<beats>" +
                xml_escape(parts[0]) +
                "</beats><beat-type>" +
                xml_escape(parts[1]) +
                "</beat-type>",
              )
            }
          }
        } else if entity.attr("senza-misura") == "yes" {
          xml.write_string("<senza-misura/>")
        } else {
          xml.write_string(
            "<beats>" +
            xml_escape(entity.attr("beats")) +
            "</beats><beat-type>" +
            xml_escape(entity.attr("beat-type")) +
            "</beat-type>",
          )
        }
        xml.write_string("</time>")
        events.push({ at: entity.start, order: 1, xml: xml.to_string(), })
      }
      "clef" => {
        let xml = StringBuilder()
        xml.write_string("<clef" + staff_number_attr(entity) + ">")
        xml.write_string("<sign>" + xml_escape(entity.attr("sign")) + "</sign>")
        if entity.attr("line") != "" {
          xml.write_string(
            "<line>" + xml_escape(entity.attr("line")) + "</line>",
          )
        }
        if entity.attr("octave-change") != "" {
          xml.write_string(
            "<clef-octave-change>" +
            xml_escape(entity.attr("octave-change")) +
            "</clef-octave-change>",
          )
        }
        xml.write_string("</clef>")
        events.push({ at: entity.start, order: 1, xml: xml.to_string(), })
      }
      "transpose" => {
        let xml = StringBuilder()
        xml.write_string("<transpose" + staff_number_attr(entity) + ">")
        if entity.attr("diatonic") != "" {
          xml.write_string(
            "<diatonic>" + xml_escape(entity.attr("diatonic")) + "</diatonic>",
          )
        }
        xml.write_string(
          "<chromatic>" + xml_escape(entity.attr("chromatic")) + "</chromatic>",
        )
        if entity.attr("octave-change") != "" {
          xml.write_string(
            "<octave-change>" +
            xml_escape(entity.attr("octave-change")) +
            "</octave-change>",
          )
        }
        if entity.attr("double") == "yes" {
          xml.write_string("<double/>")
        }
        xml.write_string("</transpose>")
        events.push({ at: entity.start, order: 1, xml: xml.to_string(), })
      }
      "staff-details" => {
        let xml = StringBuilder()
        xml.write_string("<staff-details" + staff_number_attr(entity) + ">")
        if entity.attr("staff-type") != "" {
          xml.write_string(
            "<staff-type>" +
            xml_escape(entity.attr("staff-type")) +
            "</staff-type>",
          )
        }
        if entity.attr("staff-lines") != "" {
          xml.write_string(
            "<staff-lines>" +
            xml_escape(entity.attr("staff-lines")) +
            "</staff-lines>",
          )
        }
        for tuning in ctx.project.entities {
          if tuning.kind == "staff-tuning" &&
            tuning.attr("track") == track &&
            tuning.start == entity.start {
            xml.write_string(
              "<staff-tuning line=\"" +
              xml_attr_escape(tuning.attr("line")) +
              "\"><tuning-step>" +
              xml_escape(tuning.attr("tuning-step")) +
              "</tuning-step>",
            )
            if tuning.attr("tuning-alter") != "" {
              xml.write_string(
                "<tuning-alter>" +
                xml_escape(tuning.attr("tuning-alter")) +
                "</tuning-alter>",
              )
            }
            xml.write_string(
              "<tuning-octave>" +
              xml_escape(tuning.attr("tuning-octave")) +
              "</tuning-octave></staff-tuning>",
            )
          }
        }
        if entity.attr("capo") != "" {
          xml.write_string(
            "<capo>" + xml_escape(entity.attr("capo")) + "</capo>",
          )
        }
        xml.write_string("</staff-details>")
        events.push({ at: entity.start, order: 1, xml: xml.to_string(), })
      }
      "part-symbol" => {
        let xml = StringBuilder()
        xml.write_string("<part-symbol")
        if entity.attr("top-staff") != "" {
          xml.write_string(
            " top-staff=\"" + xml_attr_escape(entity.attr("top-staff")) + "\"",
          )
        }
        if entity.attr("bottom-staff") != "" {
          xml.write_string(
            " bottom-staff=\"" +
            xml_attr_escape(entity.attr("bottom-staff")) +
            "\"",
          )
        }
        xml.write_string(">" + xml_escape(entity.label) + "</part-symbol>")
        events.push({ at: entity.start, order: 1, xml: xml.to_string(), })
      }
      "measure-style" => {
        let xml = StringBuilder()
        xml.write_string("<measure-style><" + entity.label)
        if entity.attr("type") != "" {
          xml.write_string(
            " type=\"" + xml_attr_escape(entity.attr("type")) + "\"",
          )
        }
        if entity.attr("slashes") != "" {
          xml.write_string(
            " slashes=\"" + xml_attr_escape(entity.attr("slashes")) + "\"",
          )
        }
        if entity.attr("use-dots") != "" {
          xml.write_string(
            " use-dots=\"" + xml_attr_escape(entity.attr("use-dots")) + "\"",
          )
        }
        if entity.attr("use-stems") != "" {
          xml.write_string(
            " use-stems=\"" + xml_attr_escape(entity.attr("use-stems")) + "\"",
          )
        }
        xml.write_string(">" + xml_escape(entity.attr("value")))
        xml.write_string("</" + entity.label + "></measure-style>")
        events.push({ at: entity.start, order: 1, xml: xml.to_string(), })
      }
      _ => ()
    }
  }
  if !has_time_entity {
    for point in ctx.project.meter_map {
      events.push({
        at: point.at,
        order: 1,
        xml: "<time><beats>\{point.beats}</beats><beat-type>\{point.unit}</beat-type></time>",
      })
    }
  }
  events.sort_by(fn(a, b) { a.at.cmp(b.at) })
  events
}

///|
fn direction_xml(
  entity : @ir.Entity,
  inner : String,
  sound_attrs_text : String,
) -> String {
  let out = StringBuilder()
  out.write_string("<direction")
  if entity.attr("placement") != "" {
    out.write_string(
      " placement=\"" + xml_attr_escape(entity.attr("placement")) + "\"",
    )
  }
  out.write_string("><direction-type>" + inner + "</direction-type>")
  if entity.attr("voice") != "" {
    out.write_string("<voice>" + xml_escape(entity.attr("voice")) + "</voice>")
  }
  if entity.attr("staff") != "" {
    out.write_string("<staff>" + xml_escape(entity.attr("staff")) + "</staff>")
  }
  let sound_builder = StringBuilder()
  sound_builder.write_string(sound_attrs_text)
  for (key, value) in entity.attrs {
    if starts_with_at(key, 0, "sound-") {
      sound_builder.write_string(
        " " + key[6:].to_owned() + "=\"" + xml_attr_escape(value) + "\"",
      )
    }
  }
  let sound_text = sound_builder.to_string()
  if sound_text != "" {
    out.write_string("<sound" + sound_text + "/>")
  }
  out.write_string("</direction>\n")
  out.to_string()
}

///|
fn export_events(
  ctx : ExportCtx,
  track : String,
  first_part : Bool,
  segments : Array[Segment],
) -> Array[ExportEvent] {
  let events : Array[ExportEvent] = []
  let mut has_dynamics = false
  let mut has_tempo_mark = false
  for entity in ctx.project.entities {
    if entity_for_track(entity, track, first_part) {
      if entity.kind == "dynamics" || entity.kind == "wedge" {
        has_dynamics = true
      }
      if entity.kind == "tempo-mark" {
        has_tempo_mark = true
      }
    }
  }
  for entity in ctx.project.entities {
    if !entity_for_track(entity, track, first_part) {
      continue
    }
    match entity.kind {
      "print" => {
        let xml = StringBuilder()
        xml.write_string("<print")
        if entity.attr("new-page") != "" {
          xml.write_string(
            " new-page=\"" + xml_attr_escape(entity.attr("new-page")) + "\"",
          )
        }
        if entity.attr("new-system") != "" {
          xml.write_string(
            " new-system=\"" + xml_attr_escape(entity.attr("new-system")) + "\"",
          )
        }
        if entity.attr("blank-page") != "" {
          xml.write_string(
            " blank-page=\"" + xml_attr_escape(entity.attr("blank-page")) + "\"",
          )
        }
        xml.write_string("/>\n")
        events.push({ at: entity.start, order: 0, xml: xml.to_string(), })
      }
      "dynamics" => {
        let mark = if entity.attr("level") != "" {
          entity.attr("level")
        } else {
          entity.label
        }
        let inner = if entity.attr("marks") != "" {
          let builder = StringBuilder()
          builder.write_string("<dynamics>")
          for entry in split_list(entity.attr("marks")) {
            if starts_with_at(entry, 0, "other:") {
              builder.write_string(
                "<other-dynamics>" +
                xml_escape(entry[6:].to_owned()) +
                "</other-dynamics>",
              )
            } else {
              builder.write_string("<" + entry + "/>")
            }
          }
          builder.write_string("</dynamics>")
          builder.to_string()
        } else if entity.attr("other") != "" {
          "<dynamics><other-dynamics>" +
          xml_escape(entity.attr("other")) +
          "</other-dynamics></dynamics>"
        } else {
          "<dynamics><" + mark + "/></dynamics>"
        }
        // Sound dynamics from the notes at this beat, so
        // playback velocity survives in other software.
        let mut sound = ""
        for segment in segments {
          if segment.start == entity.start && segment.note.velocity != 96 {
            sound = " dynamics=\"" +
              fmt_double(segment.note.velocity.to_double() * 100.0 / 127.0) +
              "\""
          }
        }
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner, sound),
        })
      }
      "wedge" => {
        let inner = StringBuilder()
        inner.write_string(
          "<wedge type=\"" + xml_attr_escape(entity.label) + "\"",
        )
        if entity.attr("number") != "" {
          inner.write_string(
            " number=\"" + xml_attr_escape(entity.attr("number")) + "\"",
          )
        }
        if entity.attr("spread") != "" {
          inner.write_string(
            " spread=\"" + xml_attr_escape(entity.attr("spread")) + "\"",
          )
        }
        inner.write_string("/>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "words" =>
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(
            entity,
            "<words>" + xml_escape(entity.label) + "</words>",
            "",
          ),
        })
      "pedal" => {
        let pedal_type = match entity.attr("state") {
          "down" => "start"
          "up" => "stop"
          other => if other == "" { "start" } else { other }
        }
        let inner = StringBuilder()
        inner.write_string("<pedal type=\"" + pedal_type + "\"")
        if entity.attr("line") != "" {
          inner.write_string(
            " line=\"" + xml_attr_escape(entity.attr("line")) + "\"",
          )
        }
        if entity.attr("sign") != "" {
          inner.write_string(
            " sign=\"" + xml_attr_escape(entity.attr("sign")) + "\"",
          )
        }
        inner.write_string("/>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "section" =>
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(
            entity,
            "<rehearsal>" + xml_escape(entity.label) + "</rehearsal>",
            "",
          ),
        })
      "segno" | "coda" =>
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, "<" + entity.kind + "/>", ""),
        })
      "tempo-mark" =>
        if first_part {
          let beat_unit = if entity.attr("beat-unit") == "" {
            "quarter"
          } else {
            entity.attr("beat-unit")
          }
          let per_minute = if entity.attr("per-minute") == "" {
            entity.label
          } else {
            entity.attr("per-minute")
          }
          let inner = StringBuilder()
          inner.write_string("<metronome")
          if entity.attr("parentheses") != "" {
            inner.write_string(
              " parentheses=\"" +
              xml_attr_escape(entity.attr("parentheses")) +
              "\"",
            )
          }
          inner.write_string(
            "><beat-unit>" + xml_escape(beat_unit) + "</beat-unit>",
          )
          match @ir.parse_int(entity.attr("dots")) {
            Some(dots) =>
              for _ in 0..<dots {
                inner.write_string("<beat-unit-dot/>")
              }
            None => ()
          }
          inner.write_string(
            "<per-minute>" +
            xml_escape(per_minute) +
            "</per-minute></metronome>",
          )
          let bpm = match @ir.parse_double(entity.label) {
            Some(value) => value
            None => ctx.project.bpm
          }
          events.push({
            at: entity.start,
            order: 3,
            xml: direction_xml(
              entity,
              inner.to_string(),
              " tempo=\"" + fmt_double(bpm) + "\"",
            ),
          })
        }
      "octave-shift" => {
        let inner = StringBuilder()
        inner.write_string(
          "<octave-shift type=\"" + xml_attr_escape(entity.label) + "\"",
        )
        if entity.attr("number") != "" {
          inner.write_string(
            " number=\"" + xml_attr_escape(entity.attr("number")) + "\"",
          )
        }
        if entity.attr("size") != "" {
          inner.write_string(
            " size=\"" + xml_attr_escape(entity.attr("size")) + "\"",
          )
        }
        inner.write_string("/>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "harp-pedals" => {
        let inner = StringBuilder()
        inner.write_string("<harp-pedals>")
        for pedal in split_list(entity.label) {
          if pedal.length() >= 1 {
            let step = pedal[0:1].to_owned()
            let alter = pedal[1:].to_owned()
            inner.write_string(
              "<pedal-tuning><pedal-step>" +
              xml_escape(step) +
              "</pedal-step><pedal-alter>" +
              xml_escape(if alter == "" { "0" } else { alter }) +
              "</pedal-alter></pedal-tuning>",
            )
          }
        }
        inner.write_string("</harp-pedals>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "scordatura" => {
        let inner = StringBuilder()
        inner.write_string("<scordatura>")
        for tuning in split_list(entity.label) {
          if tuning.length() >= 2 {
            inner.write_string(
              "<accord><tuning-step>" +
              xml_escape(tuning[0:1].to_owned()) +
              "</tuning-step><tuning-octave>" +
              xml_escape(tuning[1:].to_owned()) +
              "</tuning-octave></accord>",
            )
          }
        }
        inner.write_string("</scordatura>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "direction-mark" => {
        let inner = StringBuilder()
        inner.write_string("<" + entity.label)
        if entity.attr("type") != "" {
          inner.write_string(
            " type=\"" + xml_attr_escape(entity.attr("type")) + "\"",
          )
        }
        inner.write_string("/>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "principal-voice" => {
        let inner = StringBuilder()
        inner.write_string(
          "<principal-voice type=\"" + xml_attr_escape(entity.label) + "\"",
        )
        if entity.attr("symbol") != "" {
          inner.write_string(
            " symbol=\"" + xml_attr_escape(entity.attr("symbol")) + "\"",
          )
        }
        inner.write_string("/>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "accordion-registration" => {
        let inner = StringBuilder()
        inner.write_string("<accordion-registration>")
        if entity.attr("high") != "" {
          inner.write_string(
            "<accordion-high>" +
            xml_escape(entity.attr("high")) +
            "</accordion-high>",
          )
        }
        if entity.attr("middle") != "" {
          inner.write_string(
            "<accordion-middle>" +
            xml_escape(entity.attr("middle")) +
            "</accordion-middle>",
          )
        }
        if entity.attr("low") != "" {
          inner.write_string(
            "<accordion-low>" +
            xml_escape(entity.attr("low")) +
            "</accordion-low>",
          )
        }
        inner.write_string("</accordion-registration>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "other-direction" =>
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(
            entity,
            "<other-direction>" +
            xml_escape(entity.label) +
            "</other-direction>",
            "",
          ),
        })
      "dashes" => {
        let inner = StringBuilder()
        inner.write_string(
          "<dashes type=\"" + xml_attr_escape(entity.label) + "\"",
        )
        if entity.attr("number") != "" {
          inner.write_string(
            " number=\"" + xml_attr_escape(entity.attr("number")) + "\"",
          )
        }
        inner.write_string("/>")
        events.push({
          at: entity.start,
          order: 3,
          xml: direction_xml(entity, inner.to_string(), ""),
        })
      }
      "chord" =>
        events.push({ at: entity.start, order: 3, xml: harmony_xml(entity), })
      "figured-bass" => {
        let xml = StringBuilder()
        xml.write_string("<figured-bass")
        if entity.attr("parentheses") != "" {
          xml.write_string(
            " parentheses=\"" +
            xml_attr_escape(entity.attr("parentheses")) +
            "\"",
          )
        }
        xml.write_string(">")
        for figure in split_list(entity.label) {
          xml.write_string("<figure>")
          let mut rest = figure
          if rest.length() > 0 &&
            (rest[0:1] == "#" || rest[0:1] == "b" || rest[0:1] == "n") {
            xml.write_string(
              "<prefix>" + xml_escape(rest[0:1].to_owned()) + "</prefix>",
            )
            rest = rest[1:].to_owned()
          }
          let mut number = ""
          while rest.length() > 0 && rest[0:1] >= "0" && rest[0:1] <= "9" {
            number = number + rest[0:1].to_owned()
            rest = rest[1:].to_owned()
          }
          if number != "" {
            xml.write_string("<figure-number>" + number + "</figure-number>")
          }
          if rest != "" {
            xml.write_string("<suffix>" + xml_escape(rest) + "</suffix>")
          }
          xml.write_string("</figure>")
        }
        xml.write_string("</figured-bass>\n")
        events.push({ at: entity.start, order: 3, xml: xml.to_string(), })
      }
      "barline" => {
        let location = entity.attr("location")
        events.push({
          at: entity.start,
          order: if location == "left" {
            2
          } else {
            6
          },
          xml: barline_xml(entity),
        })
      }
      "repeat" => {
        let at = if entity.duration.cmp(@ir.Rational::from_int(0)) > 0 {
          entity.start.add(entity.duration)
        } else {
          entity.start
        }
        let times = entity.attr("times")
        let xml = "<barline location=\"right\"><bar-style>light-heavy</bar-style>" +
          "<repeat direction=\"backward\"" +
          (if times == "" {
            ""
          } else {
            " times=\"" + xml_attr_escape(times) + "\""
          }) +
          "/></barline>\n"
        events.push({ at, order: 6, xml, })
        add_unique(
          ctx.flags,
          "repetition by reference written as repeat barline",
        )
      }
      _ => ()
    }
  }
  // Tempo from the tempo map when no tempo-mark entity
  // carries it.
  if first_part && !has_tempo_mark {
    let mut wrote_headline = false
    for point in ctx.project.tempo_map {
      if point.at == @ir.Rational::from_int(0) {
        wrote_headline = true
      }
      events.push(tempo_event(point.at, point.bpm))
    }
    if !wrote_headline {
      events.push(tempo_event(@ir.Rational::from_int(0), ctx.project.bpm))
    }
  }
  // Volume automation as dynamics and wedges when the
  // score has no dynamics entities of its own.
  if !has_dynamics {
    let param = volume_param(track, first_part)
    let points : Array[@ir.AutomationPoint] = []
    for point in ctx.project.automation {
      if point.param == param {
        points.push(point)
      }
    }
    points.sort_by(fn(a, b) { a.at.cmp(b.at) })
    for i in 0..<points.length() {
      let point = points[i]
      let mark = dynamics_mark_of_value(point.value)
      let entity : @ir.Entity = {
        id: "generated-dynamics",
        plane: @ir.Plane::Annotation,
        kind: "dynamics",
        label: mark,
        start: point.at,
        duration: @ir.Rational::from_int(0),
        attrs: [("track", track)],
      }
      events.push({
        at: point.at,
        order: 3,
        xml: direction_xml(
          entity,
          "<dynamics><" + mark + "/></dynamics>",
          " dynamics=\"" + fmt_double(point.value * 100.0) + "\"",
        ),
      })
      if point.interp == "linear" && i + 1 < points.length() {
        let next = points[i + 1]
        let wedge_type = if next.value > point.value {
          "crescendo"
        } else {
          "diminuendo"
        }
        let wedge_entity = { ..entity, kind: "wedge", label: wedge_type, }
        events.push({
          at: point.at,
          order: 3,
          xml: direction_xml(
            wedge_entity,
            "<wedge type=\"" + wedge_type + "\"/>",
            "",
          ),
        })
        events.push({
          at: next.at,
          order: 3,
          xml: direction_xml(wedge_entity, "<wedge type=\"stop\"/>", ""),
        })
      }
    }
    if points.length() > 0 {
      add_unique(ctx.flags, "volume automation written as dynamics/wedges")
    }
  }
  // Pan automation as sound pan directions.
  let pan_param = if first_part { "pan" } else { "pan/" + track }
  for point in ctx.project.automation {
    if point.param == pan_param {
      events.push({
        at: point.at,
        order: 3,
        xml: "<direction><direction-type><words></words></direction-type>" +
        "<sound pan=\"" +
        fmt_double(point.value * 90.0) +
        "\"/></direction>\n",
      })
    }
  }
  events
}

///|
fn tempo_event(at : @ir.Rational, bpm : Double) -> ExportEvent {
  {
    at,
    order: 3,
    xml: "<direction placement=\"above\"><direction-type><metronome>" +
    "<beat-unit>quarter</beat-unit><per-minute>" +
    fmt_double(bpm) +
    "</per-minute></metronome></direction-type>" +
    "<sound tempo=\"" +
    fmt_double(bpm) +
    "\"/></direction>\n",
  }
}

///|
fn harmony_xml(entity : @ir.Entity) -> String {
  let out = StringBuilder()
  out.write_string("<harmony>")
  let mut root = entity.attr("root")
  let mut kind = entity.attr("harmony-kind")
  let mut kind_text = entity.attr("kind-text")
  let mut bass = entity.attr("bass")
  if root == "" && entity.label.length() > 0 {
    // Parse a label like Gm7 or Bb7/D.
    let label = entity.label
    root = label[0:1].to_owned()
    let mut rest = label[1:].to_owned()
    let mut alter = 0
    while rest.length() > 0 && (rest[0:1] == "#" || rest[0:1] == "b") {
      alter = alter + (if rest[0:1] == "#" { 1 } else { -1 })
      rest = rest[1:].to_owned()
    }
    let slash = find_sub(rest, "/", 0)
    if slash >= 0 {
      bass = rest[slash + 1:slash + 2].to_owned()
      kind_text = rest[0:slash].to_owned()
    } else {
      kind_text = rest
    }
    if kind == "" {
      kind = "other"
    }
    out.write_string("<root><root-step>" + xml_escape(root) + "</root-step>")
    if alter != 0 {
      out.write_string("<root-alter>\{alter}</root-alter>")
    }
    out.write_string("</root>")
  } else {
    out.write_string("<root><root-step>" + xml_escape(root) + "</root-step>")
    if entity.attr("root-alter") != "" {
      out.write_string(
        "<root-alter>" + xml_escape(entity.attr("root-alter")) + "</root-alter>",
      )
    }
    out.write_string("</root>")
  }
  if entity.attr("function") != "" {
    out.write_string(
      "<function>" + xml_escape(entity.attr("function")) + "</function>",
    )
  }
  if entity.attr("numeral-root") != "" {
    out.write_string(
      "<numeral><numeral-root>" +
      xml_escape(entity.attr("numeral-root")) +
      "</numeral-root>",
    )
    if entity.attr("numeral-alter") != "" {
      out.write_string(
        "<numeral-alter>" +
        xml_escape(entity.attr("numeral-alter")) +
        "</numeral-alter>",
      )
    }
    out.write_string("</numeral>")
  }
  out.write_string("<kind")
  if kind_text != "" {
    out.write_string(" text=\"" + xml_attr_escape(kind_text) + "\"")
  }
  if entity.attr("kind-use-symbols") != "" {
    out.write_string(
      " use-symbols=\"" +
      xml_attr_escape(entity.attr("kind-use-symbols")) +
      "\"",
    )
  }
  out.write_string(
    ">" + xml_escape(if kind == "" { "major" } else { kind }) + "</kind>",
  )
  if entity.attr("inversion") != "" {
    out.write_string(
      "<inversion>" + xml_escape(entity.attr("inversion")) + "</inversion>",
    )
  }
  if bass != "" {
    out.write_string("<bass><bass-step>" + xml_escape(bass) + "</bass-step>")
    if entity.attr("bass-alter") != "" {
      out.write_string(
        "<bass-alter>" + xml_escape(entity.attr("bass-alter")) + "</bass-alter>",
      )
    }
    out.write_string("</bass>")
  }
  if entity.attr("degrees") != "" {
    for degree in entity.attr("degrees").split(";") {
      let parts : Array[String] = []
      for part in degree.split(":") {
        parts.push(part.to_owned())
      }
      if parts.length() == 3 {
        out.write_string(
          "<degree><degree-value>" +
          xml_escape(parts[0]) +
          "</degree-value><degree-alter>" +
          xml_escape(parts[1]) +
          "</degree-alter><degree-type>" +
          xml_escape(parts[2]) +
          "</degree-type></degree>",
        )
      }
    }
  }
  if entity.attr("staff") != "" {
    out.write_string("<staff>" + xml_escape(entity.attr("staff")) + "</staff>")
  }
  out.write_string("</harmony>\n")
  out.to_string()
}

///|
fn barline_xml(entity : @ir.Entity) -> String {
  let out = StringBuilder()
  let location = entity.attr("location")
  out.write_string(
    "<barline location=\"" +
    xml_attr_escape(if location == "" { "right" } else { location }) +
    "\">",
  )
  if entity.attr("style") != "" {
    out.write_string(
      "<bar-style>" + xml_escape(entity.attr("style")) + "</bar-style>",
    )
  }
  if entity.attr("fermata") == "yes" {
    out.write_string("<fermata/>")
  }
  if entity.attr("segno") == "yes" {
    out.write_string("<segno/>")
  }
  if entity.attr("coda") == "yes" {
    out.write_string("<coda/>")
  }
  if entity.attr("wavy-line") == "yes" {
    out.write_string("<wavy-line type=\"start\"/>")
  }
  if entity.attr("ending-type") != "" {
    out.write_string(
      "<ending number=\"" +
      xml_attr_escape(entity.attr("ending-number")) +
      "\" type=\"" +
      xml_attr_escape(entity.attr("ending-type")) +
      "\">" +
      xml_escape(entity.attr("ending-text")) +
      "</ending>",
    )
  }
  if entity.attr("repeat") != "" {
    out.write_string(
      "<repeat direction=\"" + xml_attr_escape(entity.attr("repeat")) + "\"",
    )
    if entity.attr("times") != "" {
      out.write_string(
        " times=\"" + xml_attr_escape(entity.attr("times")) + "\"",
      )
    }
    if entity.attr("after-jump") != "" {
      out.write_string(
        " after-jump=\"" + xml_attr_escape(entity.attr("after-jump")) + "\"",
      )
    }
    out.write_string("/>")
  }
  out.write_string("</barline>\n")
  out.to_string()
}
