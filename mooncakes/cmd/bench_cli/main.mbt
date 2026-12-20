///|
/// Performance measurement for large projects.
/// Generates projects along two axes (track count and
/// length) and times editing, conversion, rendering, and
/// the real-time block path. Run in a release build:
/// `just bench` measures up to 64,000 notes, and
/// `just bench large` measures 128,000 and 256,000 notes
/// (rendering there takes minutes). Output is CSV:
/// axis,tracks,notes,op,ms,check where check is a size
/// or count that keeps the work from being optimized
/// away and lets runs be compared.

///|
fn timed(name : String, f : () -> Int32) -> Unit {
  let start = @audio.now_ns()
  let check = f()
  let elapsed_ms = (@audio.now_ns() - start).to_double() / 1000000.0
  println("\{name},\{elapsed_ms},\{check}")
}

///|
fn make_project(tracks : Int32, notes_per_track : Int32) -> @ir.Project {
  let notes : Array[@ir.Note] = []
  let entities : Array[@ir.Entity] = []
  for t in 0..<tracks {
    let track = "Track\{t}"
    entities.push({
      id: "track-\{t}",
      plane: @ir.Symbolic,
      kind: "track",
      label: track,
      start: @ir.Rational::from_int(0),
      duration: @ir.Rational::from_int(0),
      attrs: [("instrument", "piano"), ("pan", "0")],
    })
    for i in 0..<notes_per_track {
      let midi = 60 + i % 12
      notes.push(
        @ir.Note::new(
          id="n-\{t}-\{i}",
          track~,
          start=@ir.Rational::from_int(i),
          duration=@ir.Rational::from_int(1),
          spelled=@convert.spelled_of_midi(midi),
          midi~,
        ),
      )
    }
  }
  { ..@ir.Project::empty("bench"), bpm: 240.0, notes, entities, }
}

///|
fn bench_convert(axis : String, tracks : Int32, per_track : Int32) -> Unit {
  let project = make_project(tracks, per_track)
  let total = tracks * per_track
  let prefix = "\{axis},\{tracks},\{total}"
  timed("\{prefix},transpose", fn() {
    @edit.transpose(project, 2).notes.length()
  })
  timed("\{prefix},quantize", fn() {
    @edit.quantize(project, @ir.Rational::new(1, 4)).0.notes.length()
  })
  timed("\{prefix},lint", fn() { project.lint().length() })
  let markup = @markup.to_markup(project)
  timed("\{prefix},markup-write", fn() { @markup.to_markup(project).length() })
  timed("\{prefix},markup-read", fn() {
    @markup.parse(markup).project.notes.length()
  })
  let (musicxml, _) = @convert.export_musicxml(project)
  timed("\{prefix},musicxml-export", fn() {
    @convert.export_musicxml(project).0.length()
  })
  timed("\{prefix},musicxml-import", fn() {
    @convert.import_musicxml(musicxml).0.notes.length()
  })
  let (smf, _) = @convert.export_smf(project)
  timed("\{prefix},smf-export", fn() { @convert.export_smf(project).0.length() })
  timed("\{prefix},smf-import", fn() {
    @convert.import_smf(smf).0.notes.length()
  })
  let (dawxml, _) = @convert.export_dawproject_xml(project)
  timed("\{prefix},dawproject-export", fn() {
    @convert.export_dawproject_xml(project).0.length()
  })
  timed("\{prefix},dawproject-import", fn() {
    @convert.import_dawproject_xml(dawxml).0.notes.length()
  })
  // Real-time path: one edit snapshot, and the per-block
  // event scan over the whole project's events.
  timed("\{prefix},rt-edit-snapshot", fn() {
    @realtime.apply_command(
      @realtime.new_engine(project),
      @realtime.Transpose(1),
    ).project.notes.length()
  })
  let events : Array[@plugin.Event] = []
  for note in project.notes {
    let sample = (note.start.to_double() * 11025.0).to_int()
    events.push({
      sample,
      kind: @plugin.NoteOn,
      key: note.midi,
      param_id: 0U,
      value: 0.8,
      cents: note.cents,
    })
    events.push({
      sample: sample + 11025,
      kind: @plugin.NoteOff,
      key: note.midi,
      param_id: 0U,
      value: 0.0,
      cents: note.cents,
    })
  }
  let middle = per_track * 11025 / 2
  timed("\{prefix},rt-events-100-blocks", fn() {
    let mut found = 0
    for _ in 0..<100 {
      found = found + @realtime.events_in_block(events, middle, 512).length()
    }
    found
  })
}

///|
fn bench_render(tracks : Int32) -> Unit {
  // 32 quarter notes at 240 bpm: 8 seconds of audio,
  // density grows with the track count.
  let project = make_project(tracks, 32)
  let prefix = "render,\{tracks},\{tracks * 32}"
  timed("\{prefix},render-samples", fn() {
    @render.render_samples(project, @render.default_config()).length()
  })
}

///|
fn main {
  println("axis,tracks,notes,op,ms,check")
  let args = @env.args()
  if args.length() > 1 && args[1] == "large" {
    for per_track in [32000, 64000] {
      bench_convert("length", 4, per_track)
    }
    for tracks in [4000, 8000] {
      bench_render(tracks)
    }
  } else {
    for tracks in [1, 4, 16, 64] {
      bench_convert("tracks", tracks, 1000)
    }
    for per_track in [250, 1000, 4000, 16000] {
      bench_convert("length", 4, per_track)
    }
    for tracks in [1, 8, 32, 128] {
      bench_render(tracks)
    }
  }
}
