///|
/// Plug-in host experiment command line. Wiring only; the
/// hosts are mooncakes/clap and mooncakes/vst3 and the
/// abstraction is mooncakes/plugin. The format is chosen
/// by the path suffix (.clap or .vst3), and everything
/// below the Instance wrapper is format-neutral: that the
/// same verify runs against both backends is the point.
///
///   plugin_cli info <plugin> [plugin-id]
///   plugin_cli render <plugin> <song.daw> <track> <out.wav> [id=value ...]
///   plugin_cli verify <plugin> <song.daw> <track> <out.wav>
///   plugin_cli tuning <plugin>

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
/// One opened plug-in, whichever backend opened it. The
/// abstraction has no Instance type of its own, so the
/// sum type lives here in the wiring.
enum Instance {
  Clap(@clap.Instance)
  Vst3(@vst3.Instance)
}

///|
fn Instance::descriptor(self : Instance) -> @plugin.Descriptor {
  match self {
    Clap(instance) => instance.descriptor
    Vst3(instance) => instance.descriptor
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
fn Instance::parameter_value(self : Instance, param_id : UInt32) -> Double {
  match self {
    Clap(instance) => instance.parameter_value(param_id)
    Vst3(instance) => instance.parameter_value(param_id)
  }
}

///|
fn Instance::set_parameter(
  self : Instance,
  param_id : UInt32,
  value : Double,
) -> Result[Unit, String] {
  match self {
    Clap(instance) => instance.set_parameter(param_id, value)
    Vst3(instance) => instance.set_parameter(param_id, value)
  }
}

///|
fn Instance::save_state(self : Instance) -> Result[Bytes, String] {
  match self {
    Clap(instance) => instance.save_state()
    Vst3(instance) => instance.save_state()
  }
}

///|
fn Instance::load_state(self : Instance, state : Bytes) -> Result[Unit, String] {
  match self {
    Clap(instance) => instance.load_state(state)
    Vst3(instance) => instance.load_state(state)
  }
}

///|
fn Instance::render_events(
  self : Instance,
  events : Array[@plugin.Event],
  frames : Int32,
  sample_rate : Int32,
  input~ : Array[Double],
) -> Result[Array[Double], String] {
  match self {
    Clap(instance) =>
      instance.render_events(events, frames, sample_rate, input~)
    Vst3(instance) =>
      instance.render_events(events, frames, sample_rate, input~)
  }
}

///|
fn is_vst3_path(path : String) -> Bool {
  (path.length() >= 5 && path[path.length() - 5:] == ".vst3") ||
  (path.length() >= 3 && path[path.length() - 3:] == ".so")
}

///|
fn open_or_fail(path : String) -> Instance {
  open_with_id_or_fail(path, "")
}

///|
fn open_with_id_or_fail(path : String, plugin_id : String) -> Instance {
  if is_vst3_path(path) {
    match @vst3.open(path, plugin_id~) {
      Ok(instance) => Vst3(instance)
      Err(message) => fail("open failed: " + message)
    }
  } else {
    match @clap.open(path, plugin_id~) {
      Ok(instance) => Clap(instance)
      Err(message) => fail("open failed: " + message)
    }
  }
}

///|
fn print_instance(instance : Instance) -> Unit {
  let d = instance.descriptor()
  println("format: \{d.format.name()}")
  println("id: \{d.id}")
  println("name: \{d.name}")
  println("vendor: \{d.vendor}")
  println("version: \{d.version}")
  match instance {
    Clap(clap) => {
      println("description: \{clap.description}")
      println("features: \{@ir.join(clap.features, ",")}")
      println(
        "audio inputs: \{clap.audio_inputs} (\{clap.input_channels} channels)",
      )
      println(
        "audio outputs: \{clap.audio_outputs} (\{clap.output_channels} channels)",
      )
      println("note inputs: \{clap.note_inputs}")
      println("note dialects: \{clap.note_dialects}")
      println("has state: \{clap.has_state}")
      println("latency samples: \{clap.latency_samples}")
      println("tail samples: \{clap.tail_samples}")
    }
    Vst3(vst3) => {
      println("description: \{vst3.description}")
      println("features: \{@ir.join(vst3.features, ",")}")
      println(
        "audio inputs: \{vst3.audio_inputs} (\{vst3.input_channels} channels)",
      )
      println(
        "audio outputs: \{vst3.audio_outputs} (\{vst3.output_channels} channels)",
      )
      println("note inputs: \{vst3.note_inputs}")
      println("has state: \{vst3.has_state}")
      println("latency samples: \{vst3.latency_samples}")
      println("tail samples: \{vst3.tail_samples}")
      println("single component: \{vst3.single_component}")
    }
  }
  let parameters = instance.parameters()
  println("parameters: \{parameters.length()}")
  // DPF VST3 plug-ins publish thousands of MIDI CC
  // parameters; print the head and the tail, where the
  // real parameters live.
  for i in 0..<parameters.length() {
    if i >= 10 && i < parameters.length() - 10 {
      if i == 10 {
        println("  ...")
      }
      continue
    }
    let pv = parameters[i]
    let p = pv.parameter
    println(
      "  \{p.id} \{p.name} module=\{p.module_path} min=\{p.min_value} max=\{p.max_value} default=\{p.default_value} flags=\{p.flags} value=\{pv.value}",
    )
  }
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
fn input_burst(frames : Int32) -> Array[Double] {
  let input : Array[Double] = []
  let mut seed : UInt32 = 22222U
  for i in 0..<frames {
    seed = seed * 1664525U + 1013904223U
    let noise = (seed % 2000U).to_double() / 1000.0 - 1.0
    let decay = if i < 22050 { 1.0 } else { 0.0 }
    input.push(noise * 0.5 * decay)
    input.push(noise * 0.4 * decay)
  }
  input
}

///|
fn render_or_fail(
  instance : Instance,
  project : @ir.Project,
  track : String,
) -> Array[Double] {
  let (events, frames) = @plugin.plan_events(
    project,
    track~,
    instance_id="verify1",
    sample_rate=44100,
    tail_seconds=1.0,
  )
  let input = if instance.audio_inputs() > 0 { input_burst(frames) } else { [] }
  match instance.render_events(events, frames, 44100, input~) {
    Ok(samples) => samples
    Err(message) => {
      fail("render failed: " + message)
      []
    }
  }
}

///|
fn apply_assignments(instance : Instance, assignments : Array[String]) -> Unit {
  for assignment in assignments {
    let mut eq = -1
    for i in 0..<assignment.length() {
      if assignment[i:i + 1] == "=" {
        eq = i
      }
    }
    if eq <= 0 {
      fail("bad assignment \{assignment}, expected id=value")
    }
    let key = assignment[0:eq].to_owned()
    let value = match @plugin.parse_value(assignment[eq + 1:].to_owned()) {
      Some(v) => v
      None => {
        fail("bad value in \{assignment}")
        0.0
      }
    }
    let mut param_id : UInt32? = None
    for pv in instance.parameters() {
      if pv.parameter.id.to_string() == key || pv.parameter.name == key {
        param_id = Some(pv.parameter.id)
      }
    }
    match param_id {
      Some(id) =>
        match instance.set_parameter(id, value) {
          Ok(_) => println("set \{key} = \{value}")
          Err(message) => fail("set_parameter failed: " + message)
        }
      None => fail("unknown parameter \{key}")
    }
  }
}

///|
fn write_wav(path : String, samples : Array[Double]) -> Unit {
  @fs.write_bytes_to_file(path, @render.wav_of_samples(samples, 44100)) catch {
    _ => fail("could not write \{path}")
  }
  println("wrote \{path}")
}

///|
/// Microtonal tuning check: one A4 note at several cents
/// deviations on a fresh instance each time, with the
/// fundamental estimated from the render. The cents reach
/// the plug-in as a CLAP tuning note expression (or a
/// pitch bend in the MIDI dialect) and as VST3 note-on
/// tuning plus a tuning note expression. A plug-in that
/// ignores all of that reports the same frequency for
/// every row; that is a fact about the plug-in, recorded
/// in docs/findings.md, not a failure of this check. The
/// check fails only when a render is silent or has no
/// measurable fundamental. Amplitude is not comparable
/// across rows for every plug-in: Kars carries state
/// across instances in one process, so its peak and RMS
/// depend on the row, not on the cents. The frequency is
/// the measurement.
fn tuning(args : Array[String]) -> Unit {
  if args.length() < 2 {
    fail("usage: plugin_cli tuning <plugin>")
  }
  let probe = open_or_fail(args[1])
  print_instance(probe)
  probe.close()
  for cents in [-100.0, 0.0, 50.0, 100.0] {
    let instance = open_or_fail(args[1])
    let events : Array[@plugin.Event] = [
      { sample: 0, kind: NoteOn, key: 69, param_id: 0U, value: 0.9, cents, },
      {
        sample: 44100,
        kind: NoteOff,
        key: 69,
        param_id: 0U,
        value: 0.0,
        cents,
      },
    ]
    let samples = match instance.render_events(events, 88200, 44100, input=[]) {
      Ok(samples) => samples
      Err(message) => {
        fail("tuning render failed: " + message)
        []
      }
    }
    instance.close()
    // Estimate over 0.1s to 0.9s, past the attack.
    let segment = samples[4410 * 2:39690 * 2].to_owned()
    let freq = @plugin.estimate_fundamental(segment, 44100, 200.0, 600.0)
    let expected = 440.0 * @math.pow(2.0, cents / 1200.0)
    let measured_cents = if freq > 0.0 {
      1200.0 * @math.log2(freq / 440.0)
    } else {
      0.0
    }
    println(
      "cents=\{fmt(cents, 0)} expected=\{fmt(expected, 1)}Hz " +
      "measured=\{fmt(freq, 1)}Hz (\{fmt(measured_cents, 0)} cents from A4) " +
      "peak=\{fmt(@render.peak(samples), 3)} rms=\{fmt(@render.rms(samples), 4)}",
    )
    if @render.peak(samples) <= 0.01 || freq <= 0.0 {
      fail("tuning render was silent or unmeasurable at cents=\{cents}")
    }
  }
  println("tuning ok")
}

///|
fn verify(
  plugin_path : String,
  song : String,
  track : String,
  out : String,
) -> Unit {
  let project = read_project(song)
  let instance = open_or_fail(plugin_path)
  print_instance(instance)
  let parameters = instance.parameters()
  let base = render_or_fail(instance, project, track)
  println("base peak: \{@render.peak(base)} rms: \{@render.rms(base)}")
  write_wav(out, base)
  // Move an automatable parameter to the far end of its
  // range on a fresh instance, so oscillator phase starts
  // from the same place in every render. Search from the
  // end of the list and keep the first move that changes
  // the sound: DPF VST3 plug-ins publish two thousand MIDI
  // CC parameters before their real ones.
  let mut chosen : @plugin.ParameterValue? = None
  let mut target = 0.0
  let mut altered : Array[Double] = []
  instance.close()
  let mut altered_instance = open_or_fail(plugin_path)
  let mut tried = 0
  let mut index = parameters.length() - 1
  // Prefer stepped parameters, and skip Volume: silencing
  // the plug-in proves a parameter moved but hides whether
  // state restoration is faithful.
  let mut pass = 0
  while pass < 2 && chosen is None {
    index = parameters.length() - 1
    tried = 0
    while index >= 0 && chosen is None && tried < 10 {
      let candidate = parameters[index]
      index = index - 1
      if !candidate.parameter.is_automatable() ||
        candidate.parameter.name == "Volume" ||
        (pass == 0 && !candidate.parameter.is_stepped()) {
        continue
      }
      tried = tried + 1
      let candidate_target = if candidate.value <
        (candidate.parameter.min_value + candidate.parameter.max_value) / 2.0 {
        candidate.parameter.max_value
      } else {
        candidate.parameter.min_value
      }
      altered_instance.close()
      altered_instance = open_or_fail(plugin_path)
      ignore(
        altered_instance.set_parameter(candidate.parameter.id, candidate_target),
      )
      let candidate_render = render_or_fail(altered_instance, project, track)
      if @plugin.difference_rms(base, candidate_render) > 0.001 {
        chosen = Some(candidate)
        target = candidate_target
        altered = candidate_render
      }
    }
    pass = pass + 1
  }
  let pv = match chosen {
    Some(pv) => pv
    None => {
      fail("no parameter change changed the sound")
      parameters[0]
    }
  }
  println("changing \{pv.parameter.name} (\{pv.parameter.id}) to \{target}")
  println(
    "parameter value after set: \{altered_instance.parameter_value(pv.parameter.id)}",
  )
  println("altered peak: \{@render.peak(altered)} rms: \{@render.rms(altered)}")
  println(
    "base vs altered difference rms: \{@plugin.difference_rms(base, altered)}",
  )
  let state = match altered_instance.save_state() {
    Ok(state) => state
    Err(message) => {
      fail("state save failed: " + message)
      b""
    }
  }
  println("state bytes: \{state.length()}")
  altered_instance.close()
  let restored_instance = open_or_fail(plugin_path)
  match restored_instance.load_state(state) {
    Ok(_) => ()
    Err(message) => fail("state load failed: " + message)
  }
  println(
    "parameter value after state load: \{restored_instance.parameter_value(pv.parameter.id)}",
  )
  let restored = render_or_fail(restored_instance, project, track)
  println(
    "altered vs restored difference rms: \{@plugin.difference_rms(altered, restored)}",
  )
  // Attach to the project and show how the plug-in crosses
  // the converter boundaries.
  let attached : @plugin.Attached = {
    instance_id: "verify1",
    track,
    descriptor: restored_instance.descriptor(),
    state,
    parameters: restored_instance.parameters(),
  }
  restored_instance.close()
  let with_plugin = @plugin.attach(project, attached)
  let (dawproject, dawproject_report) = @convert.export_dawproject(with_plugin)
  println(dawproject_report.to_string())
  let (back, _) = @convert.import_dawproject(dawproject)
  let round_tripped = @plugin.attached_plugins(back)
  println("attached after DAWproject round trip: \{round_tripped.length()}")
  if round_tripped.length() == 1 {
    println("descriptor id: \{round_tripped[0].descriptor.id}")
    println("state identical: \{round_tripped[0].state == state}")
    println("parameters: \{round_tripped[0].parameters.length()}")
  }
  let (_, smf_report) = @convert.export_smf(with_plugin)
  println(smf_report.to_string())
  let (_, xml_report) = @convert.export_musicxml(with_plugin)
  println(xml_report.to_string())
  if @render.peak(base) <= 0.01 {
    fail("base render is silent")
  }
  if @plugin.difference_rms(base, altered) <= 0.001 {
    fail("parameter change did not change the sound")
  }
  println("verify ok")
}

///|
fn main {
  let args = @env.args()[1:].to_owned()
  if args.length() == 0 {
    fail("usage: plugin_cli <info|render|verify|tuning> <plugin> ...")
  }
  match args[0] {
    "info" => {
      if args.length() < 2 {
        fail("usage: plugin_cli info <plugin> [plugin-id]")
      }
      let instance = if args.length() >= 3 {
        open_with_id_or_fail(args[1], args[2])
      } else {
        open_or_fail(args[1])
      }
      print_instance(instance)
      instance.close()
    }
    "render" => {
      if args.length() < 5 {
        fail(
          "usage: plugin_cli render <plugin> <song.daw> <track> <out.wav> [id=value ...]",
        )
      }
      let instance = open_or_fail(args[1])
      print_instance(instance)
      apply_assignments(instance, args[5:].to_owned())
      let project = read_project(args[2])
      let samples = render_or_fail(instance, project, args[3])
      println("peak: \{@render.peak(samples)} rms: \{@render.rms(samples)}")
      write_wav(args[4], samples)
      instance.close()
    }
    "tuning" => tuning(args)
    "verify" => {
      if args.length() < 5 {
        fail("usage: plugin_cli verify <plugin> <song.daw> <track> <out.wav>")
      }
      verify(args[1], args[2], args[3], args[4])
    }
    other => fail("unknown subcommand \{other}")
  }
}
