///|
fn demo() -> @ir.Project {
  let mut p = @ir.Project::empty("Demo & <Test>")
  p = {
    ..p,
    bpm: 112.0,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="D5",
        midi=74,
        lyric="sa",
      ),
      @ir.Note::new(
        id="n2",
        track="Melody",
        start=@ir.Rational::from_int(1),
        duration=@ir.Rational::new(1, 2),
        spelled="Bb4",
        midi=70,
        cents=30.0,
        articulation="staccato",
      ),
      @ir.Note::new(
        id="n3",
        track="Bass",
        start=@ir.Rational::from_int(2),
        duration=@ir.Rational::from_int(2),
        spelled="D3",
        midi=50,
      ),
    ],
    entities: [
      {
        id: "p1",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("state", "down")],
      },
    ],
    choices: [{ id: "c1", options: ["a", "b"], chosen: "", }],
    opaque_items: [{ id: "o1", format: "x", payload: "y", }],
    tempo_map: [{ at: @ir.Rational::from_int(4), bpm: 72.0, }],
    meter_map: [{ at: @ir.Rational::from_int(0), beats: 4, unit: 4, }],
  }
  p
}

///|
test "smf round trip" {
  let (bytes, report) = @convert.export_smf(demo())
  @debug.assert_eq(bytes.length() > 14, true)
  @debug.assert_eq(report.dropped.length() >= 2, true)
  let (back, import_report) = @convert.import_smf(bytes)
  @debug.assert_eq(back.notes.length(), 3)
  @debug.assert_eq(back.notes[0].midi, 74)
  @debug.assert_eq(import_report.preserved.length() > 0, true)
  let (empty, bad) = @convert.import_smf(b"not midi")
  @debug.assert_eq(empty.notes.length(), 0)
  @debug.assert_eq(bad.dropped.length(), 1)
  @debug.assert_eq(@convert.spelled_of_midi(60), "C4")
  @debug.assert_eq(@convert.spelled_of_midi(70), "A#4")
}

///|
fn smf_vlq(value : Int32) -> Array[Byte] {
  if value < 128 {
    return [value.to_byte()]
  }
  let head = smf_vlq(value / 128)
  head[head.length() - 1] = (head[head.length() - 1].to_int() | 128).to_byte()
  head + [(value % 128).to_byte()]
}

///|
fn smf_ascii(text : String) -> Array[Byte] {
  let bytes : Array[Byte] = []
  for ch in text {
    bytes.push(ch.to_int().to_byte())
  }
  bytes
}

///|
fn smf_meta(
  delta : Int32,
  meta_type : Int32,
  data : Array[Byte],
) -> Array[Byte] {
  smf_vlq(delta) + [0xFF, meta_type.to_byte()] + smf_vlq(data.length()) + data
}

///|
fn smf_event(delta : Int32, data : Array[Byte]) -> Array[Byte] {
  smf_vlq(delta) + data
}

///|
fn smf_chunk(tag : String, data : Array[Byte]) -> Array[Byte] {
  smf_ascii(tag) +
  [
    ((data.length() >> 24) & 0xff).to_byte(),
    ((data.length() >> 16) & 0xff).to_byte(),
    ((data.length() >> 8) & 0xff).to_byte(),
    (data.length() & 0xff).to_byte(),
  ] +
  data
}

///|
fn smf_header(format : Int32, division : Int32, count : Int32) -> Array[Byte] {
  smf_ascii("MThd") +
  [
    0,
    0,
    0,
    6,
    ((format >> 8) & 0xff).to_byte(),
    (format & 0xff).to_byte(),
    ((count >> 8) & 0xff).to_byte(),
    (count & 0xff).to_byte(),
    ((division >> 8) & 0xff).to_byte(),
    (division & 0xff).to_byte(),
  ]
}

///|
fn smf_file(format : Int32, tracks : Array[Array[Byte]]) -> Bytes {
  let mut bytes = smf_header(format, 480, tracks.length())
  for track in tracks {
    bytes = bytes + smf_chunk("MTrk", track + smf_meta(0, 0x2F, []))
  }
  Bytes::from_array(bytes)
}

///|
fn joined(items : Array[String]) -> String {
  @ir.join(items, "; ")
}

///|
test "smf format 1 import keeps tracks and conductor" {
  let conductor = smf_meta(0, 0x03, smf_ascii("Title")) +
    smf_meta(0, 0x58, [4, 2, 24, 8]) +
    smf_meta(0, 0x58, [3, 2, 24, 8]) +
    smf_meta(0, 0x51, [0x0F, 0x42, 0x40]) +
    smf_meta(0, 0x51, [0x07, 0xA1, 0x20]) +
    smf_meta(0, 0x06, smf_ascii("Intro")) +
    smf_meta(480, 0x51, [0x0F, 0x42, 0x40]) +
    smf_meta(0, 0x58, [5, 3, 24, 8]) +
    smf_meta(0, 0x01, smf_ascii("hello"))
  let piano = smf_meta(0, 0x03, smf_ascii("Piano")) +
    smf_meta(0, 0x04, smf_ascii("Grand")) +
    smf_event(0, [0xC0, 0]) +
    smf_meta(0, 0x59, [254, 0]) +
    smf_meta(0, 0x05, smf_ascii("sa")) +
    smf_event(0, [0x90, 60, 100]) +
    smf_event(480, [0x80, 60, 64]) +
    smf_event(0, [0xE0, 0, 64]) +
    smf_event(0, [0xE0, 0, 80]) +
    smf_meta(0, 0x05, smf_ascii("mi")) +
    smf_meta(0, 0x06, smf_ascii("Verse")) +
    smf_event(0, [0x90, 62, 90]) +
    smf_event(240, [0x80, 62, 64]) +
    smf_event(0, [0xB0, 64, 127]) +
    smf_event(0, [0xB0, 64, 0]) +
    smf_event(0, [0xB0, 7, 100]) +
    smf_event(0, [0xA0, 60, 10]) +
    smf_event(0, [0xD0, 10]) +
    smf_event(0, [0xF0, 2, 1, 2]) +
    smf_event(0, [0xC0, 5]) +
    smf_meta(0, 0x03, smf_ascii("Again")) +
    smf_meta(0, 0x04, smf_ascii("Other")) +
    smf_event(0, [0x80, 99, 64]) +
    smf_event(0, [0x90, 64, 90]) +
    smf_event(0, [0x90, 65, 80]) +
    smf_meta(240, 0x2F, [])
  let unnamed = smf_event(0, [0x91, 48, 80]) +
    smf_event(480, [0x81, 48, 64]) +
    smf_meta(0, 0x05, smf_ascii("lost"))
  let duplicate = smf_meta(0, 0x03, smf_ascii("Piano")) +
    smf_meta(0, 0x59, [255, 1]) +
    smf_event(0, [0x92, 50, 80]) +
    smf_event(480, [0x82, 50, 64])
  let renamed = smf_meta(0, 0x03, smf_ascii("Piano (track 3)")) +
    smf_event(0, [0x93, 52, 80]) +
    smf_event(480, [0x83, 52, 64])
  let empty = smf_meta(0, 0x03, smf_ascii("Empty"))
  let (back, report) = @convert.import_smf(
    smf_file(1, [conductor, piano, renamed, duplicate, unnamed, empty]),
  )
  @debug.assert_eq(back.title, "Title")
  @debug.assert_eq(back.bpm, 120.0)
  @debug.assert_eq(back.tempo_map.length(), 2)
  @debug.assert_eq(back.tempo_map[1].at, @ir.Rational::from_int(1))
  @debug.assert_eq(back.tempo_map[1].bpm, 60.0)
  @debug.assert_eq(back.meter_map.length(), 2)
  @debug.assert_eq(back.meter_map[0].beats, 3)
  @debug.assert_eq(back.meter_map[1].beats, 5)
  @debug.assert_eq(back.meter_map[1].unit, 8)
  @debug.assert_eq(back.notes.length(), 7)
  @debug.assert_eq(back.notes[0].midi, 48)
  @debug.assert_eq(back.notes[0].track, "Track 4")
  @debug.assert_eq(back.notes[3].midi, 60)
  @debug.assert_eq(back.notes[3].track, "Piano")
  @debug.assert_eq(back.notes[3].lyric, "sa")
  @debug.assert_eq(back.notes[4].midi, 62)
  @debug.assert_eq(back.notes[4].lyric, "mi")
  @debug.assert_eq(back.notes[4].cents, 50.0)
  @debug.assert_eq(back.notes[5].midi, 64)
  @debug.assert_eq(back.notes[5].duration, @ir.Rational::new(1, 480))
  @debug.assert_eq(back.notes[6].midi, 65)
  let mut labels = ""
  for entity in back.entities {
    labels = labels + entity.kind + ":" + entity.label + " "
    if entity.kind == "track" && entity.label == "Piano" {
      @debug.assert_eq(entity.attr("channel"), "1")
      @debug.assert_eq(entity.attr("program"), "0")
      @debug.assert_eq(entity.attr("instrument"), "Grand")
    }
    if entity.kind == "key-signature" && entity.attr("track") == "Piano" {
      @debug.assert_eq(entity.attr("fifths"), "-2")
      @debug.assert_eq(entity.attr("mode"), "major")
    }
  }
  @debug.assert_eq(contains_xml(labels, "track:Track 4"), true)
  @debug.assert_eq(contains_xml(labels, "track:Piano (track 3)"), true)
  @debug.assert_eq(
    contains_xml(labels, "track:Piano (track 3) (track 3)"),
    true,
  )
  @debug.assert_eq(contains_xml(labels, "track:Empty"), true)
  @debug.assert_eq(contains_xml(labels, "section:Intro"), true)
  @debug.assert_eq(contains_xml(labels, "section:Verse"), true)
  @debug.assert_eq(contains_xml(labels, "pedal:sustain"), true)
  let dropped = joined(report.dropped)
  for
    name in [
      "text meta", "control change 7", "poly aftertouch", "channel aftertouch", "sysex events",
      "program changes after the first in a track", "track name changes", "instrument name changes",
      "note-off without note-on", "lyrics without a following note",
    ] {
    @debug.assert_eq(contains_xml(dropped, name), true)
  }
  let transformed = joined(report.transformed)
  for
    name in [
      "unnamed tracks numbered", "duplicate track name made unique", "unclosed notes closed at the last event",
      "pitch bend to cents",
    ] {
    @debug.assert_eq(contains_xml(transformed, name), true)
  }
  let preserved = joined(report.preserved)
  for
    name in [
      "title", "track names", "notes", "tempo map", "meter map", "lyrics", "pedal",
      "markers", "key signatures", "program and instrument name",
    ] {
    @debug.assert_eq(contains_xml(preserved, name), true)
  }
}

