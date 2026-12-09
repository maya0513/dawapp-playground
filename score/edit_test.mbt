///|
/// Tests for the Phase 2 editing operations (score/edit.mbt).
/// Projects are built through the JSON parser, which is also how
/// real files enter the model.

///|
fn edit_score() -> @score.Project raise @score.ScoreError {
  @score.parse_project(
    "{\"format\":\"dawapp-playground/score\",\"title\":\"EditScore\",\"bpm\":120,\"fifths\":-1,\"voices\":[" +
    "{\"name\":\"Melody\",\"instrument\":\"triangle\",\"notes\":[" +
    "{\"pitch\":\"Bb4\",\"duration\":\"1/4\"},{\"pitch\":\"C5\",\"duration\":\"1/4\"}," +
    "{\"rest\":true,\"duration\":\"1/4\"},{\"pitch\":\"D5\",\"duration\":\"1/2\"}]}," +
    "{\"name\":\"Bass\",\"instrument\":\"sine\",\"notes\":[" +
    "{\"pitch\":\"Bb2\",\"duration\":\"1/2\"},{\"pitch\":\"F3\",\"duration\":\"1/2\"}]}]," +
    "\"performance\":[]}",
  )
}

///|
test "score edit transpose respells via midi" {
  let p = edit_score()
  let up = @score.transpose_project(p, 2)
  let notes = @score.expand(up, apply_performance=true)
  // Bb4 + 2 = C5 (72), C5 + 2 = D5 (74).
  @debug.assert_eq(notes[0].pitch(), 72)
  @debug.assert_eq(notes[1].pitch(), 74)
  // Spelling: in a flat key (fifths -1), Eb stays Eb, not D#.
  let flat = @score.parse_project(
    "{\"format\":\"dawapp-playground/score\",\"title\":\"F\",\"bpm\":120,\"fifths\":-1,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"Eb4\",\"duration\":\"1/4\"}]}],\"performance\":[]}",
  )
  let same = @score.transpose_project(flat, 0)
  @debug.assert_eq(@score.project_to_json(same).contains("Eb4"), true)
  // Out of range raises.
  let r : Result[@score.Project, @score.ScoreError] = Ok(
    @score.transpose_project(p, 100),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
}

///|
test "score edit quantize moves later notes" {
  let p = @score.parse_project(
    "{\"format\":\"dawapp-playground/score\",\"title\":\"Q\",\"bpm\":120,\"fifths\":0,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"C4\",\"duration\":\"1/8\"},{\"pitch\":\"D4\",\"duration\":\"1/8\"},{\"pitch\":\"E4\",\"duration\":\"1/4\"}]}],\"performance\":[]}",
  )
  // Eighth = 240 ticks; quantize to a quarter grid (480):
  // durations 240 -> 480 (half up), so the third note's start
  // moves from 480 to 960. In a sequential model there is no
  // way to quantize one note without moving its successors.
  let q = @score.quantize_project(p, 480)
  let notes = @score.expand(q, apply_performance=false)
  @debug.assert_eq(notes[2].start(), 960)
  let r : Result[@score.Project, @score.ScoreError] = Ok(
    @score.quantize_project(p, 0),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
}

///|
test "score edit humanize only touches performance layer" {
  let p = edit_score()
  let h = @score.humanize_project(p, 15, 42)
  @debug.assert_eq(h.voices(), p.voices())
  @debug.assert_eq(h.performance().length() > 0, true)
  let clean = @score.expand(h, apply_performance=false)
  let dirty = @score.expand(h, apply_performance=true)
  @debug.assert_eq(clean.length(), dirty.length())
  let mut moved = 0
  for i in 0..<clean.length() {
    if clean[i].start() != dirty[i].start() {
      moved = moved + 1
    }
  }
  @debug.assert_eq(moved > 0, true)
  // Deterministic.
  @debug.assert_eq(@score.humanize_project(p, 15, 42), h)
  let r : Result[@score.Project, @score.ScoreError] = Ok(
    @score.humanize_project(p, -1, 1),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
}

///|
test "score edit split and merge voices keep indices" {
  let p = edit_score()
  let perf = [
    @score.PerformanceEntry::new(index=5, tick_offset=10, velocity=100),
  ]
  let with_perf = @score.Project::new(
    title=p.title(),
    bpm=p.bpm(),
    fifths=p.fifths(),
    voices=p.voices(),
    performance=perf,
  )
  let s = @score.split_voice(with_perf, 0, 2, "Melody-2")
  @debug.assert_eq(s.voices().length(), 3)
  @debug.assert_eq(s.performance(), perf)
  // Index 5 is still the bass voice's second note after the
  // split: flattened order is preserved, so the performance
  // entry still lands on the same note (velocity 100).
  let notes = @score.expand(s, apply_performance=true)
  @debug.assert_eq(notes[notes.length() - 1].velocity(), 100)
  let m = @score.merge_voices(s, 0)
  @debug.assert_eq(m.voices().length(), 2)
  @debug.assert_eq(m.voices()[0].notes().length(), 4)
  @debug.assert_eq(m.performance(), perf)
  // Errors.
  let r1 : Result[@score.Project, @score.ScoreError] = Ok(
    @score.split_voice(p, 9, 1, "x"),
  ) catch {
    e => Err(e)
  }
  let r2 : Result[@score.Project, @score.ScoreError] = Ok(
    @score.split_voice(p, 0, 0, "x"),
  ) catch {
    e => Err(e)
  }
  let r3 : Result[@score.Project, @score.ScoreError] = Ok(
    @score.merge_voices(p, 1),
  ) catch {
    e => Err(e)
  }
  let r4 : Result[@score.Project, @score.ScoreError] = Ok(
    @score.duplicate_voice(p, 7, "x"),
  ) catch {
    e => Err(e)
  }
  for r in [r1, r2, r3, r4] {
    @debug.assert_eq(
      match r {
        Err(_) => true
        Ok(_) => false
      },
      true,
    )
  }
}

///|
test "score edit duplicate_voice" {
  let p = edit_score()
  let d = @score.duplicate_voice(p, 1, "Bass copy")
  @debug.assert_eq(d.voices().length(), 3)
  @debug.assert_eq(d.voices()[2].name(), "Bass copy")
  @debug.assert_eq(d.voices()[2].notes(), p.voices()[1].notes())
}
