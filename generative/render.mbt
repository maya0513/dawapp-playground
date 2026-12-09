///|
/// Offline rendering for the generative experiment: mono.
/// Channel 0 (written melody) is a triangle, channel 1
/// (generated bass) a square, channel 2 (generated pad and
/// sparkle) a soft sine.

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
/// Render the expanded project to a mono buffer at 44100 Hz.
pub fn render(project : Project) -> @buffer.AudioBuffer raise GenError {
  let sr = 44100
  let seconds_per_tick = 60.0 / project.bpm / 480.0
  let total = total_ticks(project)
  let frames_total = (total.to_double() * seconds_per_tick * sr.to_double()).to_int() +
    sr / 2
  let mix : Array[Double] = Array::make(frames_total, 0.0)
  for note in expand(project) {
    let freq = @pitch.midi_to_frequency(note.pitch) catch { _ => 0.0 }
    if freq > 0.0 {
      let start = (note.start.to_double() * seconds_per_tick * sr.to_double()).to_int()
      let frames = (note.duration.to_double() *
      seconds_per_tick *
      sr.to_double()).to_int()
      let waveform = match note.channel {
        0 => @oscillator.Waveform::Triangle
        1 => @oscillator.Waveform::Square
        _ => @oscillator.Waveform::Sine
      }
      let tone = render_tone(waveform, freq, sr, frames)
      let base = match note.channel {
        0 => 0.45
        1 => 0.22
        _ => 0.16
      }
      let amp = base * note.velocity.to_double() / 127.0
      for i in 0..<frames {
        let idx = start + i
        if idx >= 0 && idx < mix.length() {
          mix[idx] = mix[idx] + tone[i] * env(i, frames, sr) * amp
        }
      }
    }
  }
  let out : Array[Double] = Array::make(frames_total, 0.0)
  for i in 0..<frames_total {
    out[i] = @sample.clamp_unit(mix[i])
  }
  @buffer.AudioBuffer::new(out, channels=1, sample_rate=sr) catch {
    _ => raise GenError::AudioFailed("buffer creation failed")
  }
}

///|
/// Render and encode as WAV bytes.
pub fn render_wav(project : Project) -> Bytes raise GenError {
  @wav.encode(render(project))
}