///|
test "smf format 0 and first-track notes" {
  let track = smf_meta(0, 0x03, smf_ascii("Song")) +
    smf_meta(0, 0x04, smf_ascii("Grand")) +
    smf_event(0, [0xC0, 0]) +
    smf_meta(0, 0x02, smf_ascii("me")) +
    smf_event(0, [0x90, 60, 100]) +
    smf_event(0, [0x91, 48, 80]) +
    smf_event(480, [0x80, 60, 64]) +
    smf_event(0, [0x81, 48, 64]) +
    smf_meta(480, 0x51, [0x0F, 0x42, 0x40])
  let (back, report) = @convert.import_smf(smf_file(0, [track]))
  @debug.assert_eq(back.title, "Song")
  @debug.assert_eq(back.bpm, 120.0)
  @debug.assert_eq(back.tempo_map.length(), 1)
  @debug.assert_eq(back.notes.length(), 2)
  @debug.assert_eq(back.notes[0].track, "Channel1")
  @debug.assert_eq(back.notes[1].track, "Channel0")
  @debug.assert_eq(
    contains_xml(joined(report.dropped), "program changes"),
    true,
  )
  @debug.assert_eq(
    contains_xml(joined(report.dropped), "instrument name"),
    true,
  )
  @debug.assert_eq(contains_xml(joined(report.dropped), "copyright meta"), true)
  // A format 1 file whose first track carries notes keeps
  // that track's name as a track name.
  let first = smf_meta(0, 0x03, smf_ascii("Lead")) +
    smf_event(0, [0x90, 60, 100]) +
    smf_event(480, [0x80, 60, 64])
  let (lead, _) = @convert.import_smf(smf_file(1, [first]))
  @debug.assert_eq(lead.title, "Imported MIDI")
  @debug.assert_eq(lead.notes[0].track, "Lead")
  // An unclosed note at the very end still gets a duration.
  let last = smf_event(0, [0x90, 60, 100])
  let (closed, _) = @convert.import_smf(smf_file(1, [last]))
  @debug.assert_eq(closed.notes[0].track, "Track 0")
  @debug.assert_eq(closed.notes[0].duration, @ir.Rational::new(1, 480))
}

///|
test "smf import rejects and names problems" {
  let good = smf_file(1, [
    smf_event(0, [0x90, 60, 100]) + smf_event(480, [0x80, 60, 64]),
  ])
  let (_, bad_magic) = @convert.import_smf(b"not midi at all, really")
  @debug.assert_eq(bad_magic.dropped[0], "unreadable file")
  let (_, format2) = @convert.import_smf(mutated(good, 9, 2))
  @debug.assert_eq(format2.dropped[0], "unsupported SMF format 2")
  let smpte = mutated(mutated(good, 12, 0xE7), 13, 0x28)
  let (_, smpte_report) = @convert.import_smf(smpte)
  @debug.assert_eq(smpte_report.dropped[0], "SMPTE division")
  let (_, zero_division) = @convert.import_smf(
    mutated(mutated(good, 12, 0), 13, 0),
  )
  @debug.assert_eq(zero_division.dropped[0], "unreadable file")
  let (_, short_header) = @convert.import_smf(mutated(good, 7, 5))
  @debug.assert_eq(short_header.dropped[0], "unreadable file")
  let (_, count_mismatch) = @convert.import_smf(mutated(good, 11, 2))
  @debug.assert_eq(count_mismatch.dropped[0], "unreadable file")
  let truncated = Bytes::from_array(
    smf_header(1, 480, 1) + smf_ascii("MTrk") + [0, 0, 1, 0, 0, 0x90],
  )
  let (_, truncated_report) = @convert.import_smf(truncated)
  @debug.assert_eq(truncated_report.dropped[0], "unreadable file")
  let malformed = Bytes::from_array(
    smf_header(1, 480, 1) + smf_chunk("MTrk", smf_event(0, [0x90, 60])),
  )
  let (_, malformed_report) = @convert.import_smf(malformed)
  @debug.assert_eq(malformed_report.dropped[0], "unreadable file")
  // Unknown chunks are skipped and named; trailing bytes too.
  let with_unknown = Bytes::from_array(
    smf_header(1, 480, 1) +
    smf_chunk("Xtra", [1, 2, 3]) +
    smf_chunk(
      "MTrk",
      smf_event(0, [0x90, 60, 100]) +
      smf_event(480, [0x80, 60, 64]) +
      smf_meta(0, 0x2F, []),
    ) +
    [0],
  )
  let (back, report) = @convert.import_smf(with_unknown)
  @debug.assert_eq(back.notes.length(), 1)
  @debug.assert_eq(
    contains_xml(joined(report.dropped), "unknown chunk Xtra"),
    true,
  )
  @debug.assert_eq(contains_xml(joined(report.dropped), "trailing bytes"), true)
  // Malformed and unhandled meta events are named.
  let metas = smf_meta(0, 0x51, [1, 2]) +
    smf_meta(0, 0x51, [0, 0, 0]) +
    smf_meta(0, 0x58, [0, 2, 24, 8]) +
    smf_meta(0, 0x58, [3, 8, 24, 8]) +
    smf_meta(0, 0x59, [0, 2]) +
    smf_meta(0, 0x59, [0]) +
    smf_meta(0, 0x00, [0, 1]) +
    smf_meta(0, 0x07, smf_ascii("cue")) +
    smf_meta(0, 0x20, [0]) +
    smf_meta(0, 0x21, [0]) +
    smf_meta(0, 0x54, [0, 0, 0, 0, 0]) +
    smf_meta(0, 0x7F, [1]) +
    smf_meta(0, 0x10, [1])
  let (_, meta_report) = @convert.import_smf(smf_file(1, [metas]))
  let dropped = joined(meta_report.dropped)
  for
    name in [
      "malformed tempo meta", "malformed meter meta", "malformed key signature meta",
      "sequence number meta", "cue point meta", "channel prefix meta", "MIDI port meta",
      "SMPTE offset meta", "sequencer-specific meta", "meta event 16",
    ] {
    @debug.assert_eq(contains_xml(dropped, name), true)
  }
}

