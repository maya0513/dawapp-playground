///|
test "trajectory interpolation" {
  let trajectory : Array[@spatial.TrajectoryPoint] = [
    { at: @ir.Rational::from_int(0), position: { x: -1.0, y: 0.0, z: 1.0, }, },
    { at: @ir.Rational::from_int(4), position: { x: 1.0, y: 1.0, z: 1.0, }, },
  ]
  let mid = @spatial.position_at(trajectory, @ir.Rational::from_int(2))
  @debug.assert_eq(mid.x, 0.0)
  @debug.assert_eq(mid.y, 0.5)
  let after = @spatial.position_at(trajectory, @ir.Rational::from_int(9))
  @debug.assert_eq(after.x, 1.0)
  let empty = @spatial.position_at([], @ir.Rational::from_int(0))
  @debug.assert_eq(empty.z, 1.0)
}

///|
test "stereo gains" {
  let (l, r, delay) = @spatial.stereo_gains({ x: 0.0, y: 0.0, z: 1.0, })
  @debug.assert_eq(l > 0.7 && l < 0.72, true)
  @debug.assert_eq(r > 0.7 && r < 0.72, true)
  @debug.assert_eq(delay, 0.0)
  let (l2, r2, delay2) = @spatial.stereo_gains({ x: 3.0, y: 0.0, z: 0.0, })
  @debug.assert_eq(r2 > l2, true)
  @debug.assert_eq(delay2 > 0.6, true)
  @debug.assert_eq(
    @spatial.elevation_brightness({ x: 0.0, y: 0.0, z: 1.0, }),
    0.5,
  )
  @debug.assert_eq(
    @spatial.elevation_brightness({ x: 0.0, y: 10.0, z: 1.0, }),
    0.95,
  )
  @debug.assert_eq(
    @spatial.elevation_brightness({ x: 0.0, y: -10.0, z: 1.0, }),
    0.05,
  )
}

///|
test "trajectories from project" {
  let mut p = @ir.Project::empty("Spatial")
  p = {
    ..p,
    entities: [
      {
        id: "s1",
        plane: @ir.Plane::Spatial,
        kind: "object",
        label: "bird",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("x", "-1"), ("y", "0.5"), ("z", "2")],
      },
      {
        id: "s2",
        plane: @ir.Plane::Spatial,
        kind: "object",
        label: "bird",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(0),
        attrs: [("x", "1"), ("y", "0.5"), ("z", "2")],
      },
    ],
  }
  let trajectories = @spatial.trajectories_of(p)
  @debug.assert_eq(trajectories.length(), 1)
  @debug.assert_eq(trajectories[0].1.length(), 2)
  @debug.assert_eq(trajectories[0].1[0].position.x, -1.0)
}

///|
test "more spatial branches" {
  let trajectory : Array[@spatial.TrajectoryPoint] = [
    { at: @ir.Rational::from_int(2), position: { x: 1.0, y: 0.0, z: 0.0, }, },
    { at: @ir.Rational::from_int(2), position: { x: 2.0, y: 0.0, z: 0.0, }, },
  ]
  let pos = @spatial.position_at(trajectory, @ir.Rational::from_int(1))
  @debug.assert_eq(pos.x, 1.0)
  let mut p = @ir.Project::empty("Bad attrs")
  p = {
    ..p,
    entities: [
      {
        id: "s1",
        plane: @ir.Plane::Spatial,
        kind: "object",
        label: "x",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("x", "east")],
      },
    ],
  }
  @debug.assert_eq(@spatial.trajectories_of(p)[0].1[0].position.x, 0.0)
}
