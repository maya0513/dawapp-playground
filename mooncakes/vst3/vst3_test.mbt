///|
test "opening a missing file is an error, not a crash" {
  match @vst3.open("/nonexistent/nope.vst3") {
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
/// plug-in (a free-running oscillator phase is not
/// cleared by reset), while fresh instances
/// start from the same phase, as a project reload would.
fn render_fresh(
  path : String,
  setup : (@vst3.Instance) -> Result[Unit, String],
) -> Result[Array[Double], String] {
  let instance = match @vst3.open(path) {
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
  let instance = match @vst3.open(path) {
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
  // Find an automatable parameter whose move to the far
  // end of its range changes the sound, searching from the
  // end of the list: DPF plug-ins publish two thousand
  // MIDI CC parameters before their real ones, and moving
  // an unmapped CC changes nothing.
  let mut chosen : @plugin.ParameterValue? = None
  let mut target = 0.0
  let mut altered : Array[Double] = []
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
      let pv = parameters[index]
      index = index - 1
      if !pv.parameter.is_automatable() ||
        pv.parameter.name == "Volume" ||
        (pass == 0 && !pv.parameter.is_stepped()) {
        continue
      }
      tried = tried + 1
      let candidate_target = if pv.value <
        (pv.parameter.min_value + pv.parameter.max_value) / 2.0 {
        pv.parameter.max_value
      } else {
        pv.parameter.min_value
      }
      match
        render_fresh(path, fn(instance) {
          match instance.set_parameter(pv.parameter.id, candidate_target) {
            Ok(_) =>
              if instance.parameter_value(pv.parameter.id) ==
                pv.parameter.clamp(candidate_target) {
                Ok(())
              } else {
                Err("parameter value did not stick")
              }
            Err(message) => Err(message)
          }
        }) {
        Ok(samples) =>
          if @plugin.difference_rms(base, samples) > 0.001 {
            chosen = Some(pv)
            target = candidate_target
            altered = samples
          }
        Err(message) => return message
      }
    }
    pass = pass + 1
  }
  let pv = match chosen {
    Some(pv) => pv
    None => return "no parameter change changed the sound"
  }
  // Save state from an instance with the parameter moved,
  // then load it into another fresh instance: the render
  // must match the altered one.
  let saver = match @vst3.open(path) {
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
    return "state round trip changed the sound: " +
      pv.parameter.name +
      " diff=" +
      @plugin.difference_rms(altered, restored).to_string()
  }
  ""
}

///|
/// Real plug-in test, enabled by pointing
/// DAW_VST3_TEST_PLUGIN at a .vst3 file (see
/// `just fetch-plugin`). Without it the test passes
/// trivially, so CI stays green on machines with no
/// plug-in fetched.
test "a real plug-in renders, changes and restores" {
  match @env.get_env_var("DAW_VST3_TEST_PLUGIN") {
    None => ()
    Some(path) => @debug.assert_eq(probe(path), "")
  }
}
