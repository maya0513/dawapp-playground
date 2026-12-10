///|
/// Tempo map, time-signature map and per-track effect chains
/// (Phase 2, direction 4: deepening the timeline experiment
/// towards what a real DAW needs).
///
/// In Phase 1 a project had ONE bpm and an implied 4/4 for its
/// whole length. Real music does not: the DaisyField Sakura
/// piano arrangement already contains three tempo events
/// signature ten times. These maps are the minimal honest
/// representation: a sorted list of (tick, value) points, with
/// step semantics (a point applies until the next point).

///|
/// One tempo-map point: from `tick` on, the tempo is `bpm`.
#derive(Eq, Debug)
pub struct TempoPoint {
  tick : Int32
  bpm : Double
}

///|
pub fn TempoPoint::new(tick~ : Int32, bpm~ : Double) -> TempoPoint {
  { tick, bpm, }
}

///|
/// One time-signature point: from `tick` on, measures have
/// `beats` beats of `beat_unit` (4 = quarter note).
#derive(Eq, Debug)
pub struct SigPoint {
  tick : Int32
  beats : Int32
  beat_unit : Int32
}

///|
pub fn SigPoint::new(
  tick~ : Int32,
  beats~ : Int32,
  beat_unit~ : Int32,
) -> SigPoint {
  { tick, beats, beat_unit, }
}

///|
/// A per-track effect chain. `lowpass_hz` <= 0 means the
/// lowpass is off (unless "cutoff" automation exists, which
/// turns it on with its own values). The delay is a feedback
/// comb: `delay_mix` <= 0 or `delay_seconds` <= 0 means off.
#derive(Eq, Debug)
pub struct FxChain {
  lowpass_hz : Double
  delay_seconds : Double
  delay_feedback : Double
  delay_mix : Double
}

///|
pub fn FxChain::new(
  lowpass_hz~ : Double,
  delay_seconds~ : Double,
  delay_feedback~ : Double,
  delay_mix~ : Double,
) -> FxChain {
  { lowpass_hz, delay_seconds, delay_feedback, delay_mix, }
}

///|
/// The neutral chain: everything off.
pub fn FxChain::default() -> FxChain {
  { lowpass_hz: 0.0, delay_seconds: 0.0, delay_feedback: 0.0, delay_mix: 0.0, }
}

///|
/// Replace a track's effect chain (tracks are immutable, so
/// this returns a copy, like the editing operations).
pub fn Track::with_fx(self : Track, fx : FxChain) -> Track {
  { ..self, fx, }
}

///|
/// Tempo points sorted by tick (insertion sort; maps are tiny).
fn sorted_tempo(project : Project) -> Array[TempoPoint] {
  let pts : Array[TempoPoint] = []
  for p in project.tempo_map {
    pts.push(p)
  }
  for i in 1..<pts.length() {
    let key = pts[i]
    let mut j = i - 1
    while j >= 0 && pts[j].tick > key.tick {
      pts[j + 1] = pts[j]
      j = j - 1
    }
    pts[j + 1] = key
  }
  pts
}

///|
fn sorted_sig(project : Project) -> Array[SigPoint] {
  let pts : Array[SigPoint] = []
  for p in project.sig_map {
    pts.push(p)
  }
  for i in 1..<pts.length() {
    let key = pts[i]
    let mut j = i - 1
    while j >= 0 && pts[j].tick > key.tick {
      pts[j + 1] = pts[j]
      j = j - 1
    }
    pts[j + 1] = key
  }
  pts
}

///|
/// The tempo in effect at `tick`: the last point at or before
/// it. Before the first point (and for an empty map) the
/// project's headline `bpm` applies, matching the segments
/// that tick <-> seconds conversion uses.
pub fn tempo_at(project : Project, tick : Int32) -> Double {
  let pts = sorted_tempo(project)
  let mut bpm = project.bpm
  for p in pts {
    if p.tick <= tick {
      bpm = p.bpm
    }
  }
  bpm
}