///|
test "smf format 1 export round trip" {
  let mut p = demo()
  p = {
    ..p,
    title: "さくら",
    notes: p.notes +
    [
      @ir.Note::new(
        id="n4",
        track="",
        start=@ir.Rational::from_int(4),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60,
      ),
    ],
    entities: [
      {
        id: "track-Melody",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Melody",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("channel", "2"),
          ("program", "10"),
          ("instrument", "Grand Piano"),
          ("pan", "-0.5"),
        ],
      },
      {
        id: "track-Bass",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Bass",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [],
      },
      {
        id: "s1",
        plane: @ir.Plane::Structure,
        kind: "section",
        label: "Intro",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [],
      },
      {
        id: "k1",
        plane: @ir.Plane::Presentation,
        kind: "key-signature",
        label: "-1",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("track", "Melody"), ("fifths", "-1"), ("mode", "minor")],
      },
      {
        id: "k2",
        plane: @ir.Plane::Presentation,
        kind: "key-signature",
        label: "x",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("fifths", "x"), ("mode", "major")],
      },
      {
        id: "p1",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "sustain",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("state", "down"), ("track", "Bass")],
      },
      {
        id: "p2",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "sustain",
        start: @ir.Rational::from_int(2),
        duration: @ir.Rational::from_int(0),
        attrs: [("state", "up")],
      },
      {
        id: "g1",
        plane: @ir.Plane::Body,
        kind: "gesture",
        label: "arc",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(1),
        attrs: [],
      },
    ],
    links: [{ from_id: "n1", to_id: "n2", kind: "derives", }],
    automation: [
      {
        at: @ir.Rational::from_int(0),
        param: "volume",
        value: 0.5,
        interp: "linear",
      },
    ],
  }
  let (bytes, report) = @convert.export_smf(p)
  @debug.assert_eq(bytes[8], 0)
  @debug.assert_eq(bytes[9], 1)
  @debug.assert_eq(bytes[11], 4)
  let dropped = joined(report.dropped)
  for
    name in [
      "entities other than track, pedal, section and key signature", "track attributes other than channel, program and instrument",
      "articulation", "choices", "opaque payloads", "automation", "links",
    ] {
    @debug.assert_eq(contains_xml(dropped, name), true)
  }
  let (back, _) = @convert.import_smf(bytes)
  @debug.assert_eq(back.title, "さくら")
  @debug.assert_eq(back.notes.length(), 4)
  @debug.assert_eq(back.notes[0].track, "Melody")
  @debug.assert_eq(back.notes[0].lyric, "sa")
  @debug.assert_eq(back.notes[2].track, "Bass")
  @debug.assert_eq(back.notes[3].track, "Main")
  @debug.assert_eq(back.meter_map.length(), 1)
  @debug.assert_eq(back.tempo_map.length(), 2)
  let mut saw_melody = false
  let mut saw_section = false
  let mut keys = 0
  let mut pedals = 0
  for entity in back.entities {
    if entity.kind == "track" && entity.label == "Melody" {
      saw_melody = true
      @debug.assert_eq(entity.attr("channel"), "2")
      @debug.assert_eq(entity.attr("program"), "10")
      @debug.assert_eq(entity.attr("instrument"), "Grand Piano")
    }
    if entity.kind == "section" && entity.label == "Intro" {
      saw_section = true
    }
    if entity.kind == "key-signature" {
      keys = keys + 1
    }
    if entity.kind == "pedal" {
      pedals = pedals + 1
    }
  }
  @debug.assert_eq(saw_melody, true)
  @debug.assert_eq(saw_section, true)
  @debug.assert_eq(keys, 2)
  @debug.assert_eq(pedals, 2)
  // An empty project is a conductor track alone.
  let (empty_bytes, _) = @convert.export_smf(@ir.Project::empty("Empty"))
  @debug.assert_eq(empty_bytes[11], 1)
  let (empty_back, _) = @convert.import_smf(empty_bytes)
  @debug.assert_eq(empty_back.title, "Empty")
  @debug.assert_eq(empty_back.notes.length(), 0)
  // Invalid channel and program attributes fall back.
  let mut odd = @ir.Project::empty("Odd")
  odd = {
    ..odd,
    notes: [
      @ir.Note::new(
        id="n1",
        track="A",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60,
      ),
      @ir.Note::new(
        id="n2",
        track="B",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="D4",
        midi=62,
      ),
      @ir.Note::new(
        id="n3",
        track="C",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="E4",
        midi=64,
      ),
    ],
    entities: [
      {
        id: "track-A",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "A",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("channel", "99"), ("program", "200")],
      },
      {
        id: "track-B",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "B",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("channel", "x")],
      },
    ],
    registries: [
      {
        id: "koto",
        kind: @ir.RegistryKind::Instrument,
        name: "Koto",
        state: "",
      },
    ],
  }
  let (odd_bytes, odd_report) = @convert.export_smf(odd)
  @debug.assert_eq(contains_xml(joined(odd_report.dropped), "registries"), true)
  let (odd_back, _) = @convert.import_smf(odd_bytes)
  for entity in odd_back.entities {
    if entity.kind == "track" && entity.label == "A" {
      @debug.assert_eq(entity.attr("channel"), "1")
      @debug.assert_eq(entity.attr("program"), "")
    }
    if entity.kind == "track" && entity.label == "B" {
      @debug.assert_eq(entity.attr("channel"), "2")
    }
    if entity.kind == "track" && entity.label == "C" {
      @debug.assert_eq(entity.attr("channel"), "3")
    }
  }
  // A note outside the midi range cannot be encoded.
  let mut invalid = @ir.Project::empty("Invalid")
  invalid = {
    ..invalid,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=200,
      ),
    ],
  }
  let (invalid_bytes, _) = @convert.export_smf(invalid)
  @debug.assert_eq(invalid_bytes.length(), 0)
}

///|
test "musicxml round trip" {
  let (xml, report) = @convert.export_musicxml(demo())
  @debug.assert_eq(report.format, "MusicXML")
  let (back, _) = @convert.import_musicxml(xml)
  // two parts flattened: melody notes then bass note
  @debug.assert_eq(back.notes.length(), 3)
  @debug.assert_eq(back.notes[0].spelled, "D5")
  @debug.assert_eq(back.notes[0].lyric, "sa")
  @debug.assert_eq(back.notes[1].spelled, "Bb4")
  @debug.assert_eq(back.notes[1].midi, 70)
}

///|
test "more converter branches" {
  let mut p = demo()
  p = {
    ..p,
    registries: [
      {
        id: "koto",
        kind: @ir.RegistryKind::Instrument,
        name: "Koto",
        state: "",
      },
    ],
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="F#4",
        midi=66,
      ),
      @ir.Note::new(
        id="n2",
        track="Melody",
        start=@ir.Rational::from_int(1),
        duration=@ir.Rational::from_int(1),
        spelled="C",
        midi=60,
      ),
    ],
  }
  let (_, report) = @convert.export_smf(p)
  @debug.assert_eq(report.dropped.length() >= 3, true)
  let (xml, _) = @convert.export_musicxml(p)
  let (back, _) = @convert.import_musicxml(xml)
  @debug.assert_eq(back.notes[0].spelled, "F#4")
  let (imported, _) = @convert.import_musicxml(
    "<score-partwise><part><measure><note><pitch><step>E</step><octave>4</octave></pitch><duration>480</duration></note><note><pitch><step>X</step><octave>4</octave></pitch><duration>480</duration></note></measure></part></score-partwise>",
  )
  @debug.assert_eq(imported.notes.length(), 2)
  @debug.assert_eq(imported.notes[0].midi, 64)
}

///|
test "smf note-on velocity zero closes the note" {
  // Format 0, PPQ 480: note on C4, then note on velocity 0
  // one beat later instead of a note off.
  let bytes = Bytes::from_array([
    b'M', b'T', b'h', b'd', 0, 0, 0, 6, 0, 0, 0, 1, 0x01, 0xE0, b'M', b'T', b'r',
    b'k', 0, 0, 0, 13, 0, 0x90, 60, 100, 0x83, 0x60, 0x90, 60, 0, 0, 0xFF, 0x2F,
    0,
  ])
  let (back, _) = @convert.import_smf(bytes)
  @debug.assert_eq(back.notes.length(), 1)
  @debug.assert_eq(back.notes[0].midi, 60)
  @debug.assert_eq(back.notes[0].duration, @ir.Rational::from_int(1))
}

///|
test "musicxml defensive branches" {
  // A spelled pitch with no octave digit exports as octave 4.
  let mut p = demo()
  p = {
    ..p,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C#",
        midi=61,
      ),
    ],
  }
  let (xml, _) = @convert.export_musicxml(p)
  let (back, _) = @convert.import_musicxml(xml)
  @debug.assert_eq(back.notes[0].spelled, "C#4")
  // Steps G, A and B.
  let (imported, _) = @convert.import_musicxml(
    "<score-partwise><part><measure><note><pitch><step>G</step><octave>4</octave></pitch><duration>480</duration></note><note><pitch><step>A</step><octave>4</octave></pitch><duration>480</duration></note><note><pitch><step>B</step><octave>4</octave></pitch><duration>480</duration></note></measure></part></score-partwise>",
  )
  @debug.assert_eq(imported.notes[0].midi, 67)
  @debug.assert_eq(imported.notes[1].midi, 69)
  @debug.assert_eq(imported.notes[2].midi, 71)
  // Malformed input is named, not half-read.
  let (short, short_report) = @convert.import_musicxml("<note>x")
  @debug.assert_eq(short.notes.length(), 0)
  @debug.assert_eq(short_report.dropped.length(), 1)
}

///|
fn rich_demo() -> @ir.Project {
  let mut p = demo()
  p = {
    ..p,
    title: "Rich & <Demo> さくら",
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::new(1, 100),
        duration=@ir.Rational::new(1, 2),
        spelled="Bb4",
        midi=70,
        cents=30.0,
        velocity=100,
        articulation="staccato",
        lyric="sa",
      ),
      @ir.Note::new(
        id="n2",
        track="Bass",
        start=@ir.Rational::from_int(2),
        duration=@ir.Rational::from_int(2),
        spelled="D3",
        midi=50,
        velocity=80,
      ),
    ],
    entities: [
      {
        id: "t1",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Melody",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("instrument", "koto"), ("pan", "-1"), ("volume", "0.8")],
      },
      {
        id: "s1",
        plane: @ir.Plane::Structure,
        kind: "section",
        label: "chorus",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(4),
        attrs: [("form", "AABA")],
      },
      {
        id: "a1",
        plane: @ir.Plane::Sound,
        kind: "audio-clip",
        label: "tape",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("file", "tape.wav"), ("channels", "2")],
      },
      {
        id: "p1",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "sustain",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("state", "down")],
      },
      {
        id: "p2",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "sustain",
        start: @ir.Rational::from_int(2),
        duration: @ir.Rational::from_int(0),
        attrs: [("state", "up")],
      },
      {
        id: "g1",
        plane: @ir.Plane::Body,
        kind: "gesture",
        label: "arc",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(1),
        attrs: [],
      },
    ],
    registries: [
      {
        id: "dev1",
        kind: @ir.RegistryKind::Device,
        name: "Surge XT",
        state: "org.surge-synth-team.surge-xt",
      },
      {
        id: "koto",
        kind: @ir.RegistryKind::Instrument,
        name: "Koto",
        state: "",
      },
    ],
    opaque_items: [
      { id: "o1", format: "vst3-state", payload: "aGVsbG8=", },
      { id: "o2", format: "rights-xml", payload: "reserved", },
    ],
    tempo_map: [{ at: @ir.Rational::from_int(4), bpm: 72.0, }],
    meter_map: [
      { at: @ir.Rational::from_int(0), beats: 3, unit: 4, },
      { at: @ir.Rational::from_int(12), beats: 5, unit: 8, },
    ],
    automation: [
      {
        at: @ir.Rational::from_int(0),
        param: "volume",
        value: 0.2,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(4),
        param: "volume",
        value: 0.9,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(0),
        param: "pan",
        value: -0.5,
        interp: "step",
      },
      {
        at: @ir.Rational::from_int(2),
        param: "pitch-bend",
        value: 2.0,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(0),
        param: "cutoff",
        value: 800.0,
        interp: "linear",
      },
    ],
  }
  p
}

