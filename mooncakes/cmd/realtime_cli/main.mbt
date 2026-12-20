///|
/// Real-time playback experiment command line. Wiring only;
/// the loop and adapters are in engine.mbt, the pure
/// decisions in mooncakes/realtime, devices and the edit
/// queue in mooncakes/audio.
///
///   realtime_cli play <song.daw> [device] [block] [seconds]
///   realtime_cli record [device] [seconds] [out.wav]
///   realtime_cli play-plugin <plugin> <song.daw> <track>
///       [device] [block] [seconds]
///   realtime_cli measure <song.daw> <clap-instrument>
///       <vst3-instrument> <clap-effect> <vst3-effect>
///   realtime_cli verify <song.daw> <clap-instrument>
///       <vst3-instrument> <clap-effect> <vst3-effect>
///
/// The device defaults to ALSA's null device, which
/// discards samples; pass "default" to hear it through
/// PipeWire. Nothing here makes sound unless asked.

///|
const SAMPLE_RATE : Int32 = 48000

///|
fn arg_int(args : Array[String], index : Int32, fallback : Int32) -> Int32 {
  if index < args.length() {
    match @ir.parse_int(args[index]) {
      Some(value) => value
      None => fallback
    }
  } else {
    fallback
  }
}

///|
fn arg_double(args : Array[String], index : Int32, fallback : Double) -> Double {
  if index < args.length() {
    match @ir.parse_double(args[index]) {
      Some(value) => value
      None => fallback
    }
  } else {
    fallback
  }
}

///|
fn arg_text(args : Array[String], index : Int32, fallback : String) -> String {
  if index < args.length() {
    args[index]
  } else {
    fallback
  }
}

///|
fn total_frames(project : @ir.Project, seconds : Double) -> Int32 {
  let full = project.beat_to_seconds(project.end_beat()) + 2.5
  let wanted = if seconds > 0.0 && seconds < full { seconds } else { full }
  (wanted * SAMPLE_RATE.to_double()).to_int()
}

///|
/// Built-in synth block producer. The schedule is rebuilt
/// when an edit bumps the version; voices are prewarmed
/// before playback unless cold is asked for, which is how
/// the verify run measures the cold-start spike. An edit
/// that transposes still pays voice synthesis for the new
/// pitches inside the block that first needs them. Blocks
/// go through the streaming Schroeder reverb at the
/// offline renderer's mix, unless reverb is off, which is
/// how an effect plug-in receives a dry input.
fn synth_produce(
  state_cell : Array[@realtime.EngineState],
  version_cell : Array[Int32],
  cache : VoiceCache,
  block_frames : Int32,
  track_filter : String,
  cold~ : Bool = false,
  reverb~ : Bool = true,
) -> (Int32, Int32) -> Array[Double] {
  let reverb_stream = @render.new_reverb_stream(SAMPLE_RATE, 0.22)
  let schedule_cell : Array[Array[ScheduledNote]] = [
    schedule_notes(state_cell[0].project, SAMPLE_RATE, track_filter),
  ]
  let seen_version = [version_cell[0]]
  if !cold {
    let ms = prewarm(schedule_cell[0], cache, SAMPLE_RATE)
    println(
      "prewarmed \{cache.length()} voices in \{fmt(ms, 0)}ms before playback",
    )
  }
  fn(_block, block_start) {
    if seen_version[0] != version_cell[0] {
      schedule_cell[0] = schedule_notes(
        state_cell[0].project,
        SAMPLE_RATE,
        track_filter,
      )
      seen_version[0] = version_cell[0]
    }
    let dry = synth_block(
      schedule_cell[0],
      cache,
      block_start,
      block_frames,
      SAMPLE_RATE,
    )
    if reverb {
      reverb_stream.process_block(dry)
    } else {
      dry
    }
  }
}

