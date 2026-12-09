///|
/// Errors raised by the tracker experiment.
pub(all) suberror TrackerError {
  BadLine(String)
  BadHeader(String)
  BadNote(String)
  UnknownPattern(Int32)
  WrongCellCount(pattern~ : Int32, channel~ : String)
  AudioFailed(String)
  MidiFailed(String)
}

///|
/// One cell of a pattern row. A note cell keeps its original
/// token ("Bb4") next to the MIDI number: the token is the
/// spelling, the number is for sound. Trackers traditionally
/// store only the number; keeping the token costs nothing and
/// saves the MusicXML export from guessing.
#derive(Eq, Debug)
pub(all) enum Cell {
  Empty
  Note(token~ : String, midi~ : Int32)
}

///|
/// One pattern: two rows (melody and bass) of `steps` cells.
/// A note sounds until the next note in its row or the end of
/// the pattern: duration is IMPLICIT, never stored. That is the
/// tracker's great economy and its great trap (there is no way
/// to write a note shorter than the gap to the next note without
/// an explicit cut cell, which this experiment does not have).
#derive(Eq, Debug)
pub struct Pattern {
  melody : Array[Cell]
  bass : Array[Cell]
}

///|
pub fn Pattern::new(melody~ : Array[Cell], bass~ : Array[Cell]) -> Pattern {
  { melody, bass, }
}

///|
/// A tracker song: header plus patterns plus an order list that
/// references patterns by index. Time is a STEP INDEX, not a
/// tick: the song is a grid of eighth-note steps (with `steps`
/// cells per 4/4 bar), and tempo only enters at render time.
#derive(Eq, Debug)
pub struct Song {
  title : String
  bpm : Double
  steps : Int32
  patterns : Array[Pattern]
  order : Array[Int32]
}

///|
pub fn Song::new(
  title~ : String,
  bpm~ : Double,
  steps~ : Int32,
  patterns~ : Array[Pattern],
  order~ : Array[Int32],
) -> Song {
  { title, bpm, steps, patterns, order, }
}

///|
/// Accessors (fields are package-private by design).
pub fn Song::title(self : Song) -> String {
  self.title
}

///|
pub fn Song::bpm(self : Song) -> Double {
  self.bpm
}

///|
pub fn Song::steps(self : Song) -> Int32 {
  self.steps
}

///|
pub fn Song::patterns(self : Song) -> Array[Pattern] {
  self.patterns
}

///|
pub fn Song::order(self : Song) -> Array[Int32] {
  self.order
}

///|
pub fn Pattern::melody(self : Pattern) -> Array[Cell] {
  self.melody
}

///|
pub fn Pattern::bass(self : Pattern) -> Array[Cell] {
  self.bass
}

///|
/// Split text into lines on '\n' (a trailing '\r' is dropped).
pub fn split_lines(text : String) -> Array[String] {
  let lines : Array[String] = []
  let mut sb = StringBuilder()
  for ch in text {
    let code = ch.to_int()
    if code == 10 {
      lines.push(sb.to_string())
      sb = StringBuilder()
    } else if code != 13 {
      sb.write_char(ch)
    }
  }
  lines.push(sb.to_string())
  lines
}

///|
/// Split a line into words on runs of spaces and tabs.
pub fn split_words(line : String) -> Array[String] {
  let words : Array[String] = []
  let mut sb = StringBuilder()
  let mut len = 0
  for ch in line {
    let code = ch.to_int()
    if code == 32 || code == 9 {
      if len > 0 {
        words.push(sb.to_string())
        sb = StringBuilder()
        len = 0
      }
    } else {
      sb.write_char(ch)
      len = len + 1
    }
  }
  if len > 0 {
    words.push(sb.to_string())
  }
  words
}

///|
/// Trim spaces and tabs from both ends.
pub fn trim(line : String) -> String {
  let chars = line.to_array()
  let mut start = 0
  let mut end = chars.length()
  while start < end &&
        (chars[start].to_int() == 32 || chars[start].to_int() == 9) {
    start = start + 1
  }
  while end > start &&
        (chars[end - 1].to_int() == 32 || chars[end - 1].to_int() == 9) {
    end = end - 1
  }
  line[start:end].to_owned()
}