///|
test "dawproject round trip" {
  let (bytes, report) = @convert.export_dawproject(rich_demo())
  @debug.assert_eq(report.format, "DAWproject")
  @debug.assert_eq(bytes[0], b'P')
  @debug.assert_eq(bytes[1], b'K')
  // The boundary is named: spelling, lyrics, articulation,
  // cents, instrument identity, choices, links, unknown
  // automation and non-plug-in opaque payloads drop.
  @debug.assert_eq(report.dropped.length() >= 6, true)
  let (xml, _) = @convert.export_dawproject_xml(rich_demo())
  @debug.assert_eq(xml.length() > 500, true)
  let (back, import_report) = @convert.import_dawproject(bytes)
  @debug.assert_eq(back.title, "Rich & <Demo> さくら")
  @debug.assert_eq(back.bpm, 112.0)
  @debug.assert_eq(back.notes.length(), 2)
  @debug.assert_eq(back.notes[0].track, "Melody")
  @debug.assert_eq(back.notes[0].midi, 70)
  @debug.assert_eq(back.notes[0].velocity, 100)
  @debug.assert_eq(back.notes[0].start, @ir.Rational::new(1, 100))
  @debug.assert_eq(back.notes[1].track, "Bass")
  @debug.assert_eq(back.tempo_map.length(), 1)
  @debug.assert_eq(back.tempo_map[0].bpm, 72.0)
  @debug.assert_eq(back.meter_map.length(), 2)
  @debug.assert_eq(back.meter_map[0].beats, 3)
  @debug.assert_eq(back.meter_map[1].beats, 5)
  @debug.assert_eq(back.meter_map[1].unit, 8)
  // volume x2, pan, pitch-bend; cutoff dropped by name
  @debug.assert_eq(back.automation.length(), 4)
  @debug.assert_eq(back.automation[0].param, "volume")
  @debug.assert_eq(back.automation[0].value, 0.2)
  @debug.assert_eq(back.automation[2].param, "pan")
  @debug.assert_eq(back.automation[2].value, -0.5)
  @debug.assert_eq(back.automation[3].param, "pitch-bend")
  // track pan/volume, section marker, audio clip, pedals
  let mut kinds = ""
  for entity in back.entities {
    kinds = kinds + entity.kind + ":" + entity.label + " "
    if entity.kind == "track" && entity.label == "Melody" {
      @debug.assert_eq(entity.attr("pan"), "-1")
      @debug.assert_eq(entity.attr("volume"), "0.8")
    }
    if entity.kind == "audio-clip" {
      @debug.assert_eq(entity.attr("file"), "tape.wav")
    }
  }
  @debug.assert_eq(kinds.length() > 20, true)
  @debug.assert_eq(back.registries.length(), 1)
  @debug.assert_eq(back.registries[0].name, "Surge XT")
  @debug.assert_eq(back.opaque_items.length(), 1)
  @debug.assert_eq(back.opaque_items[0].format, "vst3-state")
  @debug.assert_eq(back.opaque_items[0].payload, "aGVsbG8=")
  @debug.assert_eq(import_report.preserved.length() > 0, true)
}

///|
test "dawproject empty and unreadable" {
  let (bytes, _) = @convert.export_dawproject(@ir.Project::empty("Empty"))
  let (back, _) = @convert.import_dawproject(bytes)
  @debug.assert_eq(back.title, "Empty")
  @debug.assert_eq(back.notes.length(), 0)
  let (bad, bad_report) = @convert.import_dawproject(b"not a zip")
  @debug.assert_eq(bad.notes.length(), 0)
  @debug.assert_eq(bad_report.dropped.length() >= 1, true)
  let (bad_xml, bad_xml_report) = @convert.import_dawproject_xml("<html/>")
  @debug.assert_eq(bad_xml.notes.length(), 0)
  @debug.assert_eq(bad_xml_report.dropped[0], "unreadable file")
}

///|
fn mutated(bytes : Bytes, at : Int32, value : Byte) -> Bytes {
  let copy : Array[Byte] = []
  for i in 0..<bytes.length() {
    copy.push(if i == at { value } else { bytes[i] })
  }
  Bytes::from_array(copy)
}

///|
fn find_bytes(bytes : Bytes, pattern : Array[Byte]) -> Int32 {
  let mut found = -1
  for i in 0..<=(bytes.length() - pattern.length()) {
    let mut ok = true
    for j in 0..<pattern.length() {
      if bytes[i + j] != pattern[j] {
        ok = false
      }
    }
    if ok && found < 0 {
      found = i
    }
  }
  found
}

///|
test "dawproject unreadable deflated entries are named" {
  let (bytes, _) = @convert.export_dawproject(rich_demo())
  // Central directory header PK\x01\x02, compression method
  // at +10: mark the stored project.xml as deflated, so
  // its bytes are not a DEFLATE stream.
  let central = find_bytes(bytes, [b'P', b'K', 1, 2])
  @debug.assert_eq(central > 0, true)
  let (back, report) = @convert.import_dawproject(
    mutated(bytes, central + 10, 8),
  )
  @debug.assert_eq(back.notes.length(), 0)
  @debug.assert_eq(
    contains_xml(
      joined(report.dropped),
      "unreadable deflated zip entry project.xml",
    ),
    true,
  )
  // Corrupt one byte of project.xml data: CRC mismatch.
  let xml_at = find_bytes(bytes, [b'<', b'?', b'x', b'm', b'l'])
  let (_, crc_report) = @convert.import_dawproject(
    mutated(bytes, xml_at + 10, b'X'),
  )
  @debug.assert_eq(crc_report.dropped.length() >= 1, true)
}

///|
test "dawproject import of another DAW's shape" {
  // Shape follows the Bitwig Studio 5.0 example in the
  // DAWproject specification: CLAP device with a state
  // file, an audio clip with warps, a clip launcher scene.
  let xml = "<Project version=\"1.0\">" +
    "<Application name=\"Bitwig Studio\" version=\"5.0\"/>" +
    "<Transport><Tempo value=\"149\" id=\"id0\" name=\"Tempo\"/>" +
    "<TimeSignature denominator=\"4\" numerator=\"4\" id=\"id1\"/></Transport>" +
    "<Structure>" +
    "<Track contentType=\"notes\" loaded=\"true\" id=\"id2\" name=\"Bass\">" +
    "<Channel audioChannels=\"2\" destination=\"id15\" role=\"regular\" solo=\"false\" id=\"id3\">" +
    "<Devices><ClapPlugin deviceID=\"org.surge-synth-team.surge-xt\" deviceName=\"Surge XT\" deviceRole=\"instrument\" loaded=\"true\" id=\"id7\" name=\"Surge XT\">" +
    "<Parameters><RealParameter value=\"0.5\" id=\"id40\" name=\"Cutoff\"/></Parameters>" +
    "<Enabled value=\"true\" id=\"id8\" name=\"On/Off\"/>" +
    "<State path=\"plugins/abc.clap-preset\"/></ClapPlugin></Devices>" +
    "<Mute value=\"false\" id=\"id6\" name=\"Mute\"/>" +
    "<Pan value=\"0.5\" id=\"id5\" name=\"Pan\"/>" +
    "<Volume value=\"0.65914\" id=\"id4\" name=\"Volume\"/>" +
    "</Channel></Track>" +
    "<Track contentType=\"audio notes\" loaded=\"true\" id=\"id14\" name=\"Master\">" +
    "<Channel audioChannels=\"2\" role=\"master\" solo=\"false\" id=\"id15\">" +
    "<Pan value=\"0.5\" id=\"id17\" name=\"Pan\"/>" +
    "<Volume value=\"1\" id=\"id16\" name=\"Volume\"/>" +
    "</Channel></Track></Structure>" +
    "<Arrangement id=\"id19\"><Lanes timeUnit=\"beats\" id=\"id20\">" +
    "<Lanes track=\"id2\" id=\"id21\"><Clips id=\"id22\">" +
    "<Clip time=\"0\" duration=\"8\" playStart=\"0\"><Notes id=\"id23\">" +
    "<Note time=\"0\" duration=\"0.25\" channel=\"0\" key=\"65\" vel=\"0.787402\" rel=\"0.787402\"/>" +
    "<Note time=\"1.5\" duration=\"2.5\" channel=\"0\" key=\"53\" vel=\"0.5\" rel=\"0.5\"/>" +
    "</Notes></Clip>" +
    "<Clip time=\"8\" duration=\"8\" playStart=\"0\" name=\"Loop\">" +
    "<Warps contentTimeUnit=\"seconds\" timeUnit=\"beats\" id=\"id28\">" +
    "<Audio algorithm=\"stretch\" channels=\"2\" duration=\"2.82\" sampleRate=\"48000\" id=\"id27\">" +
    "<File path=\"audio/Loop.wav\"/></Audio>" +
    "<Warp time=\"0\" contentTime=\"0\"/></Warps></Clip>" +
    "</Clips></Lanes></Lanes>" +
    "<Markers id=\"id30\"><Marker time=\"4\" name=\"Drop\"/></Markers>" +
    "</Arrangement>" +
    "<Scenes><Scene><Lanes><ClipSlot track=\"id2\"/></Lanes></Scene></Scenes>" +
    "</Project>"
  let (back, report) = @convert.import_dawproject_xml(xml)
  @debug.assert_eq(back.bpm, 149.0)
  @debug.assert_eq(back.notes.length(), 2)
  @debug.assert_eq(back.notes[0].track, "Bass")
  @debug.assert_eq(back.notes[0].midi, 65)
  @debug.assert_eq(back.notes[0].velocity, 100)
  @debug.assert_eq(back.notes[1].start, @ir.Rational::new(3, 2))
  @debug.assert_eq(back.registries.length(), 1)
  @debug.assert_eq(back.registries[0].state, "org.surge-synth-team.surge-xt")
  let mut saw_section = false
  let mut saw_audio = false
  let mut saw_track = false
  for entity in back.entities {
    if entity.kind == "section" && entity.label == "Drop" {
      saw_section = true
    }
    if entity.kind == "audio-clip" && entity.attr("file") == "Loop.wav" {
      saw_audio = true
    }
    if entity.kind == "track" && entity.label == "Bass" {
      saw_track = true
    }
  }
  @debug.assert_eq(saw_section, true)
  @debug.assert_eq(saw_audio, true)
  @debug.assert_eq(saw_track, true)
  // warping and scenes drop by name; plug-in parameters
  // are carried by name and value
  @debug.assert_eq(report.dropped.length(), 2)
}

