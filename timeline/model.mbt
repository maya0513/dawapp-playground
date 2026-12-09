///|
/// Errors raised by the timeline experiment: JSON project loading,
/// rendering and export. Every failure is a value the caller can
/// inspect; nothing in this package panics on bad input.
pub(all) suberror TimelineError {
  InvalidJson(String)
  MissingField(String)
  WrongType(String)
  InvalidValue(name~ : String, value~ : String)
  UnknownClip(String)
  AudioFailed(String)
  MidiFailed(String)
}

///|
/// One note inside a note clip. Times are integer ticks relative
/// to the start of the clip (PPQ ticks per quarter note, see
/// `Project::ppq`). Pitch is a plain MIDI note number: this
/// experiment deliberately does NOT keep pitch spelling, so an
/// F sharp and a G flat are the same note here. Compare the
/// `score` experiment, which keeps spelling.
#derive(Eq, Debug)
pub struct Note {
  start : Int32
  duration : Int32
  pitch : Int32
  velocity : Int32
}

///|
/// The payload of a clip. Clips live once in `Project::clips` and
/// tracks place them by id (see `Placement`), so editing a clip
/// changes every placement at once: repetition is BY REFERENCE.
#derive(Eq, Debug)
pub(all) enum ClipData {
  Notes(Array[Note])
  // A synthesised tone used as an audio-clip placeholder: a real
  // DAW would reference a recording here.
  Tone(frequency~ : Double, duration~ : Int32, waveform~ : String)
  // A clip whose samples come from a WAV file decoded by the
  // caller (the library itself never touches the file system, so
  // it stays usable on every target).
  Sample(file~ : String, duration~ : Int32)
}

///|
#derive(Eq, Debug)
pub struct Clip {
  id : String
  data : ClipData
}

///|
/// One placement of a clip on a track, at an absolute tick.
/// `repeat` tiles the clip back to back, still by reference.
#derive(Eq, Debug)
pub struct Placement {
  clip : String
  start : Int32
  repeat : Int32
}

///|
/// One automation point. `param` is "volume" or "pan"; values
/// between points are linearly interpolated at note starts.
#derive(Eq, Debug)
pub struct AutomationPoint {
  tick : Int32
  param : String
  value : Double
}

///|
#derive(Eq, Debug)
pub struct Track {
  name : String
  instrument : String
  volume : Double
  pan : Double
  placements : Array[Placement]
  automation : Array[AutomationPoint]
  fx : FxChain
}

///|
/// A timeline project: a horizontal tape of tracks, each holding
/// placements of shared clips. Time is an integer tick count from
/// the start of the song. `bpm` is the headline tempo; the
/// tempo and signature changes live in the maps (tempo.mbt).
#derive(Eq, Debug)
pub struct Project {
  title : String
  bpm : Double
  ppq : Int32
  sample_rate : Int32
  clips : Array[Clip]
  tracks : Array[Track]
  tempo_map : Array[TempoPoint]
  sig_map : Array[SigPoint]
}

///|
/// Length of a clip in ticks: the end of its last note, or its
/// declared duration for tone and sample clips.
pub fn clip_length(clip : Clip) -> Int32 {
  match clip.data {
    Notes(notes) => {
      let mut end = 0
      for note in notes {
        if note.start + note.duration > end {
          end = note.start + note.duration
        }
      }
      end
    }
    Tone(duration~, ..) => duration
    Sample(duration~, ..) => duration
  }
}

///|
/// Find a clip by id. Raises `UnknownClip` when absent: a
/// placement that names a missing clip is a project error, not
/// something to silently skip.
pub fn find_clip(project : Project, id : String) -> Clip raise TimelineError {
  for clip in project.clips {
    if clip.id == id {
      return clip
    }
  }
  raise TimelineError::UnknownClip(id)
}

///|
/// A note after placement: absolute start tick plus the index of
/// the track it belongs to.
#derive(Eq, Debug)
pub struct PlacedNote {
  track : Int32
  start : Int32
  duration : Int32
  pitch : Int32
  velocity : Int32
}

///|
/// Expand every placement of every track into absolute notes.
/// Reference semantics live here: the same clip placed twice
/// yields the same notes twice, and a repeated placement tiles
/// the clip by its own length.
pub fn expand_notes(project : Project) -> Array[PlacedNote] raise TimelineError {
  let out : Array[PlacedNote] = []
  for ti, track in project.tracks {
    for placement in track.placements {
      let clip = find_clip(project, placement.clip)
      match clip.data {
        Notes(notes) => {
          let len = clip_length(clip)
          for r in 0..<placement.repeat {
            let base = placement.start + r * len
            for note in notes {
              out.push({
                track: ti,
                start: base + note.start,
                duration: note.duration,
                pitch: note.pitch,
                velocity: note.velocity,
              })
            }
          }
        }
        Tone(..) | Sample(..) => ()
      }
    }
  }
  out
}

