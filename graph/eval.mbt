///|
/// Graph evaluation: nodes are computed in topological order.
/// Three signal kinds flow along connections: note events
/// (sequencer -> osc), audio (osc/gain/filter/mixer -> ...),
/// and control (lfo -> gain.mod). A connection carrying the
/// wrong kind is a `TypeMismatch`, found here and not at parse
/// time: the JSON layer stays dumb on purpose.

///|
pub fn render_tone(
  waveform : @oscillator.Waveform,
  frequency : Double,
  sample_rate : Int32,
  count : Int32,
) -> Array[Double] {
  try {
    let osc = @oscillator.Oscillator::new(waveform, frequency~, sample_rate~)
    osc.render(count)
  } catch {
    _ => Array::make(count, 0.0)
  }
}

///|
fn waveform_for(name : String) -> @oscillator.Waveform {
  match name {
    "sine" => @oscillator.Waveform::Sine
    "square" => @oscillator.Waveform::Square
    "saw" => @oscillator.Waveform::Sawtooth
    _ => @oscillator.Waveform::Triangle
  }
}

///|
fn env(i : Int32, total : Int32, sample_rate : Int32) -> Double {
  let attack = sample_rate / 200
  let release = sample_rate / 10
  let a = if i < attack { i.to_double() / attack.to_double() } else { 1.0 }
  let remain = total - i
  let r = if remain < release {
    remain.to_double() / release.to_double()
  } else {
    1.0
  }
  a * r
}

///|
/// Signal inputs of a node: (audio inputs, event inputs,
/// modulation inputs) as node ids.
fn inputs_of(project : Project, id : String) -> (Array[String], Array[String]) {
  let signal : Array[String] = []
  let mods : Array[String] = []
  for conn in project.connections {
    if conn.to == id {
      if conn.is_mod {
        mods.push(conn.from)
      } else {
        signal.push(conn.from)
      }
    }
  }
  (signal, mods)
}

///|
/// Evaluate the graph and return the output node's mono audio.
pub fn evaluate(project : Project) -> Array[Double] raise GraphError {
  validate(project)
  let sr = project.sample_rate
  let seconds_per_beat = 60.0 / project.bpm
  let total_frames = (total_beats(project) * seconds_per_beat * sr.to_double()).to_int() +
    sr / 3
  let audio : Map[String, Array[Double]] = Map([])
  let events : Map[String, Array[SeqNote]] = Map([])
  let control : Map[String, Array[Double]] = Map([])
  let mut output : Array[Double] = []
  for id in topo_order(project) {
    let node = find_node(project, id)
    let (signal, mods) = inputs_of(project, id)
    match node.kind {
      "sequencer" => events[id] = node.notes
      "lfo" => {
        let raw = render_tone(
          @oscillator.Waveform::Sine,
          node.rate,
          sr,
          total_frames,
        )
        let scaled : Array[Double] = Array::make(total_frames, 0.0)
        for i in 0..<total_frames {
          scaled[i] = raw[i] * node.depth
        }
        control[id] = scaled
      }
      "osc" => {
        if signal.length() != 1 {
          raise GraphError::TypeMismatch("osc needs exactly one event input")
        }
        let notes = match events.get(signal[0]) {
          Some(ns) => ns
          None => raise GraphError::TypeMismatch("osc input is not events")
        }
        let buf : Array[Double] = Array::make(total_frames, 0.0)
        for note in notes {
          let freq = @pitch.midi_to_frequency(note.pitch) catch { _ => 0.0 }
          if freq > 0.0 {
            let start = (note.start * seconds_per_beat * sr.to_double()).to_int()
            let frames = (note.duration * seconds_per_beat * sr.to_double()).to_int()
            let tone = render_tone(
              waveform_for(node.waveform),
              freq,
              sr,
              frames,
            )
            let amp = 0.5 * note.velocity.to_double() / 127.0
            for i in 0..<frames {
              let idx = start + i
              if idx >= 0 && idx < buf.length() {
                buf[idx] = buf[idx] + tone[i] * env(i, frames, sr) * amp
              }
            }
          }
        }
        audio[id] = buf
      }
      "gain" => {
        if signal.length() != 1 {
          raise GraphError::TypeMismatch("gain needs exactly one audio input")
        }
        let input = match audio.get(signal[0]) {
          Some(a) => a
          None => raise GraphError::TypeMismatch("gain input is not audio")
        }
        let out : Array[Double] = Array::make(total_frames, 0.0)
        if mods.length() == 0 {
          for i in 0..<total_frames {
            out[i] = input[i] * node.gain
          }
        } else {
          let mod = match control.get(mods[0]) {
            Some(c) => c
            None =>
              raise GraphError::TypeMismatch("gain mod input is not control")
          }
          for i in 0..<total_frames {
            out[i] = input[i] * node.gain * (1.0 + mod[i])
          }
        }
        audio[id] = out
      }
      "filter" => {
        if signal.length() != 1 {
          raise GraphError::TypeMismatch("filter needs exactly one audio input")
        }
        let input = match audio.get(signal[0]) {
          Some(a) => a
          None => raise GraphError::TypeMismatch("filter input is not audio")
        }
        // One-pole lowpass, implemented here: audio.mbt has a
        // biquad, but its coefficient helpers take a Q and a
        // corner in a form that needs care; a one-pole is the
        // honest small choice for this experiment (see findings).
        let a = 1.0 - @math.exp(-2.0 * @math.PI * node.cutoff / sr.to_double())
        let out : Array[Double] = Array::make(total_frames, 0.0)
        let mut y = 0.0
        for i in 0..<total_frames {
          y = y + a * (input[i] - y)
          out[i] = y
        }
        audio[id] = out
      }
      "mixer" => {
        if signal.length() == 0 {
          raise GraphError::TypeMismatch("mixer needs at least one input")
        }
        let out : Array[Double] = Array::make(total_frames, 0.0)
        for src in signal {
          let input = match audio.get(src) {
            Some(a) => a
            None => raise GraphError::TypeMismatch("mixer input is not audio")
          }
          for i in 0..<total_frames {
            out[i] = out[i] + input[i]
          }
        }
        audio[id] = out
      }
      "output" => {
        if signal.length() != 1 {
          raise GraphError::TypeMismatch("output needs exactly one audio input")
        }
        match audio.get(signal[0]) {
          Some(a) => output = a
          None => raise GraphError::TypeMismatch("output input is not audio")
        }
      }
      _ => raise GraphError::InvalidValue(name="node.kind", value=node.kind)
    }
  }
  output
}

///|
/// Render the evaluated graph to a mono buffer.
pub fn render(project : Project) -> @buffer.AudioBuffer raise GraphError {
  let samples = evaluate(project)
  let out : Array[Double] = Array::make(samples.length(), 0.0)
  for i in 0..<samples.length() {
    out[i] = @sample.clamp_unit(samples[i])
  }
  @buffer.AudioBuffer::new(out, channels=1, sample_rate=project.sample_rate) catch {
    _ => raise GraphError::AudioFailed("buffer creation failed")
  }
}

///|
/// Render and encode as WAV bytes.
pub fn render_wav(project : Project) -> Bytes raise GraphError {
  @wav.encode(render(project))
}
