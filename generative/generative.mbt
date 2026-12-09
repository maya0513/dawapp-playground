///|
/// The generative experiment: the song is a compact recipe.
///
/// Storage holds:
/// - melody PHRASES (spelled notes, lengths in eighth-note
///   steps), each defined once;
/// - an ARRANGEMENT: phrase ids in order (the song form);
/// - a HARMONY list: one chord root + quality per bar.
///
/// Storage does NOT hold: the bass line, the pad chords, or the
/// closing arpeggio. Those are GENERATED at expansion time from
/// the harmony using music.mbt chords and scales, by rules that
/// live in this file (`generate_harmony`). Change a rule and
/// every render changes: that is the point of the experiment,
/// and also its danger (the file alone does not fully determine
/// the music; the generator version matters).

///|
pub(all) suberror GenError {
  InvalidJson(String)
  MissingField(String)
  WrongType(String)
  InvalidValue(name~ : String, value~ : String)
  UnknownPhrase(String)
  BadPitch(String)
  BadChord(String)
  PhraseLength(String)
  AudioFailed(String)
  MidiFailed(String)
}

///|
/// One melody note in a phrase: a spelled pitch name and a
/// length in eighth-note steps.
#derive(Eq, Debug)
pub struct PhraseNote {
  note : String
  len : Int32
}

///|
pub fn PhraseNote::new(note~ : String, len~ : Int32) -> PhraseNote {
  { note, len, }
}

///|
pub fn PhraseNote::note(self : PhraseNote) -> String {
  self.note
}

///|
pub fn PhraseNote::len(self : PhraseNote) -> Int32 {
  self.len
}

///|
/// One bar of harmony: a chord root name ("D") and quality
/// ("Minor" / "Major").
#derive(Eq, Debug)
pub struct HarmonyBar {
  root : String
  quality : String
}

///|
pub fn HarmonyBar::new(root~ : String, quality~ : String) -> HarmonyBar {
  { root, quality, }
}

///|
pub fn HarmonyBar::root(self : HarmonyBar) -> String {
  self.root
}

///|
pub fn HarmonyBar::quality(self : HarmonyBar) -> String {
  self.quality
}

///|
#derive(Eq, Debug)
pub struct PhraseDef {
  id : String
  bars : Array[Array[PhraseNote]]
}

///|
pub fn PhraseDef::new(
  id~ : String,
  bars~ : Array[Array[PhraseNote]],
) -> PhraseDef {
  { id, bars, }
}

///|
pub fn PhraseDef::id(self : PhraseDef) -> String {
  self.id
}

///|
pub fn PhraseDef::bars(self : PhraseDef) -> Array[Array[PhraseNote]] {
  self.bars
}

///|
pub struct Project {
  title : String
  bpm : Double
  phrases : Array[PhraseDef]
  arrangement : Array[String]
  harmony : Array[HarmonyBar]
}

