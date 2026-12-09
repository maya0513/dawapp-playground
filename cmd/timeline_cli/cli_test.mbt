///|
fn good_json() -> String {
  "{\"format\":\"dawapp-playground/timeline\",\"title\":\"Demo\",\"bpm\":120,\"clips\":[{\"id\":\"mel\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"Melody\",\"instrument\":\"triangle\",\"volume\":0.8,\"pan\":0.0,\"placements\":[{\"clip\":\"mel\",\"start\":0}]}]}"
}

///|
fn sample_json() -> String {
  "{\"format\":\"dawapp-playground/timeline\",\"title\":\"Demo\",\"bpm\":120,\"clips\":[{\"id\":\"loop\",\"kind\":\"sample\",\"file\":\"s.wav\",\"duration\":480}],\"tracks\":[{\"name\":\"S\",\"instrument\":\"sine\",\"volume\":0.8,\"pan\":0.0,\"placements\":[{\"clip\":\"loop\",\"start\":0}]}]}"
}

///|
fn ok_string(_path : String) -> Result[String, String] {
  Ok(good_json())
}

///|
fn run_with(
  read_string : (String) -> Result[String, String],
  read_bytes : (String) -> Result[Bytes, String],
  write_string : (String, String) -> Result[Unit, String],
  write_bytes : (String, Bytes) -> Result[Unit, String],
) -> Int32 {
  @timeline_cli.run(
    ["songs/demo.json", "out"],
    read_string~,
    read_bytes~,
    write_string~,
    write_bytes~,
    out=fn(_) { () },
    err=fn(_) { () },
  )
}

///|
fn ok_bytes(_path : String) -> Result[Bytes, String] {
  let empty : Array[Byte] = []
  Ok(Bytes::from_array(empty[:]))
}

///|
fn ok_write_string(_path : String, _text : String) -> Result[Unit, String] {
  Ok(())
}

///|
fn ok_write_bytes(_path : String, _data : Bytes) -> Result[Unit, String] {
  Ok(())
}

///|
test "path helpers" {
  @debug.assert_eq(@timeline_cli.dir_of("a/b/c.json"), "a/b/")
  @debug.assert_eq(@timeline_cli.dir_of("c.json"), "")
  @debug.assert_eq(@timeline_cli.stem_of("a/b/sakura.json"), "sakura")
  @debug.assert_eq(@timeline_cli.stem_of("sakura"), "sakura")
  @debug.assert_eq(@timeline_cli.stem_of("a.b/c"), "c")
}

///|
test "error labels" {
  @debug.assert_eq(
    @timeline_cli.error_label(@timeline.TimelineError::InvalidJson("x")),
    "InvalidJson",
  )
  @debug.assert_eq(
    @timeline_cli.error_label(@timeline.TimelineError::MissingField("bpm")),
    "MissingField(bpm)",
  )
  @debug.assert_eq(
    @timeline_cli.error_label(@timeline.TimelineError::WrongType("note")),
    "WrongType(note)",
  )
  @debug.assert_eq(
    @timeline_cli.error_label(
      @timeline.TimelineError::InvalidValue(name="bpm", value="x"),
    ),
    "InvalidValue(bpm)",
  )
  @debug.assert_eq(
    @timeline_cli.error_label(@timeline.TimelineError::UnknownClip("c")),
    "UnknownClip(c)",
  )
  @debug.assert_eq(
    @timeline_cli.error_label(@timeline.TimelineError::AudioFailed("a")),
    "AudioFailed(a)",
  )
  @debug.assert_eq(
    @timeline_cli.error_label(@timeline.TimelineError::MidiFailed("m")),
    "MidiFailed(m)",
  )
}

///|
test "sample_file_of" {
  let p = @timeline.parse_project(sample_json())
  @debug.assert_eq(@timeline_cli.sample_file_of(p), Some("s.wav"))
  let p2 = @timeline.parse_project(good_json())
  @debug.assert_eq(@timeline_cli.sample_file_of(p2), None)
}

///|
test "run success without sample" {
  @debug.assert_eq(
    run_with(ok_string, ok_bytes, ok_write_string, ok_write_bytes),
    0,
  )
}

///|
test "run success with sample" {
  let wav = @timeline.render_wav(
    @timeline.parse_project(good_json()),
    Bytes::from_array(([] : Array[Byte])[:]),
  )
  let code = @timeline_cli.run(
    ["demo.json", "out"],
    read_string=fn(_) { Ok(sample_json()) },
    read_bytes=fn(_) { Ok(wav) },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(code, 0)
}

///|
test "run usage error" {
  let code = @timeline_cli.run(
    ["only-one"],
    read_string=ok_string,
    read_bytes=ok_bytes,
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(code, 2)
}

///|
test "run read failure" {
  let code = run_with(
    fn(_) { Err("nope") },
    ok_bytes,
    ok_write_string,
    ok_write_bytes,
  )
  @debug.assert_eq(code, 1)
}

///|
test "run parse failure" {
  let code = run_with(
    fn(_) { Ok("{ not json") },
    ok_bytes,
    ok_write_string,
    ok_write_bytes,
  )
  @debug.assert_eq(code, 1)
}

///|
test "run sample read failure" {
  let code = @timeline_cli.run(
    ["demo.json", "out"],
    read_string=fn(_) { Ok(sample_json()) },
    read_bytes=fn(_) { Err("nope") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(code, 1)
}

///|
test "run export failure" {
  // sampleRate 0 parses fine but fails when the audio buffer is
  // created during rendering.
  let bad = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"B\",\"bpm\":120,\"sampleRate\":0,\"clips\":[{\"id\":\"n\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":60,\"velocity\":90}]}],\"tracks\":[{\"name\":\"T\",\"instrument\":\"sine\",\"volume\":1,\"pan\":0,\"placements\":[{\"clip\":\"n\",\"start\":0}]}]}"
  let code = run_with(
    fn(_) { Ok(bad) },
    ok_bytes,
    ok_write_string,
    ok_write_bytes,
  )
  @debug.assert_eq(code, 1)
}

///|
test "run write failures" {
  let code_wav = run_with(ok_string, ok_bytes, ok_write_string, fn(path, _) {
    if path.contains(".wav") {
      Err("disk")
    } else {
      Ok(())
    }
  })
  @debug.assert_eq(code_wav, 1)
  let code_mid = run_with(ok_string, ok_bytes, ok_write_string, fn(path, _) {
    if path.contains(".mid") {
      Err("disk")
    } else {
      Ok(())
    }
  })
  @debug.assert_eq(code_mid, 1)
  let code_xml = run_with(
    ok_string,
    ok_bytes,
    fn(_, _) { Err("disk") },
    ok_write_bytes,
  )
  @debug.assert_eq(code_xml, 1)
}
