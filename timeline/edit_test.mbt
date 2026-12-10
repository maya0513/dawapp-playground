///|
/// Tests for the Phase 2 editing operations (timeline/edit.mbt).

///|
fn edit_note(s : Int32, d : Int32, p : Int32, v : Int32) -> @timeline.Note {
  @timeline.Note::new(start=s, duration=d, pitch=p, velocity=v)
}

///|
fn edit_project() -> @timeline.Project {
  @timeline.Project::new(
    title="Edit",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "mel",
        @timeline.ClipData::Notes([
          edit_note(0, 480, 72, 96),
          edit_note(480, 480, 76, 90),
          edit_note(960, 960, 79, 88),
        ]),
      ),
      @timeline.Clip::new(
        "chime",
        @timeline.ClipData::Tone(frequency=880.0, duration=960, waveform="sine"),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="Melody",
        instrument="triangle",
        volume=0.8,
        pan=0.0,
        placements=[
          @timeline.Placement::new(clip="mel", start=0, repeat=1),
          @timeline.Placement::new(clip="mel", start=1920, repeat=1),
        ],
        automation=[],
      ),
    ],
  )
}

///|
fn clip_notes(
  p : @timeline.Project,
  id : String,
) -> Array[@timeline.Note] raise @timeline.TimelineError {
  match @timeline.find_clip(p, id).data {
    @timeline.ClipData::Notes(ns) => ns
    _ =>
      raise @timeline.TimelineError::InvalidValue(
        name="clip.kind",
        value="not notes",
      )
  }
}

///|
test "edit transpose_clip and project" {
  let p = edit_project()
  let up = @timeline.transpose_clip(p, "mel", 2)
  let ns = clip_notes(up, "mel")
  @debug.assert_eq(ns[0].pitch, 74)
  @debug.assert_eq(ns[2].pitch, 81)
  // Original is untouched (operations are pure).
  @debug.assert_eq(clip_notes(p, "mel")[0].pitch, 72)
  // Tone clips transpose in frequency.
  let up2 = @timeline.transpose_project(p, 12)
  match @timeline.find_clip(up2, "chime").data {
    @timeline.ClipData::Tone(frequency~, ..) =>
      @debug.assert_eq(frequency > 1700.0 && frequency < 1800.0, true)
    _ => fail("tone expected")
  }
  // Out of range raises.
  let r : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.transpose_clip(p, "mel", 60),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
  // Unknown clip raises.
  let r2 : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.transpose_clip(p, "nope", 1),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r2 {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
}

///|
test "edit quantize" {
  let p = @timeline.Project::new(
    title="Q",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "c",
        @timeline.ClipData::Notes([
          edit_note(130, 200, 72, 96),
          edit_note(700, 100, 74, 96),
        ]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="c", start=130, repeat=1)],
        automation=[],
      ),
    ],
  )
  let q = @timeline.quantize_project(p, 240)
  let ns = clip_notes(q, "c")
  @debug.assert_eq(ns[0].start, 240)
  @debug.assert_eq(ns[0].duration, 240)
  @debug.assert_eq(ns[1].start, 720)
  @debug.assert_eq(ns[1].duration, 240) // clamped to one grid unit
  @debug.assert_eq(q.tracks[0].placements[0].start, 240)
  let r : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.quantize_project(p, 0),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
}

///|
test "edit humanize is deterministic and bounded" {
  let p = edit_project()
  let h1 = @timeline.humanize_project(p, 12, 42)
  let h2 = @timeline.humanize_project(p, 12, 42)
  @debug.assert_eq(h1, h2)
  let ns = clip_notes(h1, "mel")
  for n in ns {
    @debug.assert_eq(n.start >= 0, true)
  }
  // With max_offset 12 the first note (start 0) can only move up.
  @debug.assert_eq(ns[0].start <= 12, true)
  // Zero offset is the identity on starts.
  let h0 = @timeline.humanize_project(p, 0, 7)
  @debug.assert_eq(clip_notes(h0, "mel")[1].start, 480)
  let r : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.humanize_project(p, -1, 1),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
}

