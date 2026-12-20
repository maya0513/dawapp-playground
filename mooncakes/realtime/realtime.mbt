///|
/// Real-time playback, the pure part: block budgets and
/// timing statistics, plug-in delay compensation, a stereo
/// delay line, and edit commands that an editor thread
/// hands to the audio loop through a queue and that take
/// effect at a block boundary.
///
/// Nothing here touches a device, a clock or a thread. The
/// native side (mooncakes/audio for ALSA output, the clock
/// and the lock-free queue; mooncakes/clap and
/// mooncakes/vst3 for streaming plug-in processing) is glue
/// behind narrow C boundaries, and the wiring that runs the
/// loop is mooncakes/cmd/realtime_cli. Keeping the decisions
/// pure is what makes them testable on every target.
///
/// Latency and tail live here, not in the project document.
/// They are properties of a running instance at a sample
/// rate and block size, reported by the host at stream
/// start; the document abstraction in mooncakes/plugin
/// (descriptor, identified parameters, opaque state) has no
/// place for them, and stage 3 found it does not need one.
/// The runtime layer queries them and compensates.

///|
/// Microseconds available to produce one block.
pub fn budget_us(block_frames : Int32, sample_rate : Int32) -> Double {
  block_frames.to_double() * 1000000.0 / sample_rate.to_double()
}

///|
/// Blocks needed to cover total_frames at block_frames each.
pub fn block_count(total_frames : Int32, block_frames : Int32) -> Int32 {
  (total_frames + block_frames - 1) / block_frames
}

///|
/// Summary of measured per-block processing times.
#derive(Eq, Debug)
pub(all) struct BlockStats {
  blocks : Int32
  mean_us : Double
  p50_us : Double
  p95_us : Double
  p99_us : Double
  max_us : Double
  /// p99 - p50: how much the slow blocks stray from the
  /// typical block.
  jitter_us : Double
  budget_us : Double
  /// Blocks whose processing time exceeded the budget:
  /// on a real device these are dropouts.
  dropouts : Int32
  /// Percent of the budget left unused at p99.
  headroom_percent : Double
}

///|
fn sorted_copy(values : Array[Double]) -> Array[Double] {
  let out = values.copy()
  for i in 1..<out.length() {
    let mut j = i
    while j > 0 && out[j - 1] > out[j] {
      let t = out[j - 1]
      out[j - 1] = out[j]
      out[j] = t
      j = j - 1
    }
  }
  out
}

///|
fn percentile(sorted : Array[Double], percent : Double) -> Double {
  // Nearest rank, for the percents used here (50, 95, 99)
  // and a non-empty sorted array.
  let rank = (percent / 100.0 * sorted.length().to_double() + 0.999999).to_int()
  sorted[rank - 1]
}

///|
/// Summarize per-block processing times against a budget.
/// An empty measurement summarizes to zeros.
pub fn summarize(times_us : Array[Double], budget : Double) -> BlockStats {
  if times_us.length() == 0 {
    return {
      blocks: 0,
      mean_us: 0.0,
      p50_us: 0.0,
      p95_us: 0.0,
      p99_us: 0.0,
      max_us: 0.0,
      jitter_us: 0.0,
      budget_us: budget,
      dropouts: 0,
      headroom_percent: 100.0,
    }
  }
  let sorted = sorted_copy(times_us)
  let mut sum = 0.0
  let mut dropouts = 0
  for t in times_us {
    sum = sum + t
    if t > budget {
      dropouts = dropouts + 1
    }
  }
  let p50 = percentile(sorted, 50.0)
  let p99 = percentile(sorted, 99.0)
  {
    blocks: times_us.length(),
    mean_us: sum / times_us.length().to_double(),
    p50_us: p50,
    p95_us: percentile(sorted, 95.0),
    p99_us: p99,
    max_us: sorted[sorted.length() - 1],
    jitter_us: p99 - p50,
    budget_us: budget,
    dropouts,
    headroom_percent: (1.0 - p99 / budget) * 100.0,
  }
}

///|
/// Latency and tail of one running signal path, as reported
/// by its host (a plug-in instance, or zero for the built-in
/// synth). Frames at the stream sample rate.
#derive(Eq, Debug)
pub(all) struct PathLatency {
  name : String
  latency_frames : Int32
  tail_frames : Int32
}

///|
fn clamped(value : Int32) -> Int32 {
  if value < 0 {
    0
  } else {
    value
  }
}

///|
/// Plug-in delay compensation: delay every path by the
/// difference to the slowest path, so all paths reach the
/// mix aligned. The slowest path itself is not delayed.
pub fn compensation_delays(paths : Array[PathLatency]) -> Array[Int32] {
  let mut slowest = 0
  for path in paths {
    if clamped(path.latency_frames) > slowest {
      slowest = clamped(path.latency_frames)
    }
  }
  let out : Array[Int32] = []
  for path in paths {
    out.push(slowest - clamped(path.latency_frames))
  }
  out
}

///|
/// End-to-end latency in frames: the slowest path plus the
/// device buffer that still has to drain after it.
pub fn total_latency_frames(
  paths : Array[PathLatency],
  device_buffer_frames : Int32,
) -> Int32 {
  let mut slowest = 0
  for path in paths {
    if clamped(path.latency_frames) > slowest {
      slowest = clamped(path.latency_frames)
    }
  }
  slowest + clamped(device_buffer_frames)
}

