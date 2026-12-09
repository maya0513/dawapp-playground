///|
/// timeline_cli entry point. All logic lives in cli.mbt; this
/// only wires it to the real file system and standard streams.
fn main {
  let args = @env.args()[1:].to_owned()
  let code = run(
    args,
    read_string=fn(path) {
      Ok(@fs.read_file_to_string(path)) catch {
        _ => Err("I/O error")
      }
    },
    read_bytes=fn(path) {
      Ok(@fs.read_file_to_bytes(path)) catch {
        _ => Err("I/O error")
      }
    },
    write_string=fn(path, text) {
      Ok(@fs.write_string_to_file(path, text)) catch {
        _ => Err("I/O error")
      }
    },
    write_bytes=fn(path, bytes) {
      Ok(@fs.write_bytes_to_file(path, bytes)) catch {
        _ => Err("I/O error")
      }
    },
    out=fn(line) { println(line) },
    err=fn(line) { eprintln(line) },
  )
  if code != 0 {
    @env.exit(code)
  }
}
