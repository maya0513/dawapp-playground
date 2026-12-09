///|
/// Offline rendering: project -> stereo audio buffer.
///
/// The synth is intentionally small and is part of the
/// experiment: one oscillator per note (from `maya0513/audio`),
/// a hand-rolled attack/release envelope, noise-based drums, and
/// a simple mixer with per-track volume/pan plus automation.
/// `audio.mbt` was not designed for a DAW, so everything DAW-like
/// (scheduling, envelopes per note, mixing) had to be built here;
/// see docs/findings.md.

///|
/// Render `count` samples of a raw oscillator tone. An invalid
/// frequency or sample rate yields silence instead of an error:
/// one bad note must not kill a whole render.
fn render_tone(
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
/// Map an instrument name to a waveform. Unknown names fall back
/// to triangle: the project format stays open for new instrument
/// names without breaking old renders.
fn waveform_for(instrument : String) -> @oscillator.Waveform {
  match instrument {
    "sine" => @oscillator.Waveform::Sine
    "square" | "bass" => @oscillator.Waveform::Square
    "saw" => @oscillator.Waveform::Sawtooth
    _ => @oscillator.Waveform::Triangle
  }
}

///|
/// Attack/release envelope value at sample `i` of `total`.
fn note_env(
  i : Int32,
  total : Int32,
  attack : Int32,
  release : Int32,
) -> Double {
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
/// Mix one pitched note into the stereo master arrays.
fn synth_note(
  left : Array[Double],
  right : Array[Double],
  start_frame : Int32,
  frames : Int32,
  pitch : Int32,
  velocity : Int32,
  instrument : String,
  gain : Double,
  pan : Double,
  sample_rate : Int32,
) -> Unit {
  let freq = @pitch.midi_to_frequency(pitch) catch { _ => 0.0 }
  if freq <= 0.0 || frames <= 0 {
    return
  }
  let tone = render_tone(waveform_for(instrument), freq, sample_rate, frames)
  let attack = if instrument == "pad" {
    sample_rate / 5
  } else {
    sample_rate / 200
  }
  let release = sample_rate / 12
  let (lg, rg) = pan_gains(pan)
  let amp = gain * velocity.to_double() / 127.0 * 0.5
  for i in 0..<frames {
    let idx = start_frame + i
    if idx >= 0 && idx < left.length() {
      let v = tone[i] * note_env(i, frames, attack, release) * amp
      left[idx] = left[idx] + v * lg
      right[idx] = right[idx] + v * rg
    }
  }
}

///|
/// Mix one drum hit. Drum "pitches" are General MIDI numbers:
/// 36 kick, 38 snare, 42 closed hat; anything else is a short
/// noise tick. Drums are synthesised, not sampled.
fn synth_drum(
  left : Array[Double],
  right : Array[Double],
  start_frame : Int32,
  pitch : Int32,
  velocity : Int32,
  gain : Double,
  pan : Double,
  sample_rate : Int32,
) -> Unit {
  let (lg, rg) = pan_gains(pan)
  let amp = gain * velocity.to_double() / 127.0
  if pitch == 36 {
    let frames = sample_rate / 4
    let tone = render_tone(
      @oscillator.Waveform::Sine,
      100.0,
      sample_rate,
      frames,
    )
    for i in 0..<frames {
      let idx = start_frame + i
      if idx >= 0 && idx < left.length() {
        let decay = 1.0 - i.to_double() / frames.to_double()
        let v = tone[i] * decay * decay * amp * 0.9
        left[idx] = left[idx] + v * lg
        right[idx] = right[idx] + v * rg
      }
    }
  } else {
    let frames = if pitch == 38 { sample_rate / 5 } else { sample_rate / 16 }
    let noise = @oscillator.white_noise(
      (pitch * 7919).reinterpret_as_uint(),
      frames,
    )
    let level = if pitch == 38 { 0.6 } else { 0.3 }
    for i in 0..<frames {
      let idx = start_frame + i
      if idx >= 0 && idx < left.length() {
        let decay = 1.0 - i.to_double() / frames.to_double()
        let v = noise[i] * decay * amp * level
        left[idx] = left[idx] + v * lg
        right[idx] = right[idx] + v * rg
      }
    }
  }
}

///|
/// Mix a tone clip placement (the audio-clip placeholder).
fn synth_tone_clip(
  left : Array[Double],
  right : Array[Double],
  start_frame : Int32,
  frequency : Double,
  frames : Int32,
  waveform : String,
  gain : Double,
  pan : Double,
  sample_rate : Int32,
) -> Unit {
  let tone = render_tone(waveform_for(waveform), frequency, sample_rate, frames)
  let (lg, rg) = pan_gains(pan)
  for i in 0..<frames {
    let idx = start_frame + i
    if idx >= 0 && idx < left.length() {
      let v = tone[i] *
        note_env(i, frames, sample_rate / 200, sample_rate / 12) *
        gain *
        0.4
      left[idx] = left[idx] + v * lg
      right[idx] = right[idx] + v * rg
    }
  }
}

///|
/// Mix a decoded sample clip into the master arrays. Samples are
/// copied frame by frame (no resampling: the sample is expected
/// at the project sample rate; the challenge sample is generated
/// at 44100 Hz).
fn synth_sample_clip(
  left : Array[Double],
  right : Array[Double],
  start_frame : Int32,
  data : @buffer.AudioBuffer,
  gain : Double,
  pan : Double,
) -> Unit {
  let (lg, rg) = pan_gains(pan)
  let channels = data.channels
  for frame in 0..<data.frames() {
    let idx = start_frame + frame
    if idx >= 0 && idx < left.length() {
      let v = if channels == 1 {
        data.samples[frame]
      } else {
        (data.samples[frame * channels] + data.samples[frame * channels + 1]) /
        2.0
      }
      left[idx] = left[idx] + v * gain * lg
      right[idx] = right[idx] + v * gain * rg
    }
  }
}

///|
/// Sample frame at which `tick` sounds, under the tempo map.
fn frame_of(project : Project, tick : Int32, sample_rate : Int32) -> Int32 {
  (tick_to_seconds(project, tick) * sample_rate.to_double()).to_int()
}

///|
/// Apply the track's lowpass (audio.mbt biquad) to a stem, in
/// blocks of 4096 frames. The cutoff comes from the track's fx
/// setting, overridden by "cutoff" automation (evaluated per
/// block). When the cutoff changes, the biquad is rebuilt and
/// its state resets: an audible compromise at block boundaries,
/// accepted and documented (audio.mbt's Biquad has no way to
/// retune coefficients in place).
fn apply_lowpass(
  left : Array[Double],
  right : Array[Double],
  track : Track,
  project : Project,
) -> Unit {
  let sr = project.sample_rate
  let mut has_auto = false
  for p in track.automation {
    if p.param == "cutoff" {
      has_auto = true
    }
  }
  if track.fx.lowpass_hz <= 0.0 && !has_auto {
    return
  }
  let default_cutoff = if track.fx.lowpass_hz > 0.0 {
    track.fx.lowpass_hz
  } else {
    18000.0
  }
  let n = left.length()
  let block = 4096
  let mut bql : @filter.Biquad? = None
  let mut bqr : @filter.Biquad? = None
  let mut current = -1.0
  let mut pos = 0
  while pos < n {
    let tick = tick_at_seconds(project, pos.to_double() / sr.to_double())
    let mut cutoff = automation_value(track, "cutoff", tick, default_cutoff)
    if cutoff < 50.0 {
      cutoff = 50.0
    }
    let ceiling = sr.to_double() * 0.45
    if cutoff > ceiling {
      cutoff = ceiling
    }
    let diff = if cutoff > current {
      cutoff - current
    } else {
      current - cutoff
    }
    if bql is None || diff > 0.5 {
      let result : Result[@filter.BiquadCoeffs, @filter.FilterError] = Ok(
        @filter.lowpass_coeffs(cutoff~, sample_rate=sr, q=0.7071067811865476),
      ) catch {
        e => Err(e)
      }
      let coeffs = match result {
        Ok(c) => Some(c)
        Err(_) => None
      }
      match coeffs {
        Some(c) => {
          bql = Some(@filter.Biquad::new(c))
          bqr = Some(@filter.Biquad::new(c))
          current = cutoff
        }
        None => {
          bql = None
          bqr = None
        }
      }
    }
    let end = if pos + block < n { pos + block } else { n }
    match (bql, bqr) {
      (Some(bl), Some(br)) =>
        for i in pos..<end {
          left[i] = bl.process(left[i])
          right[i] = br.process(right[i])
        }
      _ => ()
    }
    pos = end
  }
}

///|
/// Apply the track's feedback-comb delay to a stem. One delay
/// line per channel; the stored signal is input + feedback *
/// delayed, the output adds mix * delayed.
fn apply_delay(
  left : Array[Double],
  right : Array[Double],
  track : Track,
  sample_rate : Int32,
) -> Unit {
  let fx = track.fx
  if fx.delay_mix <= 0.0 || fx.delay_seconds <= 0.0 {
    return
  }
  let mut d = (fx.delay_seconds * sample_rate.to_double()).to_int()
  if d < 1 {
    d = 1
  }
  let linel : Array[Double] = Array::make(d, 0.0)
  let liner : Array[Double] = Array::make(d, 0.0)
  let mut idx = 0
  for i in 0..<left.length() {
    let delayed_l = linel[idx]
    let delayed_r = liner[idx]
    linel[idx] = left[i] + fx.delay_feedback * delayed_l
    liner[idx] = right[i] + fx.delay_feedback * delayed_r
    left[i] = left[i] + fx.delay_mix * delayed_l
    right[i] = right[i] + fx.delay_mix * delayed_r
    idx = idx + 1
    if idx >= d {
      idx = 0
    }
  }
}

///|
/// Render the whole project to a stereo buffer. `sample_bytes`
/// is the WAV data for `Sample` clips (empty bytes = the sample
/// was not supplied, and sample clips stay silent).
///
/// Phase 2 structure: each track is rendered into its own stem
/// (notes and clips, timed by the TEMPO MAP), the track's
/// effect chain (lowpass, then delay) is applied to the stem,
/// and the stems are summed. That is the order a real DAW
/// uses, and it is what makes per-track effects and cutoff
/// automation meaningful at all.
pub fn render(
  project : Project,
  sample_bytes : Bytes,
) -> @buffer.AudioBuffer raise TimelineError {
  let sr = project.sample_rate
  let total = total_ticks(project)
  let total_frames = frame_of(project, total, sr) + sr / 2
  let master_l : Array[Double] = Array::make(total_frames, 0.0)
  let master_r : Array[Double] = Array::make(total_frames, 0.0)
  let notes = expand_notes(project)
  let sample_data : @buffer.AudioBuffer? = if sample_bytes.length() > 0 {
    let decoded = @wav.decode(sample_bytes) catch {
      _ => raise TimelineError::AudioFailed("sample decode failed")
    }
    Some(decoded)
  } else {
    None
  }
  for ti, track in project.tracks {
    let left : Array[Double] = Array::make(total_frames, 0.0)
    let right : Array[Double] = Array::make(total_frames, 0.0)
    for note in notes {
      if note.track == ti {
        let start_frame = frame_of(project, note.start, sr)
        let frames = frame_of(project, note.start + note.duration, sr) -
          start_frame
        let gain = track.volume *
          automation_value(track, "volume", note.start, 1.0)
        let pan = automation_value(track, "pan", note.start, track.pan)
        if track.instrument == "drums" {
          synth_drum(
            left,
            right,
            start_frame,
            note.pitch,
            note.velocity,
            gain,
            pan,
            sr,
          )
        } else {
          synth_note(
            left,
            right,
            start_frame,
            frames,
            note.pitch,
            note.velocity,
            track.instrument,
            gain,
            pan,
            sr,
          )
        }
      }
    }
    for placement in track.placements {
      let clip = find_clip(project, placement.clip)
      let len = clip_length(clip)
      for r in 0..<placement.repeat {
        let start_tick = placement.start + r * len
        let start_frame = frame_of(project, start_tick, sr)
        let frames = frame_of(project, start_tick + len, sr) - start_frame
        let gain = track.volume *
          automation_value(track, "volume", start_tick, 1.0)
        let pan = automation_value(track, "pan", start_tick, track.pan)
        match clip.data {
          Tone(frequency~, waveform~, ..) =>
            synth_tone_clip(
              left, right, start_frame, frequency, frames, waveform, gain, pan, sr,
            )
          Sample(..) =>
            match sample_data {
              Some(data) =>
                synth_sample_clip(left, right, start_frame, data, gain, pan)
              None => ()
            }
          Notes(_) => ()
        }
      }
    }
    apply_lowpass(left, right, track, project)
    apply_delay(left, right, track, sr)
    for i in 0..<total_frames {
      master_l[i] = master_l[i] + left[i]
      master_r[i] = master_r[i] + right[i]
    }
  }
  let interleaved : Array[Double] = Array::make(total_frames * 2, 0.0)
  for i in 0..<total_frames {
    interleaved[i * 2] = @sample.clamp_unit(master_l[i])
    interleaved[i * 2 + 1] = @sample.clamp_unit(master_r[i])
  }
  @buffer.AudioBuffer::new(interleaved, channels=2, sample_rate=sr) catch {
    _ => raise TimelineError::AudioFailed("sample decode failed")
  }
}

///|
/// Render and encode as WAV bytes in one step.
pub fn render_wav(
  project : Project,
  sample_bytes : Bytes,
) -> Bytes raise TimelineError {
  @wav.encode(render(project, sample_bytes))
}