///|
test "edit split_clip" {
  let p = edit_project()
  let s = @timeline.split_clip(p, "mel", 960, "melA", "melB")
  let a = clip_notes(s, "melA")
  let b = clip_notes(s, "melB")
  @debug.assert_eq(a.length(), 2)
  @debug.assert_eq(b.length(), 1)
  @debug.assert_eq(b[0].start, 0)
  @debug.assert_eq(b[0].pitch, 79)
  // Placements now reference the left half.
  @debug.assert_eq(s.tracks[0].placements[0].clip, "melA")
  // A note crossing the split point becomes two notes.
  let cross = @timeline.Project::new(
    title="X",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "long",
        @timeline.ClipData::Notes([edit_note(0, 1920, 72, 96)]),
      ),
    ],
    tracks=[],
  )
  let s2 = @timeline.split_clip(cross, "long", 960, "l", "r")
  @debug.assert_eq(clip_notes(s2, "l")[0].duration, 960)
  @debug.assert_eq(clip_notes(s2, "r")[0].duration, 960)
  // Errors: tone clip, bad point, duplicate id.
  for
    (id, at, l, r) in [
      ("chime", 100, "x", "y"),
      ("mel", 0, "x", "y"),
      ("mel", 99999, "x", "y"),
      ("mel", 100, "chime", "y"),
      ("mel", 100, "x", "x"),
    ] {
    let res : Result[@timeline.Project, @timeline.TimelineError] = Ok(
      @timeline.split_clip(p, id, at, l, r),
    ) catch {
      e => Err(e)
    }
    @debug.assert_eq(
      match res {
        Err(_) => true
        Ok(_) => false
      },
      true,
    )
  }
}

///|
test "edit merge_clips" {
  let p = edit_project()
  let m = @timeline.merge_clips(p, "mel", "mel", "melmel")
  let ns = clip_notes(m, "melmel")
  @debug.assert_eq(ns.length(), 6)
  @debug.assert_eq(ns[3].start, 1920) // second copy shifted by clip length
  // Originals and placements are untouched.
  @debug.assert_eq(m.tracks[0].placements[0].clip, "mel")
  let r : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.merge_clips(p, "mel", "chime", "z"),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
  let r2 : Result[@timeline.Project, @timeline.TimelineError] = Ok(
    @timeline.merge_clips(p, "mel", "mel", "mel"),
  ) catch {
    e => Err(e)
  }
  @debug.assert_eq(
    match r2 {
      Err(_) => true
      Ok(_) => false
    },
    true,
  )
}

///|
test "edit vary_placement is copy-on-write" {
  let p = edit_project()
  let v = @timeline.vary_placement(p, 0, 1, "mel2")
  @debug.assert_eq(v.tracks[0].placements[0].clip, "mel")
  @debug.assert_eq(v.tracks[0].placements[1].clip, "mel2")
  // Editing the copy does not touch the original or the other placement.
  let v2 = @timeline.transpose_clip(v, "mel2", 12)
  let expanded = @timeline.expand_notes(v2)
  let mut first = 0
  let mut second = 0
  for n in expanded {
    if n.start == 0 {
      first = n.pitch
    } else if n.start == 1920 {
      second = n.pitch
    }
  }
  @debug.assert_eq(first, 72)
  @debug.assert_eq(second, 84)
  // Errors.
  for (ti, pi, id) in [(9, 0, "z"), (0, 9, "z"), (0, 0, "mel")] {
    let res : Result[@timeline.Project, @timeline.TimelineError] = Ok(
      @timeline.vary_placement(p, ti, pi, id),
    ) catch {
      e => Err(e)
    }
    @debug.assert_eq(
      match res {
        Err(_) => true
        Ok(_) => false
      },
      true,
    )
  }
}

