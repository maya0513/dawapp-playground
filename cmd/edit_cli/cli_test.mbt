///|
/// Tests for edit_cli with injected IO (no file system).

///|
fn sakura_like_json() -> String {
  // One clip placed seven times on track 0: placement index 5
  // exists, as the edit script requires.
  "{\"format\":\"dawapp-playground/timeline\",\"title\":\"Demo\",\"bpm\":120,\"clips\":[{\"id\":\"phraseY\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"Melody\",\"instrument\":\"triangle\",\"volume\":0.8,\"pan\":0.0,\"placements\":[{\"clip\":\"phraseY\",\"start\":0},{\"clip\":\"phraseY\",\"start\":1920},{\"clip\":\"phraseY\",\"start\":3840},{\"clip\":\"phraseY\",\"start\":5760},{\"clip\":\"phraseY\",\"start\":7680},{\"clip\":\"phraseY\",\"start\":9600},{\"clip\":\"phraseY\",\"start\":11520}]}]}"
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
test "edit_cli success writes a varied, transposed copy" {
  let mut written = ""
  let code = @edit_cli.run(
    ["in.json", "sakura-edited.json", "out"],
    read_string=fn(_) { Ok(sakura_like_json()) },
    read_bytes=ok_bytes,
    write_string=fn(path, text) {
      if path == "sakura-edited.json" {
        written = text
      }
      Ok(())
    },
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(code, 0)
  @debug.assert_eq(written.contains("phraseY-varied"), true)
  // The varied copy was transposed +2: pitch 74 appears.
  @debug.assert_eq(written.contains("74"), true)
}

///|
test "edit_cli usage and io errors" {
  let usage = @edit_cli.run(
    ["only-one"],
    read_string=fn(_) { Ok(sakura_like_json()) },
    read_bytes=ok_bytes,
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(usage, 2)
  let unreadable = @edit_cli.run(
    ["in.json", "e.json", "out"],
    read_string=fn(_) { Err("nope") },
    read_bytes=ok_bytes,
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(unreadable, 1)
  let invalid = @edit_cli.run(
    ["in.json", "e.json", "out"],
    read_string=fn(_) { Ok("{not json") },
    read_bytes=ok_bytes,
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(invalid, 1)
}

///|
test "edit_cli helpers" {
  @debug.assert_eq(@edit_cli.dir_of("a/b/c.json"), "a/b/")
  @debug.assert_eq(@edit_cli.dir_of("c.json"), "")
  @debug.assert_eq(@edit_cli.stem_of("a/b/sakura-edited.json"), "sakura-edited")
  @debug.assert_eq(@edit_cli.stem_of("noext"), "noext")
}

///|
test "edit_cli error labels" {
  @debug.assert_eq(
    @edit_cli.error_label(@timeline.TimelineError::MissingField("x")),
    "MissingField(x)",
  )
}

///|
test "edit_cli reads the sample file when the project has one" {
  let with_sample = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"Demo\",\"bpm\":120,\"clips\":[{\"id\":\"phraseY\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]},{\"id\":\"fin\",\"kind\":\"sample\",\"file\":\"fin.wav\",\"duration\":480}],\"tracks\":[{\"name\":\"Melody\",\"instrument\":\"triangle\",\"volume\":0.8,\"pan\":0.0,\"placements\":[{\"clip\":\"phraseY\",\"start\":0},{\"clip\":\"phraseY\",\"start\":1920},{\"clip\":\"phraseY\",\"start\":3840},{\"clip\":\"phraseY\",\"start\":5760},{\"clip\":\"phraseY\",\"start\":7680},{\"clip\":\"phraseY\",\"start\":9600},{\"clip\":\"phraseY\",\"start\":11520},{\"clip\":\"fin\",\"start\":13000}]}]}"
  let mut sample_path = ""
  let code = @edit_cli.run(
    ["dir/in.json", "edited.json", "out"],
    read_string=fn(_) { Ok(with_sample) },
    read_bytes=fn(path) {
      sample_path = path
      Ok(Bytes::from_array([]))
    },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(code, 0)
  @debug.assert_eq(sample_path, "dir/fin.wav")
  // And a missing sample file is an error.
  let missing = @edit_cli.run(
    ["dir/in.json", "edited.json", "out"],
    read_string=fn(_) { Ok(with_sample) },
    read_bytes=fn(_) { Err("gone") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(missing, 1)
}

///|
test "edit_cli write failures" {
  let edited_fail = @edit_cli.run(
    ["in.json", "edited.json", "out"],
    read_string=fn(_) { Ok(sakura_like_json()) },
    read_bytes=ok_bytes,
    write_string=fn(_, _) { Err("disk full") },
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(edited_fail, 1)
  let bytes_fail = @edit_cli.run(
    ["in.json", "edited.json", "out"],
    read_string=fn(_) { Ok(sakura_like_json()) },
    read_bytes=ok_bytes,
    write_string=ok_write_string,
    write_bytes=fn(_, _) { Err("disk full") },
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(bytes_fail, 1)
}

///|
test "edit_cli edit failure and later write failures" {
  // Parses fine but has too few placements for the edit script.
  let few = "{\"format\":\"dawapp-playground/timeline\",\"title\":\"Demo\",\"bpm\":120,\"clips\":[{\"id\":\"phraseY\",\"kind\":\"notes\",\"notes\":[{\"start\":0,\"duration\":480,\"pitch\":72,\"velocity\":96}]}],\"tracks\":[{\"name\":\"Melody\",\"instrument\":\"triangle\",\"volume\":0.8,\"pan\":0.0,\"placements\":[{\"clip\":\"phraseY\",\"start\":0}]}]}"
  let edit_fail = @edit_cli.run(
    ["in.json", "edited.json", "out"],
    read_string=fn(_) { Ok(few) },
    read_bytes=ok_bytes,
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(edit_fail, 1)
  // MIDI write fails (WAV write succeeds).
  let mid_fail = @edit_cli.run(
    ["in.json", "edited.json", "out"],
    read_string=fn(_) { Ok(sakura_like_json()) },
    read_bytes=ok_bytes,
    write_string=ok_write_string,
    write_bytes=fn(path, _) {
      if path.has_suffix(".mid") {
        Err("disk full")
      } else {
        Ok(())
      }
    },
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(mid_fail, 1)
  // MusicXML write fails (edited JSON write succeeds).
  let xml_fail = @edit_cli.run(
    ["in.json", "edited.json", "out"],
    read_string=fn(_) { Ok(sakura_like_json()) },
    read_bytes=ok_bytes,
    write_string=fn(path, _) {
      if path.has_suffix(".xml") {
        Err("disk full")
      } else {
        Ok(())
      }
    },
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(xml_fail, 1)
  @debug.assert_eq(
    @edit_cli.error_label(@timeline.TimelineError::WrongType("x")),
    "WrongType(x)",
  )
}