///|
/// The tempo map normalised into segments that start at tick
/// 0: when the first point is not at tick 0, the project's
/// headline `bpm` applies before it.
fn effective_tempo(project : Project) -> Array[TempoPoint] {
  let pts = sorted_tempo(project)
  let out : Array[TempoPoint] = []
  if pts.length() == 0 {
    out.push({ tick: 0, bpm: project.bpm, })
    return out
  }
  if pts[0].tick > 0 {
    out.push({ tick: 0, bpm: project.bpm, })
  }
  for p in pts {
    out.push(p)
  }
  out
}

///|
/// Convert a tick to absolute seconds by integrating the tempo
/// map segment by segment. This replaces the Phase 1 constant
/// `seconds_per_tick` wherever a map exists; with a one-point
/// map the two agree exactly.
pub fn tick_to_seconds(project : Project, tick : Int32) -> Double {
  let segs = effective_tempo(project)
  let mut seconds = 0.0
  for i in 0..<segs.length() {
    let start = segs[i].tick
    if tick <= start {
      break
    }
    let end = if i + 1 < segs.length() && segs[i + 1].tick < tick {
      segs[i + 1].tick
    } else {
      tick
    }
    seconds = seconds +
      (end - start).to_double() * 60.0 / segs[i].bpm / project.ppq.to_double()
    if end == tick {
      break
    }
  }
  seconds
}

///|
/// The inverse of `tick_to_seconds` (used to map render frames
/// back to ticks for cutoff automation).
pub fn tick_at_seconds(project : Project, seconds : Double) -> Int32 {
  let segs = effective_tempo(project)
  let mut remaining = seconds
  for i in 0..<segs.length() {
    let spt = 60.0 / segs[i].bpm / project.ppq.to_double()
    if i + 1 >= segs.length() {
      return segs[i].tick + (remaining / spt).to_int()
    }
    let seg_seconds = (segs[i + 1].tick - segs[i].tick).to_double() * spt
    if remaining < seg_seconds {
      return segs[i].tick + (remaining / spt).to_int()
    }
    remaining = remaining - seg_seconds
  }
  0
}

///|
/// The time signature in effect at `tick`.
pub fn sig_at(project : Project, tick : Int32) -> (Int32, Int32) {
  let pts = sorted_sig(project)
  let mut beats = 4
  let mut unit = 4
  if pts.length() > 0 {
    beats = pts[0].beats
    unit = pts[0].beat_unit
  }
  for p in pts {
    if p.tick <= tick {
      beats = p.beats
      unit = p.beat_unit
    }
  }
  (beats, unit)
}

///|
/// One measure of the project under the signature map.
#derive(Eq, Debug)
pub struct Measure {
  start : Int32
  ticks : Int32
  beats : Int32
  beat_unit : Int32
}

///|
pub fn Measure::new(
  start~ : Int32,
  ticks~ : Int32,
  beats~ : Int32,
  beat_unit~ : Int32,
) -> Measure {
  { start, ticks, beats, beat_unit, }
}

///|
/// All measures from tick 0 to `total`, following the
/// signature map. A signature point that falls mid-measure
/// ends the current measure early (the same choice notation
/// software makes: a signature change always starts a new
/// measure).
pub fn measures(project : Project, total : Int32) -> Array[Measure] {
  let out : Array[Measure] = []
  let pts = sorted_sig(project)
  let mut start = 0
  while start < total {
    let (beats, unit) = sig_at(project, start)
    let len = beats * project.ppq * 4 / unit
    let mut end = start + len
    // A signature change inside this measure cuts it short.
    for p in pts {
      if p.tick > start && p.tick < end {
        end = p.tick
      }
    }
    if end > total {
      end = total
    }
    out.push({ start, ticks: end - start, beats, beat_unit: unit, })
    start = end
  }
  if out.length() == 0 {
    let (beats, unit) = sig_at(project, 0)
    out.push({
      start: 0,
      ticks: beats * project.ppq * 4 / unit,
      beats,
      beat_unit: unit,
    })
  }
  out
}
