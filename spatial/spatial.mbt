///|
/// Spatial experiment: sound objects with positions and
/// trajectories, rendered to stereo with distance gain,
/// equal-power panning and a simple interaural delay.
/// The scene (where things are) is separate from the
/// rendering (how a given site reproduces it), which is
/// the ADM idea in miniature.

///|
#derive(Eq, Debug)
pub(all) struct Position {
  x : Double // right
  y : Double // up
  z : Double // front (negative is behind)
}

///|
#derive(Eq, Debug)
pub(all) struct TrajectoryPoint {
  at : @ir.Rational
  position : Position
}

///|
pub fn position_at(
  trajectory : Array[TrajectoryPoint],
  beat : @ir.Rational,
) -> Position {
  if trajectory.length() == 0 {
    return { x: 0.0, y: 0.0, z: 1.0, }
  }
  let t = beat.to_double()
  let mut prev = trajectory[0]
  for point in trajectory {
    if point.at.to_double() >= t {
      let span = point.at.to_double() - prev.at.to_double()
      if span <= 0.0 {
        return point.position
      }
      let f = (t - prev.at.to_double()) / span
      return {
        x: prev.position.x + f * (point.position.x - prev.position.x),
        y: prev.position.y + f * (point.position.y - prev.position.y),
        z: prev.position.z + f * (point.position.z - prev.position.z),
      }
    }
    prev = point
  }
  prev.position
}

///|
/// Stereo gains and delay for a position. Distance attenuates
/// by inverse square beyond one metre; azimuth pans; the
/// far ear is delayed by up to 0.7 ms.
pub fn stereo_gains(position : Position) -> (Double, Double, Double) {
  let distance2 = position.x * position.x +
    position.y * position.y +
    position.z * position.z
  let distance = distance2.sqrt()
  let gain = if distance <= 1.0 { 1.0 } else { 1.0 / distance }
  let azimuth = if distance < 0.001 { 0.0 } else { position.x / distance }
  let pan = azimuth
  let angle = (pan + 1.0) * 3.141592653589793 / 4.0
  let delay_ms = pan * 0.7
  (gain * @math.cos(angle), gain * @math.sin(angle), delay_ms)
}

///|
/// Elevation brightens or dulls: a crude spectral cue,
/// returned as a one-pole lowpass coefficient.
pub fn elevation_brightness(position : Position) -> Double {
  let v = 0.5 + position.y * 0.25
  if v < 0.05 {
    0.05
  } else if v > 0.95 {
    0.95
  } else {
    v
  }
}

///|
/// Extract spatial objects from a project: entities on the
/// spatial plane with x/y/z attributes, grouped by label
/// into trajectories.
pub fn trajectories_of(
  project : @ir.Project,
) -> Array[(String, Array[TrajectoryPoint])] {
  let labels : Array[String] = []
  for entity in project.entities {
    if entity.plane == @ir.Plane::Spatial {
      let mut seen = false
      for label in labels {
        if label == entity.label {
          seen = true
        }
      }
      if !seen {
        labels.push(entity.label)
      }
    }
  }
  let out : Array[(String, Array[TrajectoryPoint])] = []
  for label in labels {
    let points : Array[TrajectoryPoint] = []
    for entity in project.entities {
      if entity.plane == @ir.Plane::Spatial && entity.label == label {
        points.push({
          at: entity.start,
          position: {
            x: double_attr(entity, "x"),
            y: double_attr(entity, "y"),
            z: double_attr(entity, "z"),
          },
        })
      }
    }
    out.push((label, points))
  }
  out
}

///|
fn double_attr(entity : @ir.Entity, key : String) -> Double {
  match @ir.parse_double(entity.attr(key)) {
    Some(v) => v
    None => 0.0
  }
}
