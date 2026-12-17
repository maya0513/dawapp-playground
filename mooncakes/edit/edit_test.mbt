///|
fn generated(seed : Int32) -> @ir.Project {
  let notes : Array[@ir.Note] = []
  let mut state = (seed * 7919 + 13).reinterpret_as_uint()
  for i in 0..<24 {
    state = state * 1664525U + 1013904223U
    let midi = 48 + (state % 36U).reinterpret_as_int()
    state = state * 1664525U + 1013904223U
    let start = @ir.Rational::new(i * 2 + (state % 3U).reinterpret_as_int(), 2)
    notes.push(
      @ir.Note::new(
        id="n\{i}",
        track="Main",
        start~,
        duration=@ir.Rational::new(1, 2),
        spelled="C4",
        midi~,
      ),
    )
  }
  {
    ..@ir.Project::empty("Generated"),
    notes,
    choices: [{ id: "c1", options: ["a", "b"], chosen: "", }],
  }
}

///|
test "transpose is invertible" {
  for seed in 0..<20 {
    let p = generated(seed)
    let back = @edit.transpose(@edit.transpose(p, 7), -7)
    for i in 0..<p.notes.length() {
      @debug.assert_eq(back.notes[i].midi, p.notes[i].midi)
    }
  }
}

///|
test "quantize error is bounded" {
  for seed in 0..<20 {
    let p = generated(seed)
    let (_, max_move) = @edit.quantize(p, @ir.Rational::new(1, 2))
    @debug.assert_eq(max_move <= 0.25 + 0.0001, true)
  }
}

///|
test "humanize is deterministic and bounded" {
  let p = generated(3)
  let a = @edit.humanize(p, 42U, 0.05)
  let b = @edit.humanize(p, 42U, 0.05)
  for i in 0..<p.notes.length() {
    @debug.assert_eq(a.notes[i].start, b.notes[i].start)
    let shift_amount = a.notes[i].start.to_double() -
      p.notes[i].start.to_double()
    @debug.assert_eq(shift_amount <= 0.051 && shift_amount >= -0.051, true)
  }
}

///|
test "split preserves duration and links" {
  let p = generated(1)
  let before = @edit.total_duration(p)
  let split = @edit.split_note(
    p,
    "n0",
    p.notes[0].start.add(@ir.Rational::new(1, 4)),
  )
  @debug.assert_eq(split.notes.length(), p.notes.length() + 1)
  let after = @edit.total_duration(split)
  @debug.assert_eq(after > before - 0.001 && after < before + 0.001, true)
  @debug.assert_eq(split.links.length(), 2)
  let unchanged = @edit.split_note(p, "missing", @ir.Rational::from_int(1))
  @debug.assert_eq(unchanged.notes.length(), p.notes.length())
  let fixed = @edit.fix_choice(p, "c1", "b")
  @debug.assert_eq(fixed.choices[0].chosen, "b")
  @debug.assert_eq(fixed.lint().length(), 0)
}

///|
test "more edit branches" {
  let p = generated(2)
  let (q, _) = @edit.quantize(p, @ir.Rational::from_int(4))
  @debug.assert_eq(q.notes.length(), p.notes.length())
  let with_link = {
    ..p,
    links: [{ from_id: "n1", to_id: "n2", kind: "aligns", }],
    choices: [
      { id: "c1", options: ["a"], chosen: "", },
      { id: "c2", options: ["x"], chosen: "", },
    ],
  }
  let split = @edit.split_note(
    with_link,
    "n0",
    p.notes[0].start.add(@ir.Rational::new(1, 4)),
  )
  @debug.assert_eq(split.links.length(), 3)
  let fixed = @edit.fix_choice(with_link, "c1", "a")
  @debug.assert_eq(fixed.choices[1].chosen, "")
}
