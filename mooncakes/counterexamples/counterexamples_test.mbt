///|
test "all counterexamples lint clean" {
  let cases = @counterexamples.all()
  @debug.assert_eq(cases.length(), 19)
  for (_, project) in cases {
    @debug.assert_eq(project.lint().length(), 0)
    @debug.assert_eq(project.planes_used().length() >= 1, true)
  }
  @debug.assert_eq(@counterexamples.report().length() > 200, true)
  // the gamelan case really has its sixteen-beat cycle
  @debug.assert_eq(@counterexamples.gamelan().notes.length(), 16)
  // microtonal spelling and cents are independent
  let micro = @counterexamples.microtonal()
  @debug.assert_eq(micro.notes[0].cents, 50.0)
  @debug.assert_eq(micro.notes[0].spelled, "E4")
}