///|
/// Plug-in block producer. Events are planned from the
/// snapshot; when an edit bumps the version, sounding keys
/// get note-offs, the plan is rebuilt from the new snapshot,
/// and parameter changes queued by edits go out as events
/// at the block start. An effect instance receives the
/// built-in synth block as its input.
fn plugin_produce(
  instance : Instance,
  state_cell : Array[@realtime.EngineState],
  version_cell : Array[Int32],
  block_frames : Int32,
  track : String,
  input_cache : VoiceCache,
) -> (Int32, Int32) -> Array[Double] {
  let input_produce = if instance.audio_inputs() > 0 {
    synth_produce(
      state_cell,
      version_cell,
      input_cache,
      block_frames,
      "",
      reverb=false,
    )
  } else {
    fn(_block, _block_start) { [] }
  }
  let events_cell : Array[Array[@plugin.Event]] = [[]]
  let seen_version : Array[Int32] = [-1]
  let active_keys : Array[Int32] = []
  fn(_block, block_start) {
    let prefix : Array[@plugin.Event] = []
    if seen_version[0] != version_cell[0] {
      for key in active_keys {
        prefix.push({
          sample: 0,
          kind: NoteOff,
          key,
          param_id: 0U,
          value: 0.0,
          cents: 0.0,
        })
      }
      active_keys.clear()
      let (events, _) = @plugin.plan_events(
        state_cell[0].project,
        track~,
        instance_id="",
        sample_rate=SAMPLE_RATE,
        tail_seconds=1.0,
      )
      events_cell[0] = events
      seen_version[0] = version_cell[0]
    }
    let (changes, drained) = @realtime.take_param_changes(state_cell[0])
    state_cell[0] = drained
    for (param_id, value) in changes {
      prefix.push({
        sample: 0,
        kind: ParamValue,
        key: -1,
        param_id,
        value,
        cents: 0.0,
      })
    }
    let block_events = @realtime.events_in_block(
      events_cell[0],
      block_start,
      block_frames,
    )
    for event in block_events {
      match event.kind {
        NoteOn => active_keys.push(event.key)
        NoteOff => {
          let kept : Array[Int32] = []
          let mut removed = false
          for key in active_keys {
            if key == event.key && !removed {
              removed = true
            } else {
              kept.push(key)
            }
          }
          active_keys.clear()
          for key in kept {
            active_keys.push(key)
          }
        }
        ParamValue => ()
      }
    }
    let all_events = prefix + block_events
    let input = if instance.audio_inputs() > 0 {
      input_produce(_block, block_start)
    } else {
      []
    }
    instance.stream_process(all_events, block_frames, input)
  }
}

///|
fn play(args : Array[String]) -> Unit {
  if args.length() < 2 {
    fail("usage: realtime_cli play <song.daw> [device] [block] [seconds]")
  }
  let project = read_project(args[1])
  let device_name = arg_text(args, 2, "null")
  let block = arg_int(args, 3, 512)
  let seconds = arg_double(args, 4, 0.0)
  let device = open_device(device_name, SAMPLE_RATE, block)
  print_device(device)
  if device_name == "null" {
    println("null device: samples are discarded, the loop is paced by sleep")
  }
  let state_cell = [@realtime.new_engine(project)]
  let version_cell = [0]
  let cache : VoiceCache = []
  let result = run_loop(
    device,
    block,
    total_frames(project, seconds),
    device_name == "null",
    false,
    None,
    state_cell,
    version_cell,
    "Melody",
    synth_produce(state_cell, version_cell, cache, block, ""),
  )
  let _ = print_stats("synth", result, block, device.sample_rate)
  device.drain()
  device.close()
}

///|
fn play_plugin(args : Array[String]) -> Unit {
  if args.length() < 4 {
    fail(
      "usage: realtime_cli play-plugin <plugin> <song.daw> <track> [device] [block] [seconds]",
    )
  }
  let instance = open_instance(args[1])
  let project = read_project(args[2])
  let track = args[3]
  let device_name = arg_text(args, 4, "null")
  let block = arg_int(args, 5, 512)
  let seconds = arg_double(args, 6, 0.0)
  let device = open_device(device_name, SAMPLE_RATE, block)
  print_device(device)
  let latency = instance.latency()
  println(
    "\{instance.name()}: latency=\{latency.latency_frames} frames tail=\{latency.tail_frames} frames",
  )
  if device_name == "null" {
    println("null device: samples are discarded, the loop is paced by sleep")
  }
  let state_cell = [@realtime.new_engine(project)]
  let version_cell = [0]
  let cache : VoiceCache = []
  instance.stream_start(SAMPLE_RATE, block)
  let result = run_loop(
    device,
    block,
    total_frames(project, seconds),
    device_name == "null",
    false,
    None,
    state_cell,
    version_cell,
    track,
    plugin_produce(instance, state_cell, version_cell, block, track, cache),
  )
  instance.stream_stop()
  let _ = print_stats(instance.name(), result, block, device.sample_rate)
  device.drain()
  device.close()
  instance.close()
}

