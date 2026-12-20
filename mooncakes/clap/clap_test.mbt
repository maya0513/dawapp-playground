///|
test "opening a missing file is an error, not a crash" {
  match @clap.open("/nonexistent/nope.clap") {
    Ok(_) => @debug.assert_eq(true, false)
    Err(message) => @debug.assert_eq(message.length() > 0, true)
  }
}

///|
fn probe_project() -> @ir.Project {
  {
    ..@ir.Project::empty("Probe"),
    bpm: 120.0,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Bass",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(2),
        spelled="C3",
        midi=48,
        velocity=110,
      ),
    ],
  }
}

///|
/// Render the probe project on a fresh instance after
/// applying `setup`. Fresh instances matter: re-rendering
/// on one instance is not sample-identical for every
/// plug-in (Nekobi's oscillator phase is free-running and
/// its reset does not clear it), while fresh instances
/// start from the same phase, as a project reload would.
fn render_fresh(
  path : String,
  setup : (@clap.Instance) -> Result[Unit, String],
) -> Result[Array[Double], String] {
  let instance = match @clap.open(path) {
    Ok(instance) => instance
    Err(message) => return Err("open failed: " + message)
  }
  match setup(instance) {
    Ok(_) => ()
    Err(message) => {
      instance.close()
      return Err(message)
    }
  }
  // A decaying deterministic burst as audio input, so
  // effect plug-ins have something to process; instruments
  // ignore it.
  let input : Array[Double] = []
  let mut seed : UInt32 = 22222U
  for i in 0..<66150 {
    seed = seed * 1664525U + 1013904223U
    let noise = (seed % 2000U).to_double() / 1000.0 - 1.0
    let decay = if i < 22050 { 1.0 } else { 0.0 }
    input.push(noise * 0.5 * decay)
    input.push(noise * 0.4 * decay)
  }
  let (events, frames) = @plugin.plan_events(
    probe_project(),
    track="Bass",
    instance_id="probe",
    sample_rate=44100,
    tail_seconds=0.5,
  )
  let result = instance.render_events(events, frames, 44100, input~)
  instance.close()
  result
}

///|
/// Returns "" on success, or what failed. Kept assert-free
/// so the checks can bail out early with a reason.
fn probe(path : String) -> String {
  let instance = match @clap.open(path) {
    Ok(instance) => instance
    Err(message) => return "open failed: " + message
  }
  if instance.descriptor.id.length() == 0 {
    instance.close()
    return "empty descriptor id"
  }
  if instance.audio_outputs < 1 {
    instance.close()
    return "no audio output port"
  }
  let parameters = instance.parameters()
  instance.close()
  if parameters.length() == 0 {
    return "no parameters"
  }
  // Pick the first automatable parameter and move it to
  // the far end of its range.
  let mut chosen : @plugin.ParameterValue? = None
  for pv in parameters {
    if chosen is None && pv.parameter.is_automatable() {
      chosen = Some(pv)
    }
  }
  let pv = match chosen {
    Some(pv) => pv
    None => return "no automatable parameter"
  }
  let target = if pv.value <
    (pv.parameter.min_value + pv.parameter.max_value) / 2.0 {
    pv.parameter.max_value
  } else {
    pv.parameter.min_value
  }
  let base = match render_fresh(path, fn(_) { Ok(()) }) {
    Ok(samples) => samples
    Err(message) => return message
  }
  if base.length() == 0 {
    return "render failed or empty"
  }
  let mut peak = 0.0
  for sample in base {
    let magnitude = if sample < 0.0 { -sample } else { sample }
    if magnitude > peak {
      peak = magnitude
    }
  }
  if peak <= 0.01 {
    return "render is silent"
  }
  let altered = match
    render_fresh(path, fn(instance) {
      match instance.set_parameter(pv.parameter.id, target) {
        Ok(_) =>
          if instance.parameter_value(pv.parameter.id) ==
            pv.parameter.clamp(target) {
            Ok(())
          } else {
            Err("parameter value did not stick")
          }
        Err(message) => Err(message)
      }
    }) {
    Ok(samples) => samples
    Err(message) => return message
  }
  if @plugin.difference_rms(base, altered) <= 0.001 {
    return "parameter change did not change the sound"
  }
  // Save state from an instance with the parameter moved,
  // then load it into another fresh instance: the render
  // must match the altered one.
  let saver = match @clap.open(path) {
    Ok(instance) => instance
    Err(message) => return "open failed: " + message
  }
  ignore(saver.set_parameter(pv.parameter.id, target))
  let state = match saver.save_state() {
    Ok(state) => state
    Err(message) => {
      saver.close()
      return "state save failed: " + message
    }
  }
  saver.close()
  if state.length() == 0 {
    return "empty state"
  }
  let restored = match
    render_fresh(path, fn(instance) { instance.load_state(state) }) {
    Ok(samples) => samples
    Err(message) => return "state load or render failed: " + message
  }
  if @plugin.difference_rms(altered, restored) > 0.001 {
    return "state round trip changed the sound"
  }
  ""
}

///|
/// Real plug-in test, enabled by pointing
/// DAW_CLAP_TEST_PLUGIN at a .clap file (see
/// `just fetch-plugin`). Without it the test passes
/// trivially, so CI stays green on machines with no
/// plug-in fetched.
test "a real plug-in renders, changes and restores" {
  match @env.get_env_var("DAW_CLAP_TEST_PLUGIN") {
    None => ()
    Some(path) => @debug.assert_eq(probe(path), "")
  }
}
