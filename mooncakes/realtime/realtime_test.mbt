///|
test "block budget and count" {
  @debug.assert_eq(@realtime.budget_us(512, 48000) > 10666.0, true)
  @debug.assert_eq(@realtime.budget_us(512, 48000) < 10667.0, true)
  @debug.assert_eq(@realtime.block_count(1024, 512), 2)
  @debug.assert_eq(@realtime.block_count(1025, 512), 3)
  @debug.assert_eq(@realtime.block_count(0, 512), 0)
}

///|
test "summarize measures headroom, jitter and dropouts" {
  let times : Array[Double] = []
  for i in 0..<100 {
    times.push(100.0 + i.to_double())
  }
  let stats = @realtime.summarize(times, 150.0)
  @debug.assert_eq(stats.blocks, 100)
  @debug.assert_eq(stats.mean_us, 149.5)
  @debug.assert_eq(stats.p50_us, 149.0)
  @debug.assert_eq(stats.p95_us, 194.0)
  @debug.assert_eq(stats.p99_us, 198.0)
  @debug.assert_eq(stats.max_us, 199.0)
  @debug.assert_eq(stats.jitter_us, 49.0)
  @debug.assert_eq(stats.budget_us, 150.0)
  @debug.assert_eq(stats.dropouts, 49)
  @debug.assert_eq(stats.headroom_percent < 0.0, true)
  let empty = @realtime.summarize([], 1000.0)
  @debug.assert_eq(empty.blocks, 0)
  @debug.assert_eq(empty.max_us, 0.0)
  @debug.assert_eq(empty.headroom_percent, 100.0)
  let shuffled = @realtime.summarize([30.0, 10.0, 20.0], 100.0)
  @debug.assert_eq(shuffled.p50_us, 20.0)
  @debug.assert_eq(shuffled.max_us, 30.0)
  let one = @realtime.summarize([42.0], 100.0)
  @debug.assert_eq(one.p50_us, 42.0)
  @debug.assert_eq(one.p99_us, 42.0)
  @debug.assert_eq(one.dropouts, 0)
}

///|
test "delay compensation aligns paths to the slowest" {
  let paths : Array[@realtime.PathLatency] = [
    { name: "synth", latency_frames: 0, tail_frames: 100, },
    { name: "reverb", latency_frames: 256, tail_frames: 96000, },
    { name: "odd", latency_frames: -5, tail_frames: -1, },
  ]
  @debug.assert_eq(@realtime.compensation_delays(paths), [256, 0, 256])
  @debug.assert_eq(@realtime.total_latency_frames(paths, 1024), 1280)
  @debug.assert_eq(@realtime.total_latency_frames(paths, -10), 256)
  @debug.assert_eq(@realtime.tail_frames(paths), 96000)
  @debug.assert_eq(@realtime.compensation_delays([]), [])
  @debug.assert_eq(@realtime.tail_frames([]), 0)
}

///|
test "delay line delays an impulse by whole frames" {
  let line = @realtime.new_delay(3)
  let (out1, line) = @realtime.delay_block(line, [1.0, 0.5, 0.0, 0.0])
  @debug.assert_eq(out1, [0.0, 0.0, 0.0, 0.0])
  let (out2, line) = @realtime.delay_block(line, [0.0, 0.0, 0.0, 0.0])
  @debug.assert_eq(out2, [0.0, 0.0, 1.0, 0.5])
  @debug.assert_eq(line.delay_frames, 3)
  let (same, _) = @realtime.delay_block(@realtime.new_delay(0), [0.25, -0.25])
  @debug.assert_eq(same, [0.25, -0.25])
  let (clamped, _) = @realtime.delay_block(@realtime.new_delay(-2), [1.0, 1.0])
  @debug.assert_eq(clamped, [1.0, 1.0])
}

///|
fn sample_project() -> @ir.Project {
  {
    ..@ir.Project::empty("Sample"),
    notes: [
      @ir.Note::new(
        id="n0",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60,
      ),
    ],
  }
}

///|
test "edit commands produce the next snapshot" {
  let state = @realtime.new_engine(sample_project())
  @debug.assert_eq(state.gain, 1.0)
  let state = @realtime.apply_commands(state, [
    @realtime.EditCommand::Transpose(2),
    @realtime.EditCommand::AddNote(
      "Main",
      @ir.Rational::from_int(4),
      @ir.Rational::new(1, 2),
      65,
      90,
    ),
    @realtime.EditCommand::SetGain(0.5),
    @realtime.EditCommand::SetParam(7U, 0.25),
  ])
  @debug.assert_eq(state.project.notes.length(), 2)
  @debug.assert_eq(state.project.notes[0].midi, 62)
  @debug.assert_eq(state.project.notes[1].midi, 65)
  @debug.assert_eq(state.project.notes[1].spelled, "F4")
  @debug.assert_eq(state.project.notes[1].velocity, 90)
  @debug.assert_eq(state.gain, 0.5)
  let (changes, state) = @realtime.take_param_changes(state)
  @debug.assert_eq(changes.length(), 1)
  @debug.assert_eq(changes[0].0, 7U)
  @debug.assert_eq(changes[0].1, 0.25)
  @debug.assert_eq(state.param_changes.length(), 0)
  // The previous snapshot is untouched by the edit.
  let before = @realtime.new_engine(sample_project())
  let _ = @realtime.apply_command(before, @realtime.EditCommand::Transpose(12))
  @debug.assert_eq(before.project.notes[0].midi, 60)
}

///|
test "scheduled edits are due at their block" {
  let edits : Array[@realtime.ScheduledEdit] = [
    { at_block: 2, command: @realtime.EditCommand::SetGain(0.5), },
    { at_block: 5, command: @realtime.EditCommand::Transpose(1), },
    { at_block: 2, command: @realtime.EditCommand::SetGain(0.25), },
  ]
  let (due, rest) = @realtime.due_edits(edits, 2)
  @debug.assert_eq(due.length(), 2)
  @debug.assert_eq(rest.length(), 1)
  @debug.assert_eq(rest[0].at_block, 5)
  let (due, rest) = @realtime.due_edits(rest, 9)
  @debug.assert_eq(due.length(), 1)
  @debug.assert_eq(rest.length(), 0)
}

///|
test "events in a block are rebased to the block start" {
  let events : Array[@plugin.Event] = [
    {
      sample: 100,
      kind: NoteOn,
      key: 60,
      param_id: 0U,
      value: 0.8,
      cents: 25.0,
    },
    {
      sample: 512,
      kind: NoteOff,
      key: 60,
      param_id: 0U,
      value: 0.0,
      cents: 25.0,
    },
    {
      sample: 700,
      kind: ParamValue,
      key: -1,
      param_id: 3U,
      value: 0.5,
      cents: 0.0,
    },
    {
      sample: 1024,
      kind: NoteOn,
      key: 62,
      param_id: 0U,
      value: 0.8,
      cents: 0.0,
    },
  ]
  let block = @realtime.events_in_block(events, 512, 512)
  @debug.assert_eq(block.length(), 2)
  @debug.assert_eq(block[0].sample, 0)
  @debug.assert_eq(block[1].sample, 188)
  @debug.assert_eq(block[1].param_id, 3U)
}
