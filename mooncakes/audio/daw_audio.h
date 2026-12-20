/* Narrow C boundary for real-time audio output and input.
 *
 * The MoonBit side (mooncakes/audio) talks to the device
 * only through these functions. The implementation loads
 * ALSA (libasound) at run time and declares the few entry
 * points it needs itself, the same way the CLAP and VST3
 * hosts transcribe their ABIs: no development headers are
 * installed on this machine, and ALSA's default device is
 * PipeWire, so opening "default" reaches the desktop audio
 * server while "null" discards samples for measurement.
 *
 * Also here: a monotonic clock, absolute sleep for pacing
 * a null device at real time, and a single-producer
 * single-consumer lock-free queue with an editor thread
 * that pushes scheduled edit commands into it. The audio
 * loop drains the queue at block boundaries and never
 * waits on the editor.
 */
#ifndef DAW_AUDIO_H
#define DAW_AUDIO_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct daw_audio_device daw_audio_device;
typedef struct daw_audio_buffer daw_audio_buffer;
typedef struct daw_edit_queue daw_edit_queue;
typedef struct daw_editor daw_editor;

/* Open an ALSA playback device by name ("default", "null",
 * "hw:1,0", ...). Period and buffer sizes are requests;
 * the negotiated values are reported by daw_audio_info.
 * Returns NULL on failure; the reason is available from
 * daw_audio_last_error. */
daw_audio_device *daw_audio_open(const uint8_t *name, int32_t sample_rate,
                                 int32_t channels, int32_t period_frames,
                                 int32_t periods);
/* Open an ALSA capture device by name, the recording
 * counterpart of daw_audio_open. Opening "default" opens
 * the microphone through PipeWire; the verify path opens
 * only "null", which produces silence without pacing. */
daw_audio_device *daw_audio_open_capture(const uint8_t *name,
                                         int32_t sample_rate,
                                         int32_t channels,
                                         int32_t period_frames,
                                         int32_t periods);
void daw_audio_close(daw_audio_device *device);
int32_t daw_audio_is_null(const void *ptr);
daw_audio_buffer *daw_audio_last_error(void);

/* Negotiated parameters as tab-separated key/value lines:
 * device, sample_rate, channels, period_frames,
 * buffer_frames, capture (1 for a capture device). */
daw_audio_buffer *daw_audio_info(daw_audio_device *device);

/* Write interleaved float32 frames (blocking). Returns the
 * frames written, or -1 on failure. Underruns are recovered
 * and counted; see daw_audio_xruns. */
int32_t daw_audio_write(daw_audio_device *device, const uint8_t *samples,
                        int32_t frames);
/* Read interleaved float32 frames from a capture device
 * (blocking), as a buffer of frames * channels samples.
 * Returns NULL on failure. Overruns are recovered and
 * counted; see daw_audio_xruns. */
daw_audio_buffer *daw_audio_read(daw_audio_device *device, int32_t frames);
int32_t daw_audio_xruns(daw_audio_device *device);
/* Frames queued in the device buffer, or -1 when the
 * device does not report it. */
int32_t daw_audio_delay(daw_audio_device *device);
/* Wait until queued frames have played, then stop. */
void daw_audio_drain(daw_audio_device *device);

int32_t daw_audio_buffer_length(const daw_audio_buffer *buffer);
void daw_audio_buffer_copy(const daw_audio_buffer *buffer, uint8_t *dest,
                           int32_t length);
void daw_audio_buffer_free(daw_audio_buffer *buffer);

/* Monotonic clock and pacing. */
int64_t daw_now_ns(void);
void daw_sleep_until_ns(int64_t deadline_ns);
void daw_sleep_ns(int64_t duration_ns);

/* Lock-free SPSC edit queue. One producer (the editor
 * thread), one consumer (the audio loop). A command is a
 * kind and three payload slots; the meaning of the slots
 * is the MoonBit side's business. Push returns 0 when the
 * queue is full instead of blocking. */
daw_edit_queue *daw_edit_queue_create(int32_t capacity);
void daw_edit_queue_free(daw_edit_queue *queue);
int32_t daw_edit_push(daw_edit_queue *queue, int32_t kind, int32_t x,
                      int32_t y, double value);
/* Pop one command as a 24-byte record (i32 kind, i32 x,
 * i32 y, i32 reserved, f32 value, i32 reserved), or NULL
 * when empty. */
daw_audio_buffer *daw_edit_pop(daw_edit_queue *queue);

/* Editor thread: push scheduled commands at wall-clock
 * delays from thread start. The schedule is fixed 32-byte
 * records: i64 delay_ns, i32 kind, i32 x, i32 y,
 * i32 reserved, f32 value, i32 reserved. */
daw_editor *daw_editor_start(daw_edit_queue *queue, const uint8_t *schedule,
                             int32_t schedule_length);
void daw_editor_join(daw_editor *editor);

#ifdef __cplusplus
}
#endif

#endif
