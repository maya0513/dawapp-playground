///|
fn demo() -> @ir.Project {
  let mut p = @ir.Project::empty("Demo")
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
      ),
      @ir.Note::new(
        id="n2",
        track="Pad",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(4),
        spelled="D4",
        midi=62,
        velocity=60,
      ),
      @ir.Note::new(
        id="n3",
        track="Bass",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(4),
        spelled="D3",
        midi=50,
        velocity=80,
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
        attrs: [("instrument", "koto"), ("pan", "-0.2")],
      },
      {
        id: "track-Pad",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Pad",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("instrument", "pad"), ("pan", "0.2")],
      },
      {
        id: "track-Bass",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Bass",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("instrument", "bass"), ("pan", "0")],
      },
    ],
    automation: [
      {
        at: @ir.Rational::from_int(0),
        param: "volume",
        value: 0.9,
        interp: "linear",
      },
    ],
  }
  p
}

///|
test "voices produce sound" {
  for
    instrument in ["koto", "piano", "pad", "bass", "flute", "cello", "unknown"] {
    let samples = @render.voice(instrument, 440.0, 0.5, 44100)
    @debug.assert_eq(samples.length(), 22050)
    @debug.assert_eq(@render.peak(samples) > 0.05, true)
    @debug.assert_eq(@render.rms(samples) > 0.001, true)
  }
  @debug.assert_eq(@render.rms([]), 0.0)
  @debug.assert_eq(@render.peak([]), 0.0)
}

///|
test "render project to wav" {
  let config = @render.default_config()
  let samples = @render.render_samples(demo(), config)
  @debug.assert_eq(samples.length() > 44100 * 2, true)
  @debug.assert_eq(@render.peak(samples) <= 1.0, true)
  @debug.assert_eq(@render.peak(samples) > 0.1, true)
  let wav = @render.render_wav(demo(), config)
  @debug.assert_eq(wav.length() > 44, true)
  @debug.assert_eq(wav[0], b'R')
  @debug.assert_eq(wav[1], b'I')
}

///|
test "more render branches" {
  let tiny = @render.voice("koto", 30000.0, 0.1, 44100)
  @debug.assert_eq(tiny.length(), 4410)
  let mut p = demo()
  let notes : Array[@ir.Note] = []
  for i in 0..<40 {
    notes.push(
      @ir.Note::new(
        id="loud\{i}",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="D5",
        midi=74,
        velocity=127,
      ),
    )
  }
  p = { ..p, notes, }
  let samples = @render.render_samples(p, @render.default_config())
  @debug.assert_eq(@render.peak(samples) <= 1.0, true)
  @debug.assert_eq(@render.peak(samples) > 0.9, true)
}

///|
test "pan is clamped and invalid sample rate is empty" {
  for pan in ["2", "-2"] {
    let mut p = demo()
    p = {
      ..p,
      entities: [
        {
          id: "track-Melody",
          plane: @ir.Plane::Sound,
          kind: "track",
          label: "Melody",
          start: @ir.Rational::from_int(0),
          duration: @ir.Rational::from_int(0),
          attrs: [("instrument", "cello"), ("pan", pan)],
        },
      ],
    }
    let samples = @render.render_samples(p, @render.default_config())
    @debug.assert_eq(@render.peak(samples) <= 1.0, true)
    @debug.assert_eq(@render.peak(samples) > 0.0, true)
  }
  let invalid : @render.RenderConfig = {
    sample_rate: 0,
    reverb_mix: 0.22,
    master_gain: 0.8,
  }
  @debug.assert_eq(@render.render_wav(demo(), invalid).length(), 0)
  @debug.assert_eq(
    @render.wav_of_samples([0.5, -0.5], 44100).length() > 44,
    true,
  )
  @debug.assert_eq(@render.wav_of_samples([0.5, -0.5], 0).length(), 0)
}

///|
fn reverb_input(frames : Int32) -> Array[Double] {
  let out : Array[Double] = []
  let mut seed : UInt32 = 424242U
  for i in 0..<frames {
    seed = seed * 1664525U + 1013904223U
    let noise = (seed % 2000U).to_double() / 1000.0 - 1.0
    let decay = if i < 11025 { 1.0 } else { 0.0 }
    out.push(noise * 0.5 * decay)
    out.push(noise * 0.3 * decay)
  }
  out
}

///|
test "streaming reverb matches the offline reverb" {
  let input = reverb_input(44100)
  let offline = @render.reverb_samples(input, 48000, 0.22)
  for block in [512, 64, 1, 1024, 333] {
    let stream = @render.new_reverb_stream(48000, 0.22)
    let joined : Array[Double] = []
    let mut start = 0
    while start < input.length() {
      let end = if start + block * 2 <= input.length() {
        start + block * 2
      } else {
        input.length()
      }
      let chunk = stream.process_block(input[start:end].to_owned())
      for sample in chunk {
        joined.push(sample)
      }
      start = end
    }
    @debug.assert_eq(joined.length(), offline.length())
    let mut max_diff = 0.0
    for i in 0..<offline.length() {
      let diff = joined[i] - offline[i]
      let magnitude = if diff < 0.0 { -diff } else { diff }
      if magnitude > max_diff {
        max_diff = magnitude
      }
    }
    @debug.assert_eq(max_diff < 0.000000001, true)
  }
  // The wet tail is audible after the input burst ends,
  // and a fresh stream fed silence stays silent.
  let tail = offline[11025 * 2:22050 * 2]
  @debug.assert_eq(@render.rms(tail.to_owned()) > 0.001, true)
  let silent = @render.new_reverb_stream(48000, 0.22).process_block(
    Array::make(1024, 0.0),
  )
  @debug.assert_eq(@render.peak(silent), 0.0)
  // Mix zero is the dry signal; an odd trailing sample is
  // dropped; a very low sample rate still processes.
  let dry = @render.new_reverb_stream(48000, 0.0).process_block([
    0.5, -0.5, 0.25,
  ])
  @debug.assert_eq(dry, [0.5, -0.5])
  let low = @render.new_reverb_stream(100, 0.22).process_block(
    reverb_input(200),
  )
  @debug.assert_eq(low.length(), 400)
  @debug.assert_eq(@render.reverb_samples([], 48000, 0.22).length(), 0)
}
