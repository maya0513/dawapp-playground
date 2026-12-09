///|
/// The score experiment: a notation-first model built directly
/// on music.mbt, plus a SEPARATE performance layer.
///
/// - Score layer: voices of sequential notes. Pitch is a spelled
///   `music/pitch` Pitch ("Bb4" is B flat, never A sharp).
///   Duration is a rational `music/rhythm` Duration. Position is
///   musical: a note's place is the sum of the durations before
///   it in its voice. There are no ticks anywhere in this layer.
/// - Performance layer: a list of deviations addressed by note
///   index (flattened over voices, rests included). It can shift
///   a note's timing and replace its velocity, and nothing else.
///
/// Rendering and MIDI use score+performance; MusicXML uses the
/// score alone. Whether this two-layer split is right is one of
/// the questions of the whole repository (see docs/comparison.md).

///|
pub(all) suberror ScoreError {
  InvalidJson(String)
  MissingField(String)
  WrongType(String)
  InvalidValue(name~ : String, value~ : String)
  BadDuration(String)
  BadPitch(String)
  AudioFailed(String)
  MidiFailed(String)
}

///|
/// One score note. `pitch` is None for a rest.
#derive(Eq, Debug)
pub struct ScoreNote {
  pitch : @pitch.Pitch?
  duration : @rhythm.Duration
}

///|
pub fn ScoreNote::new(
  pitch~ : @pitch.Pitch?,
  duration~ : @rhythm.Duration,
) -> ScoreNote {
  { pitch, duration, }
}

///|
pub fn ScoreNote::pitch(self : ScoreNote) -> @pitch.Pitch? {
  self.pitch
}

///|
pub fn ScoreNote::duration(self : ScoreNote) -> @rhythm.Duration {
  self.duration
}

///|
/// A voice: a named sequence of notes laid end to end.
#derive(Eq, Debug)
pub struct Voice {
  name : String
  instrument : String
  notes : Array[ScoreNote]
}

///|
pub fn Voice::new(
  name~ : String,
  instrument~ : String,
  notes~ : Array[ScoreNote],
) -> Voice {
  { name, instrument, notes, }
}

///|
pub fn Voice::name(self : Voice) -> String {
  self.name
}

///|
pub fn Voice::instrument(self : Voice) -> String {
  self.instrument
}

///|
pub fn Voice::notes(self : Voice) -> Array[ScoreNote] {
  self.notes
}

///|
/// One performance deviation. `velocity` 0 means "keep the
/// default for the voice".
#derive(Eq, Debug)
pub struct PerformanceEntry {
  index : Int32
  tick_offset : Int32
  velocity : Int32
}

///|
pub fn PerformanceEntry::new(
  index~ : Int32,
  tick_offset~ : Int32,
  velocity~ : Int32,
) -> PerformanceEntry {
  { index, tick_offset, velocity, }
}

///|
pub fn PerformanceEntry::index(self : PerformanceEntry) -> Int32 {
  self.index
}

///|
pub fn PerformanceEntry::tick_offset(self : PerformanceEntry) -> Int32 {
  self.tick_offset
}

///|
pub fn PerformanceEntry::velocity(self : PerformanceEntry) -> Int32 {
  self.velocity
}

///|
#derive(Eq, Debug)
pub struct Project {
  title : String
  bpm : Double
  fifths : Int32
  voices : Array[Voice]
  performance : Array[PerformanceEntry]
}

///|
pub fn Project::new(
  title~ : String,
  bpm~ : Double,
  fifths~ : Int32,
  voices~ : Array[Voice],
  performance~ : Array[PerformanceEntry],
) -> Project {
  { title, bpm, fifths, voices, performance, }
}

///|
pub fn Project::title(self : Project) -> String {
  self.title
}

///|
pub fn Project::bpm(self : Project) -> Double {
  self.bpm
}

///|
pub fn Project::fifths(self : Project) -> Int32 {
  self.fifths
}

///|
pub fn Project::voices(self : Project) -> Array[Voice] {
  self.voices
}

///|
pub fn Project::performance(self : Project) -> Array[PerformanceEntry] {
  self.performance
}

///|
/// Parse a duration string in whole-note units: "1/4" is a
/// quarter note, "1/2" a half, "3/8" a dotted quarter, "1/1" a
/// whole note. Returns a music.mbt Duration (quarter units).
pub fn parse_duration(text : String) -> @rhythm.Duration raise ScoreError {
  let chars = text.to_array()
  let mut slash = -1
  for i, ch in chars {
    if ch == '/' {
      if slash >= 0 {
        raise ScoreError::BadDuration(text)
      }
      slash = i
    }
  }
  if slash <= 0 || slash >= chars.length() - 1 {
    raise ScoreError::BadDuration(text)
  }
  let num = parse_small_int(text[:slash].to_owned(), text)
  let den = parse_small_int(text[slash + 1:].to_owned(), text)
  if num <= 0 || den <= 0 {
    raise ScoreError::BadDuration(text)
  }
  // Whole-note fraction -> quarter-note units (x4).
  @rhythm.Duration::new(num * 4, den) catch {
    _ => raise ScoreError::BadDuration(text)
  }
}

