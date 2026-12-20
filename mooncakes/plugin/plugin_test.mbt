///|
fn demo_attached() -> @plugin.Attached {
  {
    instance_id: "nekobi1",
    track: "Bass Line",
    descriptor: {
      format: @plugin.Format::Clap,
      id: "studio.kx.distrho.Nekobi",
      name: "Nekobi",
      vendor: "Sean Bolton, falkTX",
      version: "",
    },
    state: b"\x00\x01\x02hello\xff",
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
      {
        parameter: {
          id: 0U,
          name: "Waveform",
          module_path: "waveform",
          min_value: 0.0,
          max_value: 1.0,
          default_value: 0.0,
          flags: 33U,
        },
        value: 1.0,
      },
    ],
  }
}

///|
test "format names and state formats" {
  @debug.assert_eq(@plugin.Format::Clap.name(), "clap")
  @debug.assert_eq(@plugin.Format::Vst3.name(), "vst3")
  @debug.assert_eq(@plugin.format_of_name("clap"), Some(@plugin.Format::Clap))
  @debug.assert_eq(@plugin.format_of_name("vst3"), Some(@plugin.Format::Vst3))
  @debug.assert_eq(@plugin.format_of_name("au"), None)
  @debug.assert_eq(@plugin.Format::Clap.state_format(), "clap-state")
  @debug.assert_eq(@plugin.Format::Vst3.state_format(), "vst3-state")
}

///|
test "parameter clamp, stepped and normalized conversion" {
  let cutoff = demo_attached().parameters[0].parameter
  @debug.assert_eq(cutoff.is_stepped(), false)
  @debug.assert_eq(cutoff.is_automatable(), true)
  @debug.assert_eq(cutoff.clamp(-5.0), 0.0)
  @debug.assert_eq(cutoff.clamp(250.0), 100.0)
  @debug.assert_eq(cutoff.clamp(62.5), 62.5)
  @debug.assert_eq(cutoff.to_normalized(25.0), 0.25)
  @debug.assert_eq(cutoff.from_normalized(0.25), 25.0)
  @debug.assert_eq(cutoff.from_normalized(-1.0), 0.0)
  @debug.assert_eq(cutoff.from_normalized(2.0), 100.0)
  let waveform = demo_attached().parameters[1].parameter
  @debug.assert_eq(waveform.is_stepped(), true)
  @debug.assert_eq(waveform.clamp(0.6), 1.0)
  @debug.assert_eq(waveform.clamp(0.4), 0.0)
  let degenerate : @plugin.Parameter = {
    id: 9U,
    name: "Fixed",
    module_path: "",
    min_value: 1.0,
    max_value: 1.0,
    default_value: 1.0,
    flags: 0U,
  }
  @debug.assert_eq(degenerate.is_automatable(), false)
  @debug.assert_eq(degenerate.to_normalized(1.0), 0.0)
}

///|
test "automation names" {
  @debug.assert_eq(@plugin.automation_name("nekobi1", 2U), "plugin/nekobi1/2")
  @debug.assert_eq(
    @plugin.parse_automation_name("plugin/nekobi1/2"),
    Some(("nekobi1", 2U)),
  )
  @debug.assert_eq(@plugin.parse_automation_name("volume"), None)
  @debug.assert_eq(@plugin.parse_automation_name("plugin/nekobi1"), None)
  @debug.assert_eq(@plugin.parse_automation_name("plugin/nekobi1/x"), None)
  @debug.assert_eq(@plugin.parse_automation_name("plugin/nekobi1/-1"), None)
}

///|
test "attribute escaping round trips" {
  let text = "Sean Bolton, falkTX 100% = ok\t\n"
  @debug.assert_eq(@plugin.unescape_attr(@plugin.escape_attr(text)), text)
  @debug.assert_eq(@plugin.escape_attr("plain"), "plain")
  @debug.assert_eq(@plugin.unescape_attr("plain"), "plain")
  @debug.assert_eq(@plugin.unescape_attr("%zz"), "%zz")
  @debug.assert_eq(@plugin.unescape_attr("100%"), "100%")
}

