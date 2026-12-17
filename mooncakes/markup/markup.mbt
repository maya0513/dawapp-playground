///|
/// A line-based markup notation for the eleven-plane model.
/// One statement per line, key=value attributes, `#` comments.
/// The notation is designed to be written by people and by
/// language models, diffed in version control, and parsed
/// with useful diagnostics instead of silent failure.
///
/// Example:
///   title Sakura
///   bpm 112
///   track Melody instrument=koto pan=0
///   track Bass instrument=bass pan=0
///   note D5 track=Melody at=0 dur=1 vel=96
///   note Bb4 track=Melody at=3 dur=2 art=legato lyric=sa
///   note D3 track=Bass at=0 dur=4
///
/// A track statement only declares a track; it does not
/// select one. A note names its track with track=, which
/// may be omitted only when exactly one track is declared
/// (or none, meaning Main). With several tracks declared,
/// a note without track= is a diagnostic, never a silent
/// assignment to the last declaration.
///   note D4 at=5 dur=1 midi=60   (written D4, sounding C4)
///   entity id=g1 plane=presentation kind=graphic-shape at=0 dur=4 label=arc
///   link g1 -> n1 kind=aligns
///   choice id=c1 options=a,b chosen=a
///   opaque id=o1 format=musicxml payload=<...>
///   tempo at=48 bpm=72
///   meter at=0 beats=4 unit=4
///   automation param=volume at=0 value=0.8 interp=linear
///   registry instrument koto name=Koto state=prepared

///|
pub(all) struct ParseResult {
  project : @ir.Project
  diagnostics : Array[String]
}

///|
fn split_ws(line : String) -> Array[String] {
  let out : Array[String] = []
  for part in line.split(" ") {
    if part.length() > 0 {
      out.push(part.to_owned())
    }
  }
  out
}

///|
fn attr_of(tokens : Array[String], key : String) -> String {
  let prefix = key + "="
  for token in tokens {
    if token.length() > prefix.length() && token[0:prefix.length()] == prefix {
      return token[prefix.length():].to_owned()
    }
  }
  ""
}

///|
fn rational_attr(
  tokens : Array[String],
  key : String,
  fallback : @ir.Rational,
) -> @ir.Rational {
  let v = attr_of(tokens, key)
  if v == "" {
    fallback
  } else {
    match @ir.rational_of_string(v) {
      Some(r) => r
      None => fallback
    }
  }
}

///|
/// Spelled pitch to MIDI number: letter, optional #/b repeats,
/// octave. "Bb4" -> 70, "F#4" -> 66, "C4" -> 60.
pub fn midi_of_spelled(spelled : String) -> Int32? {
  if spelled.length() < 2 {
    return None
  }
  let base = match spelled[0:0 + 1] {
    "C" => 0
    "D" => 2
    "E" => 4
    "F" => 5
    "G" => 7
    "A" => 9
    "B" => 11
    _ => -1
  }
  if base < 0 {
    return None
  }
  let mut i = 1
  let mut alter = 0
  while i < spelled.length() &&
        (spelled[i:i + 1] == "#" || spelled[i:i + 1] == "b") {
    alter = alter + (if spelled[i:i + 1] == "#" { 1 } else { -1 })
    i = i + 1
  }
  match @ir.parse_int(spelled[i:].to_owned()) {
    Some(octave) => Some((octave + 1) * 12 + base + alter)
    None => None
  }
}