///|
/// Frames to keep rendering after the last note so the
/// longest tail is heard.
pub fn tail_frames(paths : Array[PathLatency]) -> Int32 {
  let mut longest = 0
  for path in paths {
    if clamped(path.tail_frames) > longest {
      longest = clamped(path.tail_frames)
    }
  }
  longest
}

///|
/// A stereo delay line, as a value: feed a block, get the
/// delayed block and the next line. This is what applies a
/// compensation delay to a path.
#derive(Eq, Debug)
pub(all) struct DelayLine {
  ring : Array[Double]
  index : Int32
  delay_frames : Int32
}

///|
pub fn new_delay(delay_frames : Int32) -> DelayLine {
  let frames = clamped(delay_frames)
  { ring: Array::make(frames * 2, 0.0), index: 0, delay_frames: frames, }
}

///|
pub fn delay_block(
  line : DelayLine,
  input : Array[Double],
) -> (Array[Double], DelayLine) {
  if line.delay_frames == 0 {
    return (input.copy(), line)
  }
  let ring = line.ring.copy()
  let out : Array[Double] = Array::make(input.length(), 0.0)
  let mut index = line.index
  for frame in 0..<(input.length() / 2) {
    let at = index * 2
    out[frame * 2] = ring[at]
    out[frame * 2 + 1] = ring[at + 1]
    ring[at] = input[frame * 2]
    ring[at + 1] = input[frame * 2 + 1]
    index = (index + 1) % line.delay_frames
  }
  (out, { ring, index, delay_frames: line.delay_frames, })
}

///|
/// One edit handed from the editor side to the audio loop.
/// The loop applies queued edits at a block boundary, so a
/// block is always rendered from one consistent snapshot
/// and the audio side never waits on the editor.
#derive(Eq, Debug)
pub(all) enum EditCommand {
  Transpose(Int32)
  /// track, start, duration, midi, velocity
  AddNote(String, @ir.Rational, @ir.Rational, Int32, Int32)
  SetGain(Double)
  /// plug-in parameter id and plain value
  SetParam(UInt32, Double)
}

///|
/// What the audio loop renders from: the current project
/// snapshot, the master gain, and plug-in parameter changes
/// waiting to be sent as events in the next block.
#derive(Eq, Debug)
pub(all) struct EngineState {
  project : @ir.Project
  gain : Double
  param_changes : Array[(UInt32, Double)]
}

///|
pub fn new_engine(project : @ir.Project) -> EngineState {
  { project, gain: 1.0, param_changes: [], }
}

///|
fn spelled_of(midi : Int32) -> String {
  let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
  let pc = (midi % 12 + 12) % 12
  names[pc] + "\{midi / 12 - 1}"
}

///|
/// Apply one edit, producing the next snapshot. The project
/// itself is a value, so the previous snapshot stays valid
/// for the block that is still sounding.
pub fn apply_command(state : EngineState, command : EditCommand) -> EngineState {
  match command {
    Transpose(semitones) =>
      { ..state, project: @edit.transpose(state.project, semitones), }
    AddNote(track, start, duration, midi, velocity) => {
      let notes = state.project.notes.copy()
      notes.push(
        @ir.Note::new(
          id="edit-\{notes.length()}",
          track~,
          start~,
          duration~,
          spelled=spelled_of(midi),
          midi~,
          velocity~,
        ),
      )
      { ..state, project: { ..state.project, notes, }, }
    }
    SetGain(gain) => { ..state, gain, }
    SetParam(param_id, value) => {
      let param_changes = state.param_changes.copy()
      param_changes.push((param_id, value))
      { ..state, param_changes, }
    }
  }
}

///|
pub fn apply_commands(
  state : EngineState,
  commands : Array[EditCommand],
) -> EngineState {
  let mut out = state
  for command in commands {
    out = apply_command(out, command)
  }
  out
}

///|
/// Drain the parameter changes accumulated by edits, to be
/// sent as events at the start of the next block.
pub fn take_param_changes(
  state : EngineState,
) -> (Array[(UInt32, Double)], EngineState) {
  (state.param_changes, { ..state, param_changes: [], })
}

///|
/// An edit scheduled for a block, for scripted verification
/// of the edit-while-playing path.
#derive(Eq, Debug)
pub(all) struct ScheduledEdit {
  at_block : Int32
  command : EditCommand
}

///|
/// Split scheduled edits into those due at or before this
/// block and the rest, preserving order in both.
pub fn due_edits(
  edits : Array[ScheduledEdit],
  block : Int32,
) -> (Array[EditCommand], Array[ScheduledEdit]) {
  let due : Array[EditCommand] = []
  let rest : Array[ScheduledEdit] = []
  for edit in edits {
    if edit.at_block <= block {
      due.push(edit.command)
    } else {
      rest.push(edit)
    }
  }
  (due, rest)
}

///|
/// The planned plug-in events that fall in one block,
/// rebased to the block start, for streaming processing.
pub fn events_in_block(
  events : Array[@plugin.Event],
  block_start : Int32,
  block_frames : Int32,
) -> Array[@plugin.Event] {
  let out : Array[@plugin.Event] = []
  for event in events {
    if event.sample >= block_start && event.sample < block_start + block_frames {
      out.push({ ..event, sample: event.sample - block_start, })
    }
  }
  out
}