///|
fn parse_small_int(text : String, whole : String) -> Int32 raise ScoreError {
  let mut value = 0
  let mut seen = false
  for ch in text {
    let d = ch.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      raise ScoreError::BadDuration(whole)
    }
    value = value * 10 + d
    seen = true
  }
  if !seen {
    raise ScoreError::BadDuration(whole)
  }
  value
}

///|
/// A duration as a whole-note fraction string, for JSON output:
/// the inverse of `parse_duration` (fractions are reduced by
/// Duration itself, so "2/8" round-trips as "1/4").
pub fn duration_text(d : @rhythm.Duration) -> String {
  // d is in quarter units: value = numerator/denominator quarters
  // = (numerator) / (denominator*4) whole notes.
  let num = d.numerator()
  let den = d.denominator() * 4
  let g = gcd(num, den)
  "\{num / g}/\{den / g}"
}

///|
fn gcd(a : Int32, b : Int32) -> Int32 {
  let mut x = if a < 0 { -a } else { a }
  let mut y = if b < 0 { -b } else { b }
  while y != 0 {
    let t = x % y
    x = y
    y = t
  }
  // gcd(0, 0) cannot occur: duration_text always passes a
  // positive denominator, so x is positive here.
  x
}

///|
/// A note after the two layers are combined (or not): absolute
/// ticks, ready for render and MIDI.
#derive(Eq, Debug)
pub struct PerfNote {
  start : Int32
  duration : Int32
  pitch : Int32
  velocity : Int32
  voice : Int32
}

///|
pub fn PerfNote::new(
  start~ : Int32,
  duration~ : Int32,
  pitch~ : Int32,
  velocity~ : Int32,
  voice~ : Int32,
) -> PerfNote {
  { start, duration, pitch, velocity, voice, }
}

///|
pub fn PerfNote::start(self : PerfNote) -> Int32 {
  self.start
}

///|
pub fn PerfNote::duration(self : PerfNote) -> Int32 {
  self.duration
}

///|
pub fn PerfNote::pitch(self : PerfNote) -> Int32 {
  self.pitch
}

///|
pub fn PerfNote::velocity(self : PerfNote) -> Int32 {
  self.velocity
}

///|
pub fn PerfNote::voice(self : PerfNote) -> Int32 {
  self.voice
}

///|
/// Default velocity per voice: first voice louder.
fn default_velocity(voice : Int32) -> Int32 {
  if voice == 0 {
    96
  } else {
    72
  }
}

///|
/// Expand the score layer alone into absolute ticks (PPQ 480).
/// With `apply_performance`, timing offsets and velocity
/// replacements from the performance layer are applied.
/// Rests occupy time but produce no note.
pub fn expand(
  project : Project,
  apply_performance~ : Bool,
) -> Array[PerfNote] raise ScoreError {
  let out : Array[PerfNote] = []
  let mut index = 0
  for vi, voice in project.voices {
    let mut pos = 0
    for note in voice.notes {
      let dur_ticks = note.duration.to_ticks() catch {
        _ => raise ScoreError::BadDuration(duration_text(note.duration))
      }
      match note.pitch {
        Some(p) => {
          let midi = p.midi_number() catch {
            _ => raise ScoreError::BadPitch(p.to_string())
          }
          let mut start = pos
          let mut velocity = default_velocity(vi)
          if apply_performance {
            for entry in project.performance {
              if entry.index == index {
                start = start + entry.tick_offset
                if entry.velocity != 0 {
                  velocity = entry.velocity
                }
              }
            }
          }
          out.push(
            PerfNote::new(
              start~,
              duration=dur_ticks,
              pitch=midi,
              velocity~,
              voice=vi,
            ),
          )
        }
        None => ()
      }
      pos = pos + dur_ticks
      index = index + 1
    }
  }
  out
}

///|
/// Total score length in ticks (the longest voice).
pub fn total_ticks(project : Project) -> Int32 raise ScoreError {
  let mut total = 0
  for voice in project.voices {
    let mut pos = 0
    for note in voice.notes {
      let dur_ticks = note.duration.to_ticks() catch {
        _ => raise ScoreError::BadDuration(duration_text(note.duration))
      }
      pos = pos + dur_ticks
    }
    if pos > total {
      total = pos
    }
  }
  total
}