///|
pub fn parse(text : String) -> ParseResult {
  let diagnostics : Array[String] = []
  let mut project = @ir.Project::empty("Untitled")
  let notes : Array[@ir.Note] = []
  let entities : Array[@ir.Entity] = []
  let links : Array[@ir.Link] = []
  let registries : Array[@ir.RegistryEntry] = []
  let choices : Array[@ir.Choice] = []
  let opaque_items : Array[@ir.Opaque] = []
  let tempo_map : Array[@ir.TempoPoint] = []
  let meter_map : Array[@ir.MeterPoint] = []
  let automation : Array[@ir.AutomationPoint] = []
  let declared_tracks : Array[String] = []
  let note_lines : Array[Int32] = []
  let mut note_seq = 0
  let mut line_no = 0
  for raw_line in text.split("\n") {
    line_no = line_no + 1
    let mut line = raw_line
    // strip comment: a leading # or " #" starts a comment, so
    // sharp signs in pitch names (F#4) survive.
    if line.length() > 0 && line[0:0 + 1] == "#" {
      line = ""
    } else {
      let hash_parts : Array[String] = []
      for p in line.split(" #") {
        hash_parts.push(p.to_owned())
      }
      if hash_parts.length() > 0 {
        line = hash_parts[0]
      }
    }
    let tokens = split_ws(line.to_owned())
    if tokens.length() == 0 {
      continue
    }
    match tokens[0] {
      "title" => {
        let mut title = ""
        for i in 1..<tokens.length() {
          if i > 1 {
            title = title + " "
          }
          title = title + tokens[i]
        }
        project = { ..project, title, }
      }
      "bpm" =>
        if tokens.length() >= 2 {
          match @ir.parse_double(tokens[1]) {
            Some(v) => project = { ..project, bpm: v, }
            None => diagnostics.push("line \{line_no}: bad bpm")
          }
        }
      "track" =>
        if tokens.length() >= 2 {
          let track_name = tokens[1]
          let mut already = false
          for declared in declared_tracks {
            if declared == track_name {
              already = true
            }
          }
          if !already {
            declared_tracks.push(track_name)
          }
          let attrs : Array[(String, String)] = []
          for i in 2..<tokens.length() {
            let kv : Array[String] = []
            for p in tokens[i].split("=") {
              kv.push(p.to_owned())
            }
            if kv.length() == 2 {
              attrs.push((kv[0], kv[1]))
            }
          }
          entities.push({
            id: "track-" + track_name,
            plane: @ir.Plane::Sound,
            kind: "track",
            label: track_name,
            start: @ir.Rational::from_int(0),
            duration: @ir.Rational::from_int(0),
            attrs,
          })
        }
      "note" =>
        if tokens.length() >= 2 {
          note_seq = note_seq + 1
          let spelled = tokens[1]
          let spelled_midi = match midi_of_spelled(spelled) {
            Some(m) => m
            None => {
              diagnostics.push("line \{line_no}: bad pitch \{spelled}")
              60
            }
          }
          // midi= carries the sounding pitch when it differs
          // from the spelling (transposing parts).
          let midi = match @ir.parse_int(attr_of(tokens, "midi")) {
            Some(m) => m
            None => spelled_midi
          }
          let cents = match @ir.parse_double(attr_of(tokens, "cents")) {
            Some(v) => v
            None => 0.0
          }
          let velocity = match @ir.parse_int(attr_of(tokens, "vel")) {
            Some(v) => v
            None => 96
          }
          let id_attr = attr_of(tokens, "id")
          note_lines.push(line_no)
          notes.push(
            @ir.Note::new(
              id=if id_attr == "" { "n\{note_seq}" } else { id_attr },
              track=attr_of(tokens, "track"),
              start=rational_attr(tokens, "at", @ir.Rational::from_int(0)),
              duration=rational_attr(tokens, "dur", @ir.Rational::from_int(1)),
              spelled~,
              midi~,
              cents~,
              velocity~,
              articulation=attr_of(tokens, "art"),
              lyric=attr_of(tokens, "lyric"),
            ),
          )
        }
      "entity" => {
        let plane_name = attr_of(tokens, "plane")
        let plane = match @ir.plane_of_name(plane_name) {
          Some(p) => p
          None => {
            diagnostics.push("line \{line_no}: unknown plane \{plane_name}")
            @ir.Plane::Annotation
          }
        }
        let attrs : Array[(String, String)] = []
        for i in 1..<tokens.length() {
          let kv : Array[String] = []
          for p in tokens[i].split("=") {
            kv.push(p.to_owned())
          }
          if kv.length() == 2 &&
            kv[0] != "id" &&
            kv[0] != "plane" &&
            kv[0] != "kind" &&
            kv[0] != "at" &&
            kv[0] != "dur" &&
            kv[0] != "label" {
            attrs.push((kv[0], kv[1]))
          }
        }
        entities.push({
          id: attr_or(attr_of(tokens, "id"), "e\{entities.length() + 1}"),
          plane,
          kind: attr_or(attr_of(tokens, "kind"), "entity"),
          label: attr_of(tokens, "label"),
          start: rational_attr(tokens, "at", @ir.Rational::from_int(0)),
          duration: rational_attr(tokens, "dur", @ir.Rational::from_int(0)),
          attrs,
        })
      }
      "link" =>
        if tokens.length() >= 4 && tokens[2] == "->" {
          links.push({
            from_id: tokens[1],
            to_id: tokens[3],
            kind: attr_or(attr_of(tokens, "kind"), "aligns"),
          })
        } else {
          diagnostics.push("line \{line_no}: malformed link")
        }
      "registry" =>
        if tokens.length() >= 3 {
          match @ir.registry_kind_of_name(tokens[1]) {
            Some(kind) =>
              registries.push({
                id: tokens[2],
                kind,
                name: attr_or(attr_of(tokens, "name"), tokens[2]),
                state: attr_of(tokens, "state"),
              })
            None =>
              diagnostics.push("line \{line_no}: unknown registry \{tokens[1]}")
          }
        }
      "choice" => {
        let options : Array[String] = []
        for p in attr_of(tokens, "options").split(",") {
          if p.length() > 0 {
            options.push(p.to_owned())
          }
        }
        choices.push({
          id: attr_or(attr_of(tokens, "id"), "c\{choices.length() + 1}"),
          options,
          chosen: attr_of(tokens, "chosen"),
        })
      }
      "opaque" =>
        opaque_items.push({
          id: attr_or(attr_of(tokens, "id"), "o\{opaque_items.length() + 1}"),
          format: attr_or(attr_of(tokens, "format"), "unknown"),
          payload: attr_of(tokens, "payload"),
        })
      "tempo" =>
        match @ir.parse_double(attr_of(tokens, "bpm")) {
          Some(v) =>
            tempo_map.push({
              at: rational_attr(tokens, "at", @ir.Rational::from_int(0)),
              bpm: v,
            })
          None => diagnostics.push("line \{line_no}: bad tempo")
        }
      "meter" => {
        let beats = match @ir.parse_int(attr_of(tokens, "beats")) {
          Some(v) => v
          None => 4
        }
        let unit = match @ir.parse_int(attr_of(tokens, "unit")) {
          Some(v) => v
          None => 4
        }
        meter_map.push({
          at: rational_attr(tokens, "at", @ir.Rational::from_int(0)),
          beats,
          unit,
        })
      }
      "automation" => {
        let value = match @ir.parse_double(attr_of(tokens, "value")) {
          Some(v) => v
          None => 0.0
        }
        automation.push({
          at: rational_attr(tokens, "at", @ir.Rational::from_int(0)),
          param: attr_or(attr_of(tokens, "param"), "volume"),
          value,
          interp: attr_or(attr_of(tokens, "interp"), "linear"),
        })
      }
      other => diagnostics.push("line \{line_no}: unknown statement \{other}")
    }
  }
  // Resolve note tracks now that every declaration is
  // known, so declaration order cannot change meaning.
  let resolved_notes : Array[@ir.Note] = []
  for i in 0..<notes.length() {
    let note = notes[i]
    if note.track != "" {
      let mut declared = false
      for track_name in declared_tracks {
        if track_name == note.track {
          declared = true
        }
      }
      if declared_tracks.length() > 0 && !declared {
        diagnostics.push(
          "line \{note_lines[i]}: note refers to undeclared track \{note.track}",
        )
      }
      resolved_notes.push(note)
    } else if declared_tracks.length() == 1 {
      resolved_notes.push({ ..note, track: declared_tracks[0], })
    } else if declared_tracks.length() == 0 {
      resolved_notes.push({ ..note, track: "Main", })
    } else {
      diagnostics.push(
        "line \{note_lines[i]}: note has no track= but \{declared_tracks.length()} tracks are declared",
      )
      resolved_notes.push(note)
    }
  }
  project = {
    ..project,
    notes: resolved_notes,
    entities,
    links,
    registries,
    choices,
    opaque_items,
    tempo_map,
    meter_map,
    automation,
  }
  for problem in project.lint() {
    diagnostics.push(problem)
  }
  { project, diagnostics, }
}

