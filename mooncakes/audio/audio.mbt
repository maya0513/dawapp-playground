///|
/// Real-time audio output and capture backend. Native
/// only: ALSA (the default device is PipeWire on a
/// typical desktop), the monotonic clock and the
/// lock-free edit queue are C
/// (alsa_host.c) behind the narrow boundary in
/// daw_audio.h, and this file is the MoonBit wrapper.
///
/// The audio loop itself lives in the wiring
/// (mooncakes/cmd/realtime_cli); the pure decisions it
/// makes are in mooncakes/realtime.

///|
#external
pub type DeviceHandle

///|
#external
pub type QueueHandle

///|
#external
pub type EditorHandle

///|
#external
priv type BufferHandle

///|
#borrow(name)
extern "C" fn open_ffi(
  name : Bytes,
  sample_rate : Int32,
  channels : Int32,
  period_frames : Int32,
  periods : Int32,
) -> DeviceHandle = "daw_audio_open"

///|
#borrow(name)
extern "C" fn open_capture_ffi(
  name : Bytes,
  sample_rate : Int32,
  channels : Int32,
  period_frames : Int32,
  periods : Int32,
) -> DeviceHandle = "daw_audio_open_capture"

///|
extern "C" fn close_ffi(handle : DeviceHandle) -> Unit = "daw_audio_close"

///|
extern "C" fn is_null_ffi(handle : DeviceHandle) -> Int32 = "daw_audio_is_null"

///|
extern "C" fn queue_is_null_ffi(handle : QueueHandle) -> Int32 = "daw_audio_is_null"

///|
extern "C" fn editor_is_null_ffi(handle : EditorHandle) -> Int32 = "daw_audio_is_null"

///|
extern "C" fn buffer_is_null_ffi(buffer : BufferHandle) -> Int32 = "daw_audio_is_null"

///|
extern "C" fn last_error_ffi() -> BufferHandle = "daw_audio_last_error"

///|
extern "C" fn info_ffi(handle : DeviceHandle) -> BufferHandle = "daw_audio_info"

///|
#borrow(samples)
extern "C" fn write_ffi(
  handle : DeviceHandle,
  samples : Bytes,
  frames : Int32,
) -> Int32 = "daw_audio_write"

///|
extern "C" fn read_ffi(handle : DeviceHandle, frames : Int32) -> BufferHandle = "daw_audio_read"

///|
extern "C" fn xruns_ffi(handle : DeviceHandle) -> Int32 = "daw_audio_xruns"

///|
extern "C" fn delay_ffi(handle : DeviceHandle) -> Int32 = "daw_audio_delay"

///|
extern "C" fn drain_ffi(handle : DeviceHandle) -> Unit = "daw_audio_drain"

///|
extern "C" fn buffer_length_ffi(buffer : BufferHandle) -> Int32 = "daw_audio_buffer_length"

///|
#borrow(dest)
extern "C" fn buffer_copy_ffi(
  buffer : BufferHandle,
  dest : Bytes,
  length : Int32,
) -> Unit = "daw_audio_buffer_copy"

///|
extern "C" fn buffer_free_ffi(buffer : BufferHandle) -> Unit = "daw_audio_buffer_free"

///|
extern "C" fn now_ns_ffi() -> Int64 = "daw_now_ns"

///|
extern "C" fn sleep_until_ns_ffi(deadline_ns : Int64) -> Unit = "daw_sleep_until_ns"

///|
extern "C" fn queue_create_ffi(capacity : Int32) -> QueueHandle = "daw_edit_queue_create"

///|
extern "C" fn queue_free_ffi(handle : QueueHandle) -> Unit = "daw_edit_queue_free"

///|
extern "C" fn edit_push_ffi(
  handle : QueueHandle,
  kind : Int32,
  x : Int32,
  y : Int32,
  value : Double,
) -> Int32 = "daw_edit_push"

///|
extern "C" fn edit_pop_ffi(handle : QueueHandle) -> BufferHandle = "daw_edit_pop"

///|
#borrow(schedule)
extern "C" fn editor_start_ffi(
  queue : QueueHandle,
  schedule : Bytes,
  schedule_length : Int32,
) -> EditorHandle = "daw_editor_start"

