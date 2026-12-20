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
  @midi.MidiEvent::Meta(
    tick~,
    meta_type~,
    data=Bytes::from_array(utf8_encode(text)),
  )
}

///|
fn note_track_name(note : @ir.Note) -> String {
  if note.track == "" {
    "Main"
  } else {
    note.track
  }
}

///|
/// Track names in declaration order, then in the order
/// notes first use them.
fn smf_track_names(project : @ir.Project) -> Array[String] {
  let tracks : Array[String] = []
  for entity in project.entities {
    if entity.kind == "track" {
      add_unique(tracks, entity.label)
    }
  }
  for note in project.notes {
    add_unique(tracks, note_track_name(note))
  }
  tracks
}

///|
fn smf_channel(entity : @ir.Entity?, index : Int32) -> Int32 {
  match entity {
    Some(track) =>
      match @ir.parse_int(track.attr("channel")) {
        Some(channel) =>
          if channel >= 1 && channel <= 16 {
            channel - 1
          } else {
            index % 16
          }
        None => index % 16
      }
    None => index % 16
  }
}

///|
/// One track chunk, encoded through music.mbt as a
/// format 0 file with its header removed. An empty result
/// means the events were not encodable.
fn smf_track_chunk(events : Array[@midi.MidiEvent]) -> Array[Byte] {
  sort_events(events)
  let bytes = @midi.encode(events, ppq=PPQ) catch { _ => b"" }
  let chunk : Array[Byte] = []
  for i in 14..<bytes.length() {
    chunk.push(bytes[i])
  }
  chunk
}

