///|
/// CLAP host experiment command line. Wiring only; the
/// host is mooncakes/clap and the abstraction is
/// mooncakes/plugin.
///
///   clap_cli info <plugin.clap> [plugin-id]
///   clap_cli render <plugin.clap> <song.daw> <track> <out.wav> [id=value ...]
///   clap_cli verify <plugin.clap> <song.daw> <track> <out.wav>

///|
fn[T] fail(message : String) -> T {
  eprintln(message)
  @env.exit(1)
  // Unreachable: exit does not return.
  fail(message)
}

///|
fn open_or_fail(path : String) -> @clap.Instance {
  match @clap.open(path) {
    Ok(instance) => instance
    Err(message) => fail("open failed: " + message)
  }
}

///|
fn print_instance(instance : @clap.Instance) -> Unit {
  let d = instance.descriptor
  println("format: clap")
  println("id: \{d.id}")
  println("name: \{d.name}")
  println("vendor: \{d.vendor}")
  println("version: \{d.version}")
  println("description: \{instance.description}")
  println("features: \{@ir.join(instance.features, ",")}")
  println(
    "audio inputs: \{instance.audio_inputs} (\{instance.input_channels} channels)",
  )
  println(
    "audio outputs: \{instance.audio_outputs} (\{instance.output_channels} channels)",
  )
  println("note inputs: \{instance.note_inputs}")
  println("has state: \{instance.has_state}")
  let parameters = instance.parameters()
  println("parameters: \{parameters.length()}")
  for pv in parameters {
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
  instance : @clap.Instance,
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
  let input = if instance.audio_inputs > 0 { input_burst(frames) } else { [] }
  match instance.render_events(events, frames, 44100, input~) {
    Ok(samples) => samples
    Err(message) => {
      fail("render failed: " + message)
      []
    }
  }
}

///|
fn apply_assignments(
  instance : @clap.Instance,
  assignments : Array[String],
) -> Unit {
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
  // Move the first automatable parameter to the far end of
  // its range on a fresh instance, so oscillator phase
  // starts from the same place in every render.
  let mut chosen : @plugin.ParameterValue? = None
  for pv in parameters {
    if chosen is None && pv.parameter.is_automatable() {
      chosen = Some(pv)
    }
  }
  let pv = match chosen {
    Some(pv) => pv
    None => {
      fail("no automatable parameter")
      parameters[0]
    }
  }
  let target = if pv.value <
    (pv.parameter.min_value + pv.parameter.max_value) / 2.0 {
    pv.parameter.max_value
  } else {
    pv.parameter.min_value
  }
  println("changing \{pv.parameter.name} (\{pv.parameter.id}) to \{target}")
  instance.close()
  let altered_instance = open_or_fail(plugin_path)
  ignore(altered_instance.set_parameter(pv.parameter.id, target))
  println(
    "parameter value after set: \{altered_instance.parameter_value(pv.parameter.id)}",
  )
  let altered = render_or_fail(altered_instance, project, track)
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
    descriptor: restored_instance.descriptor,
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
    fail("usage: clap_cli <info|render|verify> <plugin.clap> ...")
  }
  match args[0] {
    "info" => {
      if args.length() < 2 {
        fail("usage: clap_cli info <plugin.clap> [plugin-id]")
      }
      let instance = if args.length() >= 3 {
        match @clap.open(args[1], plugin_id=args[2]) {
          Ok(instance) => instance
          Err(message) => {
            fail("open failed: " + message)
            open_or_fail(args[1])
          }
        }
      } else {
        open_or_fail(args[1])
      }
      print_instance(instance)
      instance.close()
    }
    "render" => {
      if args.length() < 5 {
        fail(
          "usage: clap_cli render <plugin.clap> <song.daw> <track> <out.wav> [id=value ...]",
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
    "verify" => {
      if args.length() < 5 {
        fail(
          "usage: clap_cli verify <plugin.clap> <song.daw> <track> <out.wav>",
        )
      }
      verify(args[1], args[2], args[3], args[4])
    }
    other => fail("unknown subcommand \{other}")
  }
}
