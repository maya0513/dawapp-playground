/* Narrow C boundary for the CLAP host experiment.
 *
 * The MoonBit side (mooncakes/plugin for the abstraction,
 * mooncakes/clap for the wrapper) talks to the host only
 * through these functions. Handles and buffers are opaque;
 * strings cross as NUL-terminated UTF-8 byte arrays, bulk
 * data (state, audio, events) as byte buffers with explicit
 * lengths. A VST3 backend would sit behind the same shape:
 * open by path and id, describe, enumerate parameters with
 * plain values, get/set, save/load opaque state, render
 * offline from a sorted event list, or stream block by
 * block with state carried across blocks.
 */
#ifndef DAW_CLAP_H
#define DAW_CLAP_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct daw_clap_instance daw_clap_instance;
typedef struct daw_clap_buffer daw_clap_buffer;

/* Event kinds in the encoded event list. Each event is a
 * fixed 32-byte little-endian record:
 *   u32 sample, u32 kind, i32 key, u32 param_id,
 *   f32 value (velocity 0..1 for notes, plain value for
 *   parameters), f32 cents (microtonal deviation of the
 *   note), 8 bytes reserved.
 * Events must be sorted by sample. A note with nonzero
 * cents is followed by a tuning note expression in the
 * CLAP dialect, or preceded by a pitch bend in the MIDI
 * dialect; see clap_host.c. */
enum {
  DAW_CLAP_EVENT_NOTE_ON = 0,
  DAW_CLAP_EVENT_NOTE_OFF = 1,
  DAW_CLAP_EVENT_PARAM = 2
};
#define DAW_CLAP_EVENT_BYTES 32

/* Open a plug-in file (.clap shared object) and create one
 * instance. plugin_id may be empty to take the first
 * plug-in in the file. Returns NULL on failure; the reason
 * is available from daw_clap_last_error. */
daw_clap_instance *daw_clap_open(const uint8_t *path,
                                 const uint8_t *plugin_id);
void daw_clap_close(daw_clap_instance *instance);
int32_t daw_clap_is_null(const void *ptr);

/* Last error message as a buffer (never NULL). */
daw_clap_buffer *daw_clap_last_error(void);

/* Descriptor and port summary as tab-separated key/value
 * lines: format, id, name, vendor, version, description,
 * features, audio_inputs, audio_outputs, input_channels,
 * output_channels, note_inputs, note_dialects, has_state,
 * latency_samples, tail_samples. Latency and tail are
 * runtime properties of the instance, reported here for
 * delay compensation; they are not part of the project
 * document. */
daw_clap_buffer *daw_clap_descriptor(daw_clap_instance *instance);

int32_t daw_clap_param_count(daw_clap_instance *instance);
/* One parameter as tab-separated fields:
 * id, name, module, min, max, default, flags, value. */
daw_clap_buffer *daw_clap_param_info(daw_clap_instance *instance,
                                     int32_t index);
double daw_clap_param_value(daw_clap_instance *instance, uint32_t param_id);
int32_t daw_clap_param_set(daw_clap_instance *instance, uint32_t param_id,
                           double value);

/* Opaque state blob. Save returns NULL when the plug-in has
 * no state extension. */
daw_clap_buffer *daw_clap_state_save(daw_clap_instance *instance);
int32_t daw_clap_state_load(daw_clap_instance *instance,
                            const uint8_t *data, int32_t length);

/* Offline render: interleaved stereo float32, frames * 2
 * samples. Input is interleaved stereo float32 fed to the
 * audio input ports (NULL or short input means silence). */
daw_clap_buffer *daw_clap_render(daw_clap_instance *instance,
                                 const uint8_t *events, int32_t events_length,
                                 const uint8_t *input, int32_t input_length,
                                 int32_t frames, int32_t sample_rate,
                                 int32_t block_frames);

/* Streaming: start activates the plug-in and allocates the
 * block buffers once; process runs one block (events are
 * relative to the block) and carries state across blocks;
 * stop deactivates. The offline render above is the same
 * session run as fast as possible, with a reset first. */
int32_t daw_clap_stream_start(daw_clap_instance *instance,
                              int32_t sample_rate, int32_t block_frames);
daw_clap_buffer *daw_clap_stream_process(daw_clap_instance *instance,
                                         const uint8_t *events,
                                         int32_t events_length,
                                         const uint8_t *input,
                                         int32_t input_length,
                                         int32_t frames);
void daw_clap_stream_stop(daw_clap_instance *instance);

int32_t daw_clap_buffer_length(const daw_clap_buffer *buffer);
const uint8_t *daw_clap_buffer_data(const daw_clap_buffer *buffer);
void daw_clap_buffer_copy(const daw_clap_buffer *buffer, uint8_t *dest,
                          int32_t length);
void daw_clap_buffer_free(daw_clap_buffer *buffer);

#ifdef __cplusplus
}
#endif

#endif
