///|
/// Converters to the formats used for carrying music out:
/// Standard MIDI File, MusicXML and (through the render
/// package) WAV. Every converter returns a loss report
/// naming what was preserved, transformed and dropped, so
/// the boundary of each format is explicit data.
///
/// Compatibility is a property of these converters only.
/// Nothing here feeds back into the internal model.

///|
pub const PPQ : Int32 = 480

///|
fn beat_to_tick(beat : @ir.Rational) -> Int32 {
  (beat.to_double() * PPQ.to_double() + 0.5).to_int()
}

///|
fn tempo_meta(tick : Int32, bpm : Double) -> @midi.MidiEvent {
  let micros = (60000000.0 / bpm).to_int()
  @midi.MidiEvent::Meta(
    tick~,
    meta_type=0x51,
    data=Bytes::from_array([
      ((micros >> 16) & 0xff).to_byte(),
      ((micros >> 8) & 0xff).to_byte(),
      (micros & 0xff).to_byte(),
    ]),
  )
}

///|
fn text_meta(tick : Int32, meta_type : Int32, text : String) -> @midi.MidiEvent {
  let bytes : Array[Byte] = []
  for i in 0..<text.length() {
    bytes.push(text[i].to_int().to_byte())
  }
  @midi.MidiEvent::Meta(tick~, meta_type~, data=Bytes::from_array(bytes))
}

///|
/// Export to Standard MIDI File (format 0 through
/// music.mbt). Spelling, planes other than performance,
/// choices and opaque payloads do not survive; the report
/// says so.
pub fn export_smf(project : @ir.Project) -> (Bytes, @ir.LossReport) {
  let events : Array[@midi.MidiEvent] = []
  events.push(text_meta(0, 0x03, project.title))
  events.push(tempo_meta(0, project.bpm))
  for point in project.tempo_map {
    events.push(tempo_meta(beat_to_tick(point.at), point.bpm))
  }
  for point in project.meter_map {
    let mut denom_power = 0
    let mut unit = point.unit
    while unit > 1 {
      unit = unit / 2
      denom_power = denom_power + 1
    }
    events.push(
      @midi.MidiEvent::Meta(
        tick=beat_to_tick(point.at),
        meta_type=0x58,
        data=Bytes::from_array([
          point.beats.to_byte(),
          denom_power.to_byte(),
          24,
          8,
        ]),
      ),
    )
  }
  let mut channel = 0
  let channels : Array[(String, Int32)] = []
  for note in project.notes {
    let mut ch = -1
    for (track, c) in channels {
      if track == note.track {
        ch = c
      }
    }
    if ch < 0 {
      ch = channel % 16
      channel = channel + 1
      channels.push((note.track, ch))
    }
    let start = beat_to_tick(note.start)
    let end = beat_to_tick(note.start.add(note.duration))
    if note.lyric != "" {
      events.push(text_meta(start, 0x05, note.lyric))
    }
    if note.cents != 0.0 {
      let bend = (note.cents * 40.96).to_int()
      events.push(
        @midi.MidiEvent::PitchBend(tick=start, channel=ch, value=bend),
      )
    }
    events.push(
      @midi.MidiEvent::NoteOn(
        tick=start,
        channel=ch,
        note=note.midi,
        velocity=note.velocity,
      ),
    )
    events.push(
      @midi.MidiEvent::NoteOff(
        tick=end,
        channel=ch,
        note=note.midi,
        velocity=64,
      ),
    )
  }
  // pedal entities become sustain control changes
  for entity in project.entities {
    if entity.kind == "pedal" {
      let down = entity.attr("state") != "up"
      events.push(
        @midi.MidiEvent::ControlChange(
          tick=beat_to_tick(entity.start),
          channel=0,
          controller=64,
          value=if down { 127 } else { 0 },
        ),
      )
    }
  }
  sort_events(events)
  let bytes = @midi.encode(events, ppq=PPQ) catch { _ => b"" }
  let dropped : Array[String] = []
  if project.entities.length() > 0 {
    dropped.push("non-performance planes")
  }
  if project.choices.length() > 0 {
    dropped.push("choices")
  }
  if project.opaque_items.length() > 0 {
    dropped.push("opaque payloads")
  }
  if project.registries.length() > 0 {
    dropped.push("registries")
  }
  if project.automation.length() > 0 {
    dropped.push("automation")
  }
  if project.links.length() > 0 {
    dropped.push("links")
  }
  (
    bytes,
    {
      format: "SMF",
      preserved: ["notes", "tempo map", "meter map", "lyrics", "pedal"],
      transformed: ["spelling to midi number", "cents to pitch bend"],
      dropped,
    },
  )
}

