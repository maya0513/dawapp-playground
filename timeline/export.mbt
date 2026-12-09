///|
/// Exports: Standard MIDI File bytes and MusicXML text.
///
/// Both are generated from the expanded note list, so what you
/// hear (WAV), what other DAWs play (MIDI) and what notation
/// software shows (MusicXML) all come from the same expansion.

///|
/// Stable insertion sort of events by tick only. Stability is
/// what orders simultaneous events correctly: events are
/// generated tempo-first and note by note in start order, so at
/// one tick a note-off (generated with its earlier note) always
/// precedes the note-on of the note that starts there.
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
/// Build the MIDI event list: a tempo meta event plus note
/// on/off pairs. The track index becomes the channel, except
/// drum tracks, which use channel 9 (the General MIDI drum
/// channel).
pub fn midi_events(
  project : Project,
) -> Array[@midi.MidiEvent] raise TimelineError {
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
  let notes = expand_notes(project)
  for i in 1..<notes.length() {
    let key = notes[i]
    let mut j = i - 1
    while j >= 0 && notes[j].start > key.start {
      notes[j + 1] = notes[j]
      j = j - 1
    }
    notes[j + 1] = key
  }
  for note in notes {
    let track = project.tracks[note.track]
    let channel = if track.instrument == "drums" { 9 } else { note.track }
    events.push(
      @midi.MidiEvent::NoteOn(
        tick=note.start,
        channel~,
        note=note.pitch,
        velocity=note.velocity,
      ),
    )
    events.push(
      @midi.MidiEvent::NoteOff(
        tick=note.start + note.duration,
        channel~,
        note=note.pitch,
        velocity=0,
      ),
    )
  }
  sort_events(events)
  events
}

///|
/// Encode the project as a Standard MIDI File (format 0).
pub fn export_midi(project : Project) -> Bytes raise TimelineError {
  let events = midi_events(project)
  @midi.encode(events, ppq=project.ppq) catch {
    _ => raise TimelineError::MidiFailed("midi encode failed")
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
/// Spelling of a MIDI pitch as (step, alter, octave), always
/// with sharps. This is where the timeline model loses
/// information: the file format only stored a number, so the
/// MusicXML writer has to guess a spelling. In C major (the
/// challenge song) the guess is always right; in general it is
/// not. The `score` experiment exists to test the alternative.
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
/// MusicXML note type (and dot count) for a tick duration.
pub fn note_type(duration : Int32, ppq : Int32) -> (String, Int32) {
  if duration == ppq * 4 {
    ("whole", 0)
  } else if duration == ppq * 3 {
    ("half", 1)
  } else if duration == ppq * 2 {
    ("half", 0)
  } else if duration == ppq * 3 / 2 {
    ("quarter", 1)
  } else if duration == ppq {
    ("quarter", 0)
  } else if duration == ppq * 3 / 4 {
    ("eighth", 1)
  } else if duration == ppq / 2 {
    ("eighth", 0)
  } else if duration == ppq / 4 {
    ("16th", 0)
  } else {
    ("quarter", 0)
  }
}

///|
fn write_note(
  sb : StringBuilder,
  pitch : Int32?,
  duration : Int32,
  ppq : Int32,
) -> Unit {
  let (typ, dots) = note_type(duration, ppq)
  sb.write_string("      <note>\n")
  match pitch {
    Some(p) => {
      let (step, alter, octave) = pitch_spelling(p)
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
/// Export the project as a MusicXML 4.0 partwise document: one
/// part per track, 4/4 measures, notes truncated at measure
/// boundaries (the challenge song never crosses one).
pub fn to_musicxml(project : Project) -> String raise TimelineError {
  let notes = expand_notes(project)
  let measure_ticks = project.ppq * 4
  let total = total_ticks(project)
  let measures = if total == 0 {
    1
  } else {
    (total + measure_ticks - 1) / measure_ticks
  }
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
  for ti, track in project.tracks {
    sb.write_string("  <part id=\"P\{ti + 1}\">\n")
    // This track's notes, sorted by start (insertion sort).
    let mine : Array[PlacedNote] = []
    for note in notes {
      if note.track == ti {
        mine.push(note)
      }
    }
    for i in 1..<mine.length() {
      let key = mine[i]
      let mut j = i - 1
      while j >= 0 && mine[j].start > key.start {
        mine[j + 1] = mine[j]
        j = j - 1
      }
      mine[j + 1] = key
    }
    for m in 0..<measures {
      let mstart = m * measure_ticks
      let mend = mstart + measure_ticks
      sb.write_string("    <measure number=\"\{m + 1}\">\n")
      if m == 0 {
        sb.write_string("      <attributes>\n")
        sb.write_string("        <divisions>\{project.ppq}</divisions>\n")
        sb.write_string("        <key><fifths>0</fifths></key>\n")
        sb.write_string(
          "        <time><beats>4</beats><beat-type>4</beat-type></time>\n",
        )
        let clef = if track.instrument == "bass" {
          "<clef><sign>F</sign><line>4</line></clef>"
        } else {
          "<clef><sign>G</sign><line>2</line></clef>"
        }
        sb.write_string("        \{clef}\n")
        sb.write_string("      </attributes>\n")
      }
      let mut cursor = mstart
      for note in mine {
        if note.start >= mstart && note.start < mend {
          if note.start > cursor {
            write_note(sb, None, note.start - cursor, project.ppq)
          }
          let dur = if note.start + note.duration > mend {
            mend - note.start
          } else {
            note.duration
          }
          write_note(sb, Some(note.pitch), dur, project.ppq)
          cursor = note.start + dur
        }
      }
      if cursor < mend {
        write_note(sb, None, mend - cursor, project.ppq)
      }
      sb.write_string("    </measure>\n")
    }
    sb.write_string("  </part>\n")
  }
  sb.write_string("</score-partwise>\n")
  sb.to_string()
}