///|
/// Total length of the project in ticks (end of the last
/// placement of any clip, repeats included).
pub fn total_ticks(project : Project) -> Int32 raise TimelineError {
  let mut end = 0
  for track in project.tracks {
    for placement in track.placements {
      let clip = find_clip(project, placement.clip)
      let len = clip_length(clip) * placement.repeat + placement.start
      if len > end {
        end = len
      }
    }
  }
  end
}

///|
/// Seconds per tick at the project tempo.
pub fn seconds_per_tick(project : Project) -> Double {
  60.0 / project.bpm / project.ppq.to_double()
}

///|
/// The interpolated automation value for `param` at `tick`, or
/// `default` when the track has no points for that parameter.
/// Points are used in tick order regardless of file order.
pub fn automation_value(
  track : Track,
  param : String,
  tick : Int32,
  default : Double,
) -> Double {
  let pts : Array[AutomationPoint] = []
  for p in track.automation {
    if p.param == param {
      pts.push(p)
    }
  }
  if pts.length() == 0 {
    return default
  }
  // Insertion sort by tick (point counts are tiny).
  for i in 1..<pts.length() {
    let key = pts[i]
    let mut j = i - 1
    while j >= 0 && pts[j].tick > key.tick {
      pts[j + 1] = pts[j]
      j = j - 1
    }
    pts[j + 1] = key
  }
  let last = pts[pts.length() - 1]
  let mut result = last.value
  if tick <= pts[0].tick {
    result = pts[0].value
  }
  for i in 0..<(pts.length() - 1) {
    let a = pts[i]
    let b = pts[i + 1]
    if tick >= a.tick && tick < b.tick {
      let t = (tick - a.tick).to_double() / (b.tick - a.tick).to_double()
      result = a.value + (b.value - a.value) * t
    }
  }
  result
}

///|
/// Equal-power pan gains for a pan value in -1..1.
pub fn pan_gains(pan : Double) -> (Double, Double) {
  // Equal-power panning (Phase 2): the centre keeps total
  // power constant instead of total amplitude. The angle runs
  // 0..PI/2 as pan runs -1..1.
  let angle = (pan + 1.0) * @math.PI / 4.0
  (@math.cos(angle), @math.sin(angle))
}

///|
/// Constructors. Struct fields stay package-private, so values
/// are built through these (the same style as audio.mbt and
/// music.mbt).
pub fn Note::new(
  start~ : Int32,
  duration~ : Int32,
  pitch~ : Int32,
  velocity~ : Int32,
) -> Note {
  { start, duration, pitch, velocity, }
}

///|
pub fn Clip::new(id : String, data : ClipData) -> Clip {
  { id, data, }
}

///|
pub fn Placement::new(
  clip~ : String,
  start~ : Int32,
  repeat~ : Int32,
) -> Placement {
  { clip, start, repeat, }
}

///|
pub fn AutomationPoint::new(
  tick~ : Int32,
  param~ : String,
  value~ : Double,
) -> AutomationPoint {
  { tick, param, value, }
}

///|
pub fn Track::new(
  name~ : String,
  instrument~ : String,
  volume~ : Double,
  pan~ : Double,
  placements~ : Array[Placement],
  automation~ : Array[AutomationPoint],
) -> Track {
  {
    name,
    instrument,
    volume,
    pan,
    placements,
    automation,
    fx: FxChain::default(),
  }
}

///|
pub fn Project::new(
  title~ : String,
  bpm~ : Double,
  ppq~ : Int32,
  sample_rate~ : Int32,
  clips~ : Array[Clip],
  tracks~ : Array[Track],
) -> Project {
  {
    title,
    bpm,
    ppq,
    sample_rate,
    clips,
    tracks,
    tempo_map: [TempoPoint::new(tick=0, bpm~)],
    sig_map: [SigPoint::new(tick=0, beats=4, beat_unit=4)],
  }
}

///|
pub fn PlacedNote::new(
  track~ : Int32,
  start~ : Int32,
  duration~ : Int32,
  pitch~ : Int32,
  velocity~ : Int32,
) -> PlacedNote {
  { track, start, duration, pitch, velocity, }
}
