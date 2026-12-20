///|
/// Rendering experiment: pleasant synthesized voices instead
/// of bench-test beeps.
///
/// Voices:
/// - koto/pluck: Karplus-Strong string with a soft excitation
///   and a gentle lowpass, so the attack is round.
/// - piano: additive partials with inharmonic stretch and a
///   two-stage decay, felt-piano-ish.
/// - pad: detuned sine/triangle layers through a slow
///   one-pole lowpass with a long attack.
/// - bass: sine fundamental plus a quiet octave, short decay.
/// - flute: sine with breath noise and vibrato that fades in.
/// - cello: bowed additive harmonics with a bowed attack,
///   delayed vibrato, bow noise, and a sustained body.
///
/// The mix goes through a Schroeder reverb (four comb filters
/// into two allpass filters) and a soft limiter. Stereo
/// placement is equal-power panning per track.

///|
pub(all) struct RenderConfig {
  sample_rate : Int32
  reverb_mix : Double
  master_gain : Double
}

///|
pub fn default_config() -> RenderConfig {
  { sample_rate: 44100, reverb_mix: 0.22, master_gain: 0.8, }
}

///|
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
/// Karplus-Strong plucked string.
fn pluck(freq : Double, seconds : Double, sample_rate : Int32) -> Array[Double] {
  let n = (seconds * sample_rate.to_double()).to_int()
  let period = (sample_rate.to_double() / freq).to_int()
  let out : Array[Double] = Array::make(n, 0.0)
  if period < 2 || n <= 0 {
    return out
  }
  let ring : Array[Double] = Array::make(period, 0.0)
  let mut seed : UInt32 = 22222U
  for i in 0..<period {
    seed = seed * 1664525U + 1013904223U
    let noise = (seed % 2000U).to_double() / 1000.0 - 1.0
    // soften the excitation: average neighbours once
    ring[i] = noise * 0.6
  }
  for i in 1..<period {
    ring[i] = (ring[i] + ring[i - 1]) * 0.5
  }
  let mut idx = 0
  let decay = 0.996
  for i in 0..<n {
    let current = ring[idx]
    let next = ring[(idx + 1) % period]
    out[i] = current
    ring[idx] = decay * 0.5 * (current + next)
    idx = (idx + 1) % period
  }
  out
}

///|
/// Additive piano-ish voice.
fn piano(freq : Double, seconds : Double, sample_rate : Int32) -> Array[Double] {
  let n = (seconds * sample_rate.to_double()).to_int()
  let out : Array[Double] = Array::make(n, 0.0)
  let partials = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
  let amps = [1.0, 0.55, 0.32, 0.18, 0.09, 0.045]
  for i in 0..<n {
    let t = i.to_double() / sample_rate.to_double()
    let mut v = 0.0
    for k in 0..<partials.length() {
      let stretch = 1.0 + 0.0004 * partials[k] * partials[k]
      let decay = @math.exp(-t * (1.6 + 1.1 * partials[k]))
      v = v +
        amps[k] *
        decay *
        @math.sin(2.0 * @math.PI * freq * partials[k] * stretch * t)
    }
    let attack = if t < 0.004 { t / 0.004 } else { 1.0 }
    out[i] = v * attack * 0.55
  }
  out
}

///|
/// Soft pad.
fn pad(freq : Double, seconds : Double, sample_rate : Int32) -> Array[Double] {
  let n = (seconds * sample_rate.to_double()).to_int()
  let out : Array[Double] = Array::make(n, 0.0)
  let mut lp = 0.0
  for i in 0..<n {
    let t = i.to_double() / sample_rate.to_double()
    let attack = if t < 0.35 { t / 0.35 } else { 1.0 }
    let release_start = seconds - 0.4
    let release = if t > release_start && release_start > 0.0 {
      (seconds - t) / 0.4
    } else {
      1.0
    }
    let env = attack * release
    let v = @math.sin(2.0 * @math.PI * freq * t) +
      0.6 * @math.sin(2.0 * @math.PI * freq * 1.003 * t) +
      0.35 * @math.sin(2.0 * @math.PI * freq * 2.0 * t)
    lp = lp + 0.08 * (v - lp)
    out[i] = lp * env * 0.32
  }
  out
}

///|
/// Warm bass.
fn bass(freq : Double, seconds : Double, sample_rate : Int32) -> Array[Double] {
  let n = (seconds * sample_rate.to_double()).to_int()
  let out : Array[Double] = Array::make(n, 0.0)
  for i in 0..<n {
    let t = i.to_double() / sample_rate.to_double()
    let env = @math.exp(-t * 1.4)
    let attack = if t < 0.01 { t / 0.01 } else { 1.0 }
    out[i] = attack *
      env *
      (
        0.85 * @math.sin(2.0 * @math.PI * freq * t) +
        0.25 * @math.sin(2.0 * @math.PI * freq * 2.0 * t)
      ) *
      0.6
  }
  out
}