///|
extern "C" fn editor_join_ffi(handle : EditorHandle) -> Unit = "daw_editor_join"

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
    None => "unknown audio error"
  }
}

///|
fn c_string(text : String) -> Bytes {
  @utf8.encode(text) + b"\x00"
}

///|
/// One opened ALSA device with its negotiated parameters.
/// Capture is true for a recording device opened with
/// open_capture, false for playback.
pub struct Device {
  handle : DeviceHandle
  name : String
  sample_rate : Int32
  channels : Int32
  period_frames : Int32
  buffer_frames : Int32
  capture : Bool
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
fn open_common(
  name : String,
  capture : Bool,
  sample_rate : Int32,
  channels : Int32,
  period_frames : Int32,
  periods : Int32,
) -> Result[Device, String] {
  let handle = if capture {
    open_capture_ffi(
      c_string(name),
      sample_rate,
      channels,
      period_frames,
      periods,
    )
  } else {
    open_ffi(c_string(name), sample_rate, channels, period_frames, periods)
  }
  if is_null_ffi(handle) != 0 {
    return Err(last_error())
  }
  let text = match take_buffer(info_ffi(handle)) {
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
  Ok({
    handle,
    name: field(fields, "device"),
    sample_rate: field_int(fields, "sample_rate"),
    channels: field_int(fields, "channels"),
    period_frames: field_int(fields, "period_frames"),
    buffer_frames: field_int(fields, "buffer_frames"),
    capture: field(fields, "capture") == "1",
  })
}

///|
/// Open a playback device by ALSA name: "default" reaches
/// PipeWire on a typical desktop, "null" discards samples.
pub fn open(
  name : String,
  sample_rate~ : Int32 = 48000,
  channels~ : Int32 = 2,
  period_frames~ : Int32 = 512,
  periods~ : Int32 = 4,
) -> Result[Device, String] {
  open_common(name, false, sample_rate, channels, period_frames, periods)
}

///|
/// Open a capture device by ALSA name, for recording.
/// "default" opens the microphone through PipeWire;
/// "null" produces silence without pacing, which is what
/// the verify path measures. Nothing opens the microphone
/// unless the caller asks for it by name.
pub fn open_capture(
  name : String,
  sample_rate~ : Int32 = 48000,
  channels~ : Int32 = 2,
  period_frames~ : Int32 = 512,
  periods~ : Int32 = 4,
) -> Result[Device, String] {
  open_common(name, true, sample_rate, channels, period_frames, periods)
}

///|
/// Write interleaved float32 frames, encoded as bytes.
/// Blocking: on a real device this paces the caller.
pub fn Device::write(
  self : Device,
  samples : Bytes,
  frames : Int32,
) -> Result[Int32, String] {
  let written = write_ffi(self.handle, samples, frames)
  if written < 0 {
    Err(last_error())
  } else {
    Ok(written)
  }
}

///|
/// Read interleaved samples from a capture device.
/// Blocking: on a real device this paces the caller, the
/// mirror image of Device::write.
pub fn Device::read(
  self : Device,
  frames : Int32,
) -> Result[Array[Double], String] {
  match take_buffer(read_ffi(self.handle, frames)) {
    Some(bytes) => {
      let out : Array[Double] = []
      let mut i = 0
      while i + 4 <= bytes.length() {
        let bits = bytes[i].to_int() |
          (bytes[i + 1].to_int() << 8) |
          (bytes[i + 2].to_int() << 16) |
          (bytes[i + 3].to_int() << 24)
        out.push(Float::reinterpret_from_int(bits).to_double())
        i = i + 4
      }
      Ok(out)
    }
    None => Err(last_error())
  }
}

///|
pub fn Device::xruns(self : Device) -> Int32 {
  xruns_ffi(self.handle)
}

///|
/// Frames queued in the device buffer, or -1 when the
/// device does not report it.
pub fn Device::delay_frames(self : Device) -> Int32 {
  delay_ffi(self.handle)
}

///|
pub fn Device::drain(self : Device) -> Unit {
  drain_ffi(self.handle)
}

///|
pub fn Device::close(self : Device) -> Unit {
  close_ffi(self.handle)
}

///|
/// Monotonic time in nanoseconds.
pub fn now_ns() -> Int64 {
  now_ns_ffi()
}

///|
/// Sleep until a monotonic deadline; returns at once when
/// the deadline has passed. This paces a null device.
pub fn sleep_until_ns(deadline_ns : Int64) -> Unit {
  sleep_until_ns_ffi(deadline_ns)
}

///|
/// One edit command as it crosses the queue: a kind and
/// three payload slots whose meaning the wiring defines.
#derive(Eq, Debug)
pub(all) struct QueuedEdit {
  kind : Int32
  x : Int32
  y : Int32
  value : Double
}

///|
/// The lock-free SPSC queue between the editor thread and
/// the audio loop.
pub struct EditQueue {
  handle : QueueHandle
}

///|
pub fn new_edit_queue(capacity~ : Int32 = 64) -> EditQueue {
  { handle: queue_create_ffi(capacity), }
}

///|
/// Push from the producer side. False when full; never
/// blocks.
pub fn EditQueue::push(self : EditQueue, edit : QueuedEdit) -> Bool {
  edit_push_ffi(self.handle, edit.kind, edit.x, edit.y, edit.value) != 0
}

///|
fn read_i32(data : Bytes, at : Int32) -> Int32 {
  data[at].to_int() |
  (data[at + 1].to_int() << 8) |
  (data[at + 2].to_int() << 16) |
  (data[at + 3].to_int() << 24)
}

///|
fn read_f32(data : Bytes, at : Int32) -> Double {
  Float::reinterpret_from_int(read_i32(data, at)).to_double()
}

///|
/// Pop from the consumer side; None when empty.
pub fn EditQueue::pop(self : EditQueue) -> QueuedEdit? {
  match take_buffer(edit_pop_ffi(self.handle)) {
    Some(bytes) =>
      Some({
        kind: read_i32(bytes, 0),
        x: read_i32(bytes, 4),
        y: read_i32(bytes, 8),
        value: read_f32(bytes, 16),
      })
    None => None
  }
}

///|
pub fn EditQueue::free(self : EditQueue) -> Unit {
  queue_free_ffi(self.handle)
}

///|
/// The editor thread pushing scheduled edits.
pub struct Editor {
  handle : EditorHandle
}

///|
fn push_i64(bytes : Array[Byte], value : Int64) -> Unit {
  for i in 0..<8 {
    bytes.push(((value >> (i * 8)) & 0xff).to_int().to_byte())
  }
}

///|
fn push_i32(bytes : Array[Byte], value : Int32) -> Unit {
  for i in 0..<4 {
    bytes.push(((value >> (i * 8)) & 0xff).to_byte())
  }
}

///|
/// Start the editor thread. Each entry is a delay in
/// nanoseconds from thread start and the edit to push then.
pub fn start_editor(
  queue : EditQueue,
  schedule : Array[(Int64, QueuedEdit)],
) -> Result[Editor, String] {
  let bytes : Array[Byte] = []
  for (delay_ns, edit) in schedule {
    push_i64(bytes, delay_ns)
    push_i32(bytes, edit.kind)
    push_i32(bytes, edit.x)
    push_i32(bytes, edit.y)
    push_i32(bytes, 0)
    push_i32(bytes, Float::reinterpret_as_int(Float::from_double(edit.value)))
    push_i32(bytes, 0)
  }
  let encoded = Bytes::from_array(bytes)
  let handle = editor_start_ffi(queue.handle, encoded, encoded.length())
  if editor_is_null_ffi(handle) != 0 {
    Err("could not start the editor thread")
  } else {
    Ok({ handle, })
  }
}

///|
pub fn Editor::join(self : Editor) -> Unit {
  editor_join_ffi(self.handle)
}

///|
/// Whether queue creation succeeded. The queue is small
/// and fixed; failure means out of memory.
pub fn EditQueue::is_valid(self : EditQueue) -> Bool {
  queue_is_null_ffi(self.handle) == 0
}
