///|
/// Command line interface. Subcommands:
///   daw lint <file.daw>
///   daw render <file.daw> <out.wav>
///   daw export-midi <file.daw> <out.mid>
///   daw export-musicxml <file.daw> <out.xml>
///   daw export-dawproject <file.daw> <out.dawproject>
///   daw import-midi <file.mid> <out.daw>
///   daw import-musicxml <file.xml|file.mxl> <out.daw>
///   daw import-dawproject <file.dawproject> <out.daw>
///   daw catalog
///   daw counterexamples
///   daw score-compose <file.daw> <beats>
///   daw score-edit <before.daw> <after.daw>
/// File access is injected so the logic is testable; main.mbt
/// wires it to the real file system.

///|
pub fn run(
  args : Array[String],
  read_string~ : (String) -> Result[String, String],
  read_bytes~ : (String) -> Result[Bytes, String],
  write_string~ : (String, String) -> Result[Unit, String],
  write_bytes~ : (String, Bytes) -> Result[Unit, String],
  out~ : (String) -> Unit,
  err~ : (String) -> Unit,
) -> Int32 {
  if args.length() == 0 {
    err(
      "usage: daw <lint|render|export-midi|export-musicxml|export-dawproject|import-midi|import-musicxml|import-dawproject|catalog|counterexamples|score-compose|score-edit> ...",
    )
    return 2
  }
  match args[0] {
    "catalog" => {
      out(@catalog.report())
      0
    }
    "counterexamples" => {
      out(@counterexamples.report())
      0
    }
    "lint" =>
      with_project(args, read_string, err, fn(project, diagnostics) {
        for d in diagnostics {
          out(d)
        }
        out(
          "notes=\{project.notes.length()} entities=\{project.entities.length()} planes=\{project.planes_used().length()} diagnostics=\{diagnostics.length()}",
        )
        if diagnostics.length() == 0 {
          0
        } else {
          1
        }
      })
    "render" =>
      with_project(args, read_string, err, fn(project, _) {
        if args.length() < 3 {
          err("usage: daw render <file.daw> <out.wav>")
          2
        } else {
          match
            write_bytes(
              args[2],
              @render.render_wav(project, @render.default_config()),
            ) {
            Ok(_) => {
              out("wrote \{args[2]}")
              0
            }
            Err(e) => {
              err(e)
              1
            }
          }
        }
      })
    "export-midi" =>
      with_project(args, read_string, err, fn(project, _) {
        if args.length() < 3 {
          err("usage: daw export-midi <file.daw> <out.mid>")
          2
        } else {
          let (bytes, report) = @convert.export_smf(project)
          out(report.to_string())
          match write_bytes(args[2], bytes) {
            Ok(_) => 0
            Err(e) => {
              err(e)
              1
            }
          }
        }
      })
    "export-musicxml" =>
      with_project(args, read_string, err, fn(project, _) {
        if args.length() < 3 {
          err("usage: daw export-musicxml <file.daw> <out.xml>")
          2
        } else {
          let (xml, report) = @convert.export_musicxml(project)
          out(report.to_string())
          match write_string(args[2], xml) {
            Ok(_) => 0
            Err(e) => {
              err(e)
              1
            }
          }
        }
      })
    "export-dawproject" =>
      with_project(args, read_string, err, fn(project, _) {
        if args.length() < 3 {
          err("usage: daw export-dawproject <file.daw> <out.dawproject>")
          2
        } else {
          let (bytes, report) = @convert.export_dawproject(project)
          out(report.to_string())
          match write_bytes(args[2], bytes) {
            Ok(_) => 0
            Err(e) => {
              err(e)
              1
            }
          }
        }
      })
    "import-dawproject" =>
      if args.length() < 3 {
        err("usage: daw import-dawproject <file.dawproject> <out.daw>")
        2
      } else {
        match read_bytes(args[1]) {
          Ok(bytes) => {
            let (project, report) = @convert.import_dawproject(bytes)
            out(report.to_string())
            match write_string(args[2], @markup.to_markup(project)) {
              Ok(_) => 0
              Err(e) => {
                err(e)
                1
              }
            }
          }
          Err(e) => {
            err(e)
            1
          }
        }
      }
    "import-musicxml" =>
      if args.length() < 3 {
        err("usage: daw import-musicxml <file.xml|file.mxl> <out.daw>")
        2
      } else {
        match read_bytes(args[1]) {
          Ok(bytes) => {
            let (project, report) = @convert.import_musicxml_bytes(bytes)
            out(report.to_string())
            match write_string(args[2], @markup.to_markup(project)) {
              Ok(_) => 0
              Err(e) => {
                err(e)
                1
              }
            }
          }
          Err(e) => {
            err(e)
            1
          }
        }
      }
    "import-midi" =>
      if args.length() < 3 {
        err("usage: daw import-midi <file.mid> <out.daw>")
        2
      } else {
        match read_bytes(args[1]) {
          Ok(bytes) => {
            let (project, report) = @convert.import_smf(bytes)
            out(report.to_string())
            match write_string(args[2], @markup.to_markup(project)) {
              Ok(_) => 0
              Err(e) => {
                err(e)
                1
              }
            }
          }
          Err(e) => {
            err(e)
            1
          }
        }
      }
    "score-compose" =>
      if args.length() < 3 {
        err("usage: daw score-compose <file.daw> <beats>")
        2
      } else {
        match read_string(args[1]) {
          Ok(text) => {
            let beats = match @ir.parse_double(args[2]) {
              Some(v) => v
              None => 0.0
            }
            let score = @llm.score_composition(text, beats)
            out(@llm.score_to_string(score))
            if score.ok {
              0
            } else {
              1
            }
          }
          Err(e) => {
            err(e)
            1
          }
        }
      }
    "score-edit" =>
      if args.length() < 3 {
        err("usage: daw score-edit <before.daw> <after.daw>")
        2
      } else {
        match (read_string(args[1]), read_string(args[2])) {
          (Ok(before), Ok(after)) => {
            let score = @llm.score_last_note_edit(before, after)
            out(@llm.score_to_string(score))
            if score.ok {
              0
            } else {
              1
            }
          }
          _ => {
            err("could not read input")
            1
          }
        }
      }
    other => {
      err("unknown subcommand \{other}")
      2
    }
  }
}

///|
fn with_project(
  args : Array[String],
  read_string : (String) -> Result[String, String],
  err : (String) -> Unit,
  body : (@ir.Project, Array[String]) -> Int32,
) -> Int32 {
  if args.length() < 2 {
    err("missing input file")
    return 2
  }
  match read_string(args[1]) {
    Ok(text) => {
      let result = @markup.parse(text)
      body(result.project, result.diagnostics)
    }
    Err(e) => {
      err(e)
      1
    }
  }
}