///|
/// Flute with breath and late vibrato.
fn flute(freq : Double, seconds : Double, sample_rate : Int32) -> Array[Double] {
  let n = (seconds * sample_rate.to_double()).to_int()
  let out : Array[Double] = Array::make(n, 0.0)
  let mut seed : UInt32 = 987654U
  let mut phase = 0.0
  for i in 0..<n {
    let t = i.to_double() / sample_rate.to_double()
    seed = seed * 1664525U + 1013904223U
    let noise = (seed % 2000U).to_double() / 1000.0 - 1.0
    let vib_depth = if t < 0.25 { 0.0 } else { 0.006 }
    let f = freq * (1.0 + vib_depth * @math.sin(2.0 * @math.PI * 5.2 * t))
    phase = phase + 2.0 * @math.PI * f / sample_rate.to_double()
    let attack = if t < 0.06 { t / 0.06 } else { 1.0 }
    let release_start = seconds - 0.12
    let release = if t > release_start && release_start > 0.0 {
      (seconds - t) / 0.12
    } else {
      1.0
    }
    out[i] = attack *
      release *
      (0.8 * @math.sin(phase) + 0.18 * @math.sin(2.0 * phase) + 0.035 * noise) *
      0.5
  }
  out
}

///|
/// Bowed cello-ish voice: sustained additive harmonics with
/// a rounded bow attack, vibrato that arrives after the
/// attack, and a trace of filtered bow noise. The harmonic
/// weights favour the second to fourth partials, where a
/// cello body speaks most strongly.
fn cello(freq : Double, seconds : Double, sample_rate : Int32) -> Array[Double] {
  let n = (seconds * sample_rate.to_double()).to_int()
  let out : Array[Double] = Array::make(n, 0.0)
  let amps = [
    1.0, 0.72, 0.58, 0.42, 0.30, 0.22, 0.16, 0.12, 0.09, 0.07, 0.05, 0.04,
  ]
  let mut seed : UInt32 = 1357911U
  let mut phase = 0.0
  let mut bow_noise = 0.0
  let mut body = 0.0
  for i in 0..<n {
    let t = i.to_double() / sample_rate.to_double()
    seed = seed * 1664525U + 1013904223U
    let noise = (seed % 2000U).to_double() / 1000.0 - 1.0
    bow_noise = bow_noise + 0.16 * (noise - bow_noise)
    let vib_depth = if t < 0.08 {
      0.0
    } else if t < 0.28 {
      0.006 * (t - 0.08) / 0.20
    } else {
      0.006
    }
    let f = freq * (1.0 + vib_depth * @math.sin(2.0 * @math.PI * 5.5 * t))
    phase = phase + 2.0 * @math.PI * f / sample_rate.to_double()
    let mut v = 0.0
    for k in 0..<amps.length() {
      v = v + amps[k] * @math.sin((k + 1).to_double() * phase)
    }
    // One-pole body resonance smoothing: keeps the bowed
    // edge without letting the upper partials turn glassy.
    body = body + 0.62 * (v - body)
    let bow_attack = if t < 0.045 {
      let x = t / 0.045
      x * x * (3.0 - 2.0 * x)
    } else {
      1.0
    }
    let swell = 0.92 + 0.08 * (1.0 - @math.exp(-t * 8.0))
    out[i] = bow_attack * swell * (body * 0.30 + bow_noise * 0.018)
  }
  out
}

///|
pub fn voice(
  instrument : String,
  freq : Double,
  seconds : Double,
  sample_rate : Int32,
) -> Array[Double] {
  match instrument {
    "piano" => piano(freq, seconds, sample_rate)
    "pad" => pad(freq, seconds, sample_rate)
    "bass" => bass(freq, seconds, sample_rate)
    "flute" => flute(freq, seconds, sample_rate)
    "cello" => cello(freq, seconds, sample_rate)
    _ => pluck(freq, seconds, sample_rate)
  }
}

///|
/// One channel of the Schroeder reverb as running state:
/// four comb filters in parallel into two allpass filters
/// in series. The buffers and indices are mutated in
/// place, so a block costs no allocation beyond its
/// output. The offline reverb and the streaming reverb
/// share this state machine sample by sample, which is
/// why their outputs agree exactly.
struct ReverbChannel {
  comb_buffers : Array[Array[Double]]
  comb_index : Array[Int32]
  comb_lp : Array[Double]
  allpass_buffers : Array[Array[Double]]
  allpass_index : Array[Int32]
}