///|
/// Semitone offset of a step letter within an octave.
fn step_semitone(letter : Char) -> Int32 raise TrackerError {
  match letter {
    'C' => 0
    'D' => 2
    'E' => 4
    'F' => 5
    'G' => 7
    'A' => 9
    'B' => 11
    _ => raise TrackerError::BadNote("bad step letter")
  }
}

///|
/// Parse a note token such as "D5", "Bb4" or "F#3" into a cell.
/// "--" is an empty cell.
pub fn parse_cell(token : String) -> Cell raise TrackerError {
  if token == "--" {
    return Cell::Empty
  }
  let chars = token.to_array()
  if chars.length() < 2 || chars.length() > 3 {
    raise TrackerError::BadNote(token)
  }
  let base = step_semitone(chars[0]) catch {
    _ => raise TrackerError::BadNote(token)
  }
  let mut alter = 0
  let mut idx = 1
  if chars.length() == 3 {
    if chars[1] == '#' {
      alter = 1
    } else if chars[1] == 'b' {
      alter = -1
    } else {
      raise TrackerError::BadNote(token)
    }
    idx = 2
  }
  let octave = chars[idx].to_int() - '0'.to_int()
  if octave < 0 || octave > 9 {
    raise TrackerError::BadNote(token)
  }
  let midi = (octave + 1) * 12 + base + alter
  if midi < 0 || midi > 127 {
    raise TrackerError::BadNote(token)
  }
  Cell::Note(token~, midi~)
}

///|
/// Decompose a note token into (step, alter, octave) for
/// MusicXML. The token was validated by `parse_cell`, so the
/// fallbacks here only fire on tokens built by hand.
pub fn token_spelling(token : String) -> (String, Int32, Int32) {
  let chars = token.to_array()
  let step = chars[0].to_string()
  if chars.length() == 3 {
    let alter = if chars[1] == '#' { 1 } else { -1 }
    (step, alter, chars[2].to_int() - '0'.to_int())
  } else {
    (step, 0, chars[1].to_int() - '0'.to_int())
  }
}

///|
fn parse_int(text : String, what : String) -> Int32 raise TrackerError {
  let mut value = 0
  let mut seen = false
  for ch in text {
    let d = ch.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      raise TrackerError::BadHeader(what)
    }
    value = value * 10 + d
    seen = true
  }
  if !seen {
    raise TrackerError::BadHeader(what)
  }
  value
}

///|
fn parse_row(
  line : String,
  pattern : Int32,
  channel : String,
  steps : Int32,
) -> Array[Cell] raise TrackerError {
  let words = split_words(line)
  if words.length() != steps {
    raise TrackerError::WrongCellCount(pattern~, channel~)
  }
  let cells : Array[Cell] = []
  for w in words {
    cells.push(parse_cell(w))
  }
  cells
}

