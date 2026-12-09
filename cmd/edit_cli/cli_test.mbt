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