///|
fn sort_events(events : Array[@midi.MidiEvent]) -> Unit {
  for i in 0..<events.length() {
    for j in (i + 1)..<events.length() {
      if events[j].tick() < events[i].tick() {
        let tmp = events[i]
        events[i] = events[j]
        events[j] = tmp
      }
    }
  }
}

///|
/// Import a Standard MIDI File. Spelling is invented from
/// the midi number (sharps), which the report records as a
/// transformation, because SMF does not carry it.
pub fn import_smf(bytes : Bytes) -> (@ir.Project, @ir.LossReport) {
  let mut project = @ir.Project::empty("Imported MIDI")
  let file = @midi.decode(bytes) catch {
    _ =>
      return (
        project,
        {
          format: "SMF",
          preserved: [],
          transformed: [],
          dropped: ["unreadable file"],
        },
      )
  }
  let notes : Array[@ir.Note] = []
  let tempo_map : Array[@ir.TempoPoint] = []
  let open : Array[(Int32, Int32, Int32, Int32)] = []
  let mut seq = 0
  for event in file.events {
    match event {
      // The decoder normalizes note-on velocity 0 to
      // note-off, so velocity is always positive here.
      NoteOn(tick~, channel~, note~, velocity~) =>
        open.push((channel, note, tick, velocity))
      NoteOff(tick~, channel~, note~, ..) => {
        close_note(open, notes, channel, note, tick, file.ppq, seq)
        seq = seq + 1
      }
      Meta(tick~, meta_type~, data~) =>
        if meta_type == 0x51 && data.length() == 3 {
          let micros = data[0].to_int() * 65536 +
            data[1].to_int() * 256 +
            data[2].to_int()
          if micros > 0 {
            tempo_map.push({
              at: @ir.Rational::new(tick, file.ppq),
              bpm: 60000000.0 / micros.to_double(),
            })
          }
        }
      _ => ()
    }
  }
  project = { ..project, notes, tempo_map, }
  if tempo_map.length() > 0 {
    project = { ..project, bpm: tempo_map[0].bpm, }
  }
  (
    project,
    {
      format: "SMF",
      preserved: ["notes", "tempo map"],
      transformed: ["midi number to invented spelling"],
      dropped: ["everything SMF cannot carry"],
    },
  )
}

///|
fn close_note(
  open : Array[(Int32, Int32, Int32, Int32)],
  notes : Array[@ir.Note],
  channel : Int32,
  note : Int32,
  tick : Int32,
  ppq : Int32,
  seq : Int32,
) -> Unit {
  let mut found = -1
  for i in 0..<open.length() {
    let (ch, n, _, _) = open[i]
    if ch == channel && n == note && found < 0 {
      found = i
    }
  }
  if found >= 0 {
    let (_, _, start_tick, velocity) = open[found]
    ignore(open.remove(found))
    notes.push(
      @ir.Note::new(
        id="m\{seq}",
        track="Channel\{channel}",
        start=@ir.Rational::new(start_tick, ppq),
        duration=@ir.Rational::new(tick - start_tick, ppq),
        spelled=spelled_of_midi(note),
        midi=note,
        velocity~,
      ),
    )
  }
}

///|
pub fn spelled_of_midi(midi : Int32) -> String {
  let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
  let pc = (midi % 12 + 12) % 12
  let octave = midi / 12 - 1
  names[pc] + "\{octave}"
}

