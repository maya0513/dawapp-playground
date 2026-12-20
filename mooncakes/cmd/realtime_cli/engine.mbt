///|
/// Real-time playback wiring: the block loop, the built-in
/// synth block renderer, and the plug-in stream adapter.
/// The pure decisions (budgets, statistics, compensation,
/// edit application) are in mooncakes/realtime; devices,
/// the clock and the edit queue are in mooncakes/audio.
///
/// Threading, honestly: the audio loop runs on the main
/// thread and is paced by the blocking device write, or by
/// absolute sleep when the device is ALSA's null device,
/// which discards samples without pacing. The editor runs
/// on its own thread and only pushes commands into the
/// lock-free queue; the loop drains it at block boundaries
/// and renders each block from one project snapshot. There
/// is no device callback thread and no priority scheduling
/// yet, and MoonBit allocation (event lists, sample arrays,
/// voice synthesis on a cache miss) happens inside the
/// block. The measurements say what that costs.

///|
fn[T] fail(message : String) -> T {
  eprintln(message)
  @env.exit(1)
  // Unreachable: exit does not return.
  fail(message)
}

///|
fn fmt(value : Double, digits : Int32) -> String {
  let mut scale = 1.0
  for _ in 0..<digits {
    scale = scale * 10.0
  }
  let scaled = (value * scale + (if value < 0.0 { -0.5 } else { 0.5 })).to_int64()
  let sign = if scaled < 0 { "-" } else { "" }
  let magnitude = if scaled < 0 { -scaled } else { scaled }
  let scale_int = scale.to_int64()
  let whole = magnitude / scale_int
  let fraction = magnitude % scale_int
  if digits == 0 {
    return sign + "\{whole}"
  }
  let mut fraction_text = "\{fraction}"
  while fraction_text.length() < digits {
    fraction_text = "0" + fraction_text
  }
  sign + "\{whole}." + fraction_text
}

///|
fn read_project(path : String) -> @ir.Project {
  let text = @fs.read_file_to_string(path) catch {
    _ => {
      fail("could not read \{path}")
      ""
    }
  }
  let result = @markup.parse(text)
  for diagnostic in result.diagnostics {
    eprintln(diagnostic)
  }
  result.project
}

///|
/// One opened plug-in, whichever backend opened it, with
/// the streaming surface the loop needs. The same sum type
/// as in plugin_cli; the abstraction has no Instance type.
enum Instance {
  Clap(@clap.Instance)
  Vst3(@vst3.Instance)
}

///|
fn open_instance(path : String) -> Instance {
  if path.length() >= 5 && path[path.length() - 5:] == ".vst3" {
    match @vst3.open(path) {
      Ok(instance) => Vst3(instance)
      Err(message) => fail("open failed: " + message)
    }
  } else {
    match @clap.open(path) {
      Ok(instance) => Clap(instance)
      Err(message) => fail("open failed: " + message)
    }
  }
}

///|
fn Instance::name(self : Instance) -> String {
  match self {
    Clap(instance) => instance.descriptor.name + " (CLAP)"
    Vst3(instance) => instance.descriptor.name + " (VST3)"
  }
}

///|
fn Instance::latency(self : Instance) -> @realtime.PathLatency {
  match self {
    Clap(instance) =>
      {
        name: instance.descriptor.name,
        latency_frames: instance.latency_samples,
        tail_frames: instance.tail_samples,
      }
    Vst3(instance) =>
      {
        name: instance.descriptor.name,
        latency_frames: instance.latency_samples,
        tail_frames: instance.tail_samples,
      }
  }
}

///|
fn Instance::audio_inputs(self : Instance) -> Int32 {
  match self {
    Clap(instance) => instance.audio_inputs
    Vst3(instance) => instance.audio_inputs
  }
}

