///|
/// LLM operability experiment: a mechanical scorer for
/// markup written by a language model given only the markup
/// documentation and an example. The tasks are composing a
/// short piece and editing an existing one; the scorer
/// checks parseability, diagnostics, length and whether an
/// edit landed where it was asked to.

///|
#derive(Eq, Debug)
pub(all) struct Score {
  parsed : Bool
  diagnostics : Int32
  notes : Int32
  total_beats : Double
  planes : Int32
  ok : Bool
}

///|
pub fn score_composition(text : String, expected_beats : Double) -> Score {
  let result = @markup.parse(text)
  let total = result.project.end_beat().to_double()
  let ok = result.diagnostics.length() == 0 &&
    result.project.notes.length() > 0 &&
    total > expected_beats - 0.01 &&
    total < expected_beats + 0.01
  {
    parsed: true,
    diagnostics: result.diagnostics.length(),
    notes: result.project.notes.length(),
    total_beats: total,
    planes: result.project.planes_used().length(),
    ok,
  }
}

///|
/// The editing task: raise the last note of the piece by a
/// whole tone. "Last" means latest start, which the scorer
/// checks directly instead of trusting the editor.
pub fn score_last_note_edit(before : String, after : String) -> Score {
  let before_result = @markup.parse(before)
  let after_result = @markup.parse(after)
  let before_last = last_note(before_result.project)
  let after_last = last_note(after_result.project)
  let ok = match (before_last, after_last) {
    (Some(b), Some(a)) =>
      after_result.diagnostics.length() == 0 &&
      a.midi == b.midi + 2 &&
      after_result.project.notes.length() ==
      before_result.project.notes.length()
    _ => false
  }
  {
    parsed: true,
    diagnostics: after_result.diagnostics.length(),
    notes: after_result.project.notes.length(),
    total_beats: after_result.project.end_beat().to_double(),
    planes: after_result.project.planes_used().length(),
    ok,
  }
}

///|
fn last_note(project : @ir.Project) -> @ir.Note? {
  let mut best : @ir.Note? = None
  for note in project.notes {
    match best {
      None => best = Some(note)
      Some(current) =>
        if note.start.cmp(current.start) > 0 {
          best = Some(note)
        }
    }
  }
  best
}

///|
pub fn score_to_string(score : Score) -> String {
  "ok=\{score.ok} notes=\{score.notes} beats=\{score.total_beats} diagnostics=\{score.diagnostics} planes=\{score.planes}\n"
}
