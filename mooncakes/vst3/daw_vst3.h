/* Narrow C boundary for the VST3 host experiment.
 *
 * The shape is deliberately the same as daw_clap.h: the
 * MoonBit side (mooncakes/plugin for the abstraction,
 * mooncakes/vst3 for the wrapper) talks to the host only
 * through these functions. Handles and buffers are opaque;
 * strings cross as NUL-terminated UTF-8 byte arrays, bulk
 * data (state, audio, events) as byte buffers with explicit
 * lengths. Whether the abstraction that CLAP suggested
 * survives VST3 behind this same boundary is the experiment;
 * where VST3 does not fit, vst3_host.cpp records it and
 * docs/findings.md reports it.
 */
#ifndef DAW_VST3_H
#define DAW_VST3_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct daw_vst3_instance daw_vst3_instance;
typedef struct daw_vst3_buffer daw_vst3_buffer;

/* Event kinds in the encoded event list. Each event is a
 * fixed 32-byte little-endian record, identical to the CLAP
 * boundary:
 *   u32 sample, u32 kind, i32 key, u32 param_id,
 *   f32 value (velocity 0..1 for notes, plain value for
 *   parameters), f32 cents (microtonal deviation of the
 *   note), 8 bytes reserved.
 * Events must be sorted by sample. A note with nonzero
 * cents carries it in the note-on tuning field and is
 * followed by a tuning note expression. Parameter values are
 * plain; the host converts through the edit controller's
 * plain/normalized conversion, which VST3 does not require
 * to be linear. */
enum {
  DAW_VST3_EVENT_NOTE_ON = 0,
  DAW_VST3_EVENT_NOTE_OFF = 1,
  DAW_VST3_EVENT_PARAM = 2
};
#define DAW_VST3_EVENT_BYTES 32

/* Open a plug-in (.vst3 bundle directory or the .so inside
 * it) and create one instance. plugin_id is the class id as
 * 32 hex digits, or empty to take the first audio module
 * class in the file. Returns NULL on failure; the reason is
 * available from daw_vst3_last_error. */
daw_vst3_instance *daw_vst3_open(const uint8_t *path,
                                 const uint8_t *plugin_id);
void daw_vst3_close(daw_vst3_instance *instance);
int32_t daw_vst3_is_null(const void *ptr);

/* Last error message as a buffer (never NULL). */
daw_vst3_buffer *daw_vst3_last_error(void);

/* Descriptor and port summary as tab-separated key/value
 * lines: format, id, name, vendor, version, description,
 * features, audio_inputs, audio_outputs, input_channels,
 * output_channels, note_inputs, has_state, latency_samples,
 * tail_samples, single_component. Latency and tail are
 * runtime properties of the instance, reported for delay
 * compensation; they are not part of the project document.
 * Single-component has no CLAP counterpart. */
daw_vst3_buffer *daw_vst3_descriptor(daw_vst3_instance *instance);

int32_t daw_vst3_param_count(daw_vst3_instance *instance);
/* One parameter as tab-separated fields:
 * id, name, module, min, max, default, flags, value.
 * Values are plain, converted through the controller.
 * VST3 publishes no plain range, so min and max are the
 * plain values of normalized 0 and 1. Flags are translated
 * into the CLAP flag bits the abstraction stores
 * (1 = stepped, 32 = automatable); VST3 flags with no CLAP
 * counterpart (read-only, hidden, bypass, list, wrap,
 * program change) do not cross. */
daw_vst3_buffer *daw_vst3_param_info(daw_vst3_instance *instance,
                                     int32_t index);
double daw_vst3_param_value(daw_vst3_instance *instance, uint32_t param_id);
int32_t daw_vst3_param_set(daw_vst3_instance *instance, uint32_t param_id,
                           double value);

/* Opaque state blob. VST3 keeps two state streams
 * (component and controller); the blob is our own container
 * holding both, so it round-trips through this host but is
 * not a state file another DAW would read. */
daw_vst3_buffer *daw_vst3_state_save(daw_vst3_instance *instance);
int32_t daw_vst3_state_load(daw_vst3_instance *instance,
                            const uint8_t *data, int32_t length);

/* Offline render: interleaved stereo float32, frames * 2
 * samples. Input is interleaved stereo float32 fed to the
 * audio input bus (NULL or short input means silence). */
daw_vst3_buffer *daw_vst3_render(daw_vst3_instance *instance,
                                 const uint8_t *events, int32_t events_length,
                                 const uint8_t *input, int32_t input_length,
                                 int32_t frames, int32_t sample_rate,
                                 int32_t block_frames);

/* Streaming: the same boundary shape as daw_clap.h. Start
 * sets up processing in realtime mode and keeps it active
 * across blocks; process runs one block with events
 * relative to the block; stop deactivates. */
int32_t daw_vst3_stream_start(daw_vst3_instance *instance,
                              int32_t sample_rate, int32_t block_frames);
daw_vst3_buffer *daw_vst3_stream_process(daw_vst3_instance *instance,
                                         const uint8_t *events,
                                         int32_t events_length,
                                         const uint8_t *input,
                                         int32_t input_length,
                                         int32_t frames);
void daw_vst3_stream_stop(daw_vst3_instance *instance);

int32_t daw_vst3_buffer_length(const daw_vst3_buffer *buffer);
const uint8_t *daw_vst3_buffer_data(const daw_vst3_buffer *buffer);
void daw_vst3_buffer_copy(const daw_vst3_buffer *buffer, uint8_t *dest,
                          int32_t length);
void daw_vst3_buffer_free(daw_vst3_buffer *buffer);

#ifdef __cplusplus
}
#endif

#endif
