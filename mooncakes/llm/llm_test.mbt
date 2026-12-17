///|
const PIECE : String = "title Test\nbpm 120\ntrack Melody instrument=piano\n" +
  "note C4 at=0 dur=1\nnote E4 at=1 dur=1\nnote G4 at=2 dur=2\n" +
  "note A4 at=4 dur=1\nnote G4 at=5 dur=1\nnote E4 at=6 dur=2\n" +
  "note D4 at=8 dur=1\nnote E4 at=9 dur=1\nnote C4 at=10 dur=2\n" +
  "note D4 at=12 dur=1\nnote E4 at=13 dur=1\nnote C4 at=14 dur=2\n"

///|
test "composition scoring" {
  let score = @llm.score_composition(PIECE, 16.0)
  @debug.assert_eq(score.ok, true)
  @debug.assert_eq(score.notes, 12)
  let bad = @llm.score_composition("note H9 at=0 dur=1\n", 16.0)
  @debug.assert_eq(bad.ok, false)
  @debug.assert_eq(@llm.score_to_string(score).length() > 10, true)
}

///|
test "edit scoring" {
  let edited = "title Test\nbpm 120\ntrack Melody instrument=piano\n" +
    "note C4 at=0 dur=1\nnote E4 at=1 dur=1\nnote G4 at=2 dur=2\n" +
    "note A4 at=4 dur=1\nnote G4 at=5 dur=1\nnote E4 at=6 dur=2\n" +
    "note D4 at=8 dur=1\nnote E4 at=9 dur=1\nnote C4 at=10 dur=2\n" +
    "note D4 at=12 dur=1\nnote E4 at=13 dur=1\nnote D4 at=14 dur=2\n"
  @debug.assert_eq(@llm.score_last_note_edit(PIECE, edited).ok, true)
  @debug.assert_eq(@llm.score_last_note_edit(PIECE, PIECE).ok, false)
  @debug.assert_eq(@llm.score_last_note_edit("", "").ok, false)
}
