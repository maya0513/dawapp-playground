///|
/// VST3 backend for the plug-in abstraction in
/// mooncakes/plugin. Native only: the host itself is C++
/// (vst3_host.cpp) behind the narrow boundary in
/// daw_vst3.h, whose shape matches the CLAP boundary, and
/// this file is the MoonBit wrapper around it. The wrapper
/// is the CLAP wrapper with the format changed, plus
/// single-component, which CLAP has no counterpart for.
/// Latency and tail are runtime properties of the
/// instance, reported for delay compensation.
///
/// One instance, opened by path, processed offline or
/// streamed block by block for real-time playback. No GUI,
/// no scanning, no process isolation: a crashing plug-in
/// takes the host with it.

///|
#external
pub type Handle

///|
#external
priv type BufferHandle

///|
#borrow(path, plugin_id)
extern "C" fn open_ffi(path : Bytes, plugin_id : Bytes) -> Handle = "daw_vst3_open"

///|
extern "C" fn close_ffi(handle : Handle) -> Unit = "daw_vst3_close"

///|
extern "C" fn is_null_ffi(handle : Handle) -> Int32 = "daw_vst3_is_null"

///|
extern "C" fn buffer_is_null_ffi(buffer : BufferHandle) -> Int32 = "daw_vst3_is_null"

///|
extern "C" fn last_error_ffi() -> BufferHandle = "daw_vst3_last_error"

///|
extern "C" fn descriptor_ffi(handle : Handle) -> BufferHandle = "daw_vst3_descriptor"

///|
extern "C" fn param_count_ffi(handle : Handle) -> Int32 = "daw_vst3_param_count"

///|
extern "C" fn param_info_ffi(handle : Handle, index : Int32) -> BufferHandle = "daw_vst3_param_info"

///|
extern "C" fn param_value_ffi(handle : Handle, param_id : UInt32) -> Double = "daw_vst3_param_value"

///|
extern "C" fn param_set_ffi(
  handle : Handle,
  param_id : UInt32,
  value : Double,
) -> Int32 = "daw_vst3_param_set"

///|
extern "C" fn state_save_ffi(handle : Handle) -> BufferHandle = "daw_vst3_state_save"

///|
#borrow(data)
extern "C" fn state_load_ffi(
  handle : Handle,
  data : Bytes,
  length : Int32,
) -> Int32 = "daw_vst3_state_load"

///|
extern "C" fn stream_start_ffi(
  handle : Handle,
  sample_rate : Int32,
  block_frames : Int32,
) -> Int32 = "daw_vst3_stream_start"

///|
#borrow(events, input)
extern "C" fn stream_process_ffi(
  handle : Handle,
  events : Bytes,
  events_length : Int32,
  input : Bytes,
  input_length : Int32,
  frames : Int32,
) -> BufferHandle = "daw_vst3_stream_process"

///|
extern "C" fn stream_stop_ffi(handle : Handle) -> Unit = "daw_vst3_stream_stop"

///|
#borrow(events, input)
extern "C" fn render_ffi(
  handle : Handle,
  events : Bytes,
  events_length : Int32,
  input : Bytes,
  input_length : Int32,
  frames : Int32,
  sample_rate : Int32,
  block_frames : Int32,
) -> BufferHandle = "daw_vst3_render"

///|
extern "C" fn buffer_length_ffi(buffer : BufferHandle) -> Int32 = "daw_vst3_buffer_length"

///|
#borrow(dest)
extern "C" fn buffer_copy_ffi(
  buffer : BufferHandle,
  dest : Bytes,
  length : Int32,
) -> Unit = "daw_vst3_buffer_copy"

///|
extern "C" fn buffer_free_ffi(buffer : BufferHandle) -> Unit = "daw_vst3_buffer_free"

///|
fn take_buffer(buffer : BufferHandle) -> Bytes? {
  if buffer_is_null_ffi(buffer) != 0 {
    return None
  }
  let length = buffer_length_ffi(buffer)
  let bytes = Bytes::make(length, 0)
  buffer_copy_ffi(buffer, bytes, length)
  buffer_free_ffi(buffer)
  Some(bytes)
}