///|
/// One unpaced measurement run on the null device: the same
/// block work as playback, run as fast as it can, so block
/// processing time is measured without waiting real time
/// for every configuration. Pacing is verified separately.
fn measure_synth(
  project : @ir.Project,
  block : Int32,
  seconds : Double,
) -> LoopResult {
  let device = open_device("null", SAMPLE_RATE, block)
  let state_cell = [@realtime.new_engine(project)]
  let version_cell = [0]
  let cache : VoiceCache = []
  let result = run_loop(
    device,
    block,
    (seconds * SAMPLE_RATE.to_double()).to_int(),
    false,
    false,
    None,
    state_cell,
    version_cell,
    "Melody",
    synth_produce(state_cell, version_cell, cache, block, ""),
  )
  device.close()
  result
}

///|
fn measure_plugin(
  instance : Instance,
  project : @ir.Project,
  track : String,
  block : Int32,
  seconds : Double,
) -> LoopResult {
  let device = open_device("null", SAMPLE_RATE, block)
  let state_cell = [@realtime.new_engine(project)]
  let version_cell = [0]
  let cache : VoiceCache = []
  instance.stream_start(SAMPLE_RATE, block)
  let result = run_loop(
    device,
    block,
    (seconds * SAMPLE_RATE.to_double()).to_int(),
    false,
    false,
    None,
    state_cell,
    version_cell,
    track,
    plugin_produce(instance, state_cell, version_cell, block, track, cache),
  )
  instance.stream_stop()
  device.close()
  result
}

///|
fn measure(args : Array[String]) -> Unit {
  if args.length() < 6 {
    fail(
      "usage: realtime_cli measure <song.daw> <clap-instrument> <vst3-instrument> <clap-effect> <vst3-effect>",
    )
  }
  let project = read_project(args[1])
  let clap_instrument = open_instance(args[2])
  let vst3_instrument = open_instance(args[3])
  let clap_effect = open_instance(args[4])
  let vst3_effect = open_instance(args[5])
  println(
    "block processing time, unpaced on the null device, 4s of \{project.title} per row",
  )
  for block in [64, 128, 256, 512, 1024] {
    let _ = print_stats(
      "synth+reverb block=\{block}",
      measure_synth(project, block, 4.0),
      block,
      SAMPLE_RATE,
    )
    let _ = print_stats(
      "\{clap_instrument.name()} block=\{block}",
      measure_plugin(clap_instrument, project, "Melody", block, 4.0),
      block,
      SAMPLE_RATE,
    )
    let _ = print_stats(
      "\{vst3_instrument.name()} block=\{block}",
      measure_plugin(vst3_instrument, project, "Melody", block, 4.0),
      block,
      SAMPLE_RATE,
    )
    let _ = print_stats(
      "synth+\{clap_effect.name()} block=\{block}",
      measure_plugin(clap_effect, project, "Melody", block, 4.0),
      block,
      SAMPLE_RATE,
    )
    let _ = print_stats(
      "synth+\{vst3_effect.name()} block=\{block}",
      measure_plugin(vst3_effect, project, "Melody", block, 4.0),
      block,
      SAMPLE_RATE,
    )
  }
  clap_instrument.close()
  vst3_instrument.close()
  clap_effect.close()
  vst3_effect.close()
}

///|
/// Open the real default device and write silence: this
/// proves the PipeWire path opens, negotiates and paces,
/// without making a sound in the user's room. Audible
/// playback is the play commands with device "default".
fn probe_default_device() -> Unit {
  match
    @audio.open(
      "default",
      sample_rate=SAMPLE_RATE,
      channels=2,
      period_frames=512,
      periods=4,
    ) {
    Ok(device) => {
      print_device(device)
      let silence = @plugin.encode_f32_stereo(Array::make(512 * 2, 0.0))
      let started = @audio.now_ns()
      for _ in 0..<48 {
        match device.write(silence, 512) {
          Ok(_) => ()
          Err(message) => fail("default device write failed: " + message)
        }
      }
      let elapsed_ms = (@audio.now_ns() - started).to_double() / 1000000.0
      println(
        "default device: wrote 24576 silent frames in \{fmt(elapsed_ms, 0)}ms " +
        "(real time would be 512ms), delay=\{device.delay_frames()} frames, xruns=\{device.xruns()}",
      )
      device.drain()
      device.close()
    }
    Err(message) => println("default device could not be opened: " + message)
  }
}