///|
fn Instance::stream_start(
  self : Instance,
  sample_rate : Int32,
  block_frames : Int32,
) -> Unit {
  let result = match self {
    Clap(instance) => instance.stream_start(sample_rate, block_frames)
    Vst3(instance) => instance.stream_start(sample_rate, block_frames)
  }
  match result {
    Ok(_) => ()
    Err(message) => fail("stream start failed: " + message)
  }
}

///|
fn Instance::stream_process(
  self : Instance,
  events : Array[@plugin.Event],
  frames : Int32,
  input : Array[Double],
) -> Array[Double] {
  let result = match self {
    Clap(instance) => instance.stream_process(events, frames, input~)
    Vst3(instance) => instance.stream_process(events, frames, input~)
  }
  match result {
    Ok(samples) => samples
    Err(message) => fail("stream process failed: " + message)
  }
}

///|
fn Instance::stream_stop(self : Instance) -> Unit {
  match self {
    Clap(instance) => instance.stream_stop()
    Vst3(instance) => instance.stream_stop()
  }
}

///|
fn Instance::close(self : Instance) -> Unit {
  match self {
    Clap(instance) => instance.close()
    Vst3(instance) => instance.close()
  }
}

///|
fn Instance::parameters(self : Instance) -> Array[@plugin.ParameterValue] {
  match self {
    Clap(instance) => instance.parameters()
    Vst3(instance) => instance.parameters()
  }
}

///|
/// Track attribute lookup, as in the offline renderer.
fn track_attr(project : @ir.Project, track : String, key : String) -> String {
  for entity in project.entities {
    if entity.kind == "track" && entity.label == track {
      return entity.attr(key)
    }
  }
  ""
}

///|
fn pan_gains(pan : Double) -> (Double, Double) {
  let clamped = if pan < -1.0 { -1.0 } else if pan > 1.0 { 1.0 } else { pan }
  let angle = (clamped + 1.0) * @math.PI / 4.0
  (@math.cos(angle), @math.sin(angle))
}

///|
fn automation_value(
  project : @ir.Project,
  param : String,
  beat : Double,
) -> Double? {
  let mut value : Double? = None
  for point in project.automation {
    if point.param == param && point.at.to_double() <= beat {
      value = Some(point.value)
    }
  }
  value
}

///|
/// Voice cache: synthesized note bodies by instrument,
/// frequency and length, as in the offline renderer. A
/// miss synthesizes inside the block; the measurements
/// include that cost, and an edit that transposes pays it
/// again for the new pitches. To keep an edit from
/// dropping out, a miss first looks for a cached voice of
/// the same instrument and length within an octave and
/// resamples it at the pitch ratio: formants shift and
/// decays shorten or lengthen, which is the real-time
/// trade against the offline renderer's exact voices.
type VoiceCache = Array[(String, Double, Double, Array[Double])]

///|
/// Returns the voice body and the resampling step to read
/// it at (1.0 for an exact voice).
fn cached_voice(
  cache : VoiceCache,
  instrument : String,
  freq : Double,
  seconds : Double,
  sample_rate : Int32,
  exact_only~ : Bool = false,
) -> (Array[Double], Double) {
  for (cached_instrument, cached_freq, cached_seconds, samples) in cache {
    if cached_instrument == instrument &&
      (cached_freq - freq) * (cached_freq - freq) < 0.01 &&
      (cached_seconds - seconds) * (cached_seconds - seconds) < 0.01 {
      return (samples, 1.0)
    }
  }
  let mut best : (Array[Double], Double) = ([], 1.0)
  let mut best_distance = 1.0
  for (cached_instrument, cached_freq, cached_seconds, samples) in cache {
    if cached_instrument == instrument &&
      (cached_seconds - seconds) * (cached_seconds - seconds) < 0.04 {
      let ratio = freq / cached_freq
      let distance = if ratio >= 1.0 { ratio - 1.0 } else { 1.0 / ratio - 1.0 }
      if ratio >= 0.5 && ratio <= 2.0 && distance < best_distance {
        best = (samples, ratio)
        best_distance = distance
      }
    }
  }
  if !exact_only && best.0.length() > 0 {
    return best
  }
  let samples = @render.voice(instrument, freq, seconds, sample_rate)
  cache.push((instrument, freq, seconds, samples))
  (samples, 1.0)
}