///|
test "dawproject defensive branches" {
  // Quotes in names, two- and four-byte UTF-8 in the title.
  let mut p = @ir.Project::empty("Café 𝄞 \"quoted\"")
  p = {
    ..p,
    notes: [
      @ir.Note::new(
        id="n1",
        track="A \"B\"",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60,
      ),
    ],
    entities: [
      {
        id: "a1",
        plane: @ir.Plane::Sound,
        kind: "audio-clip",
        label: "tape",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("file", "tape.wav")],
      },
    ],
  }
  let (bytes, _) = @convert.export_dawproject(p)
  let (back, _) = @convert.import_dawproject(bytes)
  @debug.assert_eq(back.title, "Café 𝄞 \"quoted\"")
  @debug.assert_eq(back.notes[0].track, "A \"B\"")
  // Unknown and bare ampersands survive unescaping; a
  // missing tempo value falls back; an unclosed Points and
  // an unmapped parameter are reported, not fatal.
  let (odd, odd_report) = @convert.import_dawproject_xml(
    "<Project version=\"1.0\"><Transport><Tempo id=\"id0\"/></Transport>" +
    "<Arrangement><Markers><Marker time=\"0\" name=\"a &bogus; b\"/>" +
    "<Marker time=\"4\" name=\"x & y\"/></Markers>" +
    "<Lanes track=\"id9\"><Points><Target parameter=\"id99\"/>" +
    "<RealPoint time=\"0\" value=\"1\"/></Lanes></Arrangement></Project>",
  )
  @debug.assert_eq(odd.bpm, 120.0)
  @debug.assert_eq(odd.entities.length(), 2)
  @debug.assert_eq(odd.entities[0].label, "a &bogus; b")
  @debug.assert_eq(odd.entities[1].label, "x & y")
  @debug.assert_eq(odd_report.dropped.length(), 1)
  // Unterminated attribute and tag.
  let (broken, _) = @convert.import_dawproject_xml(
    "<Project><Transport><Tempo value=\"120",
  )
  @debug.assert_eq(broken.bpm, 120.0)
  // Audio clip without a name falls back to the file name.
  let (unnamed, _) = @convert.import_dawproject_xml(
    "<Project><Structure><Track id=\"id2\" name=\"T\">" +
    "<Channel role=\"regular\" id=\"id3\"/></Track></Structure>" +
    "<Arrangement><Lanes><Lanes track=\"id2\"><Clips>" +
    "<Clip time=\"0\" duration=\"4\"><Audio channels=\"1\" id=\"id8\">" +
    "<File path=\"audio/loop.wav\"/></Audio></Clip>" +
    "</Clips></Lanes></Lanes></Arrangement></Project>",
  )
  @debug.assert_eq(unnamed.entities.length(), 2)
  @debug.assert_eq(unnamed.entities[1].label, "loop.wav")
}

///|
test "dawproject zip structure problems are named" {
  let (bytes, _) = @convert.export_dawproject(rich_demo())
  let central = find_bytes(bytes, [b'P', b'K', 1, 2])
  // Corrupt central directory signature.
  let (_, r1) = @convert.import_dawproject(mutated(bytes, central + 2, 9))
  @debug.assert_eq(r1.dropped.length() >= 1, true)
  // Local header offset pointing outside the file.
  let (_, r2) = @convert.import_dawproject(mutated(bytes, central + 42, 0xFF))
  @debug.assert_eq(r2.dropped.length() >= 1, true)
  // Entry size claiming more than the file holds.
  let (_, r3) = @convert.import_dawproject(mutated(bytes, central + 22, 0xFF))
  @debug.assert_eq(r3.dropped.length() >= 1, true)
  // A metadata.xml marked deflated but stored beside a
  // readable project.xml: the project still imports and
  // the problem is named.
  let second = central + 46 + 11
  @debug.assert_eq(bytes[second], b'P')
  let (back, r4) = @convert.import_dawproject(mutated(bytes, second + 10, 8))
  @debug.assert_eq(back.notes.length(), 2)
  @debug.assert_eq(r4.dropped.length(), 1)
}

///|
fn crc32_of(bytes : Array[Byte]) -> UInt32 {
  let mut crc : UInt32 = 4294967295U
  for byte in bytes {
    crc = crc ^ byte.to_int().reinterpret_as_uint()
    for _ in 0..<8 {
      crc = if (crc & 1U) != 0U { (crc >> 1) ^ 3988292384U } else { crc >> 1 }
    }
  }
  crc ^ 4294967295U
}

///|
test "dawproject binary plug-in state survives as text" {
  // A state file whose last byte is a truncated UTF-8
  // sequence: the byte is kept as a code point rather than
  // dropped. The CRC fields are repaired so the entry is
  // otherwise a valid stored entry, as another DAW would
  // write it.
  let (bytes, _) = @convert.export_dawproject(rich_demo())
  let payload_at = find_bytes(bytes, [
    b'a', b'G', b'V', b's', b'b', b'G', b'8', b'=',
  ])
  @debug.assert_eq(payload_at > 0, true)
  let data : Array[Byte] = [b'a', b'G', b'V', b's', b'b', b'G', b'8', 0xC3]
  let crc = crc32_of(data)
  let copy : Array[Byte] = []
  for i in 0..<bytes.length() {
    copy.push(bytes[i])
  }
  copy[payload_at + 7] = 0xC3
  // Local header of the plug-in entry and its central
  // directory record both carry the CRC.
  let name_at = find_bytes(bytes, [
    b'p', b'l', b'u', b'g', b'i', b'n', b's', b'/',
  ])
  let local_at = name_at - 30
  for k in 0..<4 {
    let byte = ((crc >> (k * 8)) & 255U).reinterpret_as_int().to_byte()
    copy[local_at + 14 + k] = byte
  }
  let mut central = find_bytes(bytes, [b'P', b'K', 1, 2])
  let mut found_central = -1
  while central >= 0 && found_central < 0 {
    let name_length = bytes[central + 28].to_int()
    if name_length == 21 {
      found_central = central
    } else {
      central = central + 46 + name_length
    }
  }
  @debug.assert_eq(found_central > 0, true)
  for k in 0..<4 {
    let byte = ((crc >> (k * 8)) & 255U).reinterpret_as_int().to_byte()
    copy[found_central + 16 + k] = byte
  }
  let (back, _) = @convert.import_dawproject(Bytes::from_array(copy))
  @debug.assert_eq(back.opaque_items.length(), 1)
  @debug.assert_eq(back.opaque_items[0].payload.length(), 8)
}

///|
test "xml escaping keeps astral characters and entities" {
  let p = @ir.Project::empty("Café 𝄞")
  let (xml, _) = @convert.export_musicxml(p)
  let mut found = false
  for i in 0..<xml.length() {
    if xml[i:i + 2] == "𝄞" {
      found = true
    }
  }
  @debug.assert_eq(found, true)
  let (odd, _) = @convert.import_dawproject_xml(
    "<Project><Arrangement><Markers>" +
    "<Marker time=\"0\" name=\"a &zz; b\"/>" +
    "<Marker time=\"4\" name=\"it&apos;s\"/>" +
    "</Markers></Arrangement></Project>",
  )
  @debug.assert_eq(odd.entities[0].label, "a &zz; b")
  @debug.assert_eq(odd.entities[1].label, "it's")
}

///|
test "dawproject carries an attached plug-in" {
  let mut project = demo()
  project = @plugin.attach(project, {
    instance_id: "nekobi1",
    track: "Bass",
    descriptor: {
      format: @plugin.Format::Clap,
      id: "studio.kx.distrho.Nekobi",
      name: "Nekobi",
      vendor: "Sean Bolton, falkTX",
      version: "",
    },
    state: b"\x00\x01state\xff",
    parameters: [
      {
        parameter: {
          id: 2U,
          name: "Cutoff",
          module_path: "cutoff",
          min_value: 0.0,
          max_value: 100.0,
          default_value: 25.0,
          flags: 32U,
        },
        value: 62.5,
      },
    ],
  })
  project = {
    ..project,
    automation: project.automation +
    [
      {
        at: @ir.Rational::from_int(0),
        param: "plugin/nekobi1/2",
        value: 80.0,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(0),
        param: "mystery",
        value: 1.0,
        interp: "linear",
      },
    ],
  }
  let (xml, report) = @convert.export_dawproject_xml(project)
  let mut saw_device = false
  let mut saw_parameter = false
  let mut saw_state = false
  for i in 0..<(xml.length() - 10) {
    if xml[i:i + 11] == "<ClapPlugin" {
      saw_device = true
    }
    if xml[i:i + 10] == "<RealParam" {
      saw_parameter = true
    }
    if xml[i:i + 6] == "<State" {
      saw_state = true
    }
  }
  @debug.assert_eq(saw_device, true)
  @debug.assert_eq(saw_parameter, true)
  @debug.assert_eq(saw_state, true)
  let mut transformed_text = ""
  for item in report.transformed {
    transformed_text = transformed_text + item + ";"
  }
  @debug.assert_eq(transformed_text.length() > 0, true)
  let mut dropped_text = ""
  for item in report.dropped {
    dropped_text = dropped_text + item + ";"
  }
  // Plug-in automation and unknown automation drop by name.
  @debug.assert_eq(dropped_text.length() > 0, true)
  let (bytes, _) = @convert.export_dawproject(project)
  let (back, import_report) = @convert.import_dawproject(bytes)
  let attached = @plugin.attached_plugins(back)
  @debug.assert_eq(attached.length(), 1)
  @debug.assert_eq(attached[0].descriptor.id, "studio.kx.distrho.Nekobi")
  @debug.assert_eq(attached[0].descriptor.name, "Nekobi")
  @debug.assert_eq(attached[0].state, b"\x00\x01state\xff")
  @debug.assert_eq(attached[0].parameters.length(), 1)
  @debug.assert_eq(attached[0].parameters[0].parameter.name, "Cutoff")
  @debug.assert_eq(attached[0].parameters[0].value, 62.5)
  @debug.assert_eq(attached[0].parameters[0].parameter.max_value, 100.0)
  @debug.assert_eq(import_report.transformed.length() >= 5, true)
}