///|
test "base64 round trips and rejects garbage" {
  @debug.assert_eq(@plugin.base64_encode(b""), "")
  @debug.assert_eq(@plugin.base64_encode(b"f"), "Zg==")
  @debug.assert_eq(@plugin.base64_encode(b"fo"), "Zm8=")
  @debug.assert_eq(@plugin.base64_encode(b"foo"), "Zm9v")
  @debug.assert_eq(@plugin.base64_decode(""), Some(b""))
  @debug.assert_eq(@plugin.base64_decode("Zg=="), Some(b"f"))
  @debug.assert_eq(@plugin.base64_decode("Zm8="), Some(b"fo"))
  @debug.assert_eq(@plugin.base64_decode("Zm9v"), Some(b"foo"))
  let blob = b"\x00\xff\x10\x80state"
  @debug.assert_eq(
    @plugin.base64_decode(@plugin.base64_encode(blob)),
    Some(blob),
  )
  @debug.assert_eq(@plugin.base64_decode("Zm9"), None)
  @debug.assert_eq(@plugin.base64_decode("Zm9!"), None)
  @debug.assert_eq(@plugin.base64_decode("Zg==Zm9v"), None)
  @debug.assert_eq(@plugin.base64_decode("Z!== "), None)
}

///|
test "value parsing" {
  @debug.assert_eq(@plugin.parse_value("62.5"), Some(62.5))
  @debug.assert_eq(@plugin.parse_value("-12"), Some(-12.0))
  @debug.assert_eq(@plugin.parse_value("+3.25"), Some(3.25))
  @debug.assert_eq(@plugin.parse_value("1.5e2"), Some(150.0))
  @debug.assert_eq(@plugin.parse_value("1.5E-2"), Some(0.015))
  @debug.assert_eq(@plugin.parse_value("2e+1"), Some(20.0))
  @debug.assert_eq(@plugin.parse_value(""), None)
  @debug.assert_eq(@plugin.parse_value("-"), None)
  @debug.assert_eq(@plugin.parse_value("abc"), None)
  @debug.assert_eq(@plugin.parse_value("1.2.3"), None)
  @debug.assert_eq(@plugin.parse_value("1e"), None)
  @debug.assert_eq(@plugin.parse_value("1ex"), None)
}

///|
test "attach and read back" {
  let project = @plugin.attach(@ir.Project::empty("Demo"), demo_attached())
  @debug.assert_eq(project.lint().length(), 0)
  let back = @plugin.attached_plugins(project)
  @debug.assert_eq(back.length(), 1)
  @debug.assert_eq(back[0].instance_id, "nekobi1")
  @debug.assert_eq(back[0].track, "Bass Line")
  @debug.assert_eq(back[0].descriptor, demo_attached().descriptor)
  @debug.assert_eq(back[0].state, demo_attached().state)
  @debug.assert_eq(back[0].parameters.length(), 2)
  @debug.assert_eq(back[0].parameters[0].parameter.name, "Cutoff")
  @debug.assert_eq(back[0].parameters[0].value, 62.5)
  @debug.assert_eq(back[0].parameters[1].parameter.flags, 33U)
  // Re-attaching replaces instead of duplicating.
  let replaced = @plugin.attach(project, demo_attached())
  @debug.assert_eq(@plugin.attached_plugins(replaced).length(), 1)
  @debug.assert_eq(replaced.entities.length(), project.entities.length())
  @debug.assert_eq(replaced.registries.length(), 1)
  @debug.assert_eq(replaced.opaque_items.length(), 1)
  @debug.assert_eq(replaced.opaque_items[0].format, "clap-state")
}

