///|
/// Offline rendering for the score experiment: the performance
/// layer is applied, then notes are synthesised mono with one
/// oscillator per note (triangle for the first voice, sine for
/// the others) and a simple envelope.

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
/// Render score+performance to a mono buffer at 44100 Hz.
pub fn render(project : Project) -> @buffer.AudioBuffer raise ScoreError {
  let sr = 44100
  let seconds_per_tick = 60.0 / project.bpm / 480.0
  let total = total_ticks(project)
  let frames_total = (total.to_double() * seconds_per_tick * sr.to_double()).to_int() +
    sr / 2
  let mix : Array[Double] = Array::make(frames_total, 0.0)
  for note in expand(project, apply_performance=true) {
    let freq = @pitch.midi_to_frequency(note.pitch) catch { _ => 0.0 }
    if freq > 0.0 {
      let start = (note.start.to_double() * seconds_per_tick * sr.to_double()).to_int()
      let frames = (note.duration.to_double() *
      seconds_per_tick *
      sr.to_double()).to_int()
      let waveform = if note.voice == 0 {
        @oscillator.Waveform::Triangle
      } else {
        @oscillator.Waveform::Sine
      }
      let tone = render_tone(waveform, freq, sr, frames)
      let base = if note.voice == 0 { 0.45 } else { 0.25 }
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
    _ => raise ScoreError::AudioFailed("buffer creation failed")
  }
}

///|
/// Render and encode as WAV bytes.
pub fn render_wav(project : Project) -> Bytes raise ScoreError {
  @wav.encode(render(project))
}