///|
fn xml_escape(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let cp = s[i].to_int()
    if cp >= 0xD800 && cp < 0xDC00 && i + 1 < s.length() {
      out = out + s[i:i + 2].to_owned()
      i = i + 2
    } else {
      match s[i:i + 1] {
        "&" => out = out + "&amp;"
        "<" => out = out + "&lt;"
        ">" => out = out + "&gt;"
        c => out = out + c.to_owned()
      }
      i = i + 1
    }
  }
  out
}

///|
/// Export MusicXML 4.0 (score-partwise). One part per track,
/// divisions of 480 per quarter note so rational durations
/// that land on the tick grid stay exact. Grace notes and
/// tuplets are written as ordinary notes with their exact
/// tick duration; the report records the transformation.
pub fn export_musicxml(project : @ir.Project) -> (String, @ir.LossReport) {
  let tracks : Array[String] = []
  for note in project.notes {
    let mut seen = false
    for t in tracks {
      if t == note.track {
        seen = true
      }
    }
    if !seen {
      tracks.push(note.track)
    }
  }
  let mut out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
  out = out +
    "<score-partwise version=\"4.0\">\n<work><work-title>" +
    xml_escape(project.title) +
    "</work-title></work>\n<part-list>\n"
  for i in 0..<tracks.length() {
    out = out +
      "<score-part id=\"P\{i + 1}\"><part-name>" +
      xml_escape(tracks[i]) +
      "</part-name></score-part>\n"
  }
  out = out + "</part-list>\n"
  for i in 0..<tracks.length() {
    out = out + "<part id=\"P\{i + 1}\">\n<measure number=\"1\">\n"
    out = out +
      "<attributes><divisions>480</divisions>" +
      "<key><fifths>0</fifths></key>" +
      "<time><beats>4</beats><beat-type>4</beat-type></time>" +
      "<clef><sign>G</sign><line>2</line></clef></attributes>\n"
    out = out +
      "<direction><sound tempo=\"\{project.bpm.to_int()}\"/></direction>\n"
    let mut cursor = @ir.Rational::from_int(0)
    for note in project.notes {
      if note.track == tracks[i] {
        if note.start.cmp(cursor) > 0 {
          let gap = beat_to_tick(note.start.sub(cursor))
          out = out + "<note><rest/><duration>\{gap}</duration></note>\n"
        }
        let (step, alter, octave) = split_spelled(note.spelled)
        out = out + "<note><pitch><step>\{step}</step>"
        if alter != 0 {
          out = out + "<alter>\{alter}</alter>"
        }
        out = out + "<octave>\{octave}</octave></pitch>"
        out = out +
          "<duration>\{beat_to_tick(note.duration)}</duration>" +
          "<voice>1</voice>"
        if note.articulation != "" {
          out = out +
            "<notations><articulations><" +
            note.articulation +
            "/></articulations></notations>"
        }
        if note.lyric != "" {
          out = out +
            "<lyric><text>" +
            xml_escape(note.lyric) +
            "</text></lyric>"
        }
        out = out + "</note>\n"
        cursor = note.start.add(note.duration)
      }
    }
    out = out + "</measure>\n</part>\n"
  }
  out = out + "</score-partwise>\n"
  let dropped : Array[String] = []
  if project.entities.length() > 0 {
    dropped.push("non-notation planes")
  }
  if project.choices.length() > 0 {
    dropped.push("choices")
  }
  if project.opaque_items.length() > 0 {
    dropped.push("opaque payloads")
  }
  if project.registries.length() > 0 {
    dropped.push("registries")
  }
  if project.automation.length() > 0 {
    dropped.push("automation")
  }
  if project.links.length() > 0 {
    dropped.push("links")
  }
  if project.tempo_map.length() > 0 {
    dropped.push("tempo map beyond headline bpm")
  }
  if project.meter_map.length() > 0 {
    dropped.push("meter map")
  }
  (
    out,
    {
      format: "MusicXML",
      preserved: ["spelling", "durations", "lyrics", "articulation", "tempo"],
      transformed: ["tuplets and grace notes to exact tick durations"],
      dropped,
    },
  )
}