///|
fn reverb_delay(base : Int32, sample_rate : Int32) -> Int32 {
  let delay = (base.to_double() * sample_rate.to_double() / 44100.0).to_int()
  if delay < 1 {
    1
  } else {
    delay
  }
}

///|
fn new_reverb_channel(sample_rate : Int32) -> ReverbChannel {
  let comb_buffers : Array[Array[Double]] = []
  for base in [1557, 1617, 1491, 1422] {
    comb_buffers.push(Array::make(reverb_delay(base, sample_rate), 0.0))
  }
  let allpass_buffers : Array[Array[Double]] = []
  for base in [225, 556] {
    allpass_buffers.push(Array::make(reverb_delay(base, sample_rate), 0.0))
  }
  {
    comb_buffers,
    comb_index: [0, 0, 0, 0],
    comb_lp: [0.0, 0.0, 0.0, 0.0],
    allpass_buffers,
    allpass_index: [0, 0],
  }
}

///|
/// The wet sample for one input sample, advancing the
/// channel state by one frame.
fn reverb_channel_next(channel : ReverbChannel, input : Double) -> Double {
  let mut wet = 0.0
  for c in 0..<channel.comb_buffers.length() {
    let buffer = channel.comb_buffers[c]
    let idx = channel.comb_index[c]
    let delayed = buffer[idx]
    let lp = channel.comb_lp[c] + 0.28 * (delayed - channel.comb_lp[c])
    channel.comb_lp[c] = lp
    buffer[idx] = input + lp * 0.78
    wet = wet + delayed * 0.25
    channel.comb_index[c] = (idx + 1) % buffer.length()
  }
  for c in 0..<channel.allpass_buffers.length() {
    let buffer = channel.allpass_buffers[c]
    let idx = channel.allpass_index[c]
    let delayed = buffer[idx]
    let v = wet + delayed * 0.5
    buffer[idx] = v
    wet = delayed - v * 0.5
    channel.allpass_index[c] = (idx + 1) % buffer.length()
  }
  wet
}

///|
/// Schroeder reverb on one channel, whole input at once.
fn reverb_channel(input : Array[Double], sample_rate : Int32) -> Array[Double] {
  let channel = new_reverb_channel(sample_rate)
  let out : Array[Double] = Array::make(input.length(), 0.0)
  for i in 0..<input.length() {
    out[i] = reverb_channel_next(channel, input[i])
  }
  out
}

///|
/// The streaming form of the Schroeder reverb, for the
/// real-time synth path: feed interleaved stereo blocks
/// of any size and get dry plus wet at the given mix,
/// with the tail carried across blocks in the state.
/// Concatenating the blocks gives the same samples as
/// reverb_samples on the whole input.
pub struct ReverbStream {
  sample_rate : Int32
  mix : Double
  left : ReverbChannel
  right : ReverbChannel
}

///|
pub fn new_reverb_stream(sample_rate : Int32, mix : Double) -> ReverbStream {
  {
    sample_rate,
    mix,
    left: new_reverb_channel(sample_rate),
    right: new_reverb_channel(sample_rate),
  }
}

///|
/// Process one interleaved stereo block. A trailing odd
/// sample has no pair and is dropped.
pub fn ReverbStream::process_block(
  self : ReverbStream,
  input : Array[Double],
) -> Array[Double] {
  let frames = input.length() / 2
  let out : Array[Double] = Array::make(frames * 2, 0.0)
  for i in 0..<frames {
    let dry_l = input[i * 2]
    let dry_r = input[i * 2 + 1]
    out[i * 2] = dry_l + reverb_channel_next(self.left, dry_l) * self.mix
    out[i * 2 + 1] = dry_r + reverb_channel_next(self.right, dry_r) * self.mix
  }
  out
}

