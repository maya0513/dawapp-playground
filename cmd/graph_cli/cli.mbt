///|
/// Command line logic for the graph experiment, with all IO
/// injected so it can be tested without a file system (the same
/// shape as timeline_cli; converted in Phase 2 so the thin
/// entry point is the only untested part).
///
/// Usage: graph_cli <project.json> <output-dir>
/// Writes <output-dir>/<stem>.wav, <stem>.mid and <stem>.xml.

///|
/// File name without directory and without extension, used as
/// the output file stem.
pub fn stem_of(path : String) -> String {
  let chars = path.to_array()
  let mut start = 0
  let mut dot = -1
  for i, ch in chars {
    if ch == '/' {
      start = i + 1
      dot = -1
    } else if ch == '.' {
      dot = i
    }
  }
  let end = if dot < 0 { chars.length() } else { dot }
  path[start:end].to_owned()
}

///|
pub fn run(
  args : Array[String],
  read_string~ : (String) -> Result[String, String],
  write_string~ : (String, String) -> Result[Unit, String],
  write_bytes~ : (String, Bytes) -> Result[Unit, String],
  out~ : (String) -> Unit,
  err~ : (String) -> Unit,
) -> Int32 {
  if args.length() != 2 {
    err("usage: graph_cli <project.json> <output-dir>")
    return 2
  }
  let input = args[0]
  let outdir = args[1]
  let text = match read_string(input) {
    Ok(t) => t
    Err(e) => {
      err("cannot read \{input}: \{e}")
      return 1
    }
  }
  let song = try @graph.parse_project(text) catch {
    e => {
      err("invalid graph file: " + error_label(e))
      return 1
    }
  } noraise {
    v => v
  }
  let stem = stem_of(input)
  let xml = @graph.to_musicxml(song)
  let (wav, mid) = try
    (@graph.render_wav(song), @graph.export_midi(song))
  catch {
    e => {
      err("export failed: " + error_label(e))
      return 1
    }
  } noraise {
    v => v
  }
  match write_bytes("\{outdir}/\{stem}.wav", wav) {
    Ok(_) => ()
    Err(e) => {
      err("cannot write wav: " + e)
      return 1
    }
  }
  match write_bytes("\{outdir}/\{stem}.mid", mid) {
    Ok(_) => ()
    Err(e) => {
      err("cannot write midi: " + e)
      return 1
    }
  }
  match write_string("\{outdir}/\{stem}.xml", xml) {
    Ok(_) => ()
    Err(e) => {
      err("cannot write musicxml: " + e)
      return 1
    }
  }
  out("wrote \{outdir}/\{stem}.wav, \{stem}.mid, \{stem}.xml")
  0
}

///|
/// Short label for a graph error, for CLI messages.
pub fn error_label(e : @graph.GraphError) -> String {
  match e {
    InvalidJson(m) => "InvalidJson(" + m + ")"
    MissingField(m) => "MissingField(" + m + ")"
    WrongType(m) => "WrongType(" + m + ")"
    InvalidValue(name~, ..) => "InvalidValue(" + name + ")"
    UnknownNode(m) => "UnknownNode(" + m + ")"
    Cycle => "Cycle"
    TypeMismatch(m) => "TypeMismatch(" + m + ")"
    MissingOutput => "MissingOutput"
    AudioFailed(m) => "AudioFailed(" + m + ")"
    MidiFailed(m) => "MidiFailed(" + m + ")"
  }
}