///|
test "dawproject vst3 device and foreign state file" {
  let xml = "<Project version=\"1.0\"><Structure>" +
    "<Track contentType=\"notes\" loaded=\"true\" id=\"id2\" name=\"Bass\">" +
    "<Channel audioChannels=\"2\" destination=\"id15\" role=\"regular\" solo=\"false\" id=\"id3\">" +
    "<Devices><Vst3Plugin deviceID=\"ABC123\" deviceName=\"Synth\" deviceRole=\"instrument\" loaded=\"true\" id=\"id7\" name=\"Synth\">" +
    "<Parameters><RealParameter value=\"0.5\" min=\"0\" max=\"1\" id=\"id40\" name=\"Cutoff\"/></Parameters>" +
    "<State path=\"plugins/synth.vst3preset\"/></Vst3Plugin>" +
    "<AuPlugin deviceID=\"au1\" deviceName=\"AU\" deviceRole=\"instrument\" loaded=\"true\" id=\"id8\" name=\"AU\"></AuPlugin>" +
    "</Devices><Mute value=\"false\" id=\"id6\" name=\"Mute\"/>" +
    "<Pan value=\"0.5\" id=\"id5\" name=\"Pan\"/>" +
    "<Volume value=\"1\" id=\"id4\" name=\"Volume\"/></Channel></Track>" +
    "<Track contentType=\"audio notes\" loaded=\"true\" id=\"id14\" name=\"Master\">" +
    "<Channel audioChannels=\"2\" role=\"master\" solo=\"false\" id=\"id15\">" +
    "<Pan value=\"0.5\" id=\"id17\" name=\"Pan\"/>" +
    "<Volume value=\"1\" id=\"id16\" name=\"Volume\"/></Channel></Track>" +
    "</Structure><Arrangement id=\"id19\"><Lanes timeUnit=\"beats\" id=\"id20\"/></Arrangement></Project>"
  let (back, _) = @convert.import_dawproject_xml(xml)
  let attached = @plugin.attached_plugins(back)
  @debug.assert_eq(attached.length(), 1)
  @debug.assert_eq(attached[0].descriptor.format, @plugin.Format::Vst3)
  @debug.assert_eq(attached[0].parameters[0].value, 0.5)
  @debug.assert_eq(back.registries.length(), 2)
}

///|
test "dawproject vst3 export and unclosed device" {
  let project = @plugin.attach(demo(), {
    instance_id: "synth1",
    track: "Bass",
    descriptor: {
      format: @plugin.Format::Vst3,
      id: "ABC123",
      name: "Synth",
      vendor: "",
      version: "",
    },
    state: b"state",
    parameters: [],
  })
  let (xml, _) = @convert.export_dawproject_xml(project)
  let mut saw_vst3 = false
  for i in 0..<(xml.length() - 11) {
    if xml[i:i + 11] == "<Vst3Plugin" {
      saw_vst3 = true
    }
  }
  @debug.assert_eq(saw_vst3, true)
  // A device element with no closing tag still imports.
  let (back, _) = @convert.import_dawproject_xml(
    "<Project><Structure><Track name=\"Bass\" id=\"id2\">" +
    "<Channel role=\"regular\" id=\"id3\"><Devices>" +
    "<ClapPlugin deviceID=\"x.y\" deviceName=\"Y\" id=\"id7\" name=\"Y\">" +
    "</Devices></Channel></Track></Structure></Project>",
  )
  @debug.assert_eq(back.registries.length(), 1)
}

///|
test "dawproject foreign state extensions" {
  // Rename the state entry extension in place (same length)
  // to a foreign preset extension and to an unknown one.
  let (bytes, _) = @convert.export_dawproject(rich_demo())
  let rename = fn(replacement : Array[Byte]) {
    let copy : Array[Byte] = []
    for i in 0..<bytes.length() {
      copy.push(bytes[i])
    }
    let mut at = find_bytes(bytes, [
      b'v', b's', b't', b'3', b'-', b's', b't', b'a', b't', b'e',
    ])
    while at >= 0 {
      for k in 0..<10 {
        copy[at + k] = replacement[k]
      }
      let rest = Bytes::from_array(copy[at + 10:])
      let next = find_bytes(rest, [
        b'v', b's', b't', b'3', b'-', b's', b't', b'a', b't', b'e',
      ])
      at = if next < 0 { -1 } else { at + 10 + next }
    }
    Bytes::from_array(copy)
  }
  let (clap_back, _) = @convert.import_dawproject(
    rename([b'c', b'l', b'a', b'p', b'-', b'p', b'r', b'e', b's', b'e']),
  )
  @debug.assert_eq(clap_back.opaque_items[0].format, "clap-state")
  let (other_back, _) = @convert.import_dawproject(
    rename([b'z', b'z', b'z', b'z', b'-', b's', b't', b'a', b't', b'e']),
  )
  @debug.assert_eq(other_back.opaque_items[0].format, "zzzz-state")
  let (vst3_back, _) = @convert.import_dawproject(
    rename([b'v', b's', b't', b'3', b'-', b'p', b'r', b'e', b's', b'e']),
  )
  @debug.assert_eq(vst3_back.opaque_items[0].format, "vst3-state")
}

///|
fn hex_digit(ch : String) -> Int32 {
  match ch {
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
    "a" => 10
    "b" => 11
    "c" => 12
    "d" => 13
    "e" => 14
    _ => 15
  }
}

///|
fn bytes_of_hex(hex : String) -> Array[Byte] {
  let bytes : Array[Byte] = []
  let mut i = 0
  while i < hex.length() {
    bytes.push(
      (hex_digit(hex[i:i + 1].to_owned()) * 16 +
      hex_digit(hex[i + 1:i + 2].to_owned())).to_byte(),
    )
    i = i + 2
  }
  bytes
}

///|
fn zip_u16(bytes : Array[Byte], value : Int32) -> Unit {
  bytes.push((value & 0xff).to_byte())
  bytes.push(((value >> 8) & 0xff).to_byte())
}

///|
fn zip_u32(bytes : Array[Byte], value : UInt32) -> Unit {
  for shift in [0, 8, 16, 24] {
    bytes.push(((value >> shift) & 255U).reinterpret_as_int().to_byte())
  }
}

///|
/// A ZIP file from (name, method, stored bytes, plain
/// bytes) entries, with sizes and CRC taken from the
/// plain bytes.
fn zip_test_file(
  entries : Array[(String, Int32, Array[Byte], Array[Byte])],
) -> Bytes {
  let out : Array[Byte] = []
  let central : Array[Byte] = []
  for (name, compression, raw, plain) in entries {
    let name_bytes = smf_ascii(name)
    let crc = crc32_of(plain)
    let offset = out.length()
    zip_u32(out, 0x04034B50U)
    zip_u16(out, 20)
    zip_u16(out, 0x0800)
    zip_u16(out, compression)
    zip_u16(out, 0)
    zip_u16(out, 0x21)
    zip_u32(out, crc)
    zip_u32(out, raw.length().reinterpret_as_uint())
    zip_u32(out, plain.length().reinterpret_as_uint())
    zip_u16(out, name_bytes.length())
    zip_u16(out, 0)
    for byte in name_bytes {
      out.push(byte)
    }
    for byte in raw {
      out.push(byte)
    }
    zip_u32(central, 0x02014B50U)
    zip_u16(central, 20)
    zip_u16(central, 20)
    zip_u16(central, 0x0800)
    zip_u16(central, compression)
    zip_u16(central, 0)
    zip_u16(central, 0x21)
    zip_u32(central, crc)
    zip_u32(central, raw.length().reinterpret_as_uint())
    zip_u32(central, plain.length().reinterpret_as_uint())
    zip_u16(central, name_bytes.length())
    zip_u16(central, 0)
    zip_u16(central, 0)
    zip_u16(central, 0)
    zip_u16(central, 0)
    zip_u32(central, 0U)
    zip_u32(central, offset.reinterpret_as_uint())
    for byte in name_bytes {
      central.push(byte)
    }
  }
  let central_offset = out.length()
  for byte in central {
    out.push(byte)
  }
  zip_u32(out, 0x06054B50U)
  zip_u16(out, 0)
  zip_u16(out, 0)
  zip_u16(out, entries.length())
  zip_u16(out, entries.length())
  zip_u32(out, central.length().reinterpret_as_uint())
  zip_u32(out, central_offset.reinterpret_as_uint())
  zip_u16(out, 0)
  Bytes::from_array(out)
}

///|
fn score_xml() -> String {
  "<score-partwise><part-list><score-part id=\"P1\">" +
  "<part-name>Main</part-name></score-part></part-list>" +
  "<part id=\"P1\"><measure number=\"1\"><note><pitch><step>C</step>" +
  "<octave>4</octave></pitch><duration>480</duration></note>" +
  "</measure></part></score-partwise>"
}

