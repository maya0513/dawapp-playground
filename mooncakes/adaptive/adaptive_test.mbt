///|
fn segment(name : String, midi : Int32) -> @adaptive.Segment {
  {
    name,
    beats: @ir.Rational::from_int(4),
    notes: [
      @ir.Note::new(
        id=name + "-n",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(4),
        spelled="C4",
        midi~,
      ),
    ],
  }
}

///|
fn machine() -> @adaptive.Machine {
  {
    states: ["calm", "tense", "combat"],
    segments: [segment("calm", 60), segment("tense", 62), segment("combat", 64)],
    transitions: [
      {
        from_state: "calm",
        to_state: "tense",
        quantize_beats: @ir.Rational::from_int(4),
      },
      {
        from_state: "tense",
        to_state: "combat",
        quantize_beats: @ir.Rational::from_int(4),
      },
      {
        from_state: "combat",
        to_state: "calm",
        quantize_beats: @ir.Rational::from_int(8),
      },
    ],
    current: "calm",
  }
}

///|
test "transitions quantize to the grid" {
  let m = machine()
  @debug.assert_eq(
    m.transition_beat("tense", @ir.Rational::new(5, 2)),
    Some(@ir.Rational::from_int(4)),
  )
  @debug.assert_eq(m.transition_beat("combat", @ir.Rational::from_int(0)), None)
  @debug.assert_eq(m.segment("tense").unwrap().beats, @ir.Rational::from_int(4))
  @debug.assert_eq(m.segment("nope"), None)
}

///|
test "intensity selects state" {
  let thresholds = [(0.0, "calm"), (0.4, "tense"), (0.75, "combat")]
  @debug.assert_eq(@adaptive.state_for_intensity(thresholds, 0.1), "calm")
  @debug.assert_eq(@adaptive.state_for_intensity(thresholds, 0.5), "tense")
  @debug.assert_eq(@adaptive.state_for_intensity(thresholds, 0.9), "combat")
  @debug.assert_eq(@adaptive.state_for_intensity([], 0.9), "")
}

///|
test "euclidean rhythms" {
  @debug.assert_eq(@adaptive.euclidean(3, 8), [
    true, false, false, true, false, false, true, false,
  ])
  @debug.assert_eq(@adaptive.euclidean(0, 4), [false, false, false, false])
  @debug.assert_eq(@adaptive.euclidean(4, 4), [true, true, true, true])
}

///|
test "pattern functions and machine runs" {
  let base = segment("calm", 60).notes
  let cycle0 = @adaptive.pattern_notes(
    base,
    0,
    @ir.Rational::from_int(4),
    2,
    12,
  )
  let cycle1 = @adaptive.pattern_notes(
    base,
    1,
    @ir.Rational::from_int(4),
    2,
    12,
  )
  @debug.assert_eq(cycle0[0].midi, 60)
  @debug.assert_eq(cycle1[0].midi, 72)
  @debug.assert_eq(cycle1[0].start, @ir.Rational::from_int(4))
  let thresholds = [(0.0, "calm"), (0.4, "tense"), (0.75, "combat")]
  let script = [
    (@ir.Rational::from_int(0), 0.1),
    (@ir.Rational::from_int(4), 0.5),
    (@ir.Rational::from_int(8), 0.9),
  ]
  let notes = @adaptive.run_machine(
    machine(),
    thresholds,
    script,
    @ir.Rational::from_int(12),
  )
  @debug.assert_eq(notes.length(), 3)
  @debug.assert_eq(notes[0].midi, 60)
  @debug.assert_eq(notes[2].midi, 64)
}

///|
test "machine edge cases" {
  let thresholds = [(0.0, "calm"), (0.9, "combat")]
  let script = [(@ir.Rational::from_int(0), 0.95)]
  let notes = @adaptive.run_machine(
    machine(),
    thresholds,
    script,
    @ir.Rational::from_int(4),
  )
  @debug.assert_eq(notes.length(), 1)
  let broken = { ..machine(), current: "nowhere", }
  let none = @adaptive.run_machine(
    broken,
    thresholds,
    [],
    @ir.Rational::from_int(4),
  )
  @debug.assert_eq(none.length(), 0)
}