///|
/// One note placed on the sample timeline. Scheduling is
/// done once per snapshot, not per block: iterating every
/// note and integrating the tempo map in every block cost
/// most of the block budget before any sample was made.
struct ScheduledNote {
  offset : Int32
  ring_frames : Int32
  instrument : String
  freq : Double
  ring_seconds : Double
  note_seconds : Double
  gain : Double
  gl : Double
  gr : Double
}

///|
fn schedule_notes(
  project : @ir.Project,
  sample_rate : Int32,
  track_filter : String,
) -> Array[ScheduledNote] {
  let rate = sample_rate.to_double()
  let out : Array[ScheduledNote] = []
  for note in project.notes {
    if track_filter != "" && note.track != track_filter {
      continue
    }
    let start_seconds = project.beat_to_seconds(note.start)
    let note_seconds = project.beat_to_seconds(note.start.add(note.duration)) -
      start_seconds
    let ring_seconds = note_seconds + 1.8
    let pan = match @ir.parse_double(track_attr(project, note.track, "pan")) {
      Some(v) => v
      None => 0.0
    }
    let (gl, gr) = pan_gains(pan)
    let volume = match
      automation_value(project, "volume", note.start.to_double()) {
      Some(v) => v
      None => 1.0
    }
    out.push({
      offset: (start_seconds * rate).to_int(),
      ring_frames: (ring_seconds * rate).to_int(),
      instrument: track_attr(project, note.track, "instrument"),
      freq: note.frequency(),
      ring_seconds,
      note_seconds,
      gain: note.velocity.to_double() / 127.0 * volume,
      gl,
      gr,
    })
  }
  out
}

///|
/// Synthesize every voice a schedule needs before playback
/// starts, the way a DAW loads samples before pressing
/// play. Without this, the first block that needs a voice
/// pays its whole synthesis and misses its deadline by an
/// order of magnitude; the verify run measures both.
/// Returns the milliseconds spent.
fn prewarm(
  schedule : Array[ScheduledNote],
  cache : VoiceCache,
  sample_rate : Int32,
) -> Double {
  let started = @audio.now_ns()
  for note in schedule {
    let _ = cached_voice(
      cache,
      note.instrument,
      note.freq,
      note.ring_seconds,
      sample_rate,
      exact_only=true,
    )
  }
  (@audio.now_ns() - started).to_double() / 1000000.0
}

///|
/// Render one block of the built-in synth from a scheduled
/// snapshot. Dry: the offline renderer's Schroeder reverb
/// is a whole-file pass and has no streaming form yet, so
/// the real-time synth path has no reverb. A note that is
/// already sounding follows the snapshot, so a transpose
/// edit moves it at the next block boundary.
fn synth_block(
  schedule : Array[ScheduledNote],
  cache : VoiceCache,
  block_start : Int32,
  frames : Int32,
  sample_rate : Int32,
) -> Array[Double] {
  let out : Array[Double] = Array::make(frames * 2, 0.0)
  let rate = sample_rate.to_double()
  for note in schedule {
    if note.offset + note.ring_frames <= block_start ||
      note.offset >= block_start + frames {
      continue
    }
    let (samples, step) = cached_voice(
      cache,
      note.instrument,
      note.freq,
      note.ring_seconds,
      sample_rate,
    )
    let first = if note.offset > block_start {
      note.offset
    } else {
      block_start
    }
    let last = if note.offset + note.ring_frames < block_start + frames {
      note.offset + note.ring_frames
    } else {
      block_start + frames
    }
    for pos in first..<last {
      let i = pos - note.offset
      let source = (i.to_double() * step).to_int()
      if source < samples.length() {
        let t = i.to_double() / rate
        let mut env = 1.0
        if (
            note.instrument == "pad" ||
            note.instrument == "flute" ||
            note.instrument == "cello"
          ) &&
          t > note.note_seconds {
          env = @math.exp(-(t - note.note_seconds) * 6.0)
        }
        let v = samples[source] * note.gain * env
        let at = (pos - block_start) * 2
        out[at] = out[at] + v * note.gl
        out[at + 1] = out[at + 1] + v * note.gr
      }
    }
  }
  out
}

