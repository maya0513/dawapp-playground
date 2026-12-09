///|
/// Tests for tracker_cli with injected IO (no file system).

///|
fn good_input() -> String {
  "title: Demo\nbpm: 120\nsteps: 8\norder: 0\n\npattern 0\nM: C4 -- -- -- -- -- -- --\nB: C3 -- -- -- -- -- -- --\n"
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
test "tracker_cli success" {
  let code = @tracker_cli.run(
    ["songs/demo.txt", "out"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(code, 0)
}

///|
test "tracker_cli usage, unreadable and invalid input" {
  let usage = @tracker_cli.run(
    ["only"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(usage, 2)
  let unreadable = @tracker_cli.run(
    ["x.txt", "out"],
    read_string=fn(_) { Err("nope") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(unreadable, 1)
  let invalid = @tracker_cli.run(
    ["x.txt", "out"],
    read_string=fn(_) { Ok("not a valid file at all") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(invalid, 1)
}

///|
test "tracker_cli stem_of" {
  @debug.assert_eq(@tracker_cli.stem_of("a/b/song.txt"), "song")
  @debug.assert_eq(@tracker_cli.stem_of("noext"), "noext")
}