///|
/// Parse a tracker song from its text format:
///
/// ```text
/// title: Sakura
/// bpm: 112
/// steps: 8
/// order: 0 0 1
///
/// pattern 0
/// M: D5 -- D5 -- E5 -- -- --
/// B: D3 -- -- -- -- -- -- --
/// ```
pub fn parse_song(text : String) -> Song raise TrackerError {
  let mut title = ""
  let mut bpm = 0.0
  let mut steps = 0
  let order : Array[Int32] = []
  let patterns : Array[Pattern] = []
  let mut cur_melody : Array[Cell]? = None
  let mut cur_bass : Array[Cell]? = None
  let mut in_pattern = false
  for raw in split_lines(text) {
    let line = trim(raw)
    if line.length() == 0 || line.has_prefix("#") {
      continue
    } else if line.has_prefix("title:") {
      title = trim(line[6:].to_owned())
    } else if line.has_prefix("bpm:") {
      let v = parse_int(trim(line[4:].to_owned()), "bpm") catch {
        _ => raise TrackerError::BadHeader("bpm")
      }
      bpm = v.to_double()
    } else if line.has_prefix("steps:") {
      steps = parse_int(trim(line[6:].to_owned()), "steps") catch {
        _ => raise TrackerError::BadHeader("steps")
      }
    } else if line.has_prefix("order:") {
      for w in split_words(trim(line[6:].to_owned())) {
        order.push(parse_int(w, "order"))
      }
    } else if line.has_prefix("pattern") {
      if in_pattern {
        match (cur_melody, cur_bass) {
          (Some(m), Some(b)) => patterns.push(Pattern::new(melody=m, bass=b))
          _ => raise TrackerError::BadLine("pattern needs both M: and B: rows")
        }
      }
      in_pattern = true
      cur_melody = None
      cur_bass = None
    } else if line.has_prefix("M:") {
      if !in_pattern || steps <= 0 {
        raise TrackerError::BadLine(line)
      }
      cur_melody = Some(
        parse_row(line[2:].to_owned(), patterns.length(), "M", steps),
      )
    } else if line.has_prefix("B:") {
      if !in_pattern || steps <= 0 {
        raise TrackerError::BadLine(line)
      }
      cur_bass = Some(
        parse_row(line[2:].to_owned(), patterns.length(), "B", steps),
      )
    } else {
      raise TrackerError::BadLine(line)
    }
  }
  if in_pattern {
    match (cur_melody, cur_bass) {
      (Some(m), Some(b)) => patterns.push(Pattern::new(melody=m, bass=b))
      _ => raise TrackerError::BadLine("pattern needs both M: and B: rows")
    }
  }
  if title.length() == 0 {
    raise TrackerError::BadHeader("title")
  }
  if bpm <= 0.0 {
    raise TrackerError::BadHeader("bpm")
  }
  if steps != 4 && steps != 8 && steps != 16 {
    raise TrackerError::BadHeader("steps")
  }
  if order.length() == 0 {
    raise TrackerError::BadHeader("order")
  }
  for idx in order {
    if idx < 0 || idx >= patterns.length() {
      raise TrackerError::UnknownPattern(idx)
    }
  }
  Song::new(title~, bpm~, steps~, patterns~, order~)
}

///|
/// A note after expansion: absolute tick, duration in ticks,
/// channel (0 melody, 1 bass) and the spelling token.
#derive(Eq, Debug)
pub struct ExpandedNote {
  start : Int32
  duration : Int32
  pitch : Int32
  velocity : Int32
  channel : Int32
  token : String
}

///|
pub fn ExpandedNote::new(
  start~ : Int32,
  duration~ : Int32,
  pitch~ : Int32,
  velocity~ : Int32,
  channel~ : Int32,
  token~ : String,
) -> ExpandedNote {
  { start, duration, pitch, velocity, channel, token, }
}

///|
pub fn ExpandedNote::start(self : ExpandedNote) -> Int32 {
  self.start
}

///|
pub fn ExpandedNote::duration(self : ExpandedNote) -> Int32 {
  self.duration
}

///|
pub fn ExpandedNote::pitch(self : ExpandedNote) -> Int32 {
  self.pitch
}

///|
pub fn ExpandedNote::velocity(self : ExpandedNote) -> Int32 {
  self.velocity
}

///|
pub fn ExpandedNote::channel(self : ExpandedNote) -> Int32 {
  self.channel
}

///|
pub fn ExpandedNote::token(self : ExpandedNote) -> String {
  self.token
}

///|
/// Ticks per step: a 4/4 bar is 1920 ticks.
pub fn ticks_per_step(song : Song) -> Int32 {
  1920 / song.steps
}

///|
/// Expand the order list into absolute notes. A note's duration
/// is the distance to the next note in its row, or to the end of
/// the pattern: this is where implicit duration becomes real.
pub fn expand(song : Song) -> Array[ExpandedNote] {
  let tps = ticks_per_step(song)
  let out : Array[ExpandedNote] = []
  for pos, pidx in song.order {
    let pattern = song.patterns[pidx]
    let base = pos * song.steps * tps
    let rows = [(pattern.melody, 0, 96), (pattern.bass, 1, 80)]
    for (row, channel, velocity) in rows {
      let mut i = 0
      while i < row.length() {
        match row[i] {
          Cell::Note(token~, midi~) => {
            let mut j = i + 1
            while j < row.length() {
              match row[j] {
                Cell::Note(..) => break
                Cell::Empty => j = j + 1
              }
            }
            out.push(
              ExpandedNote::new(
                start=base + i * tps,
                duration=(j - i) * tps,
                pitch=midi,
                velocity~,
                channel~,
                token~,
              ),
            )
            i = j
          }
          Cell::Empty => i = i + 1
        }
      }
    }
  }
  out
}

///|
/// Total length in ticks.
pub fn total_ticks(song : Song) -> Int32 {
  song.order.length() * 1920
}
