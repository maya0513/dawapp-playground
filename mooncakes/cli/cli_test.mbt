///|
fn run_cli(args : Array[String]) -> (Int32, Array[String]) {
  let lines : Array[String] = []
  let piece = "title T\nbpm 120\ntrack Melody instrument=piano\nnote C4 at=0 dur=4\n"
  let code = @cli.run(
    args,
    read_string=fn(path) {
      if path == "piece.xml" {
        Ok(
          "<score-partwise><part-list><score-part id=\"P1\">" +
          "<part-name>Main</part-name></score-part></part-list>" +
          "<part id=\"P1\"><measure number=\"1\">" +
          "<note><pitch><step>C</step><octave>4</octave></pitch>" +
          "<duration>480</duration></note></measure></part></score-partwise>",
        )
      } else if path == "piece.daw" || path == "before.daw" {
        Ok(piece)
      } else if path == "after.daw" {
        Ok("title T\nbpm 120\nnote D4 at=0 dur=4\n")
      } else {
        Err("no such file")
      }
    },
    read_bytes=fn(_) { Err("no such file") },
    write_string=fn(_, _) { Ok(()) },
    write_bytes=fn(_, _) { Ok(()) },
    out=fn(line) { lines.push(line) },
    err=fn(line) { lines.push("err: " + line) },
  )
  (code, lines)
}

///|
test "cli subcommands" {
  @debug.assert_eq(run_cli(["catalog"]).0, 0)
  @debug.assert_eq(run_cli(["counterexamples"]).0, 0)
  @debug.assert_eq(run_cli(["lint", "piece.daw"]).0, 0)
  @debug.assert_eq(run_cli(["lint", "missing.daw"]).0, 1)
  @debug.assert_eq(run_cli(["lint"]).0, 2)
  @debug.assert_eq(run_cli(["render", "piece.daw", "out.wav"]).0, 0)
  @debug.assert_eq(run_cli(["render", "piece.daw"]).0, 2)
  @debug.assert_eq(run_cli(["export-midi", "piece.daw", "out.mid"]).0, 0)
  @debug.assert_eq(run_cli(["export-midi", "piece.daw"]).0, 2)
  @debug.assert_eq(run_cli(["export-musicxml", "piece.daw", "out.xml"]).0, 0)
  @debug.assert_eq(run_cli(["export-musicxml", "piece.daw"]).0, 2)
  @debug.assert_eq(
    run_cli(["export-dawproject", "piece.daw", "out.dawproject"]).0,
    0,
  )
  @debug.assert_eq(run_cli(["export-dawproject", "piece.daw"]).0, 2)
  @debug.assert_eq(
    run_cli(["import-dawproject", "x.dawproject", "out.daw"]).0,
    1,
  )
  @debug.assert_eq(run_cli(["import-dawproject", "x.dawproject"]).0, 2)
  @debug.assert_eq(run_cli(["import-midi", "x.mid", "out.daw"]).0, 1)
  @debug.assert_eq(run_cli(["import-musicxml", "piece.xml", "out.daw"]).0, 0)
  @debug.assert_eq(run_cli(["import-musicxml", "missing.xml", "out.daw"]).0, 1)
  @debug.assert_eq(run_cli(["import-musicxml", "piece.xml"]).0, 2)
  @debug.assert_eq(run_cli(["import-midi", "x.mid"]).0, 2)
  @debug.assert_eq(run_cli(["score-compose", "piece.daw", "4"]).0, 0)
  @debug.assert_eq(run_cli(["score-compose", "piece.daw"]).0, 2)
  @debug.assert_eq(run_cli(["score-compose", "missing.daw", "4"]).0, 1)
  @debug.assert_eq(run_cli(["score-edit", "before.daw", "after.daw"]).0, 0)
  @debug.assert_eq(run_cli(["score-edit", "before.daw"]).0, 2)
  @debug.assert_eq(run_cli(["score-edit", "missing.daw", "after.daw"]).0, 1)
  @debug.assert_eq(run_cli(["bogus"]).0, 2)
  @debug.assert_eq(run_cli([]).0, 2)
}

///|
test "cli error branches" {
  let lines : Array[String] = []
  let piece = "title T\nnote C4 at=0 dur=0\n"
  let (midi_bytes, _) = @convert.export_smf(
    @markup.parse("title T\nnote C4 at=0 dur=1\n").project,
  )
  let run_it = fn(args : Array[String]) {
    @cli.run(
      args,
      read_string=fn(_) { Ok(piece) },
      read_bytes=fn(_) { Ok(midi_bytes) },
      write_string=fn(_, _) { Err("disk full") },
      write_bytes=fn(_, _) { Err("disk full") },
      out=fn(line) { lines.push(line) },
      err=fn(line) { lines.push(line) },
    )
  }
  @debug.assert_eq(run_it(["lint", "piece.daw"]), 1)
  @debug.assert_eq(run_it(["render", "piece.daw", "out.wav"]), 1)
  @debug.assert_eq(run_it(["export-midi", "piece.daw", "out.mid"]), 1)
  @debug.assert_eq(run_it(["export-musicxml", "piece.daw", "out.xml"]), 1)
  @debug.assert_eq(
    run_it(["export-dawproject", "piece.daw", "out.dawproject"]),
    1,
  )
  @debug.assert_eq(run_it(["import-dawproject", "x.dawproject", "out.daw"]), 1)
  @debug.assert_eq(run_it(["import-midi", "x.mid", "out.daw"]), 1)
  @debug.assert_eq(run_it(["import-musicxml", "piece.xml", "out.daw"]), 1)
  @debug.assert_eq(run_it(["score-compose", "piece.daw", "soon"]), 1)
}

///|
test "cli import-midi success and score-edit failure" {
  let lines : Array[String] = []
  let (midi_bytes, _) = @convert.export_smf(
    @markup.parse("title T\nnote C4 at=0 dur=1\n").project,
  )
  let code = @cli.run(
    ["import-midi", "in.mid", "out.daw"],
    read_string=fn(_) { Err("unused") },
    read_bytes=fn(_) { Ok(midi_bytes) },
    write_string=fn(_, _) { Ok(()) },
    write_bytes=fn(_, _) { Ok(()) },
    out=fn(line) { lines.push(line) },
    err=fn(line) { lines.push(line) },
  )
  @debug.assert_eq(code, 0)
  // An edit that does not raise the last note fails scoring.
  @debug.assert_eq(run_cli(["score-edit", "before.daw", "before.daw"]).0, 1)
  @debug.assert_eq(run_cli(["score-compose", "piece.daw", "8"]).0, 1)
}

///|
test "cli import-dawproject success" {
  let lines : Array[String] = []
  let (bytes, _) = @convert.export_dawproject(
    @markup.parse("title T\nnote C4 at=0 dur=1\n").project,
  )
  let code = @cli.run(
    ["import-dawproject", "in.dawproject", "out.daw"],
    read_string=fn(_) { Err("unused") },
    read_bytes=fn(_) { Ok(bytes) },
    write_string=fn(_, _) { Ok(()) },
    write_bytes=fn(_, _) { Ok(()) },
    out=fn(line) { lines.push(line) },
    err=fn(line) { lines.push(line) },
  )
  @debug.assert_eq(code, 0)
}