///|
fn container_xml() -> String {
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
  "<container><rootfiles><rootfile full-path=\"score.xml\" " +
  "media-type=\"application/vnd.recordare.musicxml+xml\"/>" +
  "</rootfiles></container>"
}

///|
fn stored_deflate(plain : Array[Byte]) -> Array[Byte] {
  let length = plain.length()
  [
    1,
    (length & 0xff).to_byte(),
    ((length >> 8) & 0xff).to_byte(),
    ((length ^ 0xffff) & 0xff).to_byte(),
    (((length ^ 0xffff) >> 8) & 0xff).to_byte(),
  ] +
  plain
}

///|
fn mxl_test_file(score_raw : Array[Byte], score_plain : Array[Byte]) -> Bytes {
  zip_test_file([
    (
      "META-INF/container.xml",
      8,
      bytes_of_hex(
        "4d8d3b0ec23010057b4e616d8b6c434761271d27080758d91b58c93fd94e04b7c754a17bc5bc1933bf63103bd5c63959b8aa0b084a2e7b4e4f0b8fe52e6f304f27e372eac889ea646ace7de540ed9862dd429005fbcb4273b9921a5610913ca3ec9f4216b094c00efbc8e83d795569701e071ab7c66ef0e7df474f46ff05f4d1fd02",
      ),
      smf_ascii(container_xml()),
    ),
    ("score.xml", 8, score_raw, score_plain),
  ])
}

///|
test "mxl import inflates every block kind" {
  let plain = smf_ascii(score_xml())
  // Fixed-Huffman score in a dynamic-Huffman container.
  let (fixed, report) = @convert.import_musicxml_bytes(
    mxl_test_file(
      bytes_of_hex(
        "b3294ece2f4ad52d482c2a29cf2c4eb5b301b17473328b4bec6c10520a9929b64a01864a50e9bcc4dc543bdfc4cc3c1b7d04df461fa1de0e2a013107d584dcd4c4e2d2a25485bcd2dca4d4225b2590585e7e09c8eacc92e40ca0b525a90576ce40e340b44d7e72496259aa9d898d3e9405341aa22ea5b428b124333fcfcec4c2c0461fceb3d18798a60fb508ea1614f781bd0a00",
      ),
      plain,
    ),
  )
  @debug.assert_eq(fixed.notes.length(), 1)
  @debug.assert_eq(fixed.notes[0].track, "Main")
  @debug.assert_eq(
    contains_xml(joined(report.transformed), "compressed MusicXML (.mxl)"),
    true,
  )
  // Stored block.
  let (stored, _) = @convert.import_musicxml_bytes(
    mxl_test_file(stored_deflate(plain), plain),
  )
  @debug.assert_eq(stored.notes.length(), 1)
  // Several blocks, split by a sync flush.
  let (multi, _) = @convert.import_musicxml_bytes(
    mxl_test_file(
      bytes_of_hex(
        "548f4d0a03210c85af32b81fd2c22cbac864d375a157b04ea042d541637bfd6a95caacf2f3c2f75e30991079de75948f4d4c58bbf96593100e69b2dbaaee67d565af1dd34d5b8f306684714f5d689c23c1b14e39f2e4b37b705c55ddf920d5da8a79165be19dae05572b0623facdb420f4aea0dbdd96a3161b3c2d9713c27f426834e8463dcb21dfefd52f000000ffff0300",
      ),
      plain,
    ),
  )
  @debug.assert_eq(multi.notes.length(), 1)
  // A larger dynamic-Huffman score with back-references.
  let mut big = "<score-partwise><work><work-title>Big</work-title></work>" +
    "<part-list><score-part id=\"P1\"><part-name>Main</part-name>" +
    "</score-part></part-list><part id=\"P1\">"
  for i in 1..<80 {
    big = big +
      "<measure number=\"\{i}\"><note><pitch><step>C</step><octave>4</octave>" +
      "</pitch><duration>480</duration></note></measure>"
  }
  big = big + "</part></score-partwise>"
  let (dynamic, _) = @convert.import_musicxml_bytes(
    mxl_test_file(
      bytes_of_hex(
        "c5da4b6e83301485e1ad4499478edfa9e478908e2b750b34b15aab0944609aed970854fa18f767025c6cee997d02e3d01d9b366dae555b6eb94b31dc9af67d3c6e4a2ee7140ff935886ff558c4707f6473ce5d8961eeb1caa7fdfa59aea7e1babaa4f854e53a88b90e629e1fa781b1cfcf0e9754757d9b56757f7949ed7e7dbf5737656870cde5f836c496748d8f43bbfb3934c7527da4688298ae86d6e3bc53df5625377534bb6d105f551063373105fd4d5478a2c6130d9e68f14487277a3c7187273ee08972cb47f2ea489e1dc9bb237978242f8fe4e991bc3d92c747f2fa285e1fb5c03b0faf8fe2f551bc3e8ad747f1fa285e1fc5eba3787d34af8fe6f5d10b7c72f1fa685e1fcdeba3797d34af8fe6f5d1bc3e86d7c7f0fa185e1fb3c08a0faf8fe1f531bc3e86d7c7f0fa185e1fcbeb63797d2caf8fe5f5b10b2c38f3fa585e1fcbeb63797d2caf8fe3f571bc3e8ed7c7f1fa385e1fb7c0ff2e5e1fc7ebe3787d1caf8fe7f5f1bc3e9ed7c7f3fa785e1fcfebe317f8ddceebe3797dfcffeb23a64d39bf76057d02",
      ),
      smf_ascii(big),
    ),
  )
  @debug.assert_eq(dynamic.title, "Big")
  @debug.assert_eq(dynamic.notes.length(), 79)
  // Plain MusicXML bytes, with and without a byte order mark.
  let (plain_back, _) = @convert.import_musicxml_bytes(Bytes::from_array(plain))
  @debug.assert_eq(plain_back.notes.length(), 1)
  let (bom_back, _) = @convert.import_musicxml_bytes(
    Bytes::from_array(
      [(239).to_byte(), (187).to_byte(), (191).to_byte()] + plain,
    ),
  )
  @debug.assert_eq(bom_back.notes.length(), 1)
}

///|
test "mxl container root file choices" {
  let plain = smf_ascii(score_xml())
  let other = smf_ascii(
    "<score-partwise><part><measure><note><pitch><step>D</step>" +
    "<octave>4</octave></pitch><duration>480</duration></note>" +
    "</measure></part></score-partwise>",
  )
  // The MusicXML rootfile wins over an earlier one, and
  // its percent-escaped path is decoded.
  let container = "<container><rootfiles>" +
    "<rootfile full-path=\"other.xml\" " +
    "media-type=\"application/oebps-package+xml\"/>" +
    "<rootfile full-path=\"score%20one.xml\" " +
    "media-type=\"application/vnd.recordare.musicxml+xml\"/>" +
    "</rootfiles></container>"
  let (back, _) = @convert.import_musicxml_bytes(
    zip_test_file([
      ("META-INF/container.xml", 0, smf_ascii(container), smf_ascii(container)),
      ("other.xml", 0, other, other),
      ("score one.xml", 0, plain, plain),
    ]),
  )
  @debug.assert_eq(back.notes[0].midi, 60)
  // A bad percent escape stays literal.
  let bad_escape = "<container><rootfiles>" +
    "<rootfile full-path=\"score%zz.xml\"/></rootfiles></container>"
  let (escaped, _) = @convert.import_musicxml_bytes(
    zip_test_file([
      (
        "META-INF/container.xml",
        0,
        smf_ascii(bad_escape),
        smf_ascii(bad_escape),
      ),
      ("score%zz.xml", 0, plain, plain),
    ]),
  )
  @debug.assert_eq(escaped.notes.length(), 1)
  // No container.xml: the first MusicXML entry is the root.
  let (fallback, fallback_report) = @convert.import_musicxml_bytes(
    zip_test_file([
      ("readme.txt", 0, smf_ascii("hello"), smf_ascii("hello")),
      ("score.musicxml", 0, plain, plain),
    ]),
  )
  @debug.assert_eq(fallback.notes.length(), 1)
  @debug.assert_eq(
    contains_xml(
      joined(fallback_report.transformed),
      "without a container entry",
    ),
    true,
  )
  // A container.xml without a rootfile falls back the same way.
  let empty_container = "<container><rootfiles/></container>"
  let (no_rootfile, _) = @convert.import_musicxml_bytes(
    zip_test_file([
      (
        "META-INF/container.xml",
        0,
        smf_ascii(empty_container),
        smf_ascii(empty_container),
      ),
      ("score.xml", 0, plain, plain),
    ]),
  )
  @debug.assert_eq(no_rootfile.notes.length(), 1)
  // The named root file is missing.
  let (missing, missing_report) = @convert.import_musicxml_bytes(
    zip_test_file([
      (
        "META-INF/container.xml",
        0,
        smf_ascii(container_xml()),
        smf_ascii(container_xml()),
      ),
    ]),
  )
  @debug.assert_eq(missing.notes.length(), 0)
  @debug.assert_eq(
    contains_xml(joined(missing_report.dropped), "root file score.xml"),
    true,
  )
  // Nothing MusicXML-looking in the container.
  let (none, none_report) = @convert.import_musicxml_bytes(
    zip_test_file([("readme.txt", 0, smf_ascii("hello"), smf_ascii("hello"))]),
  )
  @debug.assert_eq(none.notes.length(), 0)
  @debug.assert_eq(
    contains_xml(joined(none_report.dropped), "no MusicXML root file"),
    true,
  )
}