///|
/// Deterministic edit check: the same engine run twice,
/// once plain and once with scheduled edits applied at
/// block boundaries. Audio before the first edit block must
/// be identical, audio after must differ.
fn verify_scheduled_edits(project : @ir.Project) -> Unit {
  let block = 512
  let seconds = 4.0
  let frames = (seconds * SAMPLE_RATE.to_double()).to_int()
  let plain_device = open_device("null", SAMPLE_RATE, block)
  let plain_state = [@realtime.new_engine(project)]
  let plain_version = [0]
  let plain_cache : VoiceCache = []
  let plain = run_loop(
    plain_device,
    block,
    frames,
    false,
    true,
    None,
    plain_state,
    plain_version,
    "Melody",
    synth_produce(plain_state, plain_version, plain_cache, block, ""),
  )
  plain_device.close()
  let edit_block = SAMPLE_RATE / block
  let edits_cell : Array[Array[@realtime.ScheduledEdit]] = [
    [
      { at_block: edit_block, command: Transpose(2), },
      {
        at_block: edit_block * 2,
        command: AddNote(
          "Melody",
          @ir.Rational::new(9, 2),
          @ir.Rational::from_int(1),
          84,
          100,
        ),
      },
      { at_block: edit_block * 3, command: SetGain(0.4), },
    ],
  ]
  let edited_device = open_device("null", SAMPLE_RATE, block)
  let edited_state = [@realtime.new_engine(project)]
  let edited_version = [0]
  let edited_cache : VoiceCache = []
  let base_produce = synth_produce(
    edited_state, edited_version, edited_cache, block, "",
  )
  let edited = run_loop(
    edited_device,
    block,
    frames,
    false,
    true,
    None,
    edited_state,
    edited_version,
    "Melody",
    fn(block_index, block_start) {
      let (due, rest) = @realtime.due_edits(edits_cell[0], block_index)
      edits_cell[0] = rest
      if due.length() > 0 {
        edited_state[0] = @realtime.apply_commands(edited_state[0], due)
        edited_version[0] = edited_version[0] + 1
      }
      base_produce(block_index, block_start)
    },
  )
  edited_device.close()
  let prefix_frames = edit_block * block
  let mut prefix_diff = 0.0
  for i in 0..<(prefix_frames * 2) {
    let d = plain.captured[i] - edited.captured[i]
    prefix_diff = prefix_diff + d * d
  }
  let suffix_start = (edit_block * 3 + 10) * block * 2
  let mut suffix_diff = 0.0
  let mut suffix_count = 0
  for i in suffix_start..<plain.captured.length() {
    let d = plain.captured[i] - edited.captured[i]
    suffix_diff = suffix_diff + d * d
    suffix_count = suffix_count + 1
  }
  let suffix_rms = (suffix_diff / suffix_count.to_double()).sqrt()
  println(
    "scheduled edits: prefix difference=\{fmt(prefix_diff, 6)} " +
    "suffix difference rms=\{fmt(suffix_rms, 4)}",
  )
  if prefix_diff > 0.0 {
    fail("audio before the first edit block changed")
  }
  if suffix_rms < 0.001 {
    fail("edits did not change the audio after their blocks")
  }
}

