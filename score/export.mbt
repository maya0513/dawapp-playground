///|
/// Exports for the score experiment. MIDI is a performance
/// format, so it is built from score+performance. MusicXML is a
/// notation format, so it is built from the score layer alone
/// and keeps the real spelling (B flat stays B flat).

///|
fn sort_perf_notes(notes : Array[PerfNote]) -> Unit {
  for i in 1..<notes.length() {
    let key = notes[i]
    let mut j = i - 1
    while j >= 0 && notes[j].start > key.start {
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
/// MIDI events from the performance-applied expansion.
pub fn midi_events(
  project : Project,
) -> Array[@midi.MidiEvent] raise ScoreError {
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
  let notes = expand(project, apply_performance=true)
  sort_perf_notes(notes)
  for note in notes {
    events.push(
      @midi.MidiEvent::NoteOn(
        tick=note.start,
        channel=note.voice,
        note=note.pitch,
        velocity=note.velocity,
      ),
    )
    events.push(
      @midi.MidiEvent::NoteOff(
        tick=note.start + note.duration,
        channel=note.voice,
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
pub fn export_midi(project : Project) -> Bytes raise ScoreError {
  @midi.encode(midi_events(project), ppq=480) catch {
    _ => raise ScoreError::MidiFailed("midi encode failed")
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
/// Decompose a spelled pitch text ("Bb4", "F#3", "C-1") into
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
  pitch_text : String?,
  duration : Int32,
) -> Unit {
  let (typ, dots) = note_type(duration)
  sb.write_string("      <note>\n")
  match pitch_text {
    Some(text) => {
      let (step, alter, octave) = decompose_spelling(text)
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
/// One voice's score notes with absolute score ticks, in order.
fn voice_positions(
  voice : Voice,
) -> Array[(ScoreNote, Int32, Int32)] raise ScoreError {
  let out : Array[(ScoreNote, Int32, Int32)] = []
  let mut pos = 0
  for note in voice.notes {
    let dur = note.duration.to_ticks() catch {
      _ => raise ScoreError::BadDuration(duration_text(note.duration))
    }
    out.push((note, pos, dur))
    pos = pos + dur
  }
  out
}

///|
/// Export as MusicXML 4.0 partwise from the SCORE layer (no
/// performance deviations): one part per voice, real spelling,
/// the project's key signature.
pub fn to_musicxml(project : Project) -> String raise ScoreError {
  // Positions are computed first: a bad duration must fail
  // before any XML is produced.
  let placed_voices : Array[Array[(ScoreNote, Int32, Int32)]] = []
  let mut total = 0
  for voice in project.voices {
    let placed = voice_positions(voice)
    for (_, start, dur) in placed {
      if start + dur > total {
        total = start + dur
      }
    }
    placed_voices.push(placed)
  }
  let measures = if total == 0 { 1 } else { (total + 1919) / 1920 }
  let sb = StringBuilder()
  sb.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  sb.write_string("<score-partwise version=\"4.0\">\n")
  sb.write_string(
    "  <work><work-title>\{xml_escape(project.title)}</work-title></work>\n",
  )
  sb.write_string("  <part-list>\n")
  for vi, voice in project.voices {
    sb.write_string(
      "    <score-part id=\"P\{vi + 1}\"><part-name>\{xml_escape(voice.name)}</part-name></score-part>\n",
    )
  }
  sb.write_string("  </part-list>\n")
  for vi, voice in project.voices {
    let placed = voice_positions(voice)
    sb.write_string("  <part id=\"P\{vi + 1}\">\n")
    for m in 0..<measures {
      let mstart = m * 1920
      let mend = mstart + 1920
      sb.write_string("    <measure number=\"\{m + 1}\">\n")
      if m == 0 {
        sb.write_string("      <attributes>\n")
        sb.write_string("        <divisions>480</divisions>\n")
        sb.write_string(
          "        <key><fifths>\{project.fifths}</fifths></key>\n",
        )
        sb.write_string(
          "        <time><beats>4</beats><beat-type>4</beat-type></time>\n",
        )
        if vi == 0 {
          sb.write_string("        <clef><sign>G</sign><line>2</line></clef>\n")
        } else {
          sb.write_string("        <clef><sign>F</sign><line>4</line></clef>\n")
        }
        sb.write_string("      </attributes>\n")
      }
      let mut cursor = mstart
      for (note, start, dur_ticks) in placed {
        if start >= mstart && start < mend {
          if start > cursor {
            write_note(sb, None, start - cursor)
          }
          let dur = if start + dur_ticks > mend {
            mend - start
          } else {
            dur_ticks
          }
          match note.pitch {
            Some(p) => write_note(sb, Some(p.to_string()), dur)
            None => write_note(sb, None, dur)
          }
          cursor = start + dur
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
