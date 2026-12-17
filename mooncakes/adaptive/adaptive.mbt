///|
/// Process/runtime experiment: adaptive music as a state
/// machine over musical segments, and live-coding patterns
/// as functions of cycle time.
///
/// A segment is a named piece of project. States select
/// segments, transitions are quantized to a beat grid (the
/// way game audio middleware schedules them), and parameters
/// (intensity, danger) are continuous inputs. The machine
/// is data, so it can live in the process plane of a project
/// and be inspected, not just run.

///|
#derive(Eq, Debug)
pub(all) struct Segment {
  name : String
  beats : @ir.Rational
  notes : Array[@ir.Note]
}

///|
#derive(Eq, Debug)
pub(all) struct Transition {
  from_state : String
  to_state : String
  quantize_beats : @ir.Rational
}

///|
#derive(Eq, Debug)
pub(all) struct Machine {
  states : Array[String]
  segments : Array[Segment]
  transitions : Array[Transition]
  current : String
}

///|
pub fn Machine::segment(self : Machine, state : String) -> Segment? {
  for segment in self.segments {
    if segment.name == state {
      return Some(segment)
    }
  }
  None
}

///|
/// The next beat at which a transition out of the current
/// state may happen, given the current beat. Transitions
/// wait for the next quantize boundary.
pub fn Machine::transition_beat(
  self : Machine,
  to_state : String,
  now : @ir.Rational,
) -> @ir.Rational? {
  for transition in self.transitions {
    if transition.from_state == self.current && transition.to_state == to_state {
      let q = transition.quantize_beats.to_double()
      let steps = (now.to_double() / q).to_int() + 1
      return Some(
        @ir.Rational::new(
          steps * transition.quantize_beats.num,
          transition.quantize_beats.den,
        ),
      )
    }
  }
  None
}

///|
/// Choose a state from a continuous intensity parameter:
/// thresholds are sorted, the highest passed threshold wins.
pub fn state_for_intensity(
  thresholds : Array[(Double, String)],
  intensity : Double,
) -> String {
  let mut chosen = ""
  let mut best = -1.0
  for (threshold, state) in thresholds {
    if intensity >= threshold && threshold > best {
      best = threshold
      chosen = state
    }
  }
  chosen
}

///|
/// Euclidean rhythm: distribute `hits` as evenly as possible
/// over `steps`. The pattern-function view of rhythm.
pub fn euclidean(hits : Int32, steps : Int32) -> Array[Bool] {
  let out : Array[Bool] = Array::make(steps, false)
  if steps <= 0 || hits <= 0 {
    return out
  }
  for i in 0..<steps {
    out[i] = i * hits % steps < hits
  }
  out
}

///|
/// A pattern is a function from cycle number to notes.
/// `every` transforms the pattern on every n-th cycle, the
/// way live-coding systems compose patterns.
pub fn pattern_notes(
  base : Array[@ir.Note],
  cycle : Int32,
  cycle_beats : @ir.Rational,
  transpose_every : Int32,
  semitones : Int32,
) -> Array[@ir.Note] {
  let offset = @ir.Rational::new(cycle * cycle_beats.num, cycle_beats.den)
  let shift = if transpose_every > 0 &&
    cycle % transpose_every == transpose_every - 1 {
    semitones
  } else {
    0
  }
  let out : Array[@ir.Note] = []
  for note in base {
    out.push({
      ..note,
      id: note.id + "-c\{cycle}",
      start: note.start.add(offset),
      midi: note.midi + shift,
    })
  }
  out
}

///|
/// Render a machine run: follow a script of (beat, intensity)
/// inputs and collect the notes that would sound, segment by
/// segment, with transitions quantized.
pub fn run_machine(
  machine : Machine,
  thresholds : Array[(Double, String)],
  script : Array[(@ir.Rational, Double)],
  total_beats : @ir.Rational,
) -> Array[@ir.Note] {
  let out : Array[@ir.Note] = []
  let mut current = machine.current
  let mut cursor = @ir.Rational::from_int(0)
  let mut script_index = 0
  while cursor.cmp(total_beats) < 0 {
    // apply script inputs up to the cursor
    while script_index < script.length() &&
          script[script_index].0.cmp(cursor) <= 0 {
      let desired = state_for_intensity(thresholds, script[script_index].1)
      if desired != "" && desired != current {
        let probe = { ..machine, current, }
        match probe.transition_beat(desired, cursor) {
          Some(_) => current = desired
          None => ()
        }
      }
      script_index = script_index + 1
    }
    match machine.segment(current) {
      Some(segment) => {
        for note in segment.notes {
          out.push({
            ..note,
            id: note.id + "@\{cursor.to_string()}",
            start: note.start.add(cursor),
          })
        }
        cursor = cursor.add(segment.beats)
      }
      None => break
    }
  }
  out
}
