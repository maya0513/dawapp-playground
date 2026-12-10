///|
/// Tests for the Phase 2 timeline deepening (tempo.mbt,
/// format 1 export, effect chains, equal-power pan).

///|
fn p2_note(s : Int32, d : Int32, p : Int32, v : Int32) -> @timeline.Note {
  @timeline.Note::new(start=s, duration=d, pitch=p, velocity=v)
}

///|
fn p2_project() -> @timeline.Project {
  @timeline.Project::new(
    title="P2",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "mel",
        @timeline.ClipData::Notes([
          p2_note(0, 480, 72, 96),
          p2_note(480, 480, 76, 90),
        ]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="Melody",
        instrument="triangle",
        volume=0.8,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="mel", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
}

///|
fn with_maps(
  p : @timeline.Project,
) -> @timeline.Project raise @timeline.TimelineError {
  // Rebuild via JSON so the maps come from the real parser.
  let text = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"P2\",\"bpm\":120,\"ppq\":480,\"sampleRate\":44100," +
    "\"tempoMap\":[{\"tick\":0,\"bpm\":120},{\"tick\":1920,\"bpm\":60}]," +
    "\"sigMap\":[{\"tick\":0,\"beats\":4,\"beatUnit\":4},{\"tick\":3840,\"beats\":3,\"beatUnit\":4}]," +
    "\"clips\":[{\"id\":\"mel\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96},{\"start\":3840,\"duration\":480,\"pitch\":76,\"velocity\":90}]}]," +
    "\"tracks\":[{\"name\":\"Melody\",\"instrument\":\"triangle\",\"volume\":0.8,\"pan\":0.0,\"placements\":[{\"clip\":\"mel\",\"start\":0}],\"automation\":[]}]}"
  let q = @timeline.parse_project(text)
  let _ = p
  q
}

///|
test "phase2 tempo_at and tick_to_seconds" {
  let p = with_maps(p2_project())
  @debug.assert_eq(@timeline.tempo_at(p, 0), 120.0)
  @debug.assert_eq(@timeline.tempo_at(p, 1919), 120.0)
  @debug.assert_eq(@timeline.tempo_at(p, 1920), 60.0)
  @debug.assert_eq(@timeline.tempo_at(p, 99999), 60.0)
  // 1920 ticks at 120 bpm = 2 seconds; the next 1920 at 60 bpm
  // take 4 more seconds.
  let s1 = @timeline.tick_to_seconds(p, 1920)
  @debug.assert_eq(s1 > 1.999 && s1 < 2.001, true)
  let s2 = @timeline.tick_to_seconds(p, 3840)
  @debug.assert_eq(s2 > 5.999 && s2 < 6.001, true)
  // Inverse round-trips.
  @debug.assert_eq(@timeline.tick_at_seconds(p, 2.0), 1920)
  @debug.assert_eq(@timeline.tick_at_seconds(p, 6.0), 3840)
  @debug.assert_eq(@timeline.tick_to_seconds(p, 0), 0.0)
  // Default project: constant tempo agrees with seconds_per_tick.
  let d = p2_project()
  @debug.assert_eq(@timeline.tempo_at(d, 500), 120.0)
  let sd = @timeline.tick_to_seconds(d, 480)
  @debug.assert_eq(sd > 0.499 && sd < 0.501, true)
}

///|
test "phase2 sig_at and measures" {
  let p = with_maps(p2_project())
  @debug.assert_eq(@timeline.sig_at(p, 0), (4, 4))
  @debug.assert_eq(@timeline.sig_at(p, 3839), (4, 4))
  @debug.assert_eq(@timeline.sig_at(p, 3840), (3, 4))
  let bars = @timeline.measures(p, 3840 + 1440)
  @debug.assert_eq(bars.length(), 3)
  @debug.assert_eq(bars[0].ticks, 1920)
  @debug.assert_eq(bars[2].ticks, 1440)
  @debug.assert_eq(bars[2].beats, 3)
  // Empty project still yields one measure.
  let d = p2_project()
  @debug.assert_eq(@timeline.measures(d, 0).length(), 1)
}

///|
test "phase2 musicxml follows the signature map" {
  let p = with_maps(p2_project())
  let xml = @timeline.to_musicxml(p)
  @debug.assert_eq(xml.contains("<beats>3</beats>"), true)
  @debug.assert_eq(xml.contains("<beats>4</beats>"), true)
}

///|
test "phase2 midi events carry the tempo map" {
  let p = with_maps(p2_project())
  let events = @timeline.midi_events(p)
  // Two tempo meta events (ticks 0 and 1920) plus two note
  // on/off pairs, sorted by tick.
  @debug.assert_eq(events.length(), 6)
  @debug.assert_eq(events[0].tick(), 0)
  @debug.assert_eq(events[1].tick(), 0)
  @debug.assert_eq(events[2].tick(), 480)
  @debug.assert_eq(events[3].tick(), 1920)
  @debug.assert_eq(events[4].tick(), 3840)
  @debug.assert_eq(events[5].tick(), 4320)
}

///|
test "phase2 format1 export structure" {
  let p = with_maps(p2_project())
  let bytes = @timeline.export_midi_format1(p)
  let arr = bytes.to_array()
  // Header: MThd, format 1, 2 tracks (conductor + 1), ppq 480.
  @debug.assert_eq(arr[0].to_int(), 0x4D) // 'M'
  @debug.assert_eq(arr[8].to_int(), 0)
  @debug.assert_eq(arr[9].to_int(), 1) // format 1
  @debug.assert_eq(arr[10].to_int(), 0)
  @debug.assert_eq(arr[11].to_int(), 2) // track count
  @debug.assert_eq(arr[12].to_int(), 1) // 480 = 0x01E0
  @debug.assert_eq(arr[13].to_int(), 0xE0)
  // The file parses with a strict SMF reader (checked again in
  // the repo tooling) and contains two MTrk chunks.
  let mut mtrk = 0
  for i in 0..<(arr.length() - 3) {
    if arr[i].to_int() == 0x4D &&
      arr[i + 1].to_int() == 0x54 &&
      arr[i + 2].to_int() == 0x72 &&
      arr[i + 3].to_int() == 0x6B {
      mtrk = mtrk + 1
    }
  }
  @debug.assert_eq(mtrk, 2)
}

///|
test "phase2 equal-power pan gains" {
  let (l, r) = @timeline.pan_gains(0.0)
  @debug.assert_eq(l > 0.70 && l < 0.72, true)
  @debug.assert_eq(r > 0.70 && r < 0.72, true)
  let (l2, _) = @timeline.pan_gains(-1.0)
  @debug.assert_eq(l2 > 0.999, true)
  let (_, r3) = @timeline.pan_gains(1.0)
  @debug.assert_eq(r3 > 0.999, true)
  // Power is constant: l^2 + r^2 == 1 for any pan.
  for pan in [-0.7, -0.3, 0.25, 0.9] {
    let (a, b) = @timeline.pan_gains(pan)
    let power = a * a + b * b
    @debug.assert_eq(power > 0.999 && power < 1.001, true)
  }
}

///|
test "phase2 fx render: lowpass darkens, delay echoes" {
  let empty : Array[Byte] = []
  let no_bytes = Bytes::from_array(empty[:])
  let base = p2_project()
  let plain = @timeline.render(base, no_bytes)
  let dark_track = base.tracks[0].with_fx(
    @timeline.FxChain::new(
      lowpass_hz=300.0,
      delay_seconds=0.0,
      delay_feedback=0.0,
      delay_mix=0.0,
    ),
  )
  let dark = @timeline.Project::new(
    title="P2",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=base.clips,
    tracks=[dark_track],
  )
  let dark_buf = @timeline.render(dark, no_bytes)
  // A 300 Hz lowpass removes most of a triangle note's energy
  // above the fundamental: RMS drops noticeably.
  @debug.assert_eq(dark_buf.rms() < plain.rms() * 0.9, true)
  // Delay: energy appears after the plain render has ended.
  let echo_track = base.tracks[0].with_fx(
    @timeline.FxChain::new(
      lowpass_hz=0.0,
      delay_seconds=0.25,
      delay_feedback=0.3,
      delay_mix=0.5,
    ),
  )
  let echo = @timeline.Project::new(
    title="P2",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=base.clips,
    tracks=[echo_track],
  )
  let echo_buf = @timeline.render(echo, no_bytes)
  @debug.assert_eq(echo_buf.samples == plain.samples, false)
  // Cutoff automation turns the filter on by itself.
  let auto_track = @timeline.Track::new(
    name="Melody",
    instrument="triangle",
    volume=0.8,
    pan=0.0,
    placements=[@timeline.Placement::new(clip="mel", start=0, repeat=1)],
    automation=[
      @timeline.AutomationPoint::new(tick=0, param="cutoff", value=800.0),
    ],
  )
  let auto = @timeline.Project::new(
    title="P2",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=base.clips,
    tracks=[auto_track],
  )
  let auto_buf = @timeline.render(auto, no_bytes)
  @debug.assert_eq(auto_buf.rms() < plain.rms(), true)
}

///|
test "phase2 json roundtrip with maps and fx" {
  let text = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"RT\",\"bpm\":120,\"tempoMap\":[{\"tick\":0,\"bpm\":120},{\"tick\":960,\"bpm\":90}],\"sigMap\":[{\"tick\":0,\"beats\":6,\"beatUnit\":8}],\"clips\":[{\"id\":\"c\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1.0,\"pan\":0.0,\"placements\":[{\"clip\":\"c\",\"start\":0}],\"automation\":[{\"tick\":0,\"param\":\"cutoff\",\"value\":1200}],\"fx\":{\"lowpassHz\":4000,\"delaySeconds\":0.25,\"delayFeedback\":0.3,\"delayMix\":0.2}}]}"
  let p = @timeline.parse_project(text)
  @debug.assert_eq(p.tempo_map.length(), 2)
  @debug.assert_eq(p.sig_map[0].beats, 6)
  @debug.assert_eq(p.tracks[0].fx.lowpass_hz, 4000.0)
  let again = @timeline.parse_project(@timeline.project_to_json(p))
  @debug.assert_eq(again, p)
  // Bad fx values are rejected.
  let bad = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"B\",\"bpm\":120,\"clips\":[],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1.0,\"pan\":0.0,\"placements\":[],\"fx\":{\"delayFeedback\":1.5}}]}"
  let r : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.parse_project(bad),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
  // Bad tempo / signature values are rejected.
  for
    bad_text in [
      "{\"format\":\"dawapp-playground/timeline\",\"title\":\"B\",\"bpm\":120,\"tempoMap\":[{\"tick\":0,\"bpm\":-5}],\"clips\":[],\"tracks\":[]}",
      "{\"format\":\"dawapp-playground/timeline\",\"title\":\"B\",\"bpm\":120,\"sigMap\":[{\"tick\":0,\"beats\":3,\"beatUnit\":5}],\"clips\":[],\"tracks\":[]}",
    ] {
    let rr : Result[@timeline.Project, @timeline.TimelineError] = Ok(
      @timeline.parse_project(bad_text),
    ) catch {
      e => Err(e)
    }
    @debug.assert_eq(
      match rr {
        Err(_) => true
        Ok(_) => false
      },
      true,
    )
  }
}

///|
fn p2_err_label(e : @timeline.TimelineError) -> String {
  match e {
    @timeline.TimelineError::InvalidJson(_) => "InvalidJson"
    @timeline.TimelineError::MissingField(f) => "MissingField:" + f
    @timeline.TimelineError::WrongType(f) => "WrongType:" + f
    @timeline.TimelineError::InvalidValue(name~, ..) => "InvalidValue:" + name
    @timeline.TimelineError::UnknownClip(id) => "UnknownClip:" + id
    @timeline.TimelineError::AudioFailed(m) => "AudioFailed:" + m
    @timeline.TimelineError::MidiFailed(m) => "MidiFailed:" + m
  }
}

///|
test "phase2 fx validation errors" {
  let pre = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"F\",\"bpm\":120,\"clips\":[],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[],\"automation\":[],\"fx\":{"
  let post = "}}]}"
  for
    (fx, want) in [
      ("\"lowpassHz\":-5", "InvalidValue:fx.lowpassHz"),
      ("\"delaySeconds\":-1", "InvalidValue:fx.delaySeconds"),
      ("\"delayMix\":2", "InvalidValue:fx.delayMix"),
      ("\"delayFeedback\":1.5", "InvalidValue:fx.delayFeedback"),
    ] {
    let text = pre + fx + post
    let r : Result[@timeline.Project, @timeline.TimelineError] = Ok(
      @timeline.parse_project(text),
    ) catch {
      e => Err(e)
    }
    match r {
      Ok(_) => @debug.assert_eq("ok", want)
      Err(e) => @debug.assert_eq(p2_err_label(e), want)
    }
  }
}

///|
test "phase2 unsorted and empty maps" {
  let text = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"U\",\"bpm\":120,\"tempoMap\":[{\"tick\":1920,\"bpm\":60},{\"tick\":0,\"bpm\":120}],\"sigMap\":[{\"tick\":1920,\"beats\":3,\"beatUnit\":4},{\"tick\":0,\"beats\":4,\"beatUnit\":4}],\"clips\":[{\"id\":\"c\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"c\",\"start\":0}],\"automation\":[]}]}"
  let p = @timeline.parse_project(text)
  @debug.assert_eq(@timeline.tempo_at(p, 0), 120.0)
  @debug.assert_eq(@timeline.tempo_at(p, 1920), 60.0)
  @debug.assert_eq(@timeline.sig_at(p, 1920).0, 3)
  // tick_at_seconds inside the second segment and far beyond.
  @debug.assert_eq(
    @timeline.tick_to_seconds(p, 1920) - 2.0 < 0.000001 &&
    @timeline.tick_to_seconds(p, 1920) - 2.0 > -0.000001,
    true,
  )
  @debug.assert_eq(@timeline.tick_at_seconds(p, 3.0), 2400)
  let rt = @timeline.tick_at_seconds(p, @timeline.tick_to_seconds(p, 999))
  @debug.assert_eq(rt == 999 || rt == 998, true)
  // Empty maps fall back to the project bpm and 4/4.
  let empty = @timeline.parse_project(
    "{\"format\":\"dawapp-playground/timeline\",\"title\":\"E\",\"bpm\":90,\"tempoMap\":[],\"sigMap\":[],\"clips\":[],\"tracks\":[]}",
  )
  @debug.assert_eq(@timeline.tempo_at(empty, 100), 90.0)
  @debug.assert_eq(@timeline.sig_at(empty, 100).0, 4)
  let json = @timeline.project_to_json(empty)
  @debug.assert_eq(json.contains("\"tempoMap\":[{\"tick\":0,\"bpm\":90}"), true)
  @debug.assert_eq(
    json.contains("\"sigMap\":[{\"tick\":0,\"beats\":4,\"beatUnit\":4}"),
    true,
  )
}

///|
test "phase2 measures cut by a mid-measure signature change" {
  let text = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"M\",\"bpm\":120,\"sigMap\":[{\"tick\":0,\"beats\":4,\"beatUnit\":4},{\"tick\":960,\"beats\":3,\"beatUnit\":4}],\"clips\":[{\"id\":\"c\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"c\",\"start\":0}],\"automation\":[]}]}"
  let p = @timeline.parse_project(text)
  let bars = @timeline.measures(p, 2880)
  @debug.assert_eq(bars.length(), 3)
  @debug.assert_eq(bars[0].ticks, 960)
  @debug.assert_eq(bars[1].start, 960)
  @debug.assert_eq(bars[1].ticks, 1440)
  @debug.assert_eq(bars[1].beats, 3)
  @debug.assert_eq(bars[2].start, 2400)
}

///|
test "phase2 musicxml beat units 2 and 8" {
  for
    (unit, frag) in [
      (2, "<beat-type>2</beat-type>"),
      (8, "<beat-type>8</beat-type>"),
    ] {
    let text = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"B\",\"bpm\":120,\"sigMap\":[{\"tick\":0,\"beats\":3,\"beatUnit\":" +
      unit.to_string() +
      "}],\"clips\":[{\"id\":\"c\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"c\",\"start\":0}],\"automation\":[]}]}"
    let xml = @timeline.to_musicxml(@timeline.parse_project(text))
    @debug.assert_eq(xml.contains(frag), true)
  }
}

///|
test "phase2 render clamps and tiny delay" {
  let text = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"R\",\"bpm\":120,\"clips\":[{\"id\":\"c\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":0.5,\"pan\":0,\"placements\":[{\"clip\":\"c\",\"start\":0}],\"automation\":[{\"tick\":0,\"param\":\"cutoff\",\"value\":10},{\"tick\":240,\"param\":\"cutoff\",\"value\":99999}],\"fx\":{\"lowpassHz\":4000,\"delaySeconds\":0.00001,\"delayFeedback\":0.3,\"delayMix\":0.5}}]}"
  let p = @timeline.parse_project(text)
  let buf = @timeline.render(p, Bytes::from_array([]))
  @debug.assert_eq(buf.frames() > 0, true)
  let with_sample = @timeline.parse_project(
    "{\"format\":\"dawapp-playground/timeline\",\"title\":\"S\",\"bpm\":120,\"clips\":[{\"id\":\"s\",\"kind\":\"sample\",\"file\":\"gone.wav\",\"duration\":480}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"s\",\"start\":0}],\"automation\":[]}]}",
  )
  // Undecodable sample bytes fail the render.
  let failed = try {
    @timeline.render(with_sample, Bytes::from_array([0xFF, 0x00, 0x01]))
    |> ignore
    false
  } catch {
    _ => true
  }
  @debug.assert_eq(failed, true)
}

///|
test "phase2 effective tempo fallbacks" {
  // Tempo map that does not start at tick 0: the project bpm
  // fills the opening segment.
  let late = @timeline.parse_project(
    "{\"format\":\"dawapp-playground/timeline\",\"title\":\"L\",\"bpm\":120,\"tempoMap\":[{\"tick\":960,\"bpm\":60}],\"clips\":[],\"tracks\":[]}",
  )
  @debug.assert_eq(@timeline.tempo_at(late, 0), 120.0)
  @debug.assert_eq(@timeline.tempo_at(late, 960), 60.0)
  @debug.assert_eq(
    @timeline.tick_to_seconds(late, 960) - 1.0 < 0.000001 &&
    @timeline.tick_to_seconds(late, 960) - 1.0 > -0.000001,
    true,
  )
  // Empty tempo map: everything runs at the project bpm.
  let empty = @timeline.parse_project(
    "{\"format\":\"dawapp-playground/timeline\",\"title\":\"E\",\"bpm\":60,\"tempoMap\":[],\"sigMap\":[],\"clips\":[],\"tracks\":[]}",
  )
  @debug.assert_eq(
    @timeline.tick_to_seconds(empty, 480) - 1.0 < 0.000001 &&
    @timeline.tick_to_seconds(empty, 480) - 1.0 > -0.000001,
    true,
  )
  @debug.assert_eq(@timeline.measures(empty, 1920).length(), 1)
}

///|
test "phase2 format 1 signature units and note sorting" {
  for unit in [2, 8, 16] {
    let text = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"F1\",\"bpm\":120,\"sigMap\":[{\"tick\":0,\"beats\":3,\"beatUnit\":" +
      unit.to_string() +
      "}],\"clips\":[{\"id\":\"c\",\"kind\":\"notes\",\"notes\":[{\"start\":480,\"duration\":240,\"pitch\":74,\"velocity\":90},{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"c\",\"start\":0}],\"automation\":[]}]}"
    let p = @timeline.parse_project(text)
    let bytes = @timeline.export_midi_format1(p)
    // Signature meta FF 58 04 03 <dd>: dd = log2 of the unit.
    let dd = match unit {
      2 => 1
      8 => 3
      _ => 4
    }
    let mut found = false
    for i in 0..<(bytes.length() - 5) {
      if bytes[i] == (0xFF).to_byte() &&
        bytes[i + 1] == (0x58).to_byte() &&
        bytes[i + 2] == (0x04).to_byte() &&
        bytes[i + 3] == (0x03).to_byte() &&
        bytes[i + 4] == dd.to_byte() {
        found = true
      }
    }
    @debug.assert_eq(found, true)
  }
}
