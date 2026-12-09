///|
/// Exports for the graph experiment. The graph has no score
/// view at all, so both exports are built by flattening every
/// sequencer node into a note list: beats become ticks by
/// multiplication, and pitch spelling is guessed from the MIDI
/// number with sharps (the graph never knew the spelling).

///|
/// A flattened note in ticks.
#derive(Eq, Debug)
pub struct FlatNote {
  start : Int32
  duration : Int32
  pitch : Int32
  velocity : Int32
  channel : Int32
}

///|
pub fn FlatNote::new(
  start~ : Int32,
  duration~ : Int32,
  pitch~ : Int32,
  velocity~ : Int32,
  channel~ : Int32,
) -> FlatNote {
  { start, duration, pitch, velocity, channel, }
}

///|
pub fn FlatNote::start(self : FlatNote) -> Int32 {
  self.start
}

///|
pub fn FlatNote::duration(self : FlatNote) -> Int32 {
  self.duration
}

///|
pub fn FlatNote::pitch(self : FlatNote) -> Int32 {
  self.pitch
}

///|
pub fn FlatNote::velocity(self : FlatNote) -> Int32 {
  self.velocity
}

///|
pub fn FlatNote::channel(self : FlatNote) -> Int32 {
  self.channel
}

///|
/// Flatten all sequencer notes to ticks (480 per beat), sorted
/// by start.
pub fn flatten(project : Project) -> Array[FlatNote] {
  let out : Array[FlatNote] = []
  for (channel, note) in all_notes(project) {
    out.push(
      FlatNote::new(
        start=(note.start * 480.0).to_int(),
        duration=(note.duration * 480.0).to_int(),
        pitch=note.pitch,
        velocity=note.velocity,
        channel~,
      ),
    )
  }
  for i in 1..<out.length() {
    let key = out[i]
    let mut j = i - 1
    while j >= 0 && out[j].start > key.start {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = key
  }
  out
}

///|
fn sort_events(events : Array[@midi.MidiEvent]) -> Unit {
  for i in 1..<events.length() {
    let key = events[i]
    let mut j = i - 1
    while j >= 0 && events[j].tick() > key.tick() {
      events[j + 1] = events[j]
      j = j - 1
    }
    events[j + 1] = key
  }
}

///|
/// Build the MIDI events from the flattened notes.
pub fn midi_events(project : Project) -> Array[@midi.MidiEvent] {
  let events : Array[@midi.MidiEvent] = []
  let micros = (60000000.0 / project.bpm).to_int()
  events.push(
    @midi.MidiEvent::Meta(
      tick=0,
      meta_type=0x51,
      data=Bytes::from_array(
        [
          ((micros >> 16) & 0xFF).to_byte(),
          ((micros >> 8) & 0xFF).to_byte(),
          (micros & 0xFF).to_byte(),
        ][:],
      ),
    ),
  )
  for note in flatten(project) {
    events.push(
      @midi.MidiEvent::NoteOn(
        tick=note.start,
        channel=note.channel,
        note=note.pitch,
        velocity=note.velocity,
      ),
    )
    events.push(
      @midi.MidiEvent::NoteOff(
        tick=note.start + note.duration,
        channel=note.channel,
        note=note.pitch,
        velocity=0,
      ),
    )
  }
  sort_events(events)
  events
}

///|
/// Encode as a Standard MIDI File (format 0, PPQ 480).
pub fn export_midi(project : Project) -> Bytes raise GraphError {
  @midi.encode(midi_events(project), ppq=480) catch {
    _ => raise GraphError::MidiFailed("midi encode failed")
  }
}

///|
/// Escape the five XML special characters.
pub fn xml_escape(text : String) -> String {
  let sb = StringBuilder()
  for ch in text {
    match ch {
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '&' => sb.write_string("&amp;")
      '"' => sb.write_string("&quot;")
      '\'' => sb.write_string("&apos;")
      _ => sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// Spelling guessed from a MIDI number, always sharps.
pub fn pitch_spelling(pitch : Int32) -> (String, Int32, Int32) {
  let pc = (pitch % 12 + 12) % 12
  let octave = if pitch >= 0 { pitch / 12 - 1 } else { (pitch - 11) / 12 - 1 }
  match pc {
    0 => ("C", 0, octave)
    1 => ("C", 1, octave)
    2 => ("D", 0, octave)
    3 => ("D", 1, octave)
    4 => ("E", 0, octave)
    5 => ("F", 0, octave)
    6 => ("F", 1, octave)
    7 => ("G", 0, octave)
    8 => ("G", 1, octave)
    9 => ("A", 0, octave)
    10 => ("A", 1, octave)
    _ => ("B", 0, octave)
  }
}

///|
/// MusicXML note type (and dots) for a tick duration, PPQ 480.
pub fn note_type(duration : Int32) -> (String, Int32) {
  if duration == 1920 {
    ("whole", 0)
  } else if duration == 1440 {
    ("half", 1)
  } else if duration == 960 {
    ("half", 0)
  } else if duration == 720 {
    ("quarter", 1)
  } else if duration == 480 {
    ("quarter", 0)
  } else if duration == 360 {
    ("eighth", 1)
  } else if duration == 240 {
    ("eighth", 0)
  } else if duration == 120 {
    ("16th", 0)
  } else {
    ("quarter", 0)
  }
}

///|
fn write_note(sb : StringBuilder, note : FlatNote?, duration : Int32) -> Unit {
  let (typ, dots) = note_type(duration)
  sb.write_string("      <note>\n")
  match note {
    Some(n) => {
      let (step, alter, octave) = pitch_spelling(n.pitch)
      sb.write_string("        <pitch><step>\{step}</step>")
      if alter != 0 {
        sb.write_string("<alter>\{alter}</alter>")
      }
      sb.write_string("<octave>\{octave}</octave></pitch>\n")
    }
    None => sb.write_string("        <rest/>\n")
  }
  sb.write_string("        <duration>\{duration}</duration>\n")
  sb.write_string("        <voice>1</voice>\n")
  sb.write_string("        <type>\{typ}</type>\n")
  for _ in 0..<dots {
    sb.write_string("        <dot/>\n")
  }
  sb.write_string("      </note>\n")
}

///|
/// Export as MusicXML 4.0 partwise: one part per sequencer
/// channel present, measures of 4 beats. The key signature is
/// 0: the graph format has no key, and this writer does not
/// pretend otherwise (compare the pattern experiment, which
/// hardcodes -1; both are recorded as debt).
pub fn to_musicxml(project : Project) -> String {
  let notes = flatten(project)
  let mut channels : Array[Int32] = []
  for note in notes {
    let mut seen = false
    for c in channels {
      if c == note.channel {
        seen = true
      }
    }
    if !seen {
      channels.push(note.channel)
    }
  }
  if channels.length() == 0 {
    channels = [0]
  }
  let total = if notes.length() == 0 {
    0
  } else {
    let mut t = 0
    for note in notes {
      if note.start + note.duration > t {
        t = note.start + note.duration
      }
    }
    t
  }
  let measures = if total == 0 { 1 } else { (total + 1919) / 1920 }
  let sb = StringBuilder()
  sb.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  sb.write_string("<score-partwise version=\"4.0\">\n")
  sb.write_string(
    "  <work><work-title>\{xml_escape(project.title)}</work-title></work>\n",
  )
  sb.write_string("  <part-list>\n")
  for ci, _ in channels {
    sb.write_string(
      "    <score-part id=\"P\{ci + 1}\"><part-name>Sequencer \{ci + 1}</part-name></score-part>\n",
    )
  }
  sb.write_string("  </part-list>\n")
  for ci, channel in channels {
    sb.write_string("  <part id=\"P\{ci + 1}\">\n")
    for m in 0..<measures {
      let mstart = m * 1920
      let mend = mstart + 1920
      sb.write_string("    <measure number=\"\{m + 1}\">\n")
      if m == 0 {
        sb.write_string("      <attributes>\n")
        sb.write_string("        <divisions>480</divisions>\n")
        sb.write_string("        <key><fifths>0</fifths></key>\n")
        sb.write_string(
          "        <time><beats>4</beats><beat-type>4</beat-type></time>\n",
        )
        sb.write_string("        <clef><sign>G</sign><line>2</line></clef>\n")
        sb.write_string("      </attributes>\n")
      }
      let mut cursor = mstart
      for note in notes {
        if note.channel == channel && note.start >= mstart && note.start < mend {
          if note.start > cursor {
            write_note(sb, None, note.start - cursor)
          }
          let dur = if note.start + note.duration > mend {
            mend - note.start
          } else {
            note.duration
          }
          write_note(sb, Some(note), dur)
          cursor = note.start + dur
        }
      }
      if cursor < mend {
        write_note(sb, None, mend - cursor)
      }
      sb.write_string("    </measure>\n")
    }
    sb.write_string("  </part>\n")
  }
  sb.write_string("</score-partwise>\n")
  sb.to_string()
}
