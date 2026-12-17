///|
test "rational arithmetic is exact" {
  let a = @ir.Rational::new(2, 4)
  @debug.assert_eq(a, @ir.Rational::new(1, 2))
  @debug.assert_eq(a.add(@ir.Rational::new(1, 3)), @ir.Rational::new(5, 6))
  @debug.assert_eq(a.sub(@ir.Rational::new(1, 2)), @ir.Rational::from_int(0))
  @debug.assert_eq(a.cmp(@ir.Rational::new(2, 3)), -1)
  @debug.assert_eq(a.cmp(a), 0)
  @debug.assert_eq(@ir.Rational::new(3, 2).to_string(), "3/2")
  @debug.assert_eq(@ir.Rational::from_int(3).to_string(), "3")
  @debug.assert_eq(@ir.rational_of_string("3/2"), Some(@ir.Rational::new(3, 2)))
  @debug.assert_eq(@ir.rational_of_string("1.5"), Some(@ir.Rational::new(3, 2)))
  @debug.assert_eq(
    @ir.rational_of_string("-2"),
    Some(@ir.Rational::from_int(-2)),
  )
  @debug.assert_eq(@ir.rational_of_string("x"), None)
  @debug.assert_eq(@ir.rational_of_string("1/2/3"), None)
  @debug.assert_eq(@ir.parse_int(""), None)
  @debug.assert_eq(@ir.parse_int("-"), None)
  @debug.assert_eq(@ir.parse_int("12a"), None)
  @debug.assert_eq(@ir.parse_double("0.25"), Some(0.25))
  @debug.assert_eq(@ir.parse_double("zz"), None)
}

///|
test "planes and registries round trip by name" {
  @debug.assert_eq(@ir.all_planes().length(), 11)
  for plane in @ir.all_planes() {
    @debug.assert_eq(@ir.plane_of_name(plane.name()), Some(plane))
  }
  @debug.assert_eq(@ir.plane_of_name("nope"), None)
  let kinds = [
    @ir.RegistryKind::Agent,
    @ir.RegistryKind::Instrument,
    @ir.RegistryKind::Tuning,
    @ir.RegistryKind::Notation,
    @ir.RegistryKind::Device,
    @ir.RegistryKind::Site,
  ]
  for kind in kinds {
    @debug.assert_eq(@ir.registry_kind_of_name(kind.name()), Some(kind))
  }
  @debug.assert_eq(@ir.registry_kind_of_name("nope"), None)
}

///|
fn demo_project() -> @ir.Project {
  let mut p = @ir.Project::empty("Demo")
  p = {
    ..p,
    bpm: 112.0,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Melody",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="D5",
        midi=74,
      ),
      @ir.Note::new(
        id="n2",
        track="Melody",
        start=@ir.Rational::from_int(1),
        duration=@ir.Rational::from_int(2),
        spelled="Bb4",
        midi=70,
        cents=12.0,
        velocity=80,
        articulation="legato",
        lyric="sa",
      ),
    ],
    entities: [
      {
        id: "g1",
        plane: @ir.Plane::Presentation,
        kind: "graphic-shape",
        label: "rising line",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("shape", "arc")],
      },
    ],
    links: [{ from_id: "g1", to_id: "n1", kind: "aligns", }],
    choices: [{ id: "c1", options: ["a", "b"], chosen: "a", }],
    tempo_map: [{ at: @ir.Rational::from_int(4), bpm: 56.0, }],
  }
  p
}

///|
test "project basics" {
  let p = demo_project()
  @debug.assert_eq(p.end_beat(), @ir.Rational::from_int(4))
  @debug.assert_eq(p.lint().length(), 0)
  @debug.assert_eq(p.entities[0].attr("shape"), "arc")
  @debug.assert_eq(p.entities[0].attr("missing"), "")
  let planes = p.planes_used()
  @debug.assert_eq(planes.length(), 3)
  let f = p.notes[0].frequency()
  @debug.assert_eq(f > 580.0 && f < 600.0, true)
  // 4 beats at 112 bpm, then 4 beats at 56 bpm
  let s = p.beat_to_seconds(@ir.Rational::from_int(8))
  @debug.assert_eq(s > 6.4 && s < 6.5, true)
  @debug.assert_eq(p.beat_to_seconds(@ir.Rational::from_int(0)), 0.0)
}

///|
test "lint finds problems" {
  let mut p = demo_project()
  p = {
    ..p,
    bpm: 0.0,
    notes: [
      @ir.Note::new(
        id="n1",
        track="M",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(0),
        spelled="D5",
        midi=200,
        velocity=0,
      ),
      @ir.Note::new(
        id="n1",
        track="M",
        start=@ir.Rational::from_int(1),
        duration=@ir.Rational::from_int(1),
        spelled="E5",
        midi=76,
      ),
    ],
    links: [{ from_id: "ghost", to_id: "also-ghost", kind: "aligns", }],
    choices: [{ id: "c1", options: ["a"], chosen: "z", }],
  }
  let problems = p.lint()
  @debug.assert_eq(problems.length() >= 6, true)
}

///|
test "catalog has 82 items" {
  @debug.assert_eq(@ir.catalog().length(), 82)
  let (native, partial, opaque_count, missing) = @ir.coverage_counts()
  @debug.assert_eq(native + partial + opaque_count + missing, 82)
  @debug.assert_eq(missing, 0)
  @debug.assert_eq(@ir.catalog_report().length() > 10, true)
  let report : @ir.LossReport = {
    format: "SMF",
    preserved: ["notes"],
    transformed: ["spelling"],
    dropped: ["graphic notation"],
  }
  @debug.assert_eq(report.to_string().length() > 20, true)
  @debug.assert_eq(@ir.join(["a", "b"], ","), "a,b")
  @debug.assert_eq(@ir.join([], ","), "")
}

///|
test "coverage names" {
  @debug.assert_eq(@ir.Coverage::Native.name(), "native")
  @debug.assert_eq(@ir.Coverage::Partial.name(), "partial")
  @debug.assert_eq(@ir.Coverage::OpaqueOnly.name(), "opaque-only")
  @debug.assert_eq(@ir.Coverage::Missing.name(), "missing")
}