///|
/// Export to Standard MIDI File format 1: a conductor
/// track carrying the title, tempo map, meter map and
/// section markers, then one track per project track with
/// its name, instrument name, program, key signatures,
/// notes, lyrics, pitch bend and sustain pedal. Spelling,
/// articulation, choices, opaque payloads, registries,
/// automation, links and entities of other kinds do not
/// survive; the report says so.
pub fn export_smf(project : @ir.Project) -> (Bytes, @ir.LossReport) {
  let tracks = smf_track_names(project)
  let conductor : Array[@midi.MidiEvent] = []
  conductor.push(text_meta(0, 0x03, project.title))
  conductor.push(tempo_meta(0, project.bpm))
  for point in project.tempo_map {
    conductor.push(tempo_meta(beat_to_tick(point.at), point.bpm))
  }
  for point in project.meter_map {
    let mut denom_power = 0
    let mut unit = point.unit
    while unit > 1 {
      unit = unit / 2
      denom_power = denom_power + 1
    }
    conductor.push(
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
  for entity in project.entities {
    if entity.kind == "section" {
      conductor.push(text_meta(beat_to_tick(entity.start), 0x06, entity.label))
    }
  }
  let chunks : Array[Array[Byte]] = [smf_track_chunk(conductor)]
  for index in 0..<tracks.length() {
    let track = tracks[index]
    let entity = track_entity(project, track)
    let channel = smf_channel(entity, index)
    let events : Array[@midi.MidiEvent] = [text_meta(0, 0x03, track)]
    match entity {
      Some(track_entity) => {
        if track_entity.attr("instrument") != "" {
          events.push(text_meta(0, 0x04, track_entity.attr("instrument")))
        }
        match @ir.parse_int(track_entity.attr("program")) {
          Some(program) =>
            if program >= 0 && program <= 127 {
              events.push(
                @midi.MidiEvent::ProgramChange(tick=0, channel~, program~),
              )
            }
          None => ()
        }
      }
      None => ()
    }
    for key in project.entities {
      if key.kind == "key-signature" &&
        (key.attr("track") == track || (key.attr("track") == "" && index == 0)) {
        let fifths = match @ir.parse_int(key.attr("fifths")) {
          Some(value) => value
          None => 0
        }
        events.push(
          @midi.MidiEvent::Meta(
            tick=beat_to_tick(key.start),
            meta_type=0x59,
            data=Bytes::from_array([
              (fifths & 0xff).to_byte(),
              if key.attr("mode") == "minor" {
                1
              } else {
                0
              },
            ]),
          ),
        )
      }
    }
    for note in project.notes {
      if note_track_name(note) == track {
        let start = beat_to_tick(note.start)
        let end = beat_to_tick(note.start.add(note.duration))
        if note.lyric != "" {
          events.push(text_meta(start, 0x05, note.lyric))
        }
        if note.cents != 0.0 {
          let bend = (note.cents * 40.96).to_int()
          events.push(
            @midi.MidiEvent::PitchBend(tick=start, channel~, value=bend),
          )
        }
        events.push(
          @midi.MidiEvent::NoteOn(
            tick=start,
            channel~,
            note=note.midi,
            velocity=note.velocity,
          ),
        )
        events.push(
          @midi.MidiEvent::NoteOff(
            tick=end,
            channel~,
            note=note.midi,
            velocity=64,
          ),
        )
      }
    }
    for pedal in project.entities {
      if pedal.kind == "pedal" &&
        (
          pedal.attr("track") == track ||
          (pedal.attr("track") == "" && index == 0)
        ) {
        events.push(
          @midi.MidiEvent::ControlChange(
            tick=beat_to_tick(pedal.start),
            channel~,
            controller=64,
            value=if pedal.attr("state") == "up" { 0 } else { 127 },
          ),
        )
      }
    }
    chunks.push(smf_track_chunk(events))
  }
  let out : Array[Byte] = []
  for byte in utf8_encode("MThd") {
    out.push(byte)
  }
  for byte in [0, 0, 0, 6, 0, 1] {
    out.push(byte.to_byte())
  }
  out.push(((chunks.length() >> 8) & 0xff).to_byte())
  out.push((chunks.length() & 0xff).to_byte())
  out.push(((PPQ >> 8) & 0xff).to_byte())
  out.push((PPQ & 0xff).to_byte())
  let mut encodable = true
  for chunk in chunks {
    if chunk.length() == 0 {
      encodable = false
    }
    for byte in chunk {
      out.push(byte)
    }
  }
  let dropped : Array[String] = []
  for entity in project.entities {
    if entity.kind != "track" &&
      entity.kind != "pedal" &&
      entity.kind != "section" &&
      entity.kind != "key-signature" {
      add_unique(
        dropped, "entities other than track, pedal, section and key signature",
      )
    }
    if entity.kind == "track" {
      for (key, _) in entity.attrs {
        if key != "channel" && key != "program" && key != "instrument" {
          add_unique(
            dropped, "track attributes other than channel, program and instrument",
          )
        }
      }
    }
  }
  for note in project.notes {
    if note.articulation != "" {
      add_unique(dropped, "articulation")
    }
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
    if encodable {
      Bytes::from_array(out)
    } else {
      b""
    },
    {
      format: "SMF",
      preserved: [
        "title", "track names", "notes", "tempo map", "meter map", "lyrics", "pedal",
        "markers", "key signatures", "program and instrument name",
      ],
      transformed: ["spelling to midi number", "cents to pitch bend"],
      dropped,
    },
  )
}

///|
fn sort_events(events : Array[@midi.MidiEvent]) -> Unit {
  // sort_by, not all-pairs: the pairwise scan made SMF
  // export quadratic in note count.
  events.sort_by(fn(a, b) { a.tick() - b.tick() })
}

///|
fn smf_u16be(bytes : Bytes, at : Int32) -> Int32 {
  (bytes[at].to_int() << 8) | bytes[at + 1].to_int()
}

///|
fn smf_u32be(bytes : Bytes, at : Int32) -> Int32 {
  (smf_u16be(bytes, at) << 16) | smf_u16be(bytes, at + 2)
}

///|
fn smf_tag_is(bytes : Bytes, at : Int32, tag : String) -> Bool {
  let expected = utf8_encode(tag)
  bytes[at] == expected[0] &&
  bytes[at + 1] == expected[1] &&
  bytes[at + 2] == expected[2] &&
  bytes[at + 3] == expected[3]
}

///|
fn smf_bytes(bytes : Bytes, start : Int32, length : Int32) -> Array[Byte] {
  let out : Array[Byte] = []
  for i in 0..<length {
    out.push(bytes[start + i])
  }
  out
}

///|
fn smf_meta_text(data : Bytes) -> String {
  utf8_decode(smf_bytes(data, 0, data.length()))
}

///|
fn smf_unreadable(reason : String) -> (@ir.Project, @ir.LossReport) {
  (
    @ir.Project::empty("Imported MIDI"),
    { format: "SMF", preserved: [], transformed: [], dropped: [reason], },
  )
}

///|
fn add_tempo_point(
  tempo_map : Array[@ir.TempoPoint],
  at : @ir.Rational,
  bpm : Double,
) -> Unit {
  let mut replaced = false
  for i in 0..<tempo_map.length() {
    if tempo_map[i].at.cmp(at) == 0 {
      tempo_map[i] = { at, bpm, }
      replaced = true
    }
  }
  if !replaced {
    tempo_map.push({ at, bpm, })
  }
}

///|
fn add_meter_point(
  meter_map : Array[@ir.MeterPoint],
  at : @ir.Rational,
  beats : Int32,
  unit : Int32,
) -> Unit {
  let mut replaced = false
  for i in 0..<meter_map.length() {
    if meter_map[i].at.cmp(at) == 0 {
      meter_map[i] = { at, beats, unit, }
      replaced = true
    }
  }
  if !replaced {
    meter_map.push({ at, beats, unit, })
  }
}

///|
fn smf_meta_name(meta_type : Int32) -> String {
  match meta_type {
    0x00 => "sequence number meta"
    0x01 => "text meta"
    0x02 => "copyright meta"
    0x07 => "cue point meta"
    0x20 => "channel prefix meta"
    0x21 => "MIDI port meta"
    0x54 => "SMPTE offset meta"
    0x7f => "sequencer-specific meta"
    _ => "meta event \{meta_type}"
  }
}

///|
priv struct OpenNote {
  track_index : Int32
  channel : Int32
  midi : Int32
  start_tick : Int32
  velocity : Int32
  lyric : String
  cents : Double
  label : String
}

///|
fn close_open_note(
  open : Array[OpenNote],
  notes : Array[@ir.Note],
  track_index : Int32,
  channel : Int32,
  midi : Int32,
  end_tick : Int32,
  ppq : Int32,
) -> Bool {
  let mut found = -1
  for i in 0..<open.length() {
    let candidate = open[i]
    if candidate.track_index == track_index &&
      candidate.channel == channel &&
      candidate.midi == midi &&
      found < 0 {
      found = i
    }
  }
  if found < 0 {
    return false
  }
  let started = open[found]
  ignore(open.remove(found))
  let duration_ticks = if end_tick > started.start_tick {
    end_tick - started.start_tick
  } else {
    1
  }
  notes.push(
    @ir.Note::new(
      id="",
      track=started.label,
      start=@ir.Rational::new(started.start_tick, ppq),
      duration=@ir.Rational::new(duration_ticks, ppq),
      spelled=spelled_of_midi(midi),
      midi~,
      cents=started.cents,
      velocity=started.velocity,
      lyric=started.lyric,
    ),
  )
  true
}

///|
/// Import a Standard MIDI File, format 0 or format 1.
/// The header and track chunks are read here; each track
/// chunk is decoded as a format 0 file through music.mbt,
/// so running status and the full channel-message set
/// come from there. Format 1 tracks keep their names
/// (unnamed tracks are numbered, duplicate names are made
/// unique), the conductor track gives the title, tempo
/// map, meter map and markers, and each track gives a
/// track entity with its channel, program and instrument
/// name. Lyrics, sustain pedal, key signatures and pitch
/// bend (as cents on the following note) cross as well.
/// Spelling is invented from the midi number (sharps),
/// because SMF does not carry it. Everything else the
/// file contains is named in the loss report.
pub fn import_smf(bytes : Bytes) -> (@ir.Project, @ir.LossReport) {
  if bytes.length() < 14 || !smf_tag_is(bytes, 0, "MThd") {
    return smf_unreadable("unreadable file")
  }
  let header_length = smf_u32be(bytes, 4)
  let format = smf_u16be(bytes, 8)
  let track_count = smf_u16be(bytes, 10)
  let division = smf_u16be(bytes, 12)
  if format != 0 && format != 1 {
    return smf_unreadable("unsupported SMF format \{format}")
  }
  if division >= 0x8000 {
    return smf_unreadable("SMPTE division")
  }
  if header_length < 6 ||
    8 + header_length > bytes.length() ||
    track_count == 0 ||
    division == 0 {
    return smf_unreadable("unreadable file")
  }
  let dropped : Array[String] = []
  let chunks : Array[(Int32, Int32)] = []
  let mut pos = 8 + header_length
  while pos + 8 <= bytes.length() {
    let chunk_length = smf_u32be(bytes, pos + 4)
    if chunk_length < 0 || pos + 8 + chunk_length > bytes.length() {
      return smf_unreadable("unreadable file")
    }
    if smf_tag_is(bytes, pos, "MTrk") {
      chunks.push((pos, chunk_length))
    } else {
      add_unique(
        dropped,
        "unknown chunk " + utf8_decode(smf_bytes(bytes, pos, 4)),
      )
    }
    pos = pos + 8 + chunk_length
  }
  if pos < bytes.length() {
    add_unique(dropped, "trailing bytes")
  }
  if chunks.length() != track_count {
    return smf_unreadable("unreadable file")
  }
  let track_events : Array[Array[@midi.MidiEvent]] = []
  for (chunk_at, chunk_length) in chunks {
    let single : Array[Byte] = []
    for byte in utf8_encode("MThd") {
      single.push(byte)
    }
    for byte in [0, 0, 0, 6, 0, 0, 0, 1] {
      single.push(byte.to_byte())
    }
    single.push(((division >> 8) & 0xff).to_byte())
    single.push((division & 0xff).to_byte())
    for byte in smf_bytes(bytes, chunk_at, 8 + chunk_length) {
      single.push(byte)
    }
    let decoded = @midi.decode(Bytes::from_array(single)) catch {
      _ => return smf_unreadable("unreadable file")
    }
    track_events.push(decoded.events)
  }
  let preserved : Array[String] = []
  let transformed : Array[String] = ["midi number to invented spelling"]
  let notes : Array[@ir.Note] = []
  let entities : Array[@ir.Entity] = []
  let tempo_map : Array[@ir.TempoPoint] = []
  let meter_map : Array[@ir.MeterPoint] = []
  let open : Array[OpenNote] = []
  let lyrics : Array[(Int32, Int32, String)] = []
  let bends : Array[(Int32, Int32, Double)] = []
  let used_labels : Array[String] = []
  let mut title = "Imported MIDI"
  let mut entity_seq = 0
  for track_index in 0..<track_events.length() {
    let events = track_events[track_index]
    let mut name = ""
    let mut instrument = ""
    let mut program = -1
    let mut channel = -1
    let mut has_notes = false
    for event in events {
      match event {
        NoteOn(channel=event_channel, ..) => {
          has_notes = true
          if channel < 0 {
            channel = event_channel
          }
        }
        ProgramChange(channel=event_channel, program=event_program, ..) => {
          if channel < 0 {
            channel = event_channel
          }
          if program < 0 {
            program = event_program
          }
        }
        Meta(meta_type=0x03, data~, ..) =>
          if name == "" {
            name = smf_meta_text(data)
          }
        Meta(meta_type=0x04, data~, ..) =>
          if instrument == "" {
            instrument = smf_meta_text(data)
          }
        _ => ()
      }
    }
    let mut label = ""
    if format == 0 {
      if name != "" {
        title = name
      }
    } else if track_index == 0 && !has_notes {
      if name != "" {
        title = name
      }
    } else if name != "" {
      label = name
    } else {
      label = "Track \{track_index}"
      add_unique(transformed, "unnamed tracks numbered")
    }
    if label != "" {
      let mut duplicate = false
      for used in used_labels {
        if used == label {
          duplicate = true
        }
      }
      if duplicate {
        add_unique(transformed, "duplicate track name made unique")
        label = label + " (track \{track_index})"
        let mut still_duplicate = true
        while still_duplicate {
          still_duplicate = false
          for used in used_labels {
            if used == label {
              still_duplicate = true
            }
          }
          if still_duplicate {
            label = label + " (track \{track_index})"
          }
        }
      }
      used_labels.push(label)
      let attrs : Array[(String, String)] = []
      push_attr(
        attrs,
        "channel",
        if channel >= 0 {
          "\{channel + 1}"
        } else {
          ""
        },
      )
      push_attr(attrs, "program", if program >= 0 { "\{program}" } else { "" })
      push_attr(attrs, "instrument", instrument)
      entities.push({
        id: "track-" + label,
        plane: @ir.Plane::Sound,
        kind: "track",
        label,
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs,
      })
    }
    let mut names_seen = 0
    let mut instruments_seen = 0
    let mut programs_seen = 0
    let mut end_tick = 0
    for event in events {
      if event.tick() > end_tick {
        end_tick = event.tick()
      }
      match event {
        // The decoder normalizes note-on velocity 0 to
        // note-off, so velocity is always positive here.
        NoteOn(tick~, channel=note_channel, note~, velocity~) => {
          add_unique(preserved, "notes")
          let mut lyric = ""
          let mut lyric_at = -1
          for i in 0..<lyrics.length() {
            let (lyric_track, lyric_tick, _) = lyrics[i]
            if lyric_track == track_index && lyric_tick <= tick && lyric_at < 0 {
              lyric_at = i
            }
          }
          if lyric_at >= 0 {
            lyric = lyrics[lyric_at].2
            ignore(lyrics.remove(lyric_at))
          }
          let mut cents = 0.0
          for (bend_track, bend_channel, bend_cents) in bends {
            if bend_track == track_index && bend_channel == note_channel {
              cents = bend_cents
            }
          }
          open.push({
            track_index,
            channel: note_channel,
            midi: note,
            start_tick: tick,
            velocity,
            lyric,
            cents,
            label: if label != "" {
              label
            } else {
              "Channel\{note_channel}"
            },
          })
        }
        NoteOff(tick~, channel=note_channel, note~, ..) =>
          if !close_open_note(
              open, notes, track_index, note_channel, note, tick, division,
            ) {
            add_unique(dropped, "note-off without note-on")
          }
        ControlChange(tick~, controller~, value~, ..) =>
          if controller == 64 {
            add_unique(preserved, "pedal")
            entity_seq = entity_seq + 1
            let attrs : Array[(String, String)] = [
              ("state", if value >= 64 { "down" } else { "up" }),
            ]
            push_attr(attrs, "track", label)
            entities.push({
              id: "pedal\{entity_seq}",
              plane: @ir.Plane::Performance,
              kind: "pedal",
              label: "sustain",
              start: @ir.Rational::new(tick, division),
              duration: @ir.Rational::from_int(0),
              attrs,
            })
          } else {
            add_unique(dropped, "control change \{controller}")
          }
        ProgramChange(..) => {
          programs_seen = programs_seen + 1
          if label == "" {
            add_unique(dropped, "program changes")
          } else if programs_seen > 1 {
            add_unique(dropped, "program changes after the first in a track")
          } else {
            add_unique(preserved, "program and instrument name")
          }
        }
        PitchBend(channel=bend_channel, value~, ..) => {
          add_unique(transformed, "pitch bend to cents")
          let cents = value.to_double() / 40.96
          let mut replaced = false
          for i in 0..<bends.length() {
            if bends[i].0 == track_index && bends[i].1 == bend_channel {
              bends[i] = (track_index, bend_channel, cents)
              replaced = true
            }
          }
          if !replaced {
            bends.push((track_index, bend_channel, cents))
          }
        }
        PolyAftertouch(..) => add_unique(dropped, "poly aftertouch")
        ChannelAftertouch(..) => add_unique(dropped, "channel aftertouch")
        SysEx(..) => add_unique(dropped, "sysex events")
        Meta(tick~, meta_type~, data~) =>
          match meta_type {
            0x03 => {
              names_seen = names_seen + 1
              if names_seen > 1 {
                add_unique(dropped, "track name changes")
              } else {
                add_unique(
                  preserved,
                  if label != "" {
                    "track names"
                  } else {
                    "title"
                  },
                )
              }
            }
            0x04 => {
              instruments_seen = instruments_seen + 1
              if label == "" {
                add_unique(dropped, "instrument name")
              } else if instruments_seen > 1 {
                add_unique(dropped, "instrument name changes")
              } else {
                add_unique(preserved, "program and instrument name")
              }
            }
            0x05 => {
              add_unique(preserved, "lyrics")
              lyrics.push((track_index, tick, smf_meta_text(data)))
            }
            0x06 => {
              add_unique(preserved, "markers")
              entity_seq = entity_seq + 1
              let attrs : Array[(String, String)] = []
              push_attr(attrs, "track", label)
              entities.push({
                id: "section\{entity_seq}",
                plane: @ir.Plane::Structure,
                kind: "section",
                label: smf_meta_text(data),
                start: @ir.Rational::new(tick, division),
                duration: @ir.Rational::from_int(0),
                attrs,
              })
            }
            0x51 =>
              if data.length() == 3 {
                let micros = data[0].to_int() * 65536 +
                  data[1].to_int() * 256 +
                  data[2].to_int()
                if micros > 0 {
                  add_unique(preserved, "tempo map")
                  add_tempo_point(
                    tempo_map,
                    @ir.Rational::new(tick, division),
                    60000000.0 / micros.to_double(),
                  )
                } else {
                  add_unique(dropped, "malformed tempo meta")
                }
              } else {
                add_unique(dropped, "malformed tempo meta")
              }
            0x58 =>
              if data.length() >= 2 &&
                data[0].to_int() > 0 &&
                data[1].to_int() <= 7 {
                add_unique(preserved, "meter map")
                let mut unit = 1
                for _ in 0..<data[1].to_int() {
                  unit = unit * 2
                }
                add_meter_point(
                  meter_map,
                  @ir.Rational::new(tick, division),
                  data[0].to_int(),
                  unit,
                )
              } else {
                add_unique(dropped, "malformed meter meta")
              }
            0x59 =>
              if data.length() == 2 && data[1].to_int() <= 1 {
                add_unique(preserved, "key signatures")
                entity_seq = entity_seq + 1
                let raw_fifths = data[0].to_int()
                let fifths = if raw_fifths >= 128 {
                  raw_fifths - 256
                } else {
                  raw_fifths
                }
                let attrs : Array[(String, String)] = []
                push_attr(attrs, "track", label)
                attrs.push(("fifths", "\{fifths}"))
                attrs.push(
                  (
                    "mode",
                    if data[1].to_int() == 1 {
                      "minor"
                    } else {
                      "major"
                    },
                  ),
                )
                entities.push({
                  id: "key\{entity_seq}",
                  plane: @ir.Plane::Presentation,
                  kind: "key-signature",
                  label: "\{fifths}",
                  start: @ir.Rational::new(tick, division),
                  duration: @ir.Rational::from_int(0),
                  attrs,
                })
              } else {
                add_unique(dropped, "malformed key signature meta")
              }
            _ => add_unique(dropped, smf_meta_name(meta_type))
          }
      }
    }
    // Notes the file never closes end at the last event
    // of their track.
    let mut unclosed = true
    while unclosed {
      unclosed = false
      for started in open {
        if started.track_index == track_index && !unclosed {
          unclosed = true
          add_unique(transformed, "unclosed notes closed at the last event")
          ignore(
            close_open_note(
              open,
              notes,
              track_index,
              started.channel,
              started.midi,
              end_tick,
              division,
            ),
          )
        }
      }
    }
  }
  if lyrics.length() > 0 {
    add_unique(dropped, "lyrics without a following note")
  }
  notes.sort_by(fn(a, b) {
    let by_start = a.start.cmp(b.start)
    if by_start != 0 {
      by_start
    } else {
      a.midi - b.midi
    }
  })
  for i in 0..<notes.length() {
    notes[i] = { ..notes[i], id: "m\{i}", }
  }
  tempo_map.sort_by(fn(a, b) { a.at.cmp(b.at) })
  meter_map.sort_by(fn(a, b) { a.at.cmp(b.at) })
  let mut project = @ir.Project::empty(title)
  project = { ..project, notes, entities, tempo_map, meter_map, }
  if tempo_map.length() > 0 &&
    tempo_map[0].at.cmp(@ir.Rational::from_int(0)) == 0 {
    project = { ..project, bpm: tempo_map[0].bpm, }
  }
  (project, { format: "SMF", preserved, transformed, dropped, })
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
