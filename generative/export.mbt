///|
/// Exports for the generative experiment. Both exports use the
/// full expansion, generated notes included: a listener or a
/// notation program cannot tell which notes were written and
/// which were generated, unless they compare against the
/// project file. (The `generated` flag exists in the model but
/// neither SMF nor MusicXML has a place for it.)

///|
fn sort_notes(notes : Array[ExpandedNote]) -> Unit {
  for i in 1..<notes.length() {
    let key = notes[i]
    let mut j = i - 1
    while j >= 0 && notes[j].start() > key.start() {
      notes[j + 1] = notes[j]
      j = j - 1
    }
    notes[j + 1] = key
  }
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
/// Build the MIDI events from the expansion.
pub fn midi_events(project : Project) -> Array[@midi.MidiEvent] raise GenError {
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
  let notes = expand(project)
  sort_notes(notes)
  for note in notes {
    events.push(
      @midi.MidiEvent::NoteOn(
        tick=note.start(),
        channel=note.channel(),
        note=note.pitch(),
        velocity=note.velocity(),
      ),
    )
    events.push(
      @midi.MidiEvent::NoteOff(
        tick=note.start() + note.duration(),
        channel=note.channel(),
        note=note.pitch(),
        velocity=0,
      ),
    )
  }
  sort_events(events)
  events
}

///|
/// Encode as a Standard MIDI File (format 0, PPQ 480).
pub fn export_midi(project : Project) -> Bytes raise GenError {
  @midi.encode(midi_events(project), ppq=480) catch {
    _ => raise GenError::MidiFailed("midi encode failed")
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
/// Decompose a spelled pitch text ("Bb4", "F#3") into
/// (step, alter, octave) for MusicXML.
pub fn decompose_spelling(text : String) -> (String, Int32, Int32) {
  let chars = text.to_array()
  let step = chars[0].to_string()
  let mut alter = 0
  let mut idx = 1
  while idx < chars.length() && (chars[idx] == '#' || chars[idx] == 'b') {
    if chars[idx] == '#' {
      alter = alter + 1
    } else {
      alter = alter - 1
    }
    idx = idx + 1
  }
  let mut octave = 0
  let mut sign = 1
  let mut seen_digit = false
  while idx < chars.length() {
    let ch = chars[idx]
    if ch == '-' {
      sign = -1
    } else {
      octave = octave * 10 + (ch.to_int() - '0'.to_int())
      seen_digit = true
    }
    idx = idx + 1
  }
  if !seen_digit {
    octave = 4
  }
  (step, alter, sign * octave)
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
fn write_note(
  sb : StringBuilder,
  note : ExpandedNote?,
  duration : Int32,
) -> Unit {
  let (typ, dots) = note_type(duration)
  sb.write_string("      <note>\n")
  match note {
    Some(n) => {
      let (step, alter, octave) = decompose_spelling(n.token())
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
/// Export as MusicXML 4.0 partwise: parts for melody (channel
/// 0), generated bass (1) and generated pad/sparkle (2). The
/// pad part can contain chords (simultaneous notes), which are
/// written with <chord/> tags.
pub fn to_musicxml(project : Project) -> String raise GenError {
  let notes = expand(project)
  sort_notes(notes)
  let bars = total_bars(project)
  let sb = StringBuilder()
  sb.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  sb.write_string("<score-partwise version=\"4.0\">\n")
  sb.write_string(
    "  <work><work-title>\{xml_escape(project.title)}</work-title></work>\n",
  )
  sb.write_string("  <part-list>\n")
  let names = ["Melody", "Generated bass", "Generated pad"]
  for ci in 0..<3 {
    sb.write_string(
      "    <score-part id=\"P\{ci + 1}\"><part-name>\{names[ci]}</part-name></score-part>\n",
    )
  }
  sb.write_string("  </part-list>\n")
  for channel in 0..<3 {
    sb.write_string("  <part id=\"P\{channel + 1}\">\n")
    for m in 0..<bars {
      let mstart = m * 1920
      let mend = mstart + 1920
      sb.write_string("    <measure number=\"\{m + 1}\">\n")
      if m == 0 {
        sb.write_string("      <attributes>\n")
        sb.write_string("        <divisions>480</divisions>\n")
        sb.write_string("        <key><fifths>-1</fifths></key>\n")
        sb.write_string(
          "        <time><beats>4</beats><beat-type>4</beat-type></time>\n",
        )
        if channel == 1 {
          sb.write_string("        <clef><sign>F</sign><line>4</line></clef>\n")
        } else {
          sb.write_string("        <clef><sign>G</sign><line>2</line></clef>\n")
        }
        sb.write_string("      </attributes>\n")
      }
      // Notes of this channel in this measure. Simultaneous
      // notes (pad chords) share a start: write the first, then
      // the rest as <chord/> notes without advancing the cursor.
      let mine : Array[ExpandedNote] = []
      for note in notes {
        if note.channel() == channel &&
          note.start() >= mstart &&
          note.start() < mend {
          mine.push(note)
        }
      }
      let mut cursor = mstart
      let mut i = 0
      while i < mine.length() {
        let first = mine[i]
        if first.start() > cursor {
          write_note(sb, None, first.start() - cursor)
        }
        let dur = if first.start() + first.duration() > mend {
          mend - first.start()
        } else {
          first.duration()
        }
        write_note(sb, Some(first), dur)
        // Chord tones at the same start.
        let mut j = i + 1
        while j < mine.length() && mine[j].start() == first.start() {
          let (typ, dots) = note_type(dur)
          sb.write_string("      <note>\n")
          sb.write_string("        <chord/>\n")
          let (step, alter, octave) = decompose_spelling(mine[j].token())
          sb.write_string("        <pitch><step>\{step}</step>")
          if alter != 0 {
            sb.write_string("<alter>\{alter}</alter>")
          }
          sb.write_string("<octave>\{octave}</octave></pitch>\n")
          sb.write_string("        <duration>\{dur}</duration>\n")
          sb.write_string("        <voice>1</voice>\n")
          sb.write_string("        <type>\{typ}</type>\n")
          for _ in 0..<dots {
            sb.write_string("        <dot/>\n")
          }
          sb.write_string("      </note>\n")
          j = j + 1
        }
        cursor = first.start() + dur
        i = j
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
