///|
/// Editing operations for the tracker experiment (Phase 2,
/// direction 2). The tracker model turned out to be the most
/// opinionated of the three:
///
/// - Transpose works, but every transposed cell needs a NEW
///   token string: the cell stores spelling and number together,
///   so the operation has to re-spell (sharps here) and can
///   silently change the written form of a note ("Bb4" transposed
///   by 0 semitones would stay "Bb4", by 2 it becomes "C5" -
///   fine - but a flat-side spelling is never produced).
/// - Quantize is meaningless: the grid IS the model. There is
///   nothing off-grid to snap.
/// - Humanize is IMPOSSIBLE without changing the model: cells
///   have no velocity and no sub-step timing. There is nowhere
///   to write the dirt. This file therefore contains no
///   humanize function, and that absence is the finding.
/// - Copy-on-write variation (`vary_pattern`) is natural
///   because the order list references patterns by index:
///   duplicate the pattern, point one order entry at the copy.

///|
/// Sharp-side spelling of a MIDI number as a tracker token.
fn token_for(midi : Int32) -> String {
  let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
  let pc = (midi % 12 + 12) % 12
  let octave = if midi >= 0 { midi / 12 - 1 } else { (midi - 11) / 12 - 1 }
  names[pc] + octave.to_string()
}

///|
fn transpose_row(
  row : Array[Cell],
  semitones : Int32,
) -> Array[Cell] raise TrackerError {
  let out : Array[Cell] = []
  for cell in row {
    match cell {
      Cell::Empty => out.push(Cell::Empty)
      Cell::Note(midi~, ..) => {
        let p = midi + semitones
        if p < 0 || p > 127 {
          raise TrackerError::BadNote("transposed out of range")
        }
        out.push(Cell::Note(token=token_for(p), midi=p))
      }
    }
  }
  out
}

///|
/// Transpose every note cell in the song. Empty cells and the
/// order list are untouched. Raises BadNote when a transposed
/// pitch would leave 0..127.
pub fn transpose_song(
  song : Song,
  semitones : Int32,
) -> Song raise TrackerError {
  let patterns : Array[Pattern] = []
  for pat in song.patterns {
    patterns.push(
      Pattern::new(
        melody=transpose_row(pat.melody, semitones),
        bass=transpose_row(pat.bass, semitones),
      ),
    )
  }
  Song::new(
    title=song.title,
    bpm=song.bpm,
    steps=song.steps,
    patterns~,
    order=song.order,
  )
}

///|
/// Copy-on-write variation at the order-list level: duplicate
/// the pattern used at order position `order_index` and point
/// that one entry at the copy. Other order entries keep sharing
/// the original pattern. Returns the new song; the copy is the
/// last pattern in the list.
pub fn vary_pattern(
  song : Song,
  order_index : Int32,
) -> Song raise TrackerError {
  if order_index < 0 || order_index >= song.order.length() {
    raise TrackerError::BadHeader("order index out of range")
  }
  let source_index = song.order[order_index]
  if source_index < 0 || source_index >= song.patterns.length() {
    raise TrackerError::UnknownPattern(source_index)
  }
  let patterns : Array[Pattern] = []
  for pat in song.patterns {
    patterns.push(pat)
  }
  patterns.push(song.patterns[source_index])
  let new_index = patterns.length() - 1
  let order : Array[Int32] = []
  for i, entry in song.order {
    if i == order_index {
      order.push(new_index)
    } else {
      order.push(entry)
    }
  }
  Song::new(title=song.title, bpm=song.bpm, steps=song.steps, patterns~, order~)
}