///|
/// Threaded edit check: an editor thread pushes edits into
/// the lock-free queue while the loop plays paced on the
/// null device. The loop must apply every edit at a block
/// boundary and keep its deadlines.
fn verify_threaded_edits(project : @ir.Project) -> Unit {
  let block = 256
  let device = open_device("null", SAMPLE_RATE, block)
  print_device(device)
  let state_cell = [@realtime.new_engine(project)]
  let version_cell = [0]
  let cache : VoiceCache = []
  let queue = @audio.new_edit_queue(capacity=64)
  if !queue.is_valid() {
    fail("could not create the edit queue")
  }
  let schedule : Array[(Int64, @audio.QueuedEdit)] = [
    (1000000000L, { kind: EDIT_TRANSPOSE, x: 2, y: 0, value: 0.0, }),
    (2000000000L, { kind: EDIT_ADD_NOTE, x: 84, y: 100, value: 1.0, }),
    (3000000000L, { kind: EDIT_SET_GAIN, x: 0, y: 0, value: 0.4, }),
    (4000000000L, { kind: EDIT_TRANSPOSE, x: -2, y: 0, value: 0.0, }),
  ]
  // Produce first: prewarming voices takes most of a
  // second, and the editor's schedule must start with the
  // transport, not before it.
  let produce = synth_produce(state_cell, version_cell, cache, block, "")
  let editor = match @audio.start_editor(queue, schedule) {
    Ok(editor) => editor
    Err(message) => fail(message)
  }
  let result = run_loop(
    device,
    block,
    SAMPLE_RATE * 5,
    true,
    true,
    Some(queue),
    state_cell,
    version_cell,
    "Melody",
    produce,
  )
  editor.join()
  queue.free()
  for line in result.applied {
    println("applied " + line)
  }
  let stats = print_stats(
    "synth paced with editor thread block=\{block}",
    result,
    block,
    device.sample_rate,
  )
  println(
    "captured peak=\{fmt(@render.peak(result.captured), 3)} rms=\{fmt(@render.rms(result.captured), 4)}",
  )
  if result.applied.length() != 4 {
    fail("editor thread edits were not all applied")
  }
  if result.xruns != 0 {
    fail("xruns during paced playback")
  }
  if stats.dropouts > 0 {
    println("note: \{stats.dropouts} blocks exceeded the budget")
  }
  device.close()
}

///|
/// Paced plug-in playback with a parameter edit from the
/// editor thread.
fn verify_paced_plugin(
  instance : Instance,
  project : @ir.Project,
  track : String,
) -> Unit {
  let block = 256
  let device = open_device("null", SAMPLE_RATE, block)
  let state_cell = [@realtime.new_engine(project)]
  let version_cell = [0]
  let cache : VoiceCache = []
  let queue = @audio.new_edit_queue(capacity=64)
  let parameters = instance.parameters()
  let schedule : Array[(Int64, @audio.QueuedEdit)] = []
  for pv in parameters {
    // DPF VST3 plug-ins publish thousands of MIDI CC
    // parameters before the real ones; skip those.
    if pv.parameter.is_automatable() &&
      schedule.length() == 0 &&
      !(pv.parameter.name.length() >= 4 && pv.parameter.name[0:4] == "MIDI") {
      let value = if pv.parameter.is_stepped() {
        pv.parameter.max_value
      } else {
        (pv.parameter.min_value + pv.parameter.max_value) / 2.0
      }
      schedule.push(
        (
          1000000000L,
          {
            kind: EDIT_SET_PARAM,
            x: pv.parameter.id.reinterpret_as_int(),
            y: 0,
            value,
          },
        ),
      )
      println(
        "editor will set \{instance.name()} parameter \{pv.parameter.id} \{pv.parameter.name} to \{fmt(value, 3)} at t=1s",
      )
    }
  }
  let editor = match @audio.start_editor(queue, schedule) {
    Ok(editor) => editor
    Err(message) => fail(message)
  }
  instance.stream_start(SAMPLE_RATE, block)
  let result = run_loop(
    device,
    block,
    SAMPLE_RATE * 2,
    true,
    true,
    Some(queue),
    state_cell,
    version_cell,
    track,
    plugin_produce(instance, state_cell, version_cell, block, track, cache),
  )
  instance.stream_stop()
  editor.join()
  queue.free()
  for line in result.applied {
    println("applied " + line)
  }
  let _ = print_stats(
    "\{instance.name()} paced block=\{block}",
    result,
    block,
    device.sample_rate,
  )
  println(
    "captured peak=\{fmt(@render.peak(result.captured), 3)} rms=\{fmt(@render.rms(result.captured), 4)}",
  )
  if @render.peak(result.captured) <= 0.001 {
    fail("\{instance.name()} paced playback was silent")
  }
  device.close()
}

