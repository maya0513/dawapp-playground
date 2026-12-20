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