///|
/// Dry plus wet at the given mix for a whole interleaved
/// stereo input: the offline form of the streaming
/// reverb, and the reference it is measured against.
pub fn reverb_samples(
  input : Array[Double],
  sample_rate : Int32,
  mix : Double,
) -> Array[Double] {
  let frames = input.length() / 2
  let left : Array[Double] = Array::make(frames, 0.0)
  let right : Array[Double] = Array::make(frames, 0.0)
  for i in 0..<frames {
    left[i] = input[i * 2]
    right[i] = input[i * 2 + 1]
  }
  let wet_l = reverb_channel(left, sample_rate)
  let wet_r = reverb_channel(right, sample_rate)
  let out : Array[Double] = Array::make(frames * 2, 0.0)
  for i in 0..<frames {
    out[i * 2] = left[i] + wet_l[i] * mix
    out[i * 2 + 1] = right[i] + wet_r[i] * mix
  }
  out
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
/// Render a project to interleaved stereo samples.
pub fn render_samples(
  project : @ir.Project,
  config : RenderConfig,
) -> Array[Double] {
  let end_seconds = project.beat_to_seconds(project.end_beat()) + 2.5
  let frames = (end_seconds * config.sample_rate.to_double()).to_int()
  let left : Array[Double] = Array::make(frames, 0.0)
  let right : Array[Double] = Array::make(frames, 0.0)
  let voice_cache : Array[(String, Array[Double])] = []
  for note in project.notes {
    let instrument = track_attr(project, note.track, "instrument")
    let pan = match @ir.parse_double(track_attr(project, note.track, "pan")) {
      Some(v) => v
      None => 0.0
    }
    let (gl, gr) = pan_gains(pan)
    let start_seconds = project.beat_to_seconds(note.start)
    let note_seconds = project.beat_to_seconds(note.start.add(note.duration)) -
      start_seconds
    let ring_seconds = note_seconds + 1.8
    let cache_key = instrument +
      "/" +
      "\{(note.frequency() * 10.0).to_int()}" +
      "/" +
      "\{(ring_seconds * 10.0).to_int()}"
    let mut samples : Array[Double] = []
    let mut cached = false
    for (key, value) in voice_cache {
      if key == cache_key {
        samples = value
        cached = true
      }
    }
    if !cached {
      samples = voice(
        instrument,
        note.frequency(),
        ring_seconds,
        config.sample_rate,
      )
      voice_cache.push((cache_key, samples))
    }
    let offset = (start_seconds * config.sample_rate.to_double()).to_int()
    let gain = note.velocity.to_double() / 127.0
    let volume = match
      automation_value(project, "volume", note.start.to_double()) {
      Some(v) => v
      None => 1.0
    }
    for i in 0..<samples.length() {
      let pos = offset + i
      if pos >= 0 && pos < frames {
        // notes ring past their written end for plucked and
        // piano voices, but fade sustained voices at the end
        let t = i.to_double() / config.sample_rate.to_double()
        let mut env = 1.0
        if (
            instrument == "pad" ||
            instrument == "flute" ||
            instrument == "cello"
          ) &&
          t > note_seconds {
          env = @math.exp(-(t - note_seconds) * 6.0)
        }
        let v = samples[i] * gain * volume * env
        left[pos] = left[pos] + v * gl
        right[pos] = right[pos] + v * gr
      }
    }
  }
  let wet_l = reverb_channel(left, config.sample_rate)
  let wet_r = reverb_channel(right, config.sample_rate)
  let out : Array[Double] = Array::make(frames * 2, 0.0)
  for i in 0..<frames {
    let l = (left[i] + wet_l[i] * config.reverb_mix) * config.master_gain
    let r = (right[i] + wet_r[i] * config.reverb_mix) * config.master_gain
    out[i * 2] = soft_clip(l)
    out[i * 2 + 1] = soft_clip(r)
  }
  out
}

///|
fn soft_clip(v : Double) -> Double {
  if v > 1.0 {
    1.0 - 0.25 / v
  } else if v < -1.0 {
    -1.0 - 0.25 / v
  } else {
    v - v * v * v / 6.0
  }
}

///|
/// An invalid sample rate yields empty bytes rather than a
/// panic: the buffer constructor rejects it and there is no
/// meaningful WAV to write.
pub fn render_wav(project : @ir.Project, config : RenderConfig) -> Bytes {
  if config.sample_rate <= 0 {
    return b""
  }
  wav_of_samples(render_samples(project, config), config.sample_rate)
}

///|
/// WAV bytes for interleaved stereo samples from any
/// source, such as a plug-in render.
pub fn wav_of_samples(samples : Array[Double], sample_rate : Int32) -> Bytes {
  if sample_rate <= 0 {
    return b""
  }
  // Construction cannot fail here: two channels, an even
  // sample count by construction, and a positive rate.
  let buffer = try! @buffer.AudioBuffer::new(samples, channels=2, sample_rate~)
  @wav.encode(buffer)
}

///|
pub fn peak(samples : Array[Double]) -> Double {
  let mut p = 0.0
  for v in samples {
    let a = if v < 0.0 { -v } else { v }
    if a > p {
      p = a
    }
  }
  p
}

///|
pub fn rms(samples : Array[Double]) -> Double {
  if samples.length() == 0 {
    return 0.0
  }
  let mut sum = 0.0
  for v in samples {
    sum = sum + v * v
  }
  (sum / samples.length().to_double()).sqrt()
}
