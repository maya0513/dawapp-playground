///|
/// Editing operations for the score experiment (Phase 2,
/// direction 2). The contrast with the timeline experiment is
/// the point:
///
/// - Transpose has to go through MIDI numbers and come back,
///   because music.mbt's Pitch has no transpose of its own.
///   Spelling is re-derived with from_midi, so a transposed
///   "Bb" can come back as "A#": the score layer does NOT
///   survive transposition with its spelling intact unless the
///   key signature is consulted (prefer_flats follows fifths).
/// - Quantize rewrites DURATIONS, and because a voice is a
///   sequence, every later note in the voice moves with it.
///   There is no way to quantize one note in isolation.
/// - Humanize is the score model's home turf: it writes ONLY
///   the performance layer. The score itself is untouched and
///   the operation is fully reversible by clearing the layer.
/// - Split/merge of voices leaves the flattened performance
///   index of every note unchanged (voices stay in order), so
///   the performance layer survives both operations untouched.
/// - Copy-on-write variation does not exist here, on purpose:
///   nothing is shared, so there is nothing to copy on write.
///   The price is the opposite one: identical phrases are
///   stored (and must be edited) once per occurrence. See
///   `duplicate_voice`, which is all the model can offer.

///|
/// Deterministic pseudo-random generator (same LCG constants
/// as the timeline experiment and audio.mbt).
fn lcg_next(state : UInt32) -> UInt32 {
  state * 1664525U + 1013904223U
}

///|
fn lcg_offset(state : UInt32, max : Int32) -> Int32 {
  let span = (2 * max + 1).reinterpret_as_uint()
  (state % span).reinterpret_as_int() - max
}

///|
/// Transpose every pitched note by `semitones`, via MIDI
/// numbers. Spelling is re-derived preferring flats in flat
/// keys and sharps otherwise. Rests and the performance layer
/// are untouched (indices do not move).
pub fn transpose_project(
  project : Project,
  semitones : Int32,
) -> Project raise ScoreError {
  let voices : Array[Voice] = []
  for voice in project.voices {
    let notes : Array[ScoreNote] = []
    for note in voice.notes {
      match note.pitch {
        Some(p) => {
          let midi = p.midi_number() catch {
            _ => raise ScoreError::BadPitch(p.to_string())
          }
          let target = midi + semitones
          if target < 0 || target > 127 {
            raise ScoreError::InvalidValue(
              name="note.pitch",
              value="\{target} out of 0..127",
            )
          }
          let np = @pitch.Pitch::from_midi(
            target,
            prefer_flats=project.fifths < 0,
          ) catch {
            _ => raise ScoreError::BadPitch(target.to_string())
          }
          notes.push(ScoreNote::new(pitch=Some(np), duration=note.duration))
        }
        None => notes.push(note)
      }
    }
    voices.push(
      Voice::new(name=voice.name, instrument=voice.instrument, notes~),
    )
  }
  Project::new(
    title=project.title,
    bpm=project.bpm,
    fifths=project.fifths,
    voices~,
    performance=project.performance,
  )
}

///|
/// Quantize every duration to the nearest multiple of
/// `grid_ticks` (at least one grid unit). In a sequential voice
/// this shifts every following note: the operation is global
/// per voice whether you want it or not.
pub fn quantize_project(
  project : Project,
  grid_ticks : Int32,
) -> Project raise ScoreError {
  if grid_ticks <= 0 {
    raise ScoreError::InvalidValue(name="grid", value="must be positive")
  }
  let voices : Array[Voice] = []
  for voice in project.voices {
    let notes : Array[ScoreNote] = []
    for note in voice.notes {
      let ticks = note.duration.to_ticks() catch {
        _ => raise ScoreError::BadDuration(duration_text(note.duration))
      }
      let snapped = (ticks + grid_ticks / 2) / grid_ticks * grid_ticks
      let chosen = if snapped < grid_ticks { grid_ticks } else { snapped }
      let nd = @rhythm.Duration::from_ticks(chosen) catch {
        _ => raise ScoreError::BadDuration(chosen.to_string())
      }
      notes.push(ScoreNote::new(pitch=note.pitch, duration=nd))
    }
    voices.push(
      Voice::new(name=voice.name, instrument=voice.instrument, notes~),
    )
  }
  Project::new(
    title=project.title,
    bpm=project.bpm,
    fifths=project.fifths,
    voices~,
    performance=project.performance,
  )
}