///|
test "mxl import names unreadable deflate streams" {
  let plain = smf_ascii(score_xml())
  for
    hex in [
      "07", // reserved block type
       "730442", // distance beyond the output so far
       "1b03", // length symbol 286
       "73043e", // distance symbol 30
       "05009200", // over-subscribed code lengths
       "050080e4ff1f", // code length repeat past the end
       "05000224", // repeat with no previous length, then truncated
       "010100000041", // stored length complement mismatch
       "010a00f5ff4142", // stored block truncated
       "010a00", // stored header truncated
       "05000024000000", // unassigned Huffman code
       "050080e47f1b000000", // all-zero code lengths
       "b3294ece2f4ad52d482c2a29cf2c4eb5b301b17473328b4bec6c10520a9929b64a01864a50e9bcc4dc543bdfc4cc3c1b7d04df461fa1de0e2a013107d584dcd4c4e2d2a25485bcd2dca4", // fixed block cut short
    ] {
    let (back, report) = @convert.import_musicxml_bytes(
      mxl_test_file(bytes_of_hex(hex), plain),
    )
    @debug.assert_eq(back.notes.length(), 0)
    @debug.assert_eq(
      contains_xml(
        joined(report.dropped),
        "unreadable deflated zip entry score.xml",
      ),
      true,
    )
  }
  // The recorded size disagrees with the stream, in both
  // directions.
  let (longer, longer_report) = @convert.import_musicxml_bytes(
    mxl_test_file(
      bytes_of_hex(
        "b3294ece2f4ad52d482c2a29cf2c4eb5b301b17473328b4bec6c10520a9929b64a01864a50e9bcc4dc543bdfc4cc3c1b7d04df461fa1de0e2a013107d584dcd4c4e2d2a25485bcd2dca4d4225b2590585e7e09c8eacc92e40ca0b525a90576ce40e340b44d7e72496259aa9d898d3e9405341aa22ea5b428b124333fcfcec4c2c0461fceb3d18798a60fb508ea1614f781bd0a00",
      ),
      plain + smf_ascii("x"),
    ),
  )
  @debug.assert_eq(longer.notes.length(), 0)
  @debug.assert_eq(
    contains_xml(joined(longer_report.dropped), "unreadable deflated"),
    true,
  )
  let (shorter, shorter_report) = @convert.import_musicxml_bytes(
    mxl_test_file(
      bytes_of_hex(
        "b3294ece2f4ad52d482c2a29cf2c4eb5b301b17473328b4bec6c10520a9929b64a01864a50e9bcc4dc543bdfc4cc3c1b7d04df461fa1de0e2a013107d584dcd4c4e2d2a25485bcd2dca4d4225b2590585e7e09c8eacc92e40ca0b525a90576ce40e340b44d7e72496259aa9d898d3e9405341aa22ea5b428b124333fcfcec4c2c0461fceb3d18798a60fb508ea1614f781bd0a00",
      ),
      smf_ascii("x"),
    ),
  )
  @debug.assert_eq(shorter.notes.length(), 0)
  @debug.assert_eq(
    contains_xml(joined(shorter_report.dropped), "unreadable deflated"),
    true,
  )
}

///|
test "zip container problems are named" {
  let plain = smf_ascii(score_xml())
  let container = smf_ascii(container_xml())
  let good = zip_test_file([
    ("META-INF/container.xml", 0, container, container),
    ("score.xml", 0, plain, plain),
  ])
  let central = find_bytes(good, [b'P', b'K', 1, 2])
  @debug.assert_eq(central > 0, true)
  // Encrypted container entry: named, and the score is
  // still found by the fallback.
  let (encrypted, encrypted_report) = @convert.import_musicxml_bytes(
    mutated(good, central + 8, 1),
  )
  @debug.assert_eq(encrypted.notes.length(), 1)
  @debug.assert_eq(
    contains_xml(joined(encrypted_report.dropped), "encrypted zip entry"),
    true,
  )
  // ZIP64 sizes in the central directory.
  let mut zip64 = good
  for k in 0..<4 {
    zip64 = mutated(zip64, central + 20 + k, 0xFF)
  }
  let (zip64_back, zip64_report) = @convert.import_musicxml_bytes(zip64)
  @debug.assert_eq(zip64_back.notes.length(), 1)
  @debug.assert_eq(
    contains_xml(joined(zip64_report.dropped), "zip64 entry"),
    true,
  )
  // A compression method other than stored or deflate.
  let (method_back, method_report) = @convert.import_musicxml_bytes(
    mutated(good, central + 10, 9),
  )
  @debug.assert_eq(method_back.notes.length(), 1)
  @debug.assert_eq(
    contains_xml(
      joined(method_report.dropped),
      "unsupported zip compression method 9",
    ),
    true,
  )
  // A name length running past the file.
  let bad_name = mutated(mutated(good, central + 28, 0xFF), central + 29, 0xFF)
  let (bad_name_back, bad_name_report) = @convert.import_musicxml_bytes(
    bad_name,
  )
  @debug.assert_eq(bad_name_back.notes.length(), 0)
  @debug.assert_eq(
    contains_xml(joined(bad_name_report.dropped), "unreadable central"),
    true,
  )
  // A central directory offset outside the file.
  let eocd = find_bytes(good, [b'P', b'K', 5, 6])
  let mut bad_offset = good
  for k in 0..<4 {
    bad_offset = mutated(bad_offset, eocd + 16 + k, 0xFF)
  }
  let (bad_offset_back, bad_offset_report) = @convert.import_musicxml_bytes(
    bad_offset,
  )
  @debug.assert_eq(bad_offset_back.notes.length(), 0)
  @debug.assert_eq(
    contains_xml(joined(bad_offset_report.dropped), "unreadable central"),
    true,
  )
  // A stored entry shorter than its recorded size.
  let (size_back, size_report) = @convert.import_musicxml_bytes(
    zip_test_file([
      ("META-INF/container.xml", 0, container, container + smf_ascii(" ")),
      ("score.xml", 0, plain, plain),
    ]),
  )
  @debug.assert_eq(size_back.notes.length(), 1)
  @debug.assert_eq(
    contains_xml(joined(size_report.dropped), "size mismatch in zip entry"),
    true,
  )
}

///|
test "dawproject deflated entries import" {
  // The same entries other DAWs write: project.xml,
  // metadata.xml and a plug-in state file, all deflated.
  let project_xml = "<Project version=\"1.0\"><Transport>" +
    "<Tempo value=\"149\" id=\"id0\"/>" +
    "<TimeSignature numerator=\"3\" denominator=\"4\" id=\"id1\"/>" +
    "</Transport><Structure>" +
    "<Track id=\"id2\" name=\"Bass\"><Channel id=\"id3\" role=\"regular\">" +
    "<Volume value=\"0.5\" id=\"id4\"/><Pan value=\"0.5\" id=\"id5\"/>" +
    "</Channel></Track></Structure>" +
    "<Arrangement><Lanes><Lanes track=\"id2\"><Clips>" +
    "<Clip time=\"0\" duration=\"4\"><Notes>" +
    "<Note time=\"0\" duration=\"1\" channel=\"0\" key=\"65\" vel=\"0.5\"/>" +
    "</Notes></Clip></Clips></Lanes></Lanes>" +
    "<Markers><Marker time=\"0\" name=\"Intro\"/></Markers>" +
    "</Arrangement></Project>"
  let metadata_xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
    "<MetaData><Title>Compressed</Title></MetaData>\n"
  let (back, report) = @convert.import_dawproject(
    zip_test_file([
      (
        "project.xml",
        8,
        bytes_of_hex(
          "6d92dd4ac43010855f25e401faa35d41d82ea85782cac28af7a11dd6d864522669c1b777f2535d61af26e93933e7ebb4fb23b92f18825881bc76d8cbb66ae461ff4e0afdec28f011ececc4aacc02ac76f752e8b1977a6c64cda2b670d26754612110b85820151cf5f2568a11d0598df9de6d6d6d6cab2fe69f022d436c4fa9c3547c3752a0b21cf9a8bc67a2a74f8508a6a83c9e9c6195e0bc18456cf87086e337d0a6da6d895d4c3c2abc22ed124c199db18689eb05d30331ea192c20b3be28045f8a08d19c5119cfe8d9e722828edc0d6f60e16da4ad766c79732136c772cdd24a316490244cf0ddcb3b265dd3832aa3961975cc29255e0bd7565f154dfc3db7c35f5adee833067269dcafb1fef79a75f92b0e3f",
        ),
        smf_ascii(project_xml),
      ),
      (
        "metadata.xml",
        8,
        bytes_of_hex(
          "b3b1afc8cd51284b2d2acecccfb35532d433505248cd4bce4fc9cc4bb7550a0d71d3b550b2b7e3b2f14d2d4974492c49b4b309c92cc949b573cecf2d284a2d2e4e4db1d18788d8e8c3d5700100",
        ),
        smf_ascii(metadata_xml),
      ),
      (
        "plugins/state1.vst3-state",
        8,
        bytes_of_hex("4b740f2b4e72b7b00500"),
        smf_ascii("aGVsbG8="),
      ),
    ]),
  )
  @debug.assert_eq(back.title, "Compressed")
  @debug.assert_eq(back.bpm, 149.0)
  @debug.assert_eq(back.meter_map.length(), 1)
  @debug.assert_eq(back.meter_map[0].beats, 3)
  @debug.assert_eq(back.notes.length(), 1)
  @debug.assert_eq(back.notes[0].track, "Bass")
  @debug.assert_eq(back.notes[0].midi, 65)
  @debug.assert_eq(back.notes[0].velocity, 64)
  @debug.assert_eq(back.opaque_items.length(), 1)
  @debug.assert_eq(back.opaque_items[0].payload, "aGVsbG8=")
  @debug.assert_eq(report.dropped.length(), 0)
}
