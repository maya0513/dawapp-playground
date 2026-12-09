///|
/// Tests for the Phase 2 editing operations (tracker/edit.mbt).

///|
fn edit_song() -> @tracker.Song raise @tracker.TrackerError {
  @tracker.parse_song(
    "title: Edit\nbpm: 120\nsteps: 8\norder: 0 0\n\npattern 0\nM: C4 -- E4 -- G4 -- -- --\nB: C3 -- -- -- G2 -- -- --\n",
  )
}

///|
test "tracker edit transpose respells cells" {
  let s = edit_song()
  let up = @tracker.transpose_song(s, 2)
  let notes = @tracker.expand(up)
  @debug.assert_eq(notes[0].pitch(), 62) // C4 + 2 = D4
  // The melody row of the transposed song spells with sharps.
  let pat = up.patterns()[0]
  match pat.melody()[4] {
    @tracker.Cell::Note(token~, midi~) => {
      @debug.assert_eq(token, "A4") // G4 + 2
      @debug.assert_eq(midi, 69)
    }
    _ => fail("note expected")
  }
  // Original untouched.
  @debug.assert_eq(@tracker.expand(s)[0].pitch(), 60)
  // Out of range raises.
  let r : Result[@tracker.Song, @tracker.TrackerError] = Ok(
    @tracker.transpose_song(s, 100),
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
test "tracker edit vary_pattern is copy-on-write" {
  let s = edit_song()
  let v = @tracker.vary_pattern(s, 1)
  @debug.assert_eq(v.patterns().length(), 2)
  @debug.assert_eq(v.order(), [0, 1])
  // Transposing the whole song afterwards still works, and the
  // varied copy can be edited independently through a second vary.
  let v2 = @tracker.vary_pattern(v, 0)
  @debug.assert_eq(v2.patterns().length(), 3)
  @debug.assert_eq(v2.order(), [2, 1])
  // Errors.
  let r : Result[@tracker.Song, @tracker.TrackerError] = Ok(
    @tracker.vary_pattern(s, 5),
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