///|
test "edit operations change the render" {
  let p = edit_project()
  let empty : Array[Byte] = []
  let before = @timeline.render(p, Bytes::from_array(empty[:]))
  let after = @timeline.render(
    @timeline.transpose_project(p, 12),
    Bytes::from_array(empty[:]),
  )
  @debug.assert_eq(before.samples == after.samples, false)
}

///|
test "edit transpose tone down, sample clip untouched" {
  let p = edit_project()
  let down = @timeline.transpose_clip(p, "chime", -12)
  match @timeline.find_clip(down, "chime").data {
    @timeline.ClipData::Tone(frequency~, ..) =>
      @debug.assert_eq(frequency > 439.0 && frequency < 441.0, true)
    _ => fail("tone expected")
  }
  // Sample clips are not transposed; quantize walks all clip kinds.
  let demo = @timeline.parse_project(
    "{\"format\":\"dawapp-playground/timeline\",\"title\":\"D\",\"bpm\":120,\"clips\":[{\"id\":\"mel\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]},{\"id\":\"chime\",\"kind\":\"tone\",\"frequency\":880.0,\"duration\":960,\"waveform\":\"sine\"},{\"id\":\"loop\",\"kind\":\"sample\",\"file\":\"s.wav\",\"duration\":1920}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"mel\",\"start\":0}],\"automation\":[]}]}",
  )
  let same = @timeline.transpose_clip(demo, "loop", 5)
  @debug.assert_eq(
    @timeline.project_to_json(same),
    @timeline.project_to_json(demo),
  )
  let q = @timeline.quantize_project(demo, 480)
  @debug.assert_eq(
    @timeline.project_to_json(q).contains("\"file\":\"s.wav\""),
    true,
  )
}

///|
test "edit humanize clamps velocity into 1..127" {
  let notes : Array[@timeline.Note] = []
  for i in 0..<40 {
    let v = if i % 2 == 0 { 1 } else { 127 }
    notes.push(edit_note(i * 120, 120, 72, v))
  }
  let p = @timeline.Project::new(
    title="Clamp",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[@timeline.Clip::new("n", @timeline.ClipData::Notes(notes))],
    tracks=[
      @timeline.Track::new(
        name="T",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="n", start=0, repeat=1)],
        automation=[],
      ),
    ],
  )
  let h = @timeline.humanize_project(p, 240, 7)
  for n in clip_notes(h, "n") {
    @debug.assert_eq(n.velocity >= 1 && n.velocity <= 127, true)
  }
}

///|
test "edit split and vary across two tracks" {
  let p = @timeline.Project::new(
    title="Two",
    bpm=120.0,
    ppq=480,
    sample_rate=44100,
    clips=[
      @timeline.Clip::new(
        "mel",
        @timeline.ClipData::Notes([
          edit_note(0, 480, 72, 96),
          edit_note(480, 480, 76, 90),
        ]),
      ),
      @timeline.Clip::new(
        "other",
        @timeline.ClipData::Notes([edit_note(0, 480, 65, 80)]),
      ),
    ],
    tracks=[
      @timeline.Track::new(
        name="A",
        instrument="sine",
        volume=1.0,
        pan=0.0,
        placements=[@timeline.Placement::new(clip="mel", start=0, repeat=1)],
        automation=[],
      ),
      @timeline.Track::new(
        name="B",
        instrument="square",
        volume=0.5,
        pan=0.0,
        placements=[
          @timeline.Placement::new(clip="mel", start=1920, repeat=1),
          @timeline.Placement::new(clip="other", start=3840, repeat=1),
        ],
        automation=[],
      ),
    ],
  )
  let left = @timeline.split_clip(p, "mel", 240, "melL", "melR")
  @debug.assert_eq(@timeline.find_clip(left, "melL").id, "melL")
  @debug.assert_eq(@timeline.find_clip(left, "melR").id, "melR")
  let varied = @timeline.vary_placement(p, 0, 0, "melV")
  @debug.assert_eq(varied.clips.length(), 3)
  @debug.assert_eq(
    @timeline.project_to_json(varied).contains("\"clip\":\"melV\""),
    true,
  )
}
