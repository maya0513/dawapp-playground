///|
/// Exports for the pattern experiment: SMF bytes and MusicXML,
/// both from the same expansion as the WAV render.
///
/// Known debt, recorded on purpose: the mini-notation has no
/// concept of a key signature, so the MusicXML writer hardcodes
/// the Sakura source key (-1 flat). A format that cannot say
/// "key" forces its exporters to guess.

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
/// Build the MIDI events (tempo meta plus note pairs).
pub fn midi_events(
  project : Project,
) -> Array[@midi.MidiEvent] raise PatternError {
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
        channel=note.track(),
        note=note.pitch(),
        velocity=note.velocity(),
      ),
    )
    events.push(
      @midi.MidiEvent::NoteOff(
        tick=note.start() + note.duration(),
        channel=note.track(),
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
pub fn export_midi(project : Project) -> Bytes raise PatternError {
  @midi.encode(midi_events(project), ppq=480) catch {
    _ => raise PatternError::MidiFailed("midi encode failed")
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
      let (step, alter, octave) = token_spelling(n.token())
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
/// Export as MusicXML 4.0 partwise: one part per track, one
/// measure per cycle.
pub fn to_musicxml(project : Project) -> String raise PatternError {
  let notes = expand(project)
  sort_notes(notes)
  let bars = bar_count(project)
  let sb = StringBuilder()
  sb.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  sb.write_string("<score-partwise version=\"4.0\">\n")
  sb.write_string(
    "  <work><work-title>\{xml_escape(project.title)}</work-title></work>\n",
  )
  sb.write_string("  <part-list>\n")
  for ti, track in project.tracks {
    sb.write_string(
      "    <score-part id=\"P\{ti + 1}\"><part-name>\{xml_escape(track.name)}</part-name></score-part>\n",
    )
  }
  sb.write_string("  </part-list>\n")
  for ti, _track in project.tracks {
    sb.write_string("  <part id=\"P\{ti + 1}\">\n")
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
        if ti == 0 {
          sb.write_string("        <clef><sign>G</sign><line>2</line></clef>\n")
        } else {
          sb.write_string("        <clef><sign>F</sign><line>4</line></clef>\n")
        }
        sb.write_string("      </attributes>\n")
      }
      let mut cursor = mstart
      for note in notes {
        if note.track() == ti && note.start() >= mstart && note.start() < mend {
          if note.start() > cursor {
            write_note(sb, None, note.start() - cursor)
          }
          let dur = if note.start() + note.duration() > mend {
            mend - note.start()
          } else {
            note.duration()
          }
          write_note(sb, Some(note), dur)
          cursor = note.start() + dur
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
