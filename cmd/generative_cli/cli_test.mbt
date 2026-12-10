///|
/// Tests for generative_cli with injected IO (no file system).

///|
fn good_input() -> String {
  "{\"format\":\"dawapp-playground/generative\",\"title\":\"Demo\",\"bpm\":120,\"phrases\":{\"A\":[[{\"note\":\"C5\",\"len\":8}]]},\"arrangement\":[\"A\"],\"harmony\":[{\"root\":\"C\",\"quality\":\"Major\"}]}"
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
test "generative_cli success" {
  let code = @generative_cli.run(
    ["songs/demo.json", "out"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(code, 0)
}

///|
test "generative_cli usage, unreadable and invalid input" {
  let usage = @generative_cli.run(
    ["only"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(usage, 2)
  let unreadable = @generative_cli.run(
    ["x.json", "out"],
    read_string=fn(_) { Err("nope") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(unreadable, 1)
  let invalid = @generative_cli.run(
    ["x.json", "out"],
    read_string=fn(_) { Ok("not a valid file at all") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(invalid, 1)
}

///|
test "generative_cli stem_of" {
  @debug.assert_eq(@generative_cli.stem_of("a/b/song.json"), "song")
  @debug.assert_eq(@generative_cli.stem_of("noext"), "noext")
}

///|
test "generative_cli write failures" {
  let bytes_fail = @generative_cli.run(
    ["in.json", "out"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=fn(_, _) { Err("disk full") },
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(bytes_fail, 1)
  let string_fail = @generative_cli.run(
    ["in.json", "out"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=fn(_, _) { Err("disk full") },
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(string_fail, 1)
}

///|
test "generative_cli error labels" {
  @debug.assert_eq(
    @generative_cli.error_label(@generative.GenError::MissingField("x")),
    "MissingField(x)",
  )
}

///|
test "generative_cli midi write failure" {
  let code = @generative_cli.run(
    ["in.json", "out"],
    read_string=fn(_) { Ok(good_input()) },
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
  @debug.assert_eq(code, 1)
}

///|
test "generative_cli more error labels" {
  @debug.assert_eq(
    @generative_cli.error_label(@generative.GenError::WrongType("x")),
    "WrongType(x)",
  )
}
