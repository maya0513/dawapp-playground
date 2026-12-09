///|
/// Editing operations for the timeline experiment (Phase 2,
/// direction 2). Phase 1 only loaded and rendered projects; a
/// DAW lives by editing them, so these operations test whether
/// the data model helps or fights back.
///
/// Every operation is a pure function Project -> Project: the
/// input is never mutated, which makes operations composable and
/// trivially testable. The interesting model-specific findings:
///
/// - Transpose and quantize are easy: notes carry absolute ticks
///   and plain MIDI numbers, so both are local rewrites.
/// - Splitting a clip is where by-reference storage shows its
///   cost: the original clip id disappears, so every placement
///   that referenced it has to be rewritten to the left half, and
///   the right half is placed nowhere until the user places it.
/// - `vary_placement` is the copy-on-write escape hatch for the
///   classic reference problem ("change only this one instance"):
///   cheap to implement (one clip copy, one placement rewrite),
///   but the model has no memory that the copy was ever related
///   to the original.

///|
/// Deterministic pseudo-random generator (the same LCG constants
/// audio.mbt uses for its noise generators), so humanize is
/// reproducible: same seed, same result, on every target.
fn lcg_next(state : UInt32) -> UInt32 {
  state * 1664525U + 1013904223U
}

///|
/// A signed offset in -max..max from the generator state.
fn lcg_offset(state : UInt32, max : Int32) -> Int32 {
  let span = (2 * max + 1).reinterpret_as_uint()
  (state % span).reinterpret_as_int() - max
}

///|
/// Transpose every note of one clip by `semitones`. Tone clips
/// are transposed in frequency; sample clips cannot be
/// transposed and are returned unchanged (documented loss: a
/// real DAW would resample, this experiment does not).
/// Raises InvalidValue when a note would leave 0..127 or the
/// clip does not exist.
pub fn transpose_clip(
  project : Project,
  clip_id : String,
  semitones : Int32,
) -> Project raise TimelineError {
  find_clip(project, clip_id) |> ignore
  let clips : Array[Clip] = []
  for clip in project.clips {
    if clip.id == clip_id {
      match clip.data {
        Notes(notes) => {
          let out : Array[Note] = []
          for n in notes {
            let p = n.pitch + semitones
            if p < 0 || p > 127 {
              raise TimelineError::InvalidValue(
                name="note.pitch",
                value="\{p} out of 0..127",
              )
            }
            out.push({ ..n, pitch: p, })
          }
          clips.push({ ..clip, data: Notes(out), })
        }
        Tone(frequency~, duration~, waveform~) => {
          let mut factor = 1.0
          let steps = if semitones < 0 { -semitones } else { semitones }
          for _ in 0..<steps {
            factor = factor * 1.0594630943592953
          }
          let f = if semitones < 0 {
            frequency / factor
          } else {
            frequency * factor
          }
          clips.push({ ..clip, data: Tone(frequency=f, duration~, waveform~), })
        }
        Sample(..) => clips.push(clip)
      }
    } else {
      clips.push(clip)
    }
  }
  { ..project, clips, }
}

///|
/// Transpose every clip of the project (sample clips excluded,
/// see `transpose_clip`).
pub fn transpose_project(
  project : Project,
  semitones : Int32,
) -> Project raise TimelineError {
  let mut out = project
  for clip in project.clips {
    out = transpose_clip(out, clip.id, semitones)
  }
  out
}

///|
/// Snap one value to the nearest multiple of `grid` (half up).
fn snap(value : Int32, grid : Int32) -> Int32 {
  (value + grid / 2) / grid * grid
}

///|
/// Quantize note starts and durations (and placement starts) to
/// a tick grid. Durations are clamped to at least one grid unit,
/// so a note can never quantize away to nothing. Because starts
/// are absolute, quantizing one note never moves another: the
/// timeline model's structural advantage over sequential models.
pub fn quantize_project(
  project : Project,
  grid : Int32,
) -> Project raise TimelineError {
  if grid <= 0 {
    raise TimelineError::InvalidValue(name="grid", value="must be positive")
  }
  let clips : Array[Clip] = []
  for clip in project.clips {
    match clip.data {
      Notes(notes) => {
        let out : Array[Note] = []
        for n in notes {
          let d = snap(n.duration, grid)
          out.push({
            ..n,
            start: snap(n.start, grid),
            duration: if d < grid {
              grid
            } else {
              d
            },
          })
        }
        clips.push({ ..clip, data: Notes(out), })
      }
      _ => clips.push(clip)
    }
  }
  let tracks : Array[Track] = []
  for track in project.tracks {
    let placements : Array[Placement] = []
    for p in track.placements {
      placements.push({ ..p, start: snap(p.start, grid), })
    }
    tracks.push({ ..track, placements, })
  }
  { ..project, clips, tracks, }
}

///|
/// Humanize: shift every note start by a deterministic
/// pseudo-random offset in -max_offset..max_offset ticks and
/// jitter velocities by up to max_offset/2. Starts are clamped
/// at 0. The project tempo and durations do not change: this is
/// performance dirt on top of a clean grid, stored IN the notes
/// themselves (the timeline model has no performance layer, so
/// humanizing is destructive to the stored data - undoing it
/// later is impossible; compare the score experiment).
pub fn humanize_project(
  project : Project,
  max_offset : Int32,
  seed : Int32,
) -> Project raise TimelineError {
  if max_offset < 0 {
    raise TimelineError::InvalidValue(
      name="max_offset",
      value="must be non-negative",
    )
  }
  let mut state = seed.reinterpret_as_uint()
  let clips : Array[Clip] = []
  for clip in project.clips {
    match clip.data {
      Notes(notes) => {
        let out : Array[Note] = []
        for n in notes {
          state = lcg_next(state)
          let off = lcg_offset(state, max_offset)
          state = lcg_next(state)
          let vjit = lcg_offset(state, max_offset / 2)
          let start = if n.start + off < 0 { 0 } else { n.start + off }
          let mut vel = n.velocity + vjit
          if vel < 1 {
            vel = 1
          }
          if vel > 127 {
            vel = 127
          }
          out.push({ ..n, start, velocity: vel, })
        }
        clips.push({ ..clip, data: Notes(out), })
      }
      _ => clips.push(clip)
    }
  }
  { ..project, clips, }
}