///|
/// Beat at a frame, by bisection over the tempo map. The
/// map is a pure function of beat, so its inverse is too.
fn beat_at_frame(
  project : @ir.Project,
  frame : Int32,
  sample_rate : Int32,
) -> Double {
  let seconds = frame.to_double() / sample_rate.to_double()
  let mut low = 0.0
  let mut high = project.end_beat().to_double() + 64.0
  for _ in 0..<48 {
    let mid = (low + high) / 2.0
    if project.beat_to_seconds(@ir.Rational::new((mid * 960.0).to_int(), 960)) <
      seconds {
      low = mid
    } else {
      high = mid
    }
  }
  (low + high) / 2.0
}

///|
/// Queued edit kinds on the C queue boundary.
const EDIT_TRANSPOSE : Int32 = 0

///|
const EDIT_ADD_NOTE : Int32 = 1

///|
const EDIT_SET_GAIN : Int32 = 2

///|
const EDIT_SET_PARAM : Int32 = 3

///|
/// Decode one queued edit. Add-note carries beats ahead of
/// the transport in its value slot, because the editor
/// thread does not know the transport position; the loop
/// turns it into an absolute beat when it applies it.
fn decode_edit(
  queued : @audio.QueuedEdit,
  state : @realtime.EngineState,
  block_start : Int32,
  sample_rate : Int32,
  track : String,
) -> @realtime.EditCommand {
  match queued.kind {
    0 => @realtime.EditCommand::Transpose(queued.x)
    1 => {
      let beat = beat_at_frame(state.project, block_start, sample_rate) +
        queued.value
      @realtime.EditCommand::AddNote(
        track,
        @ir.Rational::new((beat * 2.0 + 0.5).to_int(), 2),
        @ir.Rational::from_int(1),
        queued.x,
        queued.y,
      )
    }
    2 => @realtime.EditCommand::SetGain(queued.value)
    _ =>
      @realtime.EditCommand::SetParam(
        queued.x.reinterpret_as_uint(),
        queued.value,
      )
  }
}

///|
fn describe_edit(command : @realtime.EditCommand) -> String {
  match command {
    Transpose(semitones) => "transpose \{semitones}"
    AddNote(track, start, _, midi, _) =>
      "add note midi=\{midi} track=\{track} at beat \{start.to_string()}"
    SetGain(gain) => "set gain \{fmt(gain, 2)}"
    SetParam(param_id, value) => "set param \{param_id} = \{fmt(value, 3)}"
  }
}

///|
/// What one run of the block loop measured.
struct LoopResult {
  times_us : Array[Double]
  deadline_misses : Int32
  xruns : Int32
  captured : Array[Double]
  applied : Array[String]
}