///|
test "attached_plugins tolerates foreign entities" {
  let mut project = @plugin.attach(@ir.Project::empty("Demo"), demo_attached())
  project = {
    ..project,
    entities: project.entities +
    [
      {
        id: "x1",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Bass",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [],
      },
      {
        id: "x2",
        plane: @ir.Plane::Sound,
        kind: "plugin",
        label: "Mystery",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("format", "au"), ("state", "x2-state")],
      },
      {
        id: "x3",
        plane: @ir.Plane::Sound,
        kind: "plugin",
        label: "Broken",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("format", "vst3"), ("state", "nowhere")],
      },
      {
        id: "x4",
        plane: @ir.Plane::Sound,
        kind: "plugin-parameter",
        label: "Odd",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("plugin", "x3"), ("param-id", "zz"), ("value", "zz")],
      },
    ],
    opaque_items: project.opaque_items +
    [{ id: "nekobi1-state", format: "clap-state", payload: "not!base64", }],
  }
  let back = @plugin.attached_plugins(project)
  @debug.assert_eq(back.length(), 2)
  // The later opaque item with the same id wins the scan,
  // and invalid base64 reads as empty state.
  @debug.assert_eq(back[0].state, b"")
  @debug.assert_eq(back[1].instance_id, "x3")
  @debug.assert_eq(back[1].descriptor.format, @plugin.Format::Vst3)
  @debug.assert_eq(back[1].parameters.length(), 1)
  @debug.assert_eq(back[1].parameters[0].parameter.id, 0U)
  @debug.assert_eq(back[1].parameters[0].value, 0.0)
}

///|
test "plan events from notes and automation" {
  let project : @ir.Project = {
    ..@ir.Project::empty("Demo"),
    bpm: 120.0,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Bass",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C3",
        midi=48,
        velocity=127,
      ),
      @ir.Note::new(
        id="n2",
        track="Bass",
        start=@ir.Rational::from_int(1),
        duration=@ir.Rational::from_int(1),
        spelled="D3",
        midi=50,
        cents=50.0,
        velocity=64,
      ),
      @ir.Note::new(
        id="n3",
        track="Lead",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(4),
        spelled="C5",
        midi=72,
      ),
    ],
    automation: [
      {
        at: @ir.Rational::from_int(1),
        param: "plugin/nekobi1/2",
        value: 80.0,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(0),
        param: "volume",
        value: 0.5,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(0),
        param: "plugin/other/2",
        value: 10.0,
        interp: "linear",
      },
    ],
  }
  let (events, frames) = @plugin.plan_events(
    project,
    track="Bass",
    instance_id="nekobi1",
    sample_rate=44100,
    tail_seconds=1.0,
  )
  // 120 bpm: one beat is 22050 samples. At beat 1 the
  // parameter, the note off and the note on share a sample
  // in that order.
  @debug.assert_eq(events.length(), 5)
  @debug.assert_eq(events[0].kind, @plugin.EventKind::NoteOn)
  @debug.assert_eq(events[0].sample, 0)
  @debug.assert_eq(events[0].value, 1.0)
  @debug.assert_eq(events[1].kind, @plugin.EventKind::ParamValue)
  @debug.assert_eq(events[1].sample, 22050)
  @debug.assert_eq(events[1].param_id, 2U)
  @debug.assert_eq(events[1].value, 80.0)
  @debug.assert_eq(events[2].kind, @plugin.EventKind::NoteOff)
  @debug.assert_eq(events[3].kind, @plugin.EventKind::NoteOn)
  @debug.assert_eq(events[3].key, 50)
  @debug.assert_eq(events[3].cents, 50.0)
  @debug.assert_eq(events[4].cents, 50.0)
  @debug.assert_eq(events[0].cents, 0.0)
  @debug.assert_eq(events[1].cents, 0.0)
  @debug.assert_eq(events[4].kind, @plugin.EventKind::NoteOff)
  @debug.assert_eq(events[4].sample, 44100)
  // End beat is 4 (the lead note), 2 seconds, plus tail.
  @debug.assert_eq(frames, 132300)
  let (all_events, _) = @plugin.plan_events(
    project,
    track="",
    instance_id="nekobi1",
    sample_rate=44100,
    tail_seconds=0.0,
  )
  @debug.assert_eq(all_events.length(), 7)
}