///|
fn split_spelled(spelled : String) -> (String, Int32, Int32) {
  if spelled.length() < 2 {
    return ("C", 0, 4)
  }
  let step = spelled[0:1].to_owned()
  let mut i = 1
  let mut alter = 0
  while i < spelled.length() &&
        (spelled[i:i + 1] == "#" || spelled[i:i + 1] == "b") {
    alter = alter + (if spelled[i:i + 1] == "#" { 1 } else { -1 })
    i = i + 1
  }
  let octave = match @ir.parse_int(spelled[i:].to_owned()) {
    Some(v) => v
    None => 4
  }
  (step, alter, octave)
}

///|
/// Import the subset of MusicXML this exporter writes (and
/// simple scores like it): step/alter/octave, duration with
/// divisions, rests, lyrics. This is an experiment-grade
/// importer, not a general MusicXML reader.
pub fn import_musicxml(text : String) -> (@ir.Project, @ir.LossReport) {
  let notes : Array[@ir.Note] = []
  let mut cursor = @ir.Rational::from_int(0)
  let mut divisions = 480
  let mut seq = 0
  let chunks : Array[String] = []
  for chunk in text.split("<note>") {
    chunks.push(chunk.to_owned())
  }
  for index in 1..<chunks.length() {
    let chunk = chunks[index]
    let duration_ticks = tag_int(chunk, "duration", 480)
    let duration = @ir.Rational::new(duration_ticks, divisions)
    if contains(chunk, "<rest/>") {
      cursor = cursor.add(duration)
    } else {
      let step = tag_text(chunk, "step", "C")
      let alter = tag_int(chunk, "alter", 0)
      let octave = tag_int(chunk, "octave", 4)
      let mut spelled = step
      if alter > 0 {
        for _ in 0..<alter {
          spelled = spelled + "#"
        }
      } else if alter < 0 {
        for _ in 0..<-alter {
          spelled = spelled + "b"
        }
      }
      spelled = spelled + "\{octave}"
      seq = seq + 1
      notes.push(
        @ir.Note::new(
          id="x\{seq}",
          track="Main",
          start=cursor,
          duration~,
          spelled~,
          midi=midi_of(step, alter, octave),
          lyric=tag_text(chunk, "text", ""),
        ),
      )
      cursor = cursor.add(duration)
    }
    let div = tag_int(chunk, "divisions", 0)
    if div > 0 {
      divisions = div
    }
  }
  let project = { ..@ir.Project::empty("Imported MusicXML"), notes, }
  (
    project,
    {
      format: "MusicXML",
      preserved: ["spelling", "durations", "lyrics"],
      transformed: ["multi-part scores flattened to one track"],
      dropped: ["layout", "notations beyond the imported subset"],
    },
  )
}

///|
fn midi_of(step : String, alter : Int32, octave : Int32) -> Int32 {
  let base = match step {
    "C" => 0
    "D" => 2
    "E" => 4
    "F" => 5
    "G" => 7
    "A" => 9
    "B" => 11
    _ => 0
  }
  (octave + 1) * 12 + base + alter
}

///|
fn contains(text : String, needle : String) -> Bool {
  if needle.length() == 0 || text.length() < needle.length() {
    return false
  }
  for i in 0..<=(text.length() - needle.length()) {
    if text[i:i + needle.length()] == needle {
      return true
    }
  }
  false
}

///|
fn tag_text(text : String, tag : String, fallback : String) -> String {
  let open = "<" + tag + ">"
  let close = "</" + tag + ">"
  let mut start = -1
  for i in 0..<=(text.length() - open.length()) {
    if start < 0 && text[i:i + open.length()] == open {
      start = i + open.length()
    }
  }
  if start < 0 {
    return fallback
  }
  for i in start..<=(text.length() - close.length()) {
    if text[i:i + close.length()] == close {
      return text[start:i].to_owned()
    }
  }
  fallback
}

///|
fn tag_int(text : String, tag : String, fallback : Int32) -> Int32 {
  match @ir.parse_int(tag_text(text, tag, "")) {
    Some(v) => v
    None => fallback
  }
}