///|
/// Run the block loop. produce renders one block from the
/// current snapshot; before each block the queue is drained
/// and edits are applied, so the block is rendered from the
/// new snapshot. When paced, the loop sleeps to the block
/// deadline after writing (the null device does not pace);
/// on a real device the blocking write is the pacing and
/// paced is false. A deadline miss is a block whose
/// production and write finished after its deadline.
fn run_loop(
  device : @audio.Device,
  block_frames : Int32,
  total_frames : Int32,
  paced : Bool,
  capture : Bool,
  queue : @audio.EditQueue?,
  state_cell : Array[@realtime.EngineState],
  version_cell : Array[Int32],
  track : String,
  produce : (Int32, Int32) -> Array[Double],
) -> LoopResult {
  let times : Array[Double] = []
  let captured : Array[Double] = []
  let applied : Array[String] = []
  let mut deadline_misses = 0
  let blocks = @realtime.block_count(total_frames, block_frames)
  let block_ns = block_frames.to_int64() *
    1000000000L /
    device.sample_rate.to_int64()
  let start_ns = @audio.now_ns()
  let mut gain_now = state_cell[0].gain * 0.8
  for block in 0..<blocks {
    let block_start = block * block_frames
    let frames = if block_start + block_frames <= total_frames {
      block_frames
    } else {
      total_frames - block_start
    }
    match queue {
      Some(edit_queue) => {
        let mut queued = edit_queue.pop()
        while queued is Some(edit) {
          let command = decode_edit(
            edit,
            state_cell[0],
            block_start,
            device.sample_rate,
            track,
          )
          state_cell[0] = @realtime.apply_command(state_cell[0], command)
          version_cell[0] = version_cell[0] + 1
          applied.push(
            "block \{block} (t=\{fmt(block_start.to_double() / device.sample_rate.to_double(), 2)}s): " +
            describe_edit(command),
          )
          queued = edit_queue.pop()
        }
      }
      None => ()
    }
    let produce_start = @audio.now_ns()
    let samples = produce(block, block_start)
    // Master gain with one-pole smoothing toward the target,
    // so a gain edit does not click.
    let target = state_cell[0].gain * 0.8
    for i in 0..<frames {
      gain_now = gain_now + (target - gain_now) * 0.002
      samples[i * 2] = samples[i * 2] * gain_now
      samples[i * 2 + 1] = samples[i * 2 + 1] * gain_now
    }
    if capture {
      for sample in samples {
        captured.push(sample)
      }
    }
    let encoded = @plugin.encode_f32_stereo(samples)
    match device.write(encoded, frames) {
      Ok(_) => ()
      Err(message) => fail("device write failed: " + message)
    }
    let produce_end = @audio.now_ns()
    times.push((produce_end - produce_start).to_double() / 1000.0)
    if paced {
      let deadline = start_ns + (block + 1).to_int64() * block_ns
      if produce_end > deadline {
        deadline_misses = deadline_misses + 1
      } else {
        @audio.sleep_until_ns(deadline)
      }
    }
  }
  {
    times_us: times,
    deadline_misses,
    xruns: device.xruns(),
    captured,
    applied,
  }
}

///|
fn print_stats(
  label : String,
  result : LoopResult,
  block_frames : Int32,
  sample_rate : Int32,
) -> @realtime.BlockStats {
  let budget = @realtime.budget_us(block_frames, sample_rate)
  let stats = @realtime.summarize(result.times_us, budget)
  println(
    "\{label}: blocks=\{stats.blocks} budget=\{fmt(budget, 0)}us " +
    "mean=\{fmt(stats.mean_us, 0)}us p50=\{fmt(stats.p50_us, 0)}us " +
    "p95=\{fmt(stats.p95_us, 0)}us p99=\{fmt(stats.p99_us, 0)}us " +
    "max=\{fmt(stats.max_us, 0)}us jitter(p99-p50)=\{fmt(stats.jitter_us, 0)}us " +
    "headroom@p99=\{fmt(stats.headroom_percent, 1)}% " +
    "over-budget=\{stats.dropouts} deadline-misses=\{result.deadline_misses} " +
    "xruns=\{result.xruns}",
  )
  stats
}

///|
fn open_device(
  name : String,
  sample_rate : Int32,
  block_frames : Int32,
) -> @audio.Device {
  match
    @audio.open(
      name,
      sample_rate~,
      channels=2,
      period_frames=block_frames,
      periods=4,
    ) {
    Ok(device) => device
    Err(message) => fail("could not open device \{name}: " + message)
  }
}

///|
fn print_device(device : @audio.Device) -> Unit {
  println(
    "device \{device.name}: rate=\{device.sample_rate} channels=\{device.channels} " +
    "period=\{device.period_frames} buffer=\{device.buffer_frames} frames " +
    "(\{fmt(device.buffer_frames.to_double() * 1000.0 / device.sample_rate.to_double(), 1)}ms)",
  )
}
