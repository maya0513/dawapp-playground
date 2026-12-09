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
  // One tempo meta event per tempo-map point (Phase 2). With
  // the default one-point map this is exactly the Phase 1
  // behaviour.
  for tp in sorted_tempo(project) {
    let micros = (60000000.0 / tp.bpm).to_int()
    events.push(
      @midi.MidiEvent::Meta(
        tick=tp.tick,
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
  }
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
/// part per track, measures and time signatures from the
/// signature map (Phase 2; Phase 1 wrote fixed 4/4 measures),
/// notes truncated at measure boundaries.
pub fn to_musicxml(project : Project) -> String raise TimelineError {
  let notes = expand_notes(project)
  let total = total_ticks(project)
  let bars = measures(project, total)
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
    let mut prev_sig : (Int32, Int32) = (0, 0)
    for mi, bar in bars {
      let mstart = bar.start
      let mend = bar.start + bar.ticks
      sb.write_string("    <measure number=\"\{mi + 1}\">\n")
      let sig = (bar.beats, bar.beat_unit)
      if mi == 0 || sig != prev_sig {
        sb.write_string("      <attributes>\n")
        if mi == 0 {
          sb.write_string("        <divisions>\{project.ppq}</divisions>\n")
          sb.write_string("        <key><fifths>0</fifths></key>\n")
        }
        sb.write_string(
          "        <time><beats>\{bar.beats}</beats><beat-type>\{bar.beat_unit}</beat-type></time>\n",
        )
        if mi == 0 {
          let clef = if track.instrument == "bass" {
            "<clef><sign>F</sign><line>4</line></clef>"
          } else {
            "<clef><sign>G</sign><line>2</line></clef>"
          }
          sb.write_string("        \{clef}\n")
        }
        sb.write_string("      </attributes>\n")
        prev_sig = sig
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

///|
/// ---- SMF format 1 (multi-track), written by hand -------------
///
/// music.mbt's midi package only encodes format 0 (all events
/// in one track). A real DAW export wants one track per
/// instrument, plus a conductor track for tempo and time
/// signatures, so the format 1 writer lives here (Phase 2).
/// It is a plain byte builder: VLQ deltas, full status bytes
/// (no running status), end-of-track meta events.

///|
fn vlq_bytes(out : Array[Byte], value : Int32) -> Unit {
  if value < 128 {
    out.push(value.to_byte())
  } else {
    let stack : Array[Byte] = []
    let mut v = value
    while v > 0 {
      stack.push((v & 0x7F).to_byte())
      v = v >> 7
    }
    let mut i = stack.length() - 1
    while i >= 0 {
      let b = stack[i].to_int()
      if i > 0 {
        out.push((b | 0x80).to_byte())
      } else {
        out.push(b.to_byte())
      }
      i = i - 1
    }
  }
}

///|
fn u32_bytes(out : Array[Byte], value : Int32) -> Unit {
  out.push(((value >> 24) & 0xFF).to_byte())
  out.push(((value >> 16) & 0xFF).to_byte())
  out.push(((value >> 8) & 0xFF).to_byte())
  out.push((value & 0xFF).to_byte())
}

///|
fn u16_bytes(out : Array[Byte], value : Int32) -> Unit {
  out.push(((value >> 8) & 0xFF).to_byte())
  out.push((value & 0xFF).to_byte())
}

///|
/// One raw MIDI event for the format 1 writer: absolute tick
/// plus the full message bytes (status included).
#derive(Eq, Debug)
struct RawEvent {
  tick : Int32
  bytes : Array[Byte]
}

///|
fn sort_raw(events : Array[RawEvent]) -> Unit {
  for i in 1..<events.length() {
    let key = events[i]
    let mut j = i - 1
    while j >= 0 && events[j].tick > key.tick {
      events[j + 1] = events[j]
      j = j - 1
    }
    events[j + 1] = key
  }
}

///|
fn meta_event(tick : Int32, meta_type : Int32, data : Array[Byte]) -> RawEvent {
  let bytes : Array[Byte] = [(0xFF).to_byte(), meta_type.to_byte()]
  vlq_bytes(bytes, data.length())
  for b in data {
    bytes.push(b)
  }
  { tick, bytes, }
}

///|
fn encode_track(events : Array[RawEvent]) -> Array[Byte] {
  sort_raw(events)
  let body : Array[Byte] = []
  let mut last = 0
  for ev in events {
    vlq_bytes(body, ev.tick - last)
    last = ev.tick
    for b in ev.bytes {
      body.push(b)
    }
  }
  // End of track, delta 0.
  body.push((0).to_byte())
  body.push((0xFF).to_byte())
  body.push((0x2F).to_byte())
  body.push((0).to_byte())
  let out : Array[Byte] = []
  for ch in "MTrk" {
    out.push(ch.to_int().to_byte())
  }
  u32_bytes(out, body.length())
  for b in body {
    out.push(b)
  }
  out
}

///|
/// Log2 of a beat unit (2 -> 1, 4 -> 2, 8 -> 3, 16 -> 4).
fn log2_unit(unit : Int32) -> Int32 {
  match unit {
    2 => 1
    4 => 2
    8 => 3
    16 => 4
    _ => 2
  }
}

///|
/// Encode the project as a Standard MIDI File in format 1:
/// a conductor track (tempo map + signature map) and one
/// track per project track. Drum tracks use channel 9; other
/// tracks use their index modulo 16 (skipping 9 when needed
/// is the caller's concern at this scale).
pub fn export_midi_format1(project : Project) -> Bytes raise TimelineError {
  let conductor : Array[RawEvent] = []
  for tp in sorted_tempo(project) {
    let micros = (60000000.0 / tp.bpm).to_int()
    conductor.push(
      meta_event(tp.tick, 0x51, [
        ((micros >> 16) & 0xFF).to_byte(),
        ((micros >> 8) & 0xFF).to_byte(),
        (micros & 0xFF).to_byte(),
      ]),
    )
  }
  for sp in sorted_sig(project) {
    conductor.push(
      meta_event(sp.tick, 0x58, [
        sp.beats.to_byte(),
        log2_unit(sp.beat_unit).to_byte(),
        (24).to_byte(),
        (8).to_byte(),
      ]),
    )
  }
  let notes = expand_notes(project)
  // Sort by start (stable) so that at one tick a note-off
  // generated with its note precedes the next note-on.
  for i in 1..<notes.length() {
    let key = notes[i]
    let mut j = i - 1
    while j >= 0 && notes[j].start > key.start {
      notes[j + 1] = notes[j]
      j = j - 1
    }
    notes[j + 1] = key
  }
  let out : Array[Byte] = []
  for ch in "MThd" {
    out.push(ch.to_int().to_byte())
  }
  u32_bytes(out, 6)
  u16_bytes(out, 1)
  u16_bytes(out, project.tracks.length() + 1)
  u16_bytes(out, project.ppq)
  let conductor_bytes = encode_track(conductor)
  for b in conductor_bytes {
    out.push(b)
  }
  for ti, track in project.tracks {
    let channel = if track.instrument == "drums" { 9 } else { ti % 16 }
    let events : Array[RawEvent] = []
    for note in notes {
      if note.track == ti {
        events.push({
          tick: note.start,
          bytes: [
            (0x90 | channel).to_byte(),
            note.pitch.to_byte(),
            note.velocity.to_byte(),
          ],
        })
        events.push({
          tick: note.start + note.duration,
          bytes: [
            (0x80 | channel).to_byte(),
            note.pitch.to_byte(),
            (0).to_byte(),
          ],
        })
      }
    }
    let track_bytes = encode_track(events)
    for b in track_bytes {
      out.push(b)
    }
  }
  Bytes::from_array(out[:])
}
