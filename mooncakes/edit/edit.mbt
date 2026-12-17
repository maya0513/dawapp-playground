///|
/// Editing operations as pure Project -> Project functions,
/// plus the properties they must keep. The property tests in
/// this package run each operation over many generated
/// projects: transpose is invertible, quantize error is
/// bounded by half a grid step, humanize is deterministic
/// and bounded, splitting a note preserves total duration.

///|
fn map_notes(project : @ir.Project, f : (@ir.Note) -> @ir.Note) -> @ir.Project {
  let notes : Array[@ir.Note] = []
  for note in project.notes {
    notes.push(f(note))
  }
  { ..project, notes, }
}

///|
/// Transpose by semitones. Spelling shifts by letter steps
/// when the interval is a whole number of letter names is
/// not knowable from semitones alone, so spelling is
/// respelled with sharps and the loss is documented here:
/// a real editor asks for the interval quality.
pub fn transpose(project : @ir.Project, semitones : Int32) -> @ir.Project {
  map_notes(project, fn(note) {
    let midi = note.midi + semitones
    { ..note, midi, spelled: spelled_of(midi), }
  })
}

///|
fn spelled_of(midi : Int32) -> String {
  let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
  let pc = (midi % 12 + 12) % 12
  names[pc] + "\{midi / 12 - 1}"
}

///|
/// Quantize note starts to a grid (in beats). Returns the
/// project and the largest move, which is at most half a
/// grid step by construction.
pub fn quantize(
  project : @ir.Project,
  grid : @ir.Rational,
) -> (@ir.Project, Double) {
  let g = grid.to_double()
  let mut max_move = 0.0
  let out = map_notes(project, fn(note) {
    let start = note.start.to_double()
    let steps = (start / g + 0.5).to_int()
    let snapped = steps.to_double() * g
    let shift_amount = if snapped > start {
      snapped - start
    } else {
      start - snapped
    }
    if shift_amount > max_move {
      max_move = shift_amount
    }
    { ..note, start: @ir.Rational::new(steps * grid.num, grid.den), }
  })
  (out, max_move)
}

///|
fn lcg(state : UInt32) -> UInt32 {
  state * 1664525U + 1013904223U
}

///|
/// Deterministic humanize: start offsets within +/- max_beats,
/// same seed, same result, on every target.
pub fn humanize(
  project : @ir.Project,
  seed : UInt32,
  max_beats : Double,
) -> @ir.Project {
  let mut state = seed
  let notes : Array[@ir.Note] = []
  for note in project.notes {
    state = lcg(state)
    let unit = (state % 2000U).to_double() / 1000.0 - 1.0
    let offset = unit * max_beats
    let start = note.start.to_double() + offset
    let snapped = if start < 0.0 { 0.0 } else { start }
    notes.push({
      ..note,
      start: @ir.Rational::new((snapped * 480.0 + 0.5).to_int(), 480),
    })
  }
  { ..project, notes, }
}

///|
/// Split a note at a beat into two notes with new ids linked
/// back to the original by derivation links.
pub fn split_note(
  project : @ir.Project,
  note_id : String,
  at : @ir.Rational,
) -> @ir.Project {
  let notes : Array[@ir.Note] = []
  let links : Array[@ir.Link] = []
  for link in project.links {
    links.push(link)
  }
  for note in project.notes {
    if note.id == note_id &&
      at.cmp(note.start) > 0 &&
      at.cmp(note.start.add(note.duration)) < 0 {
      let left = { ..note, id: note.id + "a", duration: at.sub(note.start), }
      let right = {
        ..note,
        id: note.id + "b",
        start: at,
        duration: note.start.add(note.duration).sub(at),
      }
      notes.push(left)
      notes.push(right)
      links.push({ from_id: left.id, to_id: note.id, kind: "derived-from", })
      links.push({ from_id: right.id, to_id: note.id, kind: "derived-from", })
    } else {
      notes.push(note)
    }
  }
  { ..project, notes, links, }
}

///|
/// Fix a choice: the underspecification axis in action.
pub fn fix_choice(
  project : @ir.Project,
  choice_id : String,
  value : String,
) -> @ir.Project {
  let choices : Array[@ir.Choice] = []
  for choice in project.choices {
    if choice.id == choice_id {
      choices.push({ ..choice, chosen: value, })
    } else {
      choices.push(choice)
    }
  }
  { ..project, choices, }
}

///|
/// Total note duration in beats, for conservation checks.
pub fn total_duration(project : @ir.Project) -> Double {
  let mut sum = 0.0
  for note in project.notes {
    sum = sum + note.duration.to_double()
  }
  sum
}
