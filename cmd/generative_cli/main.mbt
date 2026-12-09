///|
/// generative_cli: render a tracker song file to WAV/MIDI/MusicXML.
/// Usage: generative_cli <project.json> <output-dir>
/// Thin native-only entry point (the tested-CLI pattern lives in
/// cmd/timeline_cli; this main follows the same shape without
/// injected IO).
fn stem_of(path : String) -> String {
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
fn main {
  let args = @env.args()[1:].to_owned()
  if args.length() != 2 {
    eprintln("usage: generative_cli <project.json> <output-dir>")
    @env.exit(2)
  }
  let input = args[0]
  let outdir = args[1]
  let text = try @fs.read_file_to_string(input) catch {
    _ => {
      eprintln("cannot read \{input}")
      @env.exit(1)
    }
  } noraise {
    v => v
  }
  let song = try @generative.parse_project(text) catch {
    _ => {
      eprintln("invalid generative project: \{input}")
      @env.exit(1)
    }
  } noraise {
    v => v
  }
  let stem = stem_of(input)
  let wav = try @generative.render_wav(song) catch {
    _ => {
      eprintln("render failed")
      @env.exit(1)
    }
  } noraise {
    v => v
  }
  try @fs.write_bytes_to_file("\{outdir}/\{stem}.wav", wav) catch {
    _ => {
      eprintln("cannot write wav")
      @env.exit(1)
    }
  } noraise {
    _ => ()
  }
  let mid = try @generative.export_midi(song) catch {
    _ => {
      eprintln("midi export failed")
      @env.exit(1)
    }
  } noraise {
    v => v
  }
  try @fs.write_bytes_to_file("\{outdir}/\{stem}.mid", mid) catch {
    _ => {
      eprintln("cannot write midi")
      @env.exit(1)
    }
  } noraise {
    _ => ()
  }
  try
    @fs.write_string_to_file(
      "\{outdir}/\{stem}.xml",
      @generative.to_musicxml(song),
    )
  catch {
    _ => {
      eprintln("cannot write musicxml")
      @env.exit(1)
    }
  } noraise {
    _ => ()
  }
  println("wrote \{outdir}/\{stem}.wav, \{stem}.mid, \{stem}.xml")
}
