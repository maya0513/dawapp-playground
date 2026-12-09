///|
/// JSON project format for the timeline experiment.
///
/// Example (one melody clip placed on one track):
/// ```json
/// { "format": "dawapp-playground/timeline", "version": 1,
///   "title": "Demo", "bpm": 120, "ppq": 480, "sampleRate": 44100,
///   "clips": [ { "id": "mel", "kind": "notes",
///     "notes": [ { "start": 0, "duration": 480, "pitch": 72,
///                  "velocity": 96 } ] } ],
///   "tracks": [ { "name": "Melody", "instrument": "triangle",
///     "volume": 0.8, "pan": 0.0,
///     "placements": [ { "clip": "mel", "start": 0, "repeat": 1 } ],
///     "automation": [] } ] }
/// ```
/// The parser is hand-written on top of `moonbitlang/core/json`:
/// every field is checked, and unknown clip kinds, out-of-range
/// pitches and missing fields are errors, never guesses.

///|
fn as_object(
  value : @json.Json,
  what : String,
) -> Map[String, @json.Json] raise TimelineError {
  match value {
    Object(fields) => fields
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn as_array(
  value : @json.Json,
  what : String,
) -> Array[@json.Json] raise TimelineError {
  match value {
    Array(items) => items
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn field(
  fields : Map[String, @json.Json],
  key : String,
) -> @json.Json raise TimelineError {
  match fields.get(key) {
    Some(v) => v
    None => raise TimelineError::MissingField(key)
  }
}

///|
fn opt_field(
  fields : Map[String, @json.Json],
  key : String,
  default : @json.Json,
) -> @json.Json {
  match fields.get(key) {
    Some(v) => v
    None => default
  }
}

///|
fn as_string(value : @json.Json, what : String) -> String raise TimelineError {
  match value {
    String(s) => s
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn as_double(value : @json.Json, what : String) -> Double raise TimelineError {
  match value {
    Number(n, ..) => n
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn as_int(value : @json.Json, what : String) -> Int32 raise TimelineError {
  match value {
    Number(n, ..) => n.to_int()
    _ => raise TimelineError::WrongType(what)
  }
}

///|
fn check_range(
  name : String,
  value : Int32,
  lo : Int32,
  hi : Int32,
) -> Unit raise TimelineError {
  if value < lo || value > hi {
    raise TimelineError::InvalidValue(
      name~,
      value="\{(value)} not in \{lo}..\{hi}",
    )
  }
}

///|
fn parse_note(value : @json.Json) -> Note raise TimelineError {
  let f = as_object(value, "note")
  let start = as_int(field(f, "start"), "note.start")
  let duration = as_int(field(f, "duration"), "note.duration")
  let pitch = as_int(field(f, "pitch"), "note.pitch")
  let velocity = as_int(field(f, "velocity"), "note.velocity")
  check_range("note.start", start, 0, 0x7FFFFFFF)
  check_range("note.duration", duration, 1, 0x7FFFFFFF)
  check_range("note.pitch", pitch, 0, 127)
  check_range("note.velocity", velocity, 1, 127)
  { start, duration, pitch, velocity, }
}

///|
fn parse_clip(value : @json.Json) -> Clip raise TimelineError {
  let f = as_object(value, "clip")
  let id = as_string(field(f, "id"), "clip.id")
  let kind = as_string(field(f, "kind"), "clip.kind")
  if kind == "notes" {
    let items = as_array(field(f, "notes"), "clip.notes")
    let notes : Array[Note] = []
    for item in items {
      notes.push(parse_note(item))
    }
    { id, data: Notes(notes), }
  } else if kind == "tone" {
    let frequency = as_double(field(f, "frequency"), "clip.frequency")
    let duration = as_int(field(f, "duration"), "clip.duration")
    let waveform = as_string(field(f, "waveform"), "clip.waveform")
    if frequency <= 0.0 {
      raise TimelineError::InvalidValue(
        name="clip.frequency",
        value="must be positive",
      )
    }
    check_range("clip.duration", duration, 1, 0x7FFFFFFF)
    { id, data: Tone(frequency~, duration~, waveform~), }
  } else if kind == "sample" {
    let file = as_string(field(f, "file"), "clip.file")
    let duration = as_int(field(f, "duration"), "clip.duration")
    check_range("clip.duration", duration, 1, 0x7FFFFFFF)
    { id, data: Sample(file~, duration~), }
  } else {
    raise TimelineError::InvalidValue(name="clip.kind", value=kind)
  }
}

///|
fn parse_track(value : @json.Json) -> Track raise TimelineError {
  let f = as_object(value, "track")
  let name = as_string(field(f, "name"), "track.name")
  let instrument = as_string(field(f, "instrument"), "track.instrument")
  let volume = as_double(field(f, "volume"), "track.volume")
  let pan = as_double(field(f, "pan"), "track.pan")
  if volume < 0.0 {
    raise TimelineError::InvalidValue(name="track.volume", value="negative")
  }
  if pan < -1.0 || pan > 1.0 {
    raise TimelineError::InvalidValue(name="track.pan", value="out of -1..1")
  }
  let placements : Array[Placement] = []
  for item in as_array(field(f, "placements"), "track.placements") {
    let pf = as_object(item, "placement")
    let clip = as_string(field(pf, "clip"), "placement.clip")
    let start = as_int(field(pf, "start"), "placement.start")
    let repeat = as_int(
      opt_field(pf, "repeat", @json.Json::number(1.0)),
      "placement.repeat",
    )
    check_range("placement.start", start, 0, 0x7FFFFFFF)
    check_range("placement.repeat", repeat, 1, 10000)
    placements.push({ clip, start, repeat, })
  }
  let automation : Array[AutomationPoint] = []
  for
    item in as_array(
      opt_field(f, "automation", @json.Json::array([])),
      "track.automation",
    ) {
    let af = as_object(item, "automation point")
    let tick = as_int(field(af, "tick"), "automation.tick")
    let param = as_string(field(af, "param"), "automation.param")
    let value = as_double(field(af, "value"), "automation.value")
    if param != "volume" && param != "pan" && param != "cutoff" {
      raise TimelineError::InvalidValue(name="automation.param", value=param)
    }
    check_range("automation.tick", tick, 0, 0x7FFFFFFF)
    automation.push({ tick, param, value, })
  }
  let fx = parse_fx(opt_field(f, "fx", @json.Json::object(Map([]))))
  { name, instrument, volume, pan, placements, automation, fx, }
}

///|
fn parse_fx(value : @json.Json) -> FxChain raise TimelineError {
  let f = as_object(value, "track.fx")
  let lowpass = as_double(
    opt_field(f, "lowpassHz", @json.Json::number(0.0)),
    "fx.lowpassHz",
  )
  let delay_seconds = as_double(
    opt_field(f, "delaySeconds", @json.Json::number(0.0)),
    "fx.delaySeconds",
  )
  let delay_feedback = as_double(
    opt_field(f, "delayFeedback", @json.Json::number(0.0)),
    "fx.delayFeedback",
  )
  let delay_mix = as_double(
    opt_field(f, "delayMix", @json.Json::number(0.0)),
    "fx.delayMix",
  )
  if lowpass < 0.0 {
    raise TimelineError::InvalidValue(name="fx.lowpassHz", value="negative")
  }
  if delay_seconds < 0.0 {
    raise TimelineError::InvalidValue(name="fx.delaySeconds", value="negative")
  }
  if delay_feedback < 0.0 || delay_feedback >= 1.0 {
    raise TimelineError::InvalidValue(
      name="fx.delayFeedback",
      value="out of 0..<1",
    )
  }
  if delay_mix < 0.0 || delay_mix > 1.0 {
    raise TimelineError::InvalidValue(name="fx.delayMix", value="out of 0..1")
  }
  FxChain::new(lowpass_hz=lowpass, delay_seconds~, delay_feedback~, delay_mix~)
}

///|
/// Parse a timeline project from JSON text.
pub fn parse_project(text : String) -> Project raise TimelineError {
  let value = @json.parse(text[:]) catch {
    e => raise TimelineError::InvalidJson(e.to_string())
  }
  let f = as_object(value, "project")
  let format = as_string(field(f, "format"), "format")
  if format != "dawapp-playground/timeline" {
    raise TimelineError::InvalidValue(name="format", value=format)
  }
  let title = as_string(field(f, "title"), "title")
  let bpm = as_double(field(f, "bpm"), "bpm")
  if bpm <= 0.0 {
    raise TimelineError::InvalidValue(name="bpm", value="must be positive")
  }
  let ppq = as_int(opt_field(f, "ppq", @json.Json::number(480.0)), "ppq")
  check_range("ppq", ppq, 1, 32767)
  let sample_rate = as_int(
    opt_field(f, "sampleRate", @json.Json::number(44100.0)),
    "sampleRate",
  )
  let clips : Array[Clip] = []
  for item in as_array(field(f, "clips"), "clips") {
    clips.push(parse_clip(item))
  }
  let tracks : Array[Track] = []
  for item in as_array(field(f, "tracks"), "tracks") {
    tracks.push(parse_track(item))
  }
  let tempo_map : Array[TempoPoint] = [TempoPoint::new(tick=0, bpm~)]
  match f.get("tempoMap") {
    Some(v) => {
      tempo_map.clear()
      for item in as_array(v, "tempoMap") {
        let pf = as_object(item, "tempo point")
        let tick = as_int(field(pf, "tick"), "tempo.tick")
        let tb = as_double(field(pf, "bpm"), "tempo.bpm")
        if tb <= 0.0 {
          raise TimelineError::InvalidValue(
            name="tempo.bpm",
            value="must be positive",
          )
        }
        check_range("tempo.tick", tick, 0, 0x7FFFFFFF)
        tempo_map.push(TempoPoint::new(tick~, bpm=tb))
      }
      if tempo_map.length() == 0 {
        tempo_map.push(TempoPoint::new(tick=0, bpm~))
      }
    }
    None => ()
  }
  let sig_map : Array[SigPoint] = [SigPoint::new(tick=0, beats=4, beat_unit=4)]
  match f.get("sigMap") {
    Some(v) => {
      sig_map.clear()
      for item in as_array(v, "sigMap") {
        let pf = as_object(item, "sig point")
        let tick = as_int(field(pf, "tick"), "sig.tick")
        let beats = as_int(field(pf, "beats"), "sig.beats")
        let unit = as_int(field(pf, "beatUnit"), "sig.beatUnit")
        check_range("sig.tick", tick, 0, 0x7FFFFFFF)
        check_range("sig.beats", beats, 1, 32)
        if unit != 2 && unit != 4 && unit != 8 && unit != 16 {
          raise TimelineError::InvalidValue(
            name="sig.beatUnit",
            value="must be 2, 4, 8 or 16",
          )
        }
        sig_map.push(SigPoint::new(tick~, beats~, beat_unit=unit))
      }
      if sig_map.length() == 0 {
        sig_map.push(SigPoint::new(tick=0, beats=4, beat_unit=4))
      }
    }
    None => ()
  }
  { title, bpm, ppq, sample_rate, clips, tracks, tempo_map, sig_map, }
}

///|
fn note_json(note : Note) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["start"] = @json.Json::number(note.start.to_double())
  map["duration"] = @json.Json::number(note.duration.to_double())
  map["pitch"] = @json.Json::number(note.pitch.to_double())
  map["velocity"] = @json.Json::number(note.velocity.to_double())
  @json.Json::object(map)
}

///|
fn clip_json(clip : Clip) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["id"] = @json.Json::string(clip.id)
  match clip.data {
    Notes(notes) => {
      map["kind"] = @json.Json::string("notes")
      map["notes"] = @json.Json::array(notes.map(note_json))
    }
    Tone(frequency~, duration~, waveform~) => {
      map["kind"] = @json.Json::string("tone")
      map["frequency"] = @json.Json::number(frequency)
      map["duration"] = @json.Json::number(duration.to_double())
      map["waveform"] = @json.Json::string(waveform)
    }
    Sample(file~, duration~) => {
      map["kind"] = @json.Json::string("sample")
      map["file"] = @json.Json::string(file)
      map["duration"] = @json.Json::number(duration.to_double())
    }
  }
  @json.Json::object(map)
}

///|
fn track_json(track : Track) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  map["name"] = @json.Json::string(track.name)
  map["instrument"] = @json.Json::string(track.instrument)
  map["volume"] = @json.Json::number(track.volume)
  map["pan"] = @json.Json::number(track.pan)
  let placements : Array[@json.Json] = []
  for p in track.placements {
    let pm : Map[String, @json.Json] = Map([])
    pm["clip"] = @json.Json::string(p.clip)
    pm["start"] = @json.Json::number(p.start.to_double())
    pm["repeat"] = @json.Json::number(p.repeat.to_double())
    placements.push(@json.Json::object(pm))
  }
  map["placements"] = @json.Json::array(placements)
  let automation : Array[@json.Json] = []
  for a in track.automation {
    let am : Map[String, @json.Json] = Map([])
    am["tick"] = @json.Json::number(a.tick.to_double())
    am["param"] = @json.Json::string(a.param)
    am["value"] = @json.Json::number(a.value)
    automation.push(@json.Json::object(am))
  }
  map["automation"] = @json.Json::array(automation)
  let fxm : Map[String, @json.Json] = Map([])
  fxm["lowpassHz"] = @json.Json::number(track.fx.lowpass_hz)
  fxm["delaySeconds"] = @json.Json::number(track.fx.delay_seconds)
  fxm["delayFeedback"] = @json.Json::number(track.fx.delay_feedback)
  fxm["delayMix"] = @json.Json::number(track.fx.delay_mix)
  map["fx"] = @json.Json::object(fxm)
  @json.Json::object(map)
}

///|
/// Serialise a project back to JSON text. Together with
/// `parse_project` this round-trips: parse(to_json(p)) == p for
/// every project the parser accepts.
pub fn project_to_json(project : Project) -> String {
  let map : Map[String, @json.Json] = Map([])
  map["format"] = @json.Json::string("dawapp-playground/timeline")
  map["version"] = @json.Json::number(1.0)
  map["title"] = @json.Json::string(project.title)
  map["bpm"] = @json.Json::number(project.bpm)
  map["ppq"] = @json.Json::number(project.ppq.to_double())
  map["sampleRate"] = @json.Json::number(project.sample_rate.to_double())
  map["clips"] = @json.Json::array(project.clips.map(clip_json))
  map["tracks"] = @json.Json::array(project.tracks.map(track_json))
  let tempos : Array[@json.Json] = []
  for tp in project.tempo_map {
    let tm : Map[String, @json.Json] = Map([])
    tm["tick"] = @json.Json::number(tp.tick.to_double())
    tm["bpm"] = @json.Json::number(tp.bpm)
    tempos.push(@json.Json::object(tm))
  }
  map["tempoMap"] = @json.Json::array(tempos)
  let sigs : Array[@json.Json] = []
  for sp in project.sig_map {
    let sm : Map[String, @json.Json] = Map([])
    sm["tick"] = @json.Json::number(sp.tick.to_double())
    sm["beats"] = @json.Json::number(sp.beats.to_double())
    sm["beatUnit"] = @json.Json::number(sp.beat_unit.to_double())
    sigs.push(@json.Json::object(sm))
  }
  map["sigMap"] = @json.Json::array(sigs)
  @json.Json::object(map).stringify()
}