///|
/// Humanize by REPLACING the performance layer with seeded
/// timing offsets for every pitched note (velocities are left
/// to the defaults by writing velocity 0 = "keep"). The score
/// layer is not touched: clearing the returned project's
/// performance layer restores the original exactly.
pub fn humanize_project(
  project : Project,
  max_offset : Int32,
  seed : Int32,
) -> Project raise ScoreError {
  if max_offset < 0 {
    raise ScoreError::InvalidValue(
      name="max_offset",
      value="must be non-negative",
    )
  }
  let mut state = seed.reinterpret_as_uint()
  let performance : Array[PerformanceEntry] = []
  let mut index = 0
  for voice in project.voices {
    for note in voice.notes {
      match note.pitch {
        Some(_) => {
          state = lcg_next(state)
          performance.push(
            PerformanceEntry::new(
              index~,
              tick_offset=lcg_offset(state, max_offset),
              velocity=0,
            ),
          )
        }
        None => ()
      }
      index = index + 1
    }
  }
  Project::new(
    title=project.title,
    bpm=project.bpm,
    fifths=project.fifths,
    voices=project.voices,
    performance~,
  )
}

///|
/// Split one voice into two at `note_index`. The two halves
/// become consecutive voices, so the flattened note order (and
/// therefore every performance index) is unchanged.
pub fn split_voice(
  project : Project,
  voice_index : Int32,
  note_index : Int32,
  new_name : String,
) -> Project raise ScoreError {
  if voice_index < 0 || voice_index >= project.voices.length() {
    raise ScoreError::InvalidValue(name="voice_index", value="out of range")
  }
  let voice = project.voices[voice_index]
  if note_index <= 0 || note_index >= voice.notes.length() {
    raise ScoreError::InvalidValue(name="note_index", value="outside voice")
  }
  let voices : Array[Voice] = []
  for vi, v in project.voices {
    if vi == voice_index {
      voices.push(
        Voice::new(
          name=v.name,
          instrument=v.instrument,
          notes=v.notes[:note_index].to_owned(),
        ),
      )
      voices.push(
        Voice::new(
          name=new_name,
          instrument=v.instrument,
          notes=v.notes[note_index:].to_owned(),
        ),
      )
    } else {
      voices.push(v)
    }
  }
  Project::new(
    title=project.title,
    bpm=project.bpm,
    fifths=project.fifths,
    voices~,
    performance=project.performance,
  )
}

///|
/// Merge voice `first_index` with the voice after it. Note
/// order is preserved, so performance indices are unchanged.
pub fn merge_voices(
  project : Project,
  first_index : Int32,
) -> Project raise ScoreError {
  if first_index < 0 || first_index + 1 >= project.voices.length() {
    raise ScoreError::InvalidValue(name="voice_index", value="out of range")
  }
  let voices : Array[Voice] = []
  for vi, v in project.voices {
    if vi == first_index {
      let notes : Array[ScoreNote] = []
      for n in v.notes {
        notes.push(n)
      }
      for n in project.voices[first_index + 1].notes {
        notes.push(n)
      }
      voices.push(Voice::new(name=v.name, instrument=v.instrument, notes~))
    } else if vi == first_index + 1 {
      ()
    } else {
      voices.push(v)
    }
  }
  Project::new(
    title=project.title,
    bpm=project.bpm,
    fifths=project.fifths,
    voices~,
    performance=project.performance,
  )
}

///|
/// Duplicate a voice under a new name. This is the closest the
/// score model gets to "variation": there is no sharing to
/// break, so duplication is explicit and the copy is a stranger
/// from birth (compare timeline's vary_placement, where the
/// copy at least starts life as a placement-level fork).
pub fn duplicate_voice(
  project : Project,
  voice_index : Int32,
  new_name : String,
) -> Project raise ScoreError {
  if voice_index < 0 || voice_index >= project.voices.length() {
    raise ScoreError::InvalidValue(name="voice_index", value="out of range")
  }
  let voices : Array[Voice] = []
  for vi, v in project.voices {
    voices.push(v)
    if vi == voice_index {
      voices.push(
        Voice::new(name=new_name, instrument=v.instrument, notes=v.notes),
      )
    }
  }
  Project::new(
    title=project.title,
    bpm=project.bpm,
    fifths=project.fifths,
    voices~,
    performance=project.performance,
  )
}