///|
/// Record from a capture device to a WAV file. The device
/// defaults to ALSA's null device, which produces silence;
/// pass "default" to record the microphone through
/// PipeWire. Nothing records unless asked.
fn record(args : Array[String]) -> Unit {
  let device_name = arg_text(args, 1, "null")
  let seconds = arg_double(args, 2, 2.0)
  let out_path = arg_text(args, 3, "record.wav")
  let block = 512
  let device = match
    @audio.open_capture(
      device_name,
      sample_rate=SAMPLE_RATE,
      channels=2,
      period_frames=block,
      periods=4,
    ) {
    Ok(device) => device
    Err(message) =>
      fail("could not open capture device \{device_name}: " + message)
  }
  print_device(device)
  let total_frames = (seconds * SAMPLE_RATE.to_double()).to_int()
  let captured : Array[Double] = []
  let started = @audio.now_ns()
  let mut frames = 0
  while frames < total_frames {
    let want = if frames + block <= total_frames {
      block
    } else {
      total_frames - frames
    }
    match device.read(want) {
      Ok(samples) => {
        for sample in samples {
          captured.push(sample)
        }
        frames = frames + want
      }
      Err(message) => fail("capture read failed: " + message)
    }
    if device_name == "null" {
      // The null device does not pace; sleep to real time
      // so the recording lasts as long as it claims.
      @audio.sleep_until_ns(
        started + frames.to_int64() * 1000000000L / SAMPLE_RATE.to_int64(),
      )
    }
  }
  let elapsed_ms = (@audio.now_ns() - started).to_double() / 1000000.0
  println(
    "recorded \{frames} frames in \{fmt(elapsed_ms, 0)}ms " +
    "peak=\{fmt(@render.peak(captured), 3)} rms=\{fmt(@render.rms(captured), 4)} " +
    "delay=\{device.delay_frames()} frames xruns=\{device.xruns()}",
  )
  device.close()
  @fs.write_bytes_to_file(
    out_path,
    @render.wav_of_samples(captured, SAMPLE_RATE),
  ) catch {
    _ => fail("could not write \{out_path}")
  }
  println("wrote \{out_path}")
}

///|
/// Streaming reverb check: the synth rendered dry in
/// blocks, then through the streaming reverb in blocks of
/// two sizes, against the offline reverb on the whole
/// input. The state machine is shared, so the difference
/// is zero; the tail after the input ends is measured
/// from the stream continuing on silence.
fn verify_reverb(project : @ir.Project) -> Unit {
  let block = 512
  let frames = SAMPLE_RATE * 2
  let cache : VoiceCache = []
  let schedule = schedule_notes(project, SAMPLE_RATE, "")
  let _ = prewarm(schedule, cache, SAMPLE_RATE)
  let dry : Array[Double] = []
  let mut start = 0
  while start < frames {
    let chunk = synth_block(schedule, cache, start, block, SAMPLE_RATE)
    for sample in chunk {
      dry.push(sample)
    }
    start = start + block
  }
  let offline = @render.reverb_samples(dry, SAMPLE_RATE, 0.22)
  for stream_block in [512, 333] {
    let stream = @render.new_reverb_stream(SAMPLE_RATE, 0.22)
    let mut max_diff = 0.0
    let mut at = 0
    while at < dry.length() {
      let end = if at + stream_block * 2 <= dry.length() {
        at + stream_block * 2
      } else {
        dry.length()
      }
      let chunk = stream.process_block(dry[at:end].to_owned())
      for i in 0..<chunk.length() {
        let diff = chunk[i] - offline[at + i]
        let magnitude = if diff < 0.0 { -diff } else { diff }
        if magnitude > max_diff {
          max_diff = magnitude
        }
      }
      at = end
    }
    // One second of silence through the same stream: the
    // tail the state carried across the last block.
    let tail = stream.process_block(Array::make(SAMPLE_RATE * 2, 0.0))
    println(
      "streaming reverb block=\{stream_block}: max difference from offline=\{fmt(max_diff, 9)} " +
      "dry rms=\{fmt(@render.rms(dry), 4)} wet rms=\{fmt(@render.rms(offline), 4)} " +
      "tail rms after input=\{fmt(@render.rms(tail), 4)}",
    )
    if max_diff > 0.000000001 {
      fail("streaming reverb differs from the offline reverb")
    }
    if @render.rms(tail) <= 0.0001 {
      fail("streaming reverb tail is silent")
    }
  }
}

