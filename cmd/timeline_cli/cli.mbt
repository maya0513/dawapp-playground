///|
/// Command line logic for the timeline experiment, with all IO
/// injected so it can be tested without a file system (the same
/// shape as jedf's CLI). `main` only wires this to the real FS.
///
/// Usage: timeline_cli <project.json> <output-dir>
/// Writes <output-dir>/challenge.wav, challenge.mid and
/// challenge.xml. If the project uses a sample clip, the WAV
/// file named by the clip is read from the project file's
/// directory.

///|
/// Directory part of a path ("" when there is no slash).
pub fn dir_of(path : String) -> String {
  let chars = path.to_array()
  let mut last = -1
  for i, ch in chars {
    if ch == '/' {
      last = i
    }
  }
  if last < 0 {
    ""
  } else {
    path[:last + 1].to_owned()
  }
}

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
/// The sample file a project needs, if any: the file of its
/// first sample clip.
pub fn sample_file_of(project : @timeline.Project) -> String? {
  for clip in project.clips {
    match clip.data {
      @timeline.ClipData::Sample(file~, ..) => return Some(file)
      _ => ()
    }
  }
  None
}

///|
pub fn run(
  args : Array[String],
  read_string~ : (String) -> Result[String, String],
  read_bytes~ : (String) -> Result[Bytes, String],
  write_string~ : (String, String) -> Result[Unit, String],
  write_bytes~ : (String, Bytes) -> Result[Unit, String],
  out~ : (String) -> Unit,
  err~ : (String) -> Unit,
) -> Int {
  if args.length() != 2 {
    err("usage: timeline_cli <project.json> <output-dir>")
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
  let project = try { @timeline.parse_project(text) } catch {
    e => {
      err("invalid project: " + error_label(e))
      return 1
    }
  } noraise {
    v => v
  }
  let empty : Array[Byte] = []
  let mut sample_bytes = Bytes::from_array(empty[:])
  match sample_file_of(project) {
    Some(file) => {
      match read_bytes(dir_of(input) + file) {
        Ok(b) => sample_bytes = b
        Err(e) => {
          err("cannot read sample \{file}: \{e}")
          return 1
        }
      }
    }
    None => ()
  }
  let stem = stem_of(input)
  let (wav, mid, xml) = try {
    (
      @timeline.render_wav(project, sample_bytes),
      @timeline.export_midi(project),
      @timeline.to_musicxml(project),
    )
  } catch {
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
/// Short label for a timeline error, for CLI messages.
pub fn error_label(e : @timeline.TimelineError) -> String {
  match e {
    InvalidJson(_) => "InvalidJson"
    MissingField(f) => "MissingField(" + f + ")"
    WrongType(w) => "WrongType(" + w + ")"
    InvalidValue(name~, ..) => "InvalidValue(" + name + ")"
    UnknownClip(id) => "UnknownClip(" + id + ")"
    AudioFailed(m) => "AudioFailed(" + m + ")"
    MidiFailed(m) => "MidiFailed(" + m + ")"
  }
}