///|
pub fn Project::new(
  title~ : String,
  bpm~ : Double,
  phrases~ : Array[PhraseDef],
  arrangement~ : Array[String],
  harmony~ : Array[HarmonyBar],
) -> Project {
  { title, bpm, phrases, arrangement, harmony, }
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
pub fn Project::phrases(self : Project) -> Array[PhraseDef] {
  self.phrases
}

///|
pub fn Project::arrangement(self : Project) -> Array[String] {
  self.arrangement
}

///|
pub fn Project::harmony(self : Project) -> Array[HarmonyBar] {
  self.harmony
}

///|
/// Total bars: the arrangement's phrases expanded.
pub fn find_phrase(project : Project, id : String) -> PhraseDef raise GenError {
  for phrase in project.phrases {
    if phrase.id == id {
      return phrase
    }
  }
  raise GenError::UnknownPhrase(id)
}

///|
/// Total bars: the arrangement phrases expanded.
pub fn total_bars(project : Project) -> Int32 raise GenError {
  let mut bars = 0
  for id in project.arrangement {
    let phrase = find_phrase(project, id)
    bars = bars + phrase.bars.length()
  }
  bars
}

///|
/// A note after expansion: absolute ticks. `generated` marks
/// notes the generator invented (harmony), as opposed to notes
/// written in a phrase.
#derive(Eq, Debug)
pub struct ExpandedNote {
  start : Int32
  duration : Int32
  pitch : Int32
  velocity : Int32
  channel : Int32
  token : String
  generated : Bool
}

///|
pub fn ExpandedNote::new(
  start~ : Int32,
  duration~ : Int32,
  pitch~ : Int32,
  velocity~ : Int32,
  channel~ : Int32,
  token~ : String,
  generated~ : Bool,
) -> ExpandedNote {
  { start, duration, pitch, velocity, channel, token, generated, }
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
pub fn ExpandedNote::generated(self : ExpandedNote) -> Bool {
  self.generated
}

///|
/// Parse a spelled pitch name via music.mbt.
pub fn parse_pitch(text : String) -> @pitch.Pitch raise GenError {
  @pitch.Pitch::parse(text) catch {
    _ => raise GenError::BadPitch(text)
  }
}

///|
/// Chord quality by name.
pub fn parse_quality(text : String) -> @chord.ChordQuality raise GenError {
  match text {
    "Major" => @chord.ChordQuality::Major
    "Minor" => @chord.ChordQuality::Minor
    "Dominant7" => @chord.ChordQuality::Dominant7
    "Minor7" => @chord.ChordQuality::Minor7
    "Major7" => @chord.ChordQuality::Major7
    _ => raise GenError::BadChord(text)
  }
}

///|
/// The generation rules. For each bar, from its harmony entry:
/// - bass (channel 1): the chord root, one octave below the
///   chord's root, held for the whole bar;
/// - pad (channel 2): the chord tones (music.mbt `Chord`) as
///   two half-bar stabs;
/// - sparkle (channel 2, LAST bar only): the natural-minor
///   scale on the bar's root (music.mbt `scale`), ascending in
///   eighth notes under the melody.
/// Everything here is a choice, and every choice is audible:
/// that is what "generative" costs and buys.
pub fn generate_harmony(
  project : Project,
  bar_index : Int32,
  bar_start_tick : Int32,
  out : Array[ExpandedNote],
) -> Unit raise GenError {
  let bar = project.harmony[bar_index]
  let quality = parse_quality(bar.quality)
  let root4 = parse_pitch(bar.root + "4")
  let chord = @chord.Chord::new(root4, quality)
  let tones = chord.notes() catch {
    _ => raise GenError::BadChord(bar.root + " " + bar.quality)
  }
  // Bass: root one octave down, whole bar.
  let root_midi = root4.midi_number() catch {
    _ => raise GenError::BadPitch(bar.root)
  }
  out.push(
    ExpandedNote::new(
      start=bar_start_tick,
      duration=1920,
      pitch=root_midi - 24,
      velocity=82,
      channel=1,
      token=bar.root + "2",
      generated=true,
    ),
  )
  // Pad stabs at beats 0 and 2.
  for stab in 0..<2 {
    for tone in tones {
      let midi = tone.midi_number() catch {
        _ => raise GenError::BadPitch(tone.to_string())
      }
      out.push(
        ExpandedNote::new(
          start=bar_start_tick + stab * 960,
          duration=960,
          pitch=midi,
          velocity=54,
          channel=2,
          token=tone.to_string(),
          generated=true,
        ),
      )
    }
  }
  // Sparkle on the last bar only.
  if bar_index == project.harmony.length() - 1 {
    let scale_notes = @scale.generate(root4, @scale.ScaleKind::NaturalMinor) catch {
      _ => raise GenError::BadChord(bar.root + " scale")
    }
    for i, tone in scale_notes {
      if i < 8 {
        let midi = tone.midi_number() catch {
          _ => raise GenError::BadPitch(tone.to_string())
        }
        out.push(
          ExpandedNote::new(
            start=bar_start_tick + i * 240,
            duration=240,
            pitch=midi,
            velocity=42,
            channel=2,
            token=tone.to_string(),
            generated=true,
          ),
        )
      }
    }
  }
}

///|
/// Expand the whole project: phrases laid out by the
/// arrangement (melody, channel 0, not generated), plus the
/// generated harmony per bar.
pub fn expand(project : Project) -> Array[ExpandedNote] raise GenError {
  let bars = total_bars(project)
  if bars != project.harmony.length() {
    raise GenError::InvalidValue(
      name="harmony",
      value="bar count does not match arrangement",
    )
  }
  let out : Array[ExpandedNote] = []
  let mut bar_index = 0
  for id in project.arrangement {
    let phrase = find_phrase(project, id)
    for bar_notes in phrase.bars {
      let bar_start = bar_index * 1920
      let mut step = 0
      for pn in bar_notes {
        let pitch = parse_pitch(pn.note)
        let midi = pitch.midi_number() catch {
          _ => raise GenError::BadPitch(pn.note)
        }
        out.push(
          ExpandedNote::new(
            start=bar_start + step * 240,
            duration=pn.len * 240,
            pitch=midi,
            velocity=96,
            channel=0,
            token=pn.note,
            generated=false,
          ),
        )
        step = step + pn.len
      }
      generate_harmony(project, bar_index, bar_start, out)
      bar_index = bar_index + 1
    }
  }
  out
}

///|
/// Total length in ticks.
pub fn total_ticks(project : Project) -> Int32 raise GenError {
  total_bars(project) * 1920
}