///|
/// Capture check on the null device: open, negotiate,
/// read blocks, measure. The null device produces silence
/// without pacing, so this proves the capture path and
/// its negotiated parameters, not a microphone. The
/// default capture device is the microphone and is not
/// opened here; record with device "default" is the
/// explicit way to use it.
fn verify_capture() -> Unit {
  let block = 512
  let device = match
    @audio.open_capture(
      "null",
      sample_rate=SAMPLE_RATE,
      channels=2,
      period_frames=block,
      periods=4,
    ) {
    Ok(device) => device
    Err(message) => fail("could not open null capture device: " + message)
  }
  print_device(device)
  let started = @audio.now_ns()
  let captured : Array[Double] = []
  for _ in 0..<48 {
    match device.read(block) {
      Ok(samples) =>
        for sample in samples {
          captured.push(sample)
        }
      Err(message) => fail("capture read failed: " + message)
    }
  }
  let elapsed_ms = (@audio.now_ns() - started).to_double() / 1000000.0
  println(
    "null capture: read \{captured.length() / 2} frames in \{fmt(elapsed_ms, 1)}ms " +
    "(real time would be 512ms; the null device does not pace) " +
    "peak=\{fmt(@render.peak(captured), 3)} rms=\{fmt(@render.rms(captured), 4)} " +
    "delay=\{device.delay_frames()} frames xruns=\{device.xruns()}",
  )
  if captured.length() != 48 * block * 2 {
    fail("capture returned the wrong number of samples")
  }
  if @render.peak(captured) != 0.0 {
    fail("null capture is not silent")
  }
  device.close()
}

///|
fn verify(args : Array[String]) -> Unit {
  if args.length() < 6 {
    fail(
      "usage: realtime_cli verify <song.daw> <clap-instrument> <vst3-instrument> <clap-effect> <vst3-effect>",
    )
  }
  let project = read_project(args[1])
  println("== device probe ==")
  probe_default_device()
  let null_device = open_device("null", SAMPLE_RATE, 512)
  print_device(null_device)
  null_device.close()
  println("== delay compensation ==")
  let clap_instrument = open_instance(args[2])
  let vst3_instrument = open_instance(args[3])
  let clap_effect = open_instance(args[4])
  let vst3_effect = open_instance(args[5])
  let paths : Array[@realtime.PathLatency] = [
    { name: "synth", latency_frames: 0, tail_frames: 0, },
    clap_instrument.latency(),
    vst3_instrument.latency(),
    clap_effect.latency(),
    vst3_effect.latency(),
    { name: "synthetic-256", latency_frames: 256, tail_frames: 48000, },
  ]
  let delays = @realtime.compensation_delays(paths)
  for i in 0..<paths.length() {
    println(
      "path \{paths[i].name}: latency=\{paths[i].latency_frames} tail=\{paths[i].tail_frames} compensation delay=\{delays[i]} frames",
    )
  }
  println(
    "total latency with a 2048-frame device buffer: \{@realtime.total_latency_frames(paths, 2048)} frames " +
    "(\{fmt(@realtime.total_latency_frames(paths, 2048).to_double() * 1000.0 / SAMPLE_RATE.to_double(), 1)}ms), " +
    "longest tail \{@realtime.tail_frames(paths)} frames",
  )
  println("== cold start without prewarm ==")
  let cold_device = open_device("null", SAMPLE_RATE, 512)
  let cold_state = [@realtime.new_engine(project)]
  let cold_version = [0]
  let cold_cache : VoiceCache = []
  let cold = run_loop(
    cold_device,
    512,
    SAMPLE_RATE * 2,
    false,
    false,
    None,
    cold_state,
    cold_version,
    "Melody",
    synth_produce(cold_state, cold_version, cold_cache, 512, "", cold=true),
  )
  cold_device.close()
  let _ = print_stats("synth cold block=512", cold, 512, SAMPLE_RATE)
  println("== streaming reverb ==")
  verify_reverb(project)
  println("== capture (null device) ==")
  verify_capture()
  println("== scheduled edits (deterministic) ==")
  verify_scheduled_edits(project)
  println("== editor thread while playing (paced, null device) ==")
  verify_threaded_edits(project)
  println("== paced plug-in playback ==")
  verify_paced_plugin(clap_instrument, project, "Melody")
  verify_paced_plugin(vst3_instrument, project, "Melody")
  clap_instrument.close()
  vst3_instrument.close()
  clap_effect.close()
  vst3_effect.close()
  println("verify ok")
}

///|
fn main {
  let args = @env.args()[1:].to_owned()
  if args.length() == 0 {
    fail("usage: realtime_cli <play|record|play-plugin|measure|verify> ...")
  }
  match args[0] {
    "play" => play(args)
    "record" => record(args)
    "play-plugin" => play_plugin(args)
    "measure" => measure(args)
    "verify" => verify(args)
    other => fail("unknown subcommand \{other}")
  }
}