///|
test "event encoding and audio decoding" {
  let events : Array[@plugin.Event] = [
    { sample: 0, kind: NoteOn, key: 48, param_id: 0U, value: 0.5, cents: 50.0, },
    {
      sample: 22050,
      kind: NoteOff,
      key: 48,
      param_id: 0U,
      value: 0.0,
      cents: 50.0,
    },
    {
      sample: 22050,
      kind: ParamValue,
      key: -1,
      param_id: 2U,
      value: 80.0,
      cents: 0.0,
    },
  ]
  let encoded = @plugin.encode_events(events)
  @debug.assert_eq(encoded.length(), 96)
  @debug.assert_eq(encoded[4].to_int(), 0)
  @debug.assert_eq(encoded[8].to_int(), 48)
  @debug.assert_eq(encoded[32 + 4].to_int(), 1)
  @debug.assert_eq(encoded[64 + 4].to_int(), 2)
  @debug.assert_eq(encoded[64 + 12].to_int(), 2)
  // float32 0.5 is 0x3F000000 little-endian at offset 16.
  @debug.assert_eq(encoded[18].to_int(), 0x00)
  @debug.assert_eq(encoded[19].to_int(), 0x3F)
  // float32 50.0 is 0x42480000 little-endian at offset 20.
  @debug.assert_eq(encoded[22].to_int(), 0x48)
  @debug.assert_eq(encoded[23].to_int(), 0x42)
  let encoded_audio = @plugin.encode_f32_stereo([0.5, -0.25])
  @debug.assert_eq(encoded_audio.length(), 8)
  @debug.assert_eq(@plugin.decode_f32_stereo(encoded_audio), [0.5, -0.25])
  let audio = @plugin.decode_f32_stereo(encoded[16:20].to_owned() + b"\x00\x00")
  @debug.assert_eq(audio.length(), 1)
  @debug.assert_eq(audio[0], 0.5)
  @debug.assert_eq(@plugin.decode_f32_stereo(b"").length(), 0)
  @debug.assert_eq(@plugin.difference_rms([0.5, -0.5], [0.5, -0.5]), 0.0)
  @debug.assert_eq(@plugin.difference_rms([], []), 0.0)
  let diff = @plugin.difference_rms([1.0, 0.0], [0.0, 0.0, 5.0])
  @debug.assert_eq(diff > 0.7 && diff < 0.71, true)
}

///|
test "attach keeps other registries" {
  let project = {
    ..@ir.Project::empty("x"),
    registries: [
      {
        id: "other",
        kind: @ir.RegistryKind::Device,
        name: "Other",
        state: "other.id",
      },
    ],
  }
  let attached = @plugin.attach(project, demo_attached())
  @debug.assert_eq(attached.registries.length(), 2)
}

///|
fn sine_stereo(freq : Double, frames : Int32) -> Array[Double] {
  let out : Array[Double] = []
  for i in 0..<frames {
    let t = i.to_double() / 44100.0
    let v = 0.5 * @math.sin(2.0 * @math.PI * freq * t) +
      0.2 * @math.sin(4.0 * @math.PI * freq * t)
    out.push(v)
    out.push(v)
  }
  out
}

///|
test "fundamental estimation" {
  let a4 = @plugin.estimate_fundamental(
    sine_stereo(440.0, 44100),
    44100,
    200.0,
    600.0,
  )
  @debug.assert_eq(a4 > 438.0 && a4 < 442.0, true)
  // A quarter tone sharp: 440 * 2^(50/1200) is about 452.9.
  let sharp = @plugin.estimate_fundamental(
    sine_stereo(452.9, 44100),
    44100,
    200.0,
    600.0,
  )
  @debug.assert_eq(sharp > 450.0 && sharp < 456.0, true)
  @debug.assert_eq(
    @plugin.estimate_fundamental(Array::make(88200, 0.0), 44100, 200.0, 600.0),
    0.0,
  )
  @debug.assert_eq(
    @plugin.estimate_fundamental(sine_stereo(440.0, 100), 44100, 200.0, 600.0),
    0.0,
  )
  @debug.assert_eq(
    @plugin.estimate_fundamental(sine_stereo(440.0, 44100), 0, 200.0, 600.0),
    0.0,
  )
  @debug.assert_eq(
    @plugin.estimate_fundamental(sine_stereo(440.0, 44100), 44100, 600.0, 200.0),
    0.0,
  )
  // A decaying burst has no strong period in range.
  let burst : Array[Double] = []
  let mut seed : UInt32 = 22222U
  for _ in 0..<44100 {
    seed = seed * 1664525U + 1013904223U
    let noise = (seed % 2000U).to_double() / 1000.0 - 1.0
    burst.push(noise * 0.5)
    burst.push(noise * 0.5)
  }
  @debug.assert_eq(
    @plugin.estimate_fundamental(burst, 44100, 200.0, 600.0),
    0.0,
  )
}