///|
fn attr_or(value : String, fallback : String) -> String {
  if value == "" {
    fallback
  } else {
    value
  }
}

///|
/// Serialize back to markup. Notes, entities, links,
/// registries, choices, opaque payloads, tempo/meter maps
/// and automation all survive the round trip.
pub fn to_markup(project : @ir.Project) -> String {
  let mut out = "title " + project.title + "\n"
  out = out + "bpm \{project.bpm}\n"
  for entry in project.registries {
    out = out +
      "registry \{entry.kind.name()} \{entry.id} name=\{entry.name}" +
      (if entry.state == "" { "" } else { " state=\{entry.state}" }) +
      "\n"
  }
  for point in project.meter_map {
    out = out +
      "meter at=\{point.at.to_string()} beats=\{point.beats} unit=\{point.unit}\n"
  }
  for point in project.tempo_map {
    out = out + "tempo at=\{point.at.to_string()} bpm=\{point.bpm}\n"
  }
  for entity in project.entities {
    if entity.kind == "track" {
      out = out + "track " + entity.label
      for (k, v) in entity.attrs {
        out = out + " \{k}=\{v}"
      }
      out = out + "\n"
    }
  }
  for note in project.notes {
    out = out +
      "note \{note.spelled} id=\{note.id} track=\{note.track} at=\{note.start.to_string()} dur=\{note.duration.to_string()} vel=\{note.velocity}"
    if midi_of_spelled(note.spelled) != Some(note.midi) {
      out = out + " midi=\{note.midi}"
    }
    if note.cents != 0.0 {
      out = out + " cents=\{note.cents}"
    }
    if note.articulation != "" {
      out = out + " art=\{note.articulation}"
    }
    if note.lyric != "" {
      out = out + " lyric=\{note.lyric}"
    }
    out = out + "\n"
  }
  for entity in project.entities {
    if entity.kind != "track" {
      out = out +
        "entity id=\{entity.id} plane=\{entity.plane.name()} kind=\{entity.kind} at=\{entity.start.to_string()} dur=\{entity.duration.to_string()}"
      if entity.label != "" {
        out = out + " label=\{entity.label}"
      }
      for (k, v) in entity.attrs {
        out = out + " \{k}=\{v}"
      }
      out = out + "\n"
    }
  }
  for link in project.links {
    out = out + "link \{link.from_id} -> \{link.to_id} kind=\{link.kind}\n"
  }
  for choice in project.choices {
    out = out +
      "choice id=\{choice.id} options=" +
      @ir.join(choice.options, ",") +
      (if choice.chosen == "" { "" } else { " chosen=\{choice.chosen}" }) +
      "\n"
  }
  for item in project.opaque_items {
    out = out +
      "opaque id=\{item.id} format=\{item.format} payload=\{item.payload}\n"
  }
  for point in project.automation {
    out = out +
      "automation param=\{point.param} at=\{point.at.to_string()} value=\{point.value} interp=\{point.interp}\n"
  }
  out
}