///|
fn last_error() -> String {
  match take_buffer(last_error_ffi()) {
    Some(bytes) => @utf8.decode_lossy(bytes)
    None => "unknown VST3 host error"
  }
}

///|
fn c_string(text : String) -> Bytes {
  @utf8.encode(text) + b"\x00"
}

///|
pub struct Instance {
  handle : Handle
  descriptor : @plugin.Descriptor
  description : String
  features : Array[String]
  audio_inputs : Int32
  audio_outputs : Int32
  input_channels : Int32
  output_channels : Int32
  note_inputs : Int32
  has_state : Bool
  latency_samples : Int32
  tail_samples : Int32
  single_component : Bool
}

///|
fn split_tabs(line : String) -> Array[String] {
  let out : Array[String] = []
  for part in line.split("\t") {
    out.push(part.to_owned())
  }
  out
}

///|
fn field(fields : Array[(String, String)], key : String) -> String {
  for (k, v) in fields {
    if k == key {
      return v
    }
  }
  ""
}

///|
fn field_int(fields : Array[(String, String)], key : String) -> Int32 {
  match @ir.parse_int(field(fields, key)) {
    Some(v) => v
    None => 0
  }
}

///|
/// Open a .vst3 bundle (or the .so inside it) and create
/// one instance. An empty plugin_id takes the first audio
/// module class in the file; otherwise plugin_id is the
/// class id as 32 hex digits.
pub fn open(
  path : String,
  plugin_id~ : String = "",
) -> Result[Instance, String] {
  let handle = open_ffi(c_string(path), c_string(plugin_id))
  if is_null_ffi(handle) != 0 {
    return Err(last_error())
  }
  let text = match take_buffer(descriptor_ffi(handle)) {
    Some(bytes) => @utf8.decode_lossy(bytes)
    None => ""
  }
  let fields : Array[(String, String)] = []
  for line in text.split("\n") {
    let parts = split_tabs(line.to_owned())
    if parts.length() == 2 {
      fields.push((parts[0], parts[1]))
    }
  }
  let features : Array[String] = []
  for feature in field(fields, "features").split(",") {
    if feature.length() > 0 {
      features.push(feature.to_owned())
    }
  }
  Ok({
    handle,
    descriptor: {
      format: @plugin.Format::Vst3,
      id: field(fields, "id"),
      name: field(fields, "name"),
      vendor: field(fields, "vendor"),
      version: field(fields, "version"),
    },
    description: field(fields, "description"),
    features,
    audio_inputs: field_int(fields, "audio_inputs"),
    audio_outputs: field_int(fields, "audio_outputs"),
    input_channels: field_int(fields, "input_channels"),
    output_channels: field_int(fields, "output_channels"),
    note_inputs: field_int(fields, "note_inputs"),
    has_state: field(fields, "has_state") == "1",
    latency_samples: field_int(fields, "latency_samples"),
    tail_samples: field_int(fields, "tail_samples"),
    single_component: field(fields, "single_component") == "1",
  })
}

///|
pub fn Instance::close(self : Instance) -> Unit {
  close_ffi(self.handle)
}

///|
/// Every parameter with its current plain value.
pub fn Instance::parameters(self : Instance) -> Array[@plugin.ParameterValue] {
  let out : Array[@plugin.ParameterValue] = []
  let count = param_count_ffi(self.handle)
  for i in 0..<count {
    let text = match take_buffer(param_info_ffi(self.handle, i)) {
      Some(bytes) => @utf8.decode_lossy(bytes)
      None => ""
    }
    let parts = split_tabs(text)
    if parts.length() == 8 {
      let id = match @ir.parse_int(parts[0]) {
        Some(v) => v.reinterpret_as_uint()
        None => 0U
      }
      let flags = match @ir.parse_int(parts[6]) {
        Some(v) => v.reinterpret_as_uint()
        None => 0U
      }
      let value_or = fn(text : String, fallback : Double) {
        match @plugin.parse_value(text) {
          Some(v) => v
          None => fallback
        }
      }
      out.push({
        parameter: {
          id,
          name: parts[1],
          module_path: parts[2],
          min_value: value_or(parts[3], 0.0),
          max_value: value_or(parts[4], 1.0),
          default_value: value_or(parts[5], 0.0),
          flags,
        },
        value: value_or(parts[7], 0.0),
      })
    }
  }
  out
}

