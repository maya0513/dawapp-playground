///|
/// Tests for score_cli with injected IO (no file system).

///|
fn good_input() -> String {
  "{\"format\":\"dawapp-playground/score\",\"title\":\"Demo\",\"bpm\":120,\"fifths\":0,\"voices\":[{\"name\":\"V\",\"instrument\":\"sine\",\"notes\":[{\"pitch\":\"C4\",\"duration\":\"1/4\"}]}],\"performance\":[]}"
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
test "score_cli success" {
  let code = @score_cli.run(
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
test "score_cli usage, unreadable and invalid input" {
  let usage = @score_cli.run(
    ["only"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(usage, 2)
  let unreadable = @score_cli.run(
    ["x.json", "out"],
    read_string=fn(_) { Err("nope") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(unreadable, 1)
  let invalid = @score_cli.run(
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
test "score_cli stem_of" {
  @debug.assert_eq(@score_cli.stem_of("a/b/song.json"), "song")
  @debug.assert_eq(@score_cli.stem_of("noext"), "noext")
}
