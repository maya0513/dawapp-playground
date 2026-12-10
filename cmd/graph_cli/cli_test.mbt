///|
/// Tests for graph_cli with injected IO (no file system).

///|
fn good_input() -> String {
  "{\"format\":\"dawapp-playground/graph\",\"title\":\"Demo\",\"bpm\":120,\"sampleRate\":44100,\"nodes\":[{\"id\":\"seq\",\"type\":\"sequencer\",\"channel\":0,\"notes\":[{\"start\":0.0,\"duration\":1.0,\"pitch\":72,\"velocity\":96}]},{\"id\":\"osc\",\"type\":\"osc\",\"waveform\":\"sine\"},{\"id\":\"out\",\"type\":\"output\"}],\"connections\":[{\"from\":\"seq\",\"to\":\"osc\"},{\"from\":\"osc\",\"to\":\"out\"}]}"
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
test "graph_cli success" {
  let code = @graph_cli.run(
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
test "graph_cli usage, unreadable and invalid input" {
  let usage = @graph_cli.run(
    ["only"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(usage, 2)
  let unreadable = @graph_cli.run(
    ["x.json", "out"],
    read_string=fn(_) { Err("nope") },
    write_string=ok_write_string,
    write_bytes=ok_write_bytes,
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(unreadable, 1)
  let invalid = @graph_cli.run(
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
test "graph_cli stem_of" {
  @debug.assert_eq(@graph_cli.stem_of("a/b/song.json"), "song")
  @debug.assert_eq(@graph_cli.stem_of("noext"), "noext")
}

///|
test "graph_cli write failures" {
  let bytes_fail = @graph_cli.run(
    ["in.json", "out"],
    read_string=fn(_) { Ok(good_input()) },
    write_string=ok_write_string,
    write_bytes=fn(_, _) { Err("disk full") },
    out=fn(_) { () },
    err=fn(_) { () },
  )
  @debug.assert_eq(bytes_fail, 1)
  let string_fail = @graph_cli.run(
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
test "graph_cli error labels" {
  @debug.assert_eq(
    @graph_cli.error_label(@graph.GraphError::MissingField("x")),
    "MissingField(x)",
  )
}

///|
test "graph_cli midi write failure" {
  let code = @graph_cli.run(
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
test "graph_cli more error labels" {
  @debug.assert_eq(
    @graph_cli.error_label(@graph.GraphError::MidiFailed("x")),
    "MidiFailed(x)",
  )
}
