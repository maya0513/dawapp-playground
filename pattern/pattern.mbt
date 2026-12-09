///|
/// The pattern experiment: a live-coding style mini-notation.
///
/// A song is tracks of bar strings. One bar = one CYCLE. Inside
/// a bar string, whitespace-separated tokens share the cycle by
/// weight:
///
/// - `d5` a note (lowercase letter, optional `b`/`#`, octave)
/// - `~` a rest
/// - `d5@2` elongation: weight 2 instead of 1
/// - `d5*3` repetition: 3 hits inside the token's span
///
/// Time therefore is a FRACTION OF A CYCLE, not a tick and not a
/// position in a score: `e5@4` in a bar whose weights sum to 8
/// lasts half a cycle wherever it appears. Notes are stored as
/// the strings themselves; expansion happens only at render
/// time. Repetition in storage is textual (the same bar string
/// written again), which is the opposite choice from the
/// timeline's by-reference clips.

///|
pub(all) suberror PatternError {
  InvalidJson(String)
  MissingField(String)
  WrongType(String)
  InvalidValue(name~ : String, value~ : String)
  BadToken(String)
  BadWeight(String)
  AudioFailed(String)
  MidiFailed(String)
}

///|
/// One parsed token. `token` keeps the original note text for
/// spelling; rests have pitch -1.
#derive(Eq, Debug)
pub struct Token {
  token : String
  pitch : Int32
  weight : Int32
  repeat : Int32
}

///|
pub fn Token::new(
  token~ : String,
  pitch~ : Int32,
  weight~ : Int32,
  repeat~ : Int32,
) -> Token {
  { token, pitch, weight, repeat, }
}

///|
pub fn Token::token(self : Token) -> String {
  self.token
}

///|
pub fn Token::pitch(self : Token) -> Int32 {
  self.pitch
}

///|
pub fn Token::weight(self : Token) -> Int32 {
  self.weight
}

///|
pub fn Token::repeat(self : Token) -> Int32 {
  self.repeat
}

///|
/// A track: a name, an instrument, and one pattern string per
/// bar (the strings are kept verbatim; parsing happens in
/// `parse_bar` whenever notes are needed).
#derive(Eq, Debug)
pub struct Track {
  name : String
  instrument : String
  bars : Array[String]
}

///|
pub fn Track::new(
  name~ : String,
  instrument~ : String,
  bars~ : Array[String],
) -> Track {
  { name, instrument, bars, }
}

///|
pub fn Track::name(self : Track) -> String {
  self.name
}

///|
pub fn Track::instrument(self : Track) -> String {
  self.instrument
}

///|
pub fn Track::bars(self : Track) -> Array[String] {
  self.bars
}

///|
#derive(Eq, Debug)
pub struct Project {
  title : String
  bpm : Double
  tracks : Array[Track]
}

///|
pub fn Project::new(
  title~ : String,
  bpm~ : Double,
  tracks~ : Array[Track],
) -> Project {
  { title, bpm, tracks, }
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
pub fn Project::tracks(self : Project) -> Array[Track] {
  self.tracks
}

///|
/// Number of bars (cycles) in the song: the longest track.
pub fn bar_count(project : Project) -> Int32 {
  let mut n = 0
  for track in project.tracks {
    if track.bars.length() > n {
      n = track.bars.length()
    }
  }
  n
}

///|
/// Split a bar string into raw token strings on whitespace.
pub fn split_tokens(text : String) -> Array[String] {
  let out : Array[String] = []
  let mut sb = StringBuilder()
  let mut len = 0
  for ch in text {
    let code = ch.to_int()
    if code == 32 || code == 9 {
      if len > 0 {
        out.push(sb.to_string())
        sb = StringBuilder()
        len = 0
      }
    } else {
      sb.write_char(ch)
      len = len + 1
    }
  }
  if len > 0 {
    out.push(sb.to_string())
  }
  out
}

///|
fn parse_small_uint(text : String, whole : String) -> Int32 raise PatternError {
  let mut value = 0
  let mut seen = false
  for ch in text {
    let d = ch.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      raise PatternError::BadWeight(whole)
    }
    value = value * 10 + d
    seen = true
  }
  if !seen || value <= 0 {
    raise PatternError::BadWeight(whole)
  }
  value
}