///|
pub fn Instance::parameter_value(self : Instance, param_id : UInt32) -> Double {
  param_value_ffi(self.handle, param_id)
}

///|
pub fn Instance::set_parameter(
  self : Instance,
  param_id : UInt32,
  value : Double,
) -> Result[Unit, String] {
  if param_set_ffi(self.handle, param_id, value) != 0 {
    Ok(())
  } else {
    Err(last_error())
  }
}

///|
pub fn Instance::save_state(self : Instance) -> Result[Bytes, String] {
  match take_buffer(state_save_ffi(self.handle)) {
    Some(bytes) => Ok(bytes)
    None => Err(last_error())
  }
}

///|
pub fn Instance::load_state(
  self : Instance,
  state : Bytes,
) -> Result[Unit, String] {
  if state_load_ffi(self.handle, state, state.length()) != 0 {
    Ok(())
  } else {
    Err(last_error())
  }
}

///|
/// Render planned events offline to interleaved stereo
/// samples.
pub fn Instance::render_events(
  self : Instance,
  events : Array[@plugin.Event],
  frames : Int32,
  sample_rate : Int32,
  input~ : Array[Double] = [],
) -> Result[Array[Double], String] {
  let encoded = @plugin.encode_events(events)
  let input_bytes = @plugin.encode_f32_stereo(input)
  match
    take_buffer(
      render_ffi(
        self.handle,
        encoded,
        encoded.length(),
        input_bytes,
        input_bytes.length(),
        frames,
        sample_rate,
        512,
      ),
    ) {
    Some(bytes) => Ok(@plugin.decode_f32_stereo(bytes))
    None => Err(last_error())
  }
}

///|
/// Render one track of a project through this instance.
pub fn Instance::render_project(
  self : Instance,
  project : @ir.Project,
  track~ : String,
  instance_id~ : String,
  sample_rate~ : Int32 = 44100,
  tail_seconds~ : Double = 1.0,
) -> Result[Array[Double], String] {
  let (events, frames) = @plugin.plan_events(
    project,
    track~,
    instance_id~,
    sample_rate~,
    tail_seconds~,
  )
  self.render_events(events, frames, sample_rate)
}

///|
/// Start a streaming session in realtime process mode,
/// kept active across blocks. This is the real-time path;
/// render_events is the offline mode of the same setup.
pub fn Instance::stream_start(
  self : Instance,
  sample_rate : Int32,
  block_frames : Int32,
) -> Result[Unit, String] {
  if stream_start_ffi(self.handle, sample_rate, block_frames) != 0 {
    Ok(())
  } else {
    Err(last_error())
  }
}

///|
/// Process one block of a streaming session. Events are
/// relative to the block start.
pub fn Instance::stream_process(
  self : Instance,
  events : Array[@plugin.Event],
  frames : Int32,
  input~ : Array[Double] = [],
) -> Result[Array[Double], String] {
  let encoded = @plugin.encode_events(events)
  let input_bytes = @plugin.encode_f32_stereo(input)
  match
    take_buffer(
      stream_process_ffi(
        self.handle,
        encoded,
        encoded.length(),
        input_bytes,
        input_bytes.length(),
        frames,
      ),
    ) {
    Some(bytes) => Ok(@plugin.decode_f32_stereo(bytes))
    None => Err(last_error())
  }
}

///|
pub fn Instance::stream_stop(self : Instance) -> Unit {
  stream_stop_ffi(self.handle)
}