///|
/// Split a note clip at tick `at` into two clips. A note that
/// crosses the split point becomes two notes (one in each half).
/// Placements that referenced the original clip are rewritten
/// to the left half; the right half starts unplaced. Raises for
/// non-note clips, unknown ids, duplicate new ids and split
/// points outside 0..clip_length.
pub fn split_clip(
  project : Project,
  clip_id : String,
  at : Int32,
  left_id : String,
  right_id : String,
) -> Project raise TimelineError {
  let source = find_clip(project, clip_id)
  let notes = match source.data {
    Notes(ns) => ns
    _ =>
      raise TimelineError::InvalidValue(
        name="clip.kind",
        value="split needs a notes clip",
      )
  }
  if left_id == right_id {
    raise TimelineError::InvalidValue(name="clip.id", value="ids must differ")
  }
  for clip in project.clips {
    if clip.id != clip_id && (clip.id == left_id || clip.id == right_id) {
      raise TimelineError::InvalidValue(
        name="clip.id",
        value="id already exists",
      )
    }
  }
  let len = clip_length(source)
  if at <= 0 || at >= len {
    raise TimelineError::InvalidValue(name="split.at", value="outside the clip")
  }
  let left : Array[Note] = []
  let right : Array[Note] = []
  for n in notes {
    let end = n.start + n.duration
    if end <= at {
      left.push(n)
    } else if n.start >= at {
      right.push({ ..n, start: n.start - at, })
    } else {
      left.push({ ..n, duration: at - n.start, })
      right.push({ ..n, start: 0, duration: end - at, })
    }
  }
  let clips : Array[Clip] = []
  for clip in project.clips {
    if clip.id == clip_id {
      clips.push(Clip::new(left_id, Notes(left)))
      clips.push(Clip::new(right_id, Notes(right)))
    } else {
      clips.push(clip)
    }
  }
  let tracks : Array[Track] = []
  for track in project.tracks {
    let placements : Array[Placement] = []
    for p in track.placements {
      if p.clip == clip_id {
        placements.push({ ..p, clip: left_id, })
      } else {
        placements.push(p)
      }
    }
    tracks.push({ ..track, placements, })
  }
  { ..project, clips, tracks, }
}

///|
/// Merge two note clips into a new clip: the second clip's
/// notes are shifted by the first clip's length. Unlike
/// `split_clip`, the originals stay in the library and no
/// placement is rewritten: merging is purely additive here,
/// which is honest about what a merge can know (it cannot guess
/// which placements wanted the merged form).
pub fn merge_clips(
  project : Project,
  first_id : String,
  second_id : String,
  new_id : String,
) -> Project raise TimelineError {
  let first = find_clip(project, first_id)
  let second = find_clip(project, second_id)
  for clip in project.clips {
    if clip.id == new_id {
      raise TimelineError::InvalidValue(
        name="clip.id",
        value="id already exists",
      )
    }
  }
  let (a, b) = match (first.data, second.data) {
    (Notes(x), Notes(y)) => (x, y)
    _ =>
      raise TimelineError::InvalidValue(
        name="clip.kind",
        value="merge needs notes clips",
      )
  }
  let shift = clip_length(first)
  let out : Array[Note] = []
  for n in a {
    out.push(n)
  }
  for n in b {
    out.push({ ..n, start: n.start + shift, })
  }
  let clips : Array[Clip] = []
  for clip in project.clips {
    clips.push(clip)
  }
  clips.push(Clip::new(new_id, Notes(out)))
  { ..project, clips, }
}

///|
/// Copy-on-write variation: duplicate the clip used by ONE
/// placement and point that placement at the copy. Every other
/// placement keeps sharing the original. This is the operation
/// the by-reference model was missing in Phase 1; it costs one
/// clip copy and one placement rewrite, but afterwards the two
/// clips are unrelated strangers (no provenance is kept).
pub fn vary_placement(
  project : Project,
  track_index : Int32,
  placement_index : Int32,
  new_id : String,
) -> Project raise TimelineError {
  if track_index < 0 || track_index >= project.tracks.length() {
    raise TimelineError::InvalidValue(name="track_index", value="out of range")
  }
  let track = project.tracks[track_index]
  if placement_index < 0 || placement_index >= track.placements.length() {
    raise TimelineError::InvalidValue(
      name="placement_index",
      value="out of range",
    )
  }
  for clip in project.clips {
    if clip.id == new_id {
      raise TimelineError::InvalidValue(
        name="clip.id",
        value="id already exists",
      )
    }
  }
  let placement = track.placements[placement_index]
  let source = find_clip(project, placement.clip)
  let clips : Array[Clip] = []
  for clip in project.clips {
    clips.push(clip)
  }
  clips.push(Clip::new(new_id, source.data))
  let tracks : Array[Track] = []
  for ti, t in project.tracks {
    if ti == track_index {
      let placements : Array[Placement] = []
      for pi, p in t.placements {
        if pi == placement_index {
          placements.push({ ..p, clip: new_id, })
        } else {
          placements.push(p)
        }
      }
      tracks.push({ ..t, placements, })
    } else {
      tracks.push(t)
    }
  }
  { ..project, clips, tracks, }
}