///|
/// Parse one token: note or rest with optional `@weight` and
/// `*repeat` suffixes (in that order).
pub fn parse_token(raw : String) -> Token raise PatternError {
  let chars = raw.to_array()
  // Split off suffixes.
  let mut head_end = chars.length()
  let mut weight = 1
  let mut repeat = 1
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '@' || chars[i] == '*' {
      head_end = i
      break
    }
    i = i + 1
  }
  let mut j = head_end
  while j < chars.length() {
    let kind = chars[j]
    if kind != '@' && kind != '*' {
      raise PatternError::BadToken(raw)
    }
    let mut k = j + 1
    let num_start = k
    while k < chars.length() &&
          chars[k].to_int() >= '0'.to_int() &&
          chars[k].to_int() <= '9'.to_int() {
      k = k + 1
    }
    let value = parse_small_uint(raw[num_start:k].to_owned(), raw)
    if kind == '@' {
      weight = value
    } else {
      repeat = value
    }
    j = k
  }
  let head = raw[:head_end].to_owned()
  if head == "~" {
    return Token::new(token=head, pitch=-1, weight~, repeat~)
  }
  let hc = head.to_array()
  if hc.length() < 2 || hc.length() > 3 {
    raise PatternError::BadToken(raw)
  }
  let base = match hc[0] {
    'c' => 0
    'd' => 2
    'e' => 4
    'f' => 5
    'g' => 7
    'a' => 9
    'b' => 11
    _ => raise PatternError::BadToken(raw)
  }
  let mut alter = 0
  let mut idx = 1
  if hc.length() == 3 {
    if hc[1] == '#' {
      alter = 1
    } else if hc[1] == 'b' {
      alter = -1
    } else {
      raise PatternError::BadToken(raw)
    }
    idx = 2
  }
  let octave = hc[idx].to_int() - '0'.to_int()
  if octave < 0 || octave > 9 {
    raise PatternError::BadToken(raw)
  }
  let midi = (octave + 1) * 12 + base + alter
  if midi < 0 || midi > 127 {
    raise PatternError::BadToken(raw)
  }
  Token::new(token=head, pitch=midi, weight~, repeat~)
}

///|
/// Parse a whole bar string into tokens.
pub fn parse_bar(text : String) -> Array[Token] raise PatternError {
  let raws = split_tokens(text)
  if raws.length() == 0 {
    raise PatternError::BadToken(text)
  }
  let out : Array[Token] = []
  for raw in raws {
    out.push(parse_token(raw))
  }
  out
}

///|
/// Total weight of a bar's tokens.
pub fn bar_weight(tokens : Array[Token]) -> Int32 {
  let mut total = 0
  for t in tokens {
    total = total + t.weight
  }
  total
}

///|
/// Decompose a note token ("bb4", "f#3") into (step, alter,
/// octave) with an uppercase step, for MusicXML.
pub fn token_spelling(token : String) -> (String, Int32, Int32) {
  let chars = token.to_array()
  let step = match chars[0] {
    'c' => "C"
    'd' => "D"
    'e' => "E"
    'f' => "F"
    'g' => "G"
    'a' => "A"
    _ => "B"
  }
  if chars.length() == 3 {
    let alter = if chars[1] == '#' { 1 } else { -1 }
    (step, alter, chars[2].to_int() - '0'.to_int())
  } else {
    (step, 0, chars[1].to_int() - '0'.to_int())
  }
}

///|
/// A note after expansion: absolute ticks.
#derive(Eq, Debug)
pub struct ExpandedNote {
  start : Int32
  duration : Int32
  pitch : Int32
  velocity : Int32
  track : Int32
  token : String
}

///|
pub fn ExpandedNote::new(
  start~ : Int32,
  duration~ : Int32,
  pitch~ : Int32,
  velocity~ : Int32,
  track~ : Int32,
  token~ : String,
) -> ExpandedNote {
  { start, duration, pitch, velocity, track, token, }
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
pub fn ExpandedNote::track(self : ExpandedNote) -> Int32 {
  self.track
}

///|
pub fn ExpandedNote::token(self : ExpandedNote) -> String {
  self.token
}

///|
/// Expand all tracks into absolute notes. One cycle is 1920
/// ticks (a 4/4 bar at PPQ 480); a token's span is
/// weight/total-weight of the cycle. Tick positions use integer
/// division, so weights should divide the cycle evenly (the
/// Sakura strings use an eighth-note grid, which does).
pub fn expand(project : Project) -> Array[ExpandedNote] raise PatternError {
  let out : Array[ExpandedNote] = []
  for ti, track in project.tracks {
    let velocity = if ti == 0 { 96 } else { 80 }
    for bar, text in track.bars {
      let tokens = parse_bar(text)
      let total = bar_weight(tokens)
      let base = bar * 1920
      let mut cum = 0
      for token in tokens {
        let span = token.weight * 1920 / total
        if token.pitch >= 0 {
          let each = span / token.repeat
          for r in 0..<token.repeat {
            out.push(
              ExpandedNote::new(
                start=base + cum + r * each,
                duration=each,
                pitch=token.pitch,
                velocity~,
                track=ti,
                token=token.token,
              ),
            )
          }
        }
        cum = cum + span
      }
    }
  }
  out
}

///|
/// Total length in ticks.
pub fn total_ticks(project : Project) -> Int32 {
  bar_count(project) * 1920
}
