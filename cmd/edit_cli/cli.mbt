///|
/// Worked example for the Phase 2 editing operations: apply a
/// fixed, documented edit script to the timeline Sakura project
/// and write the edited project plus its renders.
///
/// The edit script (all operations from timeline/edit.mbt):
/// 1. vary_placement: the SECOND placement of phraseY on the
///    melody track (track 0, placement index 5) is forked into a
///    new clip "phraseY-varied" (copy-on-write). The first
///    phraseY keeps sharing the original clip.
/// 2. transpose_clip: only the varied copy is transposed +2
///    semitones (a whole step up).
/// 3. humanize_project: the whole project is humanized with
///    max_offset 12 ticks and seed 42 (deterministic).
///
/// Usage: edit_cli <project.json> <edited.json> <output-dir>
/// Writes <edited.json> and <output-dir>/sakura-edited.wav/.mid/.xml
/// (the stem comes from <edited.json>).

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
/// File name without directory and without extension.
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
/// The sample file a project needs, if any (first sample clip).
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
/// Apply the documented edit script to a parsed project.
pub fn apply_edits(
  project : @timeline.Project,
) -> @timeline.Project raise @timeline.TimelineError {
  let varied = @timeline.vary_placement(project, 0, 5, "phraseY-varied")
  let transposed = @timeline.transpose_clip(varied, "phraseY-varied", 2)
  @timeline.humanize_project(transposed, 12, 42)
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
) -> Int32 {
  if args.length() != 3 {
    err("usage: edit_cli <project.json> <edited.json> <output-dir>")
    return 2
  }
  let input = args[0]
  let edited_path = args[1]
  let outdir = args[2]
  let text = match read_string(input) {
    Ok(t) => t
    Err(e) => {
      err("cannot read \{input}: \{e}")
      return 1
    }
  }
  let project = try @timeline.parse_project(text) catch {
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
    Some(file) =>
      match read_bytes(dir_of(input) + file) {
        Ok(b) => sample_bytes = b
        Err(e) => {
          err("cannot read sample \{file}: \{e}")
          return 1
        }
      }
    None => ()
  }
  let edited = try apply_edits(project) catch {
    e => {
      err("edit failed: " + error_label(e))
      return 1
    }
  } noraise {
    v => v
  }
  match write_string(edited_path, @timeline.project_to_json(edited)) {
    Ok(_) => ()
    Err(e) => {
      err("cannot write edited project: " + e)
      return 1
    }
  }
  let stem = stem_of(edited_path)
  let (wav, mid, xml) = try
    (
      @timeline.render_wav(edited, sample_bytes),
      @timeline.export_midi(edited),
      @timeline.to_musicxml(edited),
    )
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
  out(
    "wrote \{edited_path} and \{outdir}/\{stem}.wav, \{stem}.mid, \{stem}.xml",
  )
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
