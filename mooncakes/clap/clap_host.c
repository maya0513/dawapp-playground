/* Minimal CLAP host, written from the CLAP specification
 * (https://github.com/free-audio/clap, MIT). The ABI
 * declarations below are our own minimal transcription of
 * the parts a headless offline host needs; layouts were
 * checked against the official headers. No GUI, no
 * scanning: one instance, opened by path, processed in
 * blocks either offline or as a real-time stream paced by
 * the caller. That is the whole experiment.
 *
 * Threading: everything runs on the calling thread. The
 * host callbacks record requests (restart, process,
 * callback, parameter flush) instead of acting on them
 * re-entrantly; pending main-thread callbacks are served
 * between operations.
 */

#define _POSIX_C_SOURCE 200809L

#include "daw_clap.h"

#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- CLAP ABI (minimal) ---- */

typedef struct {
  uint32_t major;
  uint32_t minor;
  uint32_t revision;
} clap_version_t;

typedef uint32_t clap_id;
#define CLAP_INVALID_ID UINT32_MAX

typedef struct clap_host clap_host_t;
typedef struct clap_plugin clap_plugin_t;

typedef struct {
  clap_version_t clap_version;
  const char *id;
  const char *name;
  const char *vendor;
  const char *url;
  const char *manual_url;
  const char *support_url;
  const char *version;
  const char *description;
  const char *const *features;
} clap_plugin_descriptor_t;

struct clap_host {
  clap_version_t clap_version;
  void *host_data;
  const char *name;
  const char *vendor;
  const char *url;
  const char *version;
  const void *(*get_extension)(const clap_host_t *host, const char *id);
  void (*request_restart)(const clap_host_t *host);
  void (*request_process)(const clap_host_t *host);
  void (*request_callback)(const clap_host_t *host);
};

typedef struct {
  uint32_t size;
  uint32_t time;
  uint16_t space_id;
  uint16_t type;
  uint32_t flags;
} clap_event_header_t;

enum {
  CLAP_EVENT_NOTE_ON = 0,
  CLAP_EVENT_NOTE_OFF = 1,
  CLAP_EVENT_NOTE_EXPRESSION = 4,
  CLAP_EVENT_PARAM_VALUE = 5,
  CLAP_EVENT_MIDI = 10
};

/* Note expression ids; tuning is in semitones. */
enum { CLAP_NOTE_EXPRESSION_TUNING = 2 };

typedef struct {
  clap_event_header_t header;
  int32_t note_id;
  int16_t port_index;
  int16_t channel;
  int16_t key;
  double velocity;
} clap_event_note_t;

typedef struct {
  clap_event_header_t header;
  int32_t expression_id;
  int32_t note_id;
  int16_t port_index;
  int16_t channel;
  int16_t key;
  double value;
} clap_event_note_expression_t;

_Static_assert(sizeof(clap_event_note_expression_t) == 40,
               "note expression layout");
_Static_assert(offsetof(clap_event_note_expression_t, value) == 32,
               "note expression value offset");

typedef struct {
  clap_event_header_t header;
  clap_id param_id;
  void *cookie;
  int32_t note_id;
  int16_t port_index;
  int16_t channel;
  int16_t key;
  double value;
} clap_event_param_value_t;

typedef struct {
  clap_event_header_t header;
  uint16_t port_index;
  uint8_t data[3];
} clap_event_midi_t;

typedef struct clap_input_events {
  void *ctx;
  uint32_t (*size)(const struct clap_input_events *list);
  const clap_event_header_t *(*get)(const struct clap_input_events *list,
                                    uint32_t index);
} clap_input_events_t;

typedef struct clap_output_events {
  void *ctx;
  bool (*try_push)(const struct clap_output_events *list,
                   const clap_event_header_t *event);
} clap_output_events_t;

typedef struct {
  float **data32;
  double **data64;
  uint32_t channel_count;
  uint32_t latency;
  uint64_t constant_mask;
} clap_audio_buffer_t;

typedef struct {
  int64_t steady_time;
  uint32_t frames_count;
  const void *transport;
  const clap_audio_buffer_t *audio_inputs;
  clap_audio_buffer_t *audio_outputs;
  uint32_t audio_inputs_count;
  uint32_t audio_outputs_count;
  const clap_input_events_t *in_events;
  const clap_output_events_t *out_events;
} clap_process_t;

struct clap_plugin {
  const clap_plugin_descriptor_t *desc;
  void *plugin_data;
  bool (*init)(const clap_plugin_t *plugin);
  void (*destroy)(const clap_plugin_t *plugin);
  bool (*activate)(const clap_plugin_t *plugin, double sample_rate,
                   uint32_t min_frames, uint32_t max_frames);
  void (*deactivate)(const clap_plugin_t *plugin);
  bool (*start_processing)(const clap_plugin_t *plugin);
  void (*stop_processing)(const clap_plugin_t *plugin);
  void (*reset)(const clap_plugin_t *plugin);
  int32_t (*process)(const clap_plugin_t *plugin,
                     const clap_process_t *process);
  const void *(*get_extension)(const clap_plugin_t *plugin, const char *id);
  void (*on_main_thread)(const clap_plugin_t *plugin);
};

typedef struct {
  clap_version_t clap_version;
  bool (*init)(const char *plugin_path);
  void (*deinit)(void);
  const void *(*get_factory)(const char *factory_id);
} clap_plugin_entry_t;

typedef struct clap_plugin_factory {
  uint32_t (*get_plugin_count)(const struct clap_plugin_factory *factory);
  const clap_plugin_descriptor_t *(*get_plugin_descriptor)(
      const struct clap_plugin_factory *factory, uint32_t index);
  const clap_plugin_t *(*create_plugin)(
      const struct clap_plugin_factory *factory, const clap_host_t *host,
      const char *plugin_id);
} clap_plugin_factory_t;

typedef struct {
  clap_id id;
  uint32_t flags;
  void *cookie;
  char name[256];
  char module[1024];
  double min_value;
  double max_value;
  double default_value;
} clap_param_info_t;

typedef struct {
  uint32_t (*count)(const clap_plugin_t *plugin);
  bool (*get_info)(const clap_plugin_t *plugin, uint32_t index,
                   clap_param_info_t *info);
  bool (*get_value)(const clap_plugin_t *plugin, clap_id param_id,
                    double *out_value);
  bool (*value_to_text)(const clap_plugin_t *plugin, clap_id param_id,
                        double value, char *buffer, uint32_t capacity);
  bool (*text_to_value)(const clap_plugin_t *plugin, clap_id param_id,
                        const char *text, double *out_value);
  void (*flush)(const clap_plugin_t *plugin,
                const clap_input_events_t *in,
                const clap_output_events_t *out);
} clap_plugin_params_t;

typedef struct {
  void (*rescan)(const clap_host_t *host, uint32_t flags);
  void (*clear)(const clap_host_t *host, clap_id param_id, uint32_t flags);
  void (*request_flush)(const clap_host_t *host);
} clap_host_params_t;

typedef struct clap_istream {
  void *ctx;
  int64_t (*read)(const struct clap_istream *stream, void *buffer,
                  uint64_t size);
} clap_istream_t;

typedef struct clap_ostream {
  void *ctx;
  int64_t (*write)(const struct clap_ostream *stream, const void *buffer,
                   uint64_t size);
} clap_ostream_t;

typedef struct {
  bool (*save)(const clap_plugin_t *plugin, const clap_ostream_t *stream);
  bool (*load)(const clap_plugin_t *plugin, const clap_istream_t *stream);
} clap_plugin_state_t;

typedef struct {
  void (*mark_dirty)(const clap_host_t *host);
} clap_host_state_t;

typedef struct {
  clap_id id;
  char name[256];
  uint32_t flags;
  uint32_t channel_count;
  const char *port_type;
  clap_id in_place_pair;
} clap_audio_port_info_t;

typedef struct {
  uint32_t (*count)(const clap_plugin_t *plugin, bool is_input);
  bool (*get)(const clap_plugin_t *plugin, uint32_t index, bool is_input,
              clap_audio_port_info_t *info);
} clap_plugin_audio_ports_t;

typedef struct {
  bool (*is_rescan_flag_supported)(const clap_host_t *host, uint32_t flag);
  void (*rescan)(const clap_host_t *host, uint32_t flags);
} clap_host_audio_ports_t;

enum {
  CLAP_NOTE_DIALECT_CLAP = 1 << 0,
  CLAP_NOTE_DIALECT_MIDI = 1 << 1,
  CLAP_NOTE_DIALECT_MIDI_MPE = 1 << 2,
  CLAP_NOTE_DIALECT_MIDI2 = 1 << 3
};

typedef struct {
  clap_id id;
  uint32_t supported_dialects;
  uint32_t preferred_dialect;
  char name[256];
} clap_note_port_info_t;

typedef struct {
  uint32_t (*count)(const clap_plugin_t *plugin, bool is_input);
  bool (*get)(const clap_plugin_t *plugin, uint32_t index, bool is_input,
              clap_note_port_info_t *info);
} clap_plugin_note_ports_t;

typedef struct {
  uint32_t (*supported_dialects)(const clap_host_t *host);
  void (*rescan)(const clap_host_t *host, uint32_t flags);
} clap_host_note_ports_t;

typedef struct {
  bool (*is_main_thread)(const clap_host_t *host);
  bool (*is_audio_thread)(const clap_host_t *host);
} clap_host_thread_check_t;

typedef struct {
  void (*log)(const clap_host_t *host, int32_t severity, const char *message);
} clap_host_log_t;

/* Latency and tail: how many frames the plug-in delays the
 * signal, and how long it keeps sounding after the input
 * ends. The host side only needs the change notification. */
typedef struct {
  uint32_t (*get)(const clap_plugin_t *plugin);
} clap_plugin_latency_t;

typedef struct {
  void (*changed)(const clap_host_t *host);
} clap_host_latency_t;

typedef struct {
  uint32_t (*get)(const clap_plugin_t *plugin);
} clap_plugin_tail_t;

typedef struct {
  void (*changed)(const clap_host_t *host);
} clap_host_tail_t;

/* ---- buffers and errors ---- */

struct daw_clap_buffer {
  uint8_t *data;
  size_t length;
};

static char last_error[1024] = "";

static void set_error(const char *message) {
  snprintf(last_error, sizeof(last_error), "%s", message);
}

static daw_clap_buffer *buffer_of(const void *data, size_t length) {
  daw_clap_buffer *buffer = malloc(sizeof(*buffer));
  if (!buffer) return NULL;
  buffer->data = malloc(length ? length : 1);
  if (!buffer->data) {
    free(buffer);
    return NULL;
  }
  if (length) memcpy(buffer->data, data, length);
  buffer->length = length;
  return buffer;
}

static daw_clap_buffer *buffer_of_text(const char *text) {
  return buffer_of(text, strlen(text));
}

int32_t daw_clap_is_null(const void *ptr) { return ptr == NULL; }

daw_clap_buffer *daw_clap_last_error(void) {
  return buffer_of_text(last_error);
}

int32_t daw_clap_buffer_length(const daw_clap_buffer *buffer) {
  return buffer ? (int32_t)buffer->length : 0;
}

const uint8_t *daw_clap_buffer_data(const daw_clap_buffer *buffer) {
  return buffer ? buffer->data : (const uint8_t *)"";
}

void daw_clap_buffer_copy(const daw_clap_buffer *buffer, uint8_t *dest,
                          int32_t length) {
  if (!buffer || length <= 0) return;
  size_t count = (size_t)length < buffer->length ? (size_t)length
                                                  : buffer->length;
  memcpy(dest, buffer->data, count);
}

void daw_clap_buffer_free(daw_clap_buffer *buffer) {
  if (!buffer) return;
  free(buffer->data);
  free(buffer);
}

/* ---- instance ---- */

struct daw_clap_instance {
  void *dso;
  const clap_plugin_entry_t *entry;
  const clap_plugin_t *plugin;
  clap_host_t host;
  const clap_plugin_params_t *params;
  const clap_plugin_state_t *state;
  clap_param_info_t *param_infos;
  uint32_t param_count;
  uint32_t audio_inputs;
  uint32_t audio_outputs;
  uint32_t *input_channels;
  uint32_t *output_channels;
  uint32_t note_inputs;
  uint32_t note_dialects;
  bool processing;
  bool callback_requested;
  bool flush_requested;
  /* Streaming session state, allocated at stream start. */
  bool streaming;
  int32_t stream_block_frames;
  int64_t stream_steady_time;
  uint32_t stream_total_in;
  uint32_t stream_total_out;
  float *stream_in_storage;
  float *stream_out_storage;
  float **stream_in_pointers;
  float **stream_out_pointers;
  clap_audio_buffer_t *stream_audio_inputs;
  clap_audio_buffer_t *stream_audio_outputs;
};

void daw_clap_stream_stop(daw_clap_instance *instance);

static void host_request_restart(const clap_host_t *host) { (void)host; }
static void host_request_process(const clap_host_t *host) { (void)host; }

static void host_request_callback(const clap_host_t *host) {
  daw_clap_instance *instance = host->host_data;
  instance->callback_requested = true;
}

static void host_params_rescan(const clap_host_t *host, uint32_t flags) {
  (void)host;
  (void)flags;
}
static void host_params_clear(const clap_host_t *host, clap_id id,
                              uint32_t flags) {
  (void)host;
  (void)id;
  (void)flags;
}
static void host_params_request_flush(const clap_host_t *host) {
  daw_clap_instance *instance = host->host_data;
  instance->flush_requested = true;
}
static const clap_host_params_t host_params = {
    host_params_rescan, host_params_clear, host_params_request_flush};

static void host_state_mark_dirty(const clap_host_t *host) { (void)host; }
static const clap_host_state_t host_state = {host_state_mark_dirty};

static bool host_audio_ports_supported(const clap_host_t *host,
                                       uint32_t flag) {
  (void)host;
  (void)flag;
  return false;
}
static void host_audio_ports_rescan(const clap_host_t *host, uint32_t flags) {
  (void)host;
  (void)flags;
}
static const clap_host_audio_ports_t host_audio_ports = {
    host_audio_ports_supported, host_audio_ports_rescan};

static uint32_t host_note_ports_dialects(const clap_host_t *host) {
  (void)host;
  return CLAP_NOTE_DIALECT_CLAP | CLAP_NOTE_DIALECT_MIDI;
}
static void host_note_ports_rescan(const clap_host_t *host, uint32_t flags) {
  (void)host;
  (void)flags;
}
static const clap_host_note_ports_t host_note_ports = {
    host_note_ports_dialects, host_note_ports_rescan};

static bool host_is_main_thread(const clap_host_t *host) {
  (void)host;
  return true;
}
static bool host_is_audio_thread(const clap_host_t *host) {
  daw_clap_instance *instance = host->host_data;
  return instance->processing;
}
static const clap_host_thread_check_t host_thread_check = {
    host_is_main_thread, host_is_audio_thread};

static void host_log(const clap_host_t *host, int32_t severity,
                     const char *message) {
  (void)host;
  (void)severity;
  (void)message;
}
static const clap_host_log_t host_log_ext = {host_log};

static void host_latency_changed(const clap_host_t *host) { (void)host; }
static const clap_host_latency_t host_latency = {host_latency_changed};

static void host_tail_changed(const clap_host_t *host) { (void)host; }
static const clap_host_tail_t host_tail = {host_tail_changed};

static const void *host_get_extension(const clap_host_t *host,
                                      const char *id) {
  (void)host;
  if (strcmp(id, "clap.params") == 0) return &host_params;
  if (strcmp(id, "clap.state") == 0) return &host_state;
  if (strcmp(id, "clap.audio-ports") == 0) return &host_audio_ports;
  if (strcmp(id, "clap.note-ports") == 0) return &host_note_ports;
  if (strcmp(id, "clap.thread-check") == 0) return &host_thread_check;
  if (strcmp(id, "clap.log") == 0) return &host_log_ext;
  if (strcmp(id, "clap.latency") == 0) return &host_latency;
  if (strcmp(id, "clap.tail") == 0) return &host_tail;
  return NULL;
}

/* Serve a pending main-thread callback, once. */
static void serve_callback(daw_clap_instance *instance) {
  if (instance->callback_requested && instance->plugin) {
    instance->callback_requested = false;
    instance->plugin->on_main_thread(instance->plugin);
  }
}

static void refresh_params(daw_clap_instance *instance) {
  free(instance->param_infos);
  instance->param_infos = NULL;
  instance->param_count = 0;
  if (!instance->params) return;
  uint32_t count = instance->params->count(instance->plugin);
  instance->param_infos = calloc(count ? count : 1, sizeof(clap_param_info_t));
  if (!instance->param_infos) return;
  for (uint32_t i = 0; i < count; i++) {
    instance->params->get_info(instance->plugin, i,
                               &instance->param_infos[i]);
  }
  instance->param_count = count;
}

static void scan_ports(daw_clap_instance *instance) {
  const clap_plugin_audio_ports_t *audio_ports =
      instance->plugin->get_extension(instance->plugin, "clap.audio-ports");
  if (audio_ports) {
    instance->audio_inputs = audio_ports->count(instance->plugin, true);
    instance->audio_outputs = audio_ports->count(instance->plugin, false);
    instance->input_channels =
        calloc(instance->audio_inputs ? instance->audio_inputs : 1,
               sizeof(uint32_t));
    instance->output_channels =
        calloc(instance->audio_outputs ? instance->audio_outputs : 1,
               sizeof(uint32_t));
    for (uint32_t i = 0; i < instance->audio_inputs; i++) {
      clap_audio_port_info_t info;
      memset(&info, 0, sizeof(info));
      if (audio_ports->get(instance->plugin, i, true, &info))
        instance->input_channels[i] = info.channel_count;
    }
    for (uint32_t i = 0; i < instance->audio_outputs; i++) {
      clap_audio_port_info_t info;
      memset(&info, 0, sizeof(info));
      if (audio_ports->get(instance->plugin, i, false, &info))
        instance->output_channels[i] = info.channel_count;
    }
  }
  const clap_plugin_note_ports_t *note_ports =
      instance->plugin->get_extension(instance->plugin, "clap.note-ports");
  if (note_ports) {
    instance->note_inputs = note_ports->count(instance->plugin, true);
    if (instance->note_inputs > 0) {
      clap_note_port_info_t info;
      memset(&info, 0, sizeof(info));
      if (note_ports->get(instance->plugin, 0, true, &info)) {
        instance->note_dialects = info.supported_dialects;
        if (info.preferred_dialect) {
          /* Prefer the plug-in's dialect when we can speak it. */
          if (info.preferred_dialect == CLAP_NOTE_DIALECT_MIDI &&
              (info.supported_dialects & CLAP_NOTE_DIALECT_MIDI))
            instance->note_dialects = CLAP_NOTE_DIALECT_MIDI;
          else if (info.preferred_dialect == CLAP_NOTE_DIALECT_CLAP)
            instance->note_dialects = CLAP_NOTE_DIALECT_CLAP;
        }
      }
    }
  }
}

daw_clap_instance *daw_clap_open(const uint8_t *path,
                                 const uint8_t *plugin_id) {
  last_error[0] = '\0';
  daw_clap_instance *instance = calloc(1, sizeof(*instance));
  if (!instance) {
    set_error("out of memory");
    return NULL;
  }
  instance->dso = dlopen((const char *)path, RTLD_NOW | RTLD_LOCAL);
  if (!instance->dso) {
    set_error(dlerror());
    free(instance);
    return NULL;
  }
  instance->entry = dlsym(instance->dso, "clap_entry");
  if (!instance->entry) {
    set_error("no clap_entry symbol; not a CLAP plug-in");
    dlclose(instance->dso);
    free(instance);
    return NULL;
  }
  if (!instance->entry->init((const char *)path)) {
    set_error("clap_entry.init failed");
    dlclose(instance->dso);
    free(instance);
    return NULL;
  }
  const clap_plugin_factory_t *factory =
      instance->entry->get_factory("clap.plugin-factory");
  if (!factory || factory->get_plugin_count(factory) == 0) {
    set_error("no plug-ins in factory");
    instance->entry->deinit();
    dlclose(instance->dso);
    free(instance);
    return NULL;
  }
  const char *wanted = (const char *)plugin_id;
  const clap_plugin_descriptor_t *descriptor = NULL;
  uint32_t count = factory->get_plugin_count(factory);
  for (uint32_t i = 0; i < count; i++) {
    const clap_plugin_descriptor_t *candidate =
        factory->get_plugin_descriptor(factory, i);
    if (candidate && (wanted[0] == '\0' || strcmp(candidate->id, wanted) == 0)) {
      descriptor = candidate;
      break;
    }
  }
  if (!descriptor) {
    set_error("plug-in id not found in file");
    instance->entry->deinit();
    dlclose(instance->dso);
    free(instance);
    return NULL;
  }
  instance->host = (clap_host_t){
      .clap_version = {1, 2, 2},
      .host_data = instance,
      .name = "dawapp-playground",
      .vendor = "maya0513",
      .url = "",
      .version = "0.2.0",
      .get_extension = host_get_extension,
      .request_restart = host_request_restart,
      .request_process = host_request_process,
      .request_callback = host_request_callback,
  };
  instance->plugin =
      factory->create_plugin(factory, &instance->host, descriptor->id);
  if (!instance->plugin) {
    set_error("create_plugin failed");
    instance->entry->deinit();
    dlclose(instance->dso);
    free(instance);
    return NULL;
  }
  if (!instance->plugin->init(instance->plugin)) {
    set_error("plugin init failed");
    instance->plugin->destroy(instance->plugin);
    instance->entry->deinit();
    dlclose(instance->dso);
    free(instance);
    return NULL;
  }
  instance->params =
      instance->plugin->get_extension(instance->plugin, "clap.params");
  instance->state =
      instance->plugin->get_extension(instance->plugin, "clap.state");
  scan_ports(instance);
  refresh_params(instance);
  serve_callback(instance);
  return instance;
}

void daw_clap_close(daw_clap_instance *instance) {
  if (!instance) return;
  daw_clap_stream_stop(instance);
  if (instance->plugin) instance->plugin->destroy(instance->plugin);
  if (instance->entry) instance->entry->deinit();
  if (instance->dso) dlclose(instance->dso);
  free(instance->param_infos);
  free(instance->input_channels);
  free(instance->output_channels);
  free(instance);
}

static const char *or_empty(const char *text) { return text ? text : ""; }

daw_clap_buffer *daw_clap_descriptor(daw_clap_instance *instance) {
  const clap_plugin_descriptor_t *desc = instance->plugin->desc;
  char features[1024] = "";
  if (desc->features) {
    for (int i = 0; desc->features[i]; i++) {
      if (i) strncat(features, ",", sizeof(features) - strlen(features) - 1);
      strncat(features, desc->features[i],
              sizeof(features) - strlen(features) - 1);
    }
  }
  uint32_t input_channels = 0;
  uint32_t output_channels = 0;
  for (uint32_t i = 0; i < instance->audio_inputs; i++)
    input_channels += instance->input_channels[i];
  for (uint32_t i = 0; i < instance->audio_outputs; i++)
    output_channels += instance->output_channels[i];
  const clap_plugin_latency_t *latency_ext =
      instance->plugin->get_extension(instance->plugin, "clap.latency");
  const clap_plugin_tail_t *tail_ext =
      instance->plugin->get_extension(instance->plugin, "clap.tail");
  uint32_t latency = latency_ext ? latency_ext->get(instance->plugin) : 0;
  uint32_t tail = tail_ext ? tail_ext->get(instance->plugin) : 0;
  char text[4096];
  snprintf(text, sizeof(text),
           "format\tclap\n"
           "id\t%s\n"
           "name\t%s\n"
           "vendor\t%s\n"
           "version\t%s\n"
           "description\t%s\n"
           "features\t%s\n"
           "audio_inputs\t%u\n"
           "audio_outputs\t%u\n"
           "input_channels\t%u\n"
           "output_channels\t%u\n"
           "note_inputs\t%u\n"
           "note_dialects\t%u\n"
           "has_state\t%d\n"
           "latency_samples\t%u\n"
           "tail_samples\t%u\n",
           or_empty(desc->id), or_empty(desc->name), or_empty(desc->vendor),
           or_empty(desc->version), or_empty(desc->description), features,
           instance->audio_inputs, instance->audio_outputs, input_channels,
           output_channels, instance->note_inputs, instance->note_dialects,
           instance->state != NULL, latency, tail);
  return buffer_of_text(text);
}

int32_t daw_clap_param_count(daw_clap_instance *instance) {
  return (int32_t)instance->param_count;
}

daw_clap_buffer *daw_clap_param_info(daw_clap_instance *instance,
                                     int32_t index) {
  if (index < 0 || (uint32_t)index >= instance->param_count) {
    set_error("parameter index out of range");
    return NULL;
  }
  clap_param_info_t *info = &instance->param_infos[index];
  double value = info->default_value;
  if (instance->params)
    instance->params->get_value(instance->plugin, info->id, &value);
  char text[2048];
  snprintf(text, sizeof(text), "%u\t%s\t%s\t%.17g\t%.17g\t%.17g\t%u\t%.17g",
           info->id, info->name, info->module, info->min_value,
           info->max_value, info->default_value, info->flags, value);
  return buffer_of_text(text);
}

double daw_clap_param_value(daw_clap_instance *instance, uint32_t param_id) {
  double value = 0.0;
  if (instance->params &&
      instance->params->get_value(instance->plugin, param_id, &value))
    return value;
  set_error("get_value failed");
  return 0.0;
}

/* Event list plumbing shared by flush and process. */
typedef struct {
  const clap_event_header_t **events;
  uint32_t count;
} event_list_t;

static uint32_t event_list_size(const clap_input_events_t *list) {
  return ((event_list_t *)list->ctx)->count;
}
static const clap_event_header_t *event_list_get(
    const clap_input_events_t *list, uint32_t index) {
  return ((event_list_t *)list->ctx)->events[index];
}
static bool output_try_push(const clap_output_events_t *list,
                            const clap_event_header_t *event) {
  (void)list;
  (void)event;
  return true; /* output events are observed, not recorded */
}

static void *cookie_of(daw_clap_instance *instance, clap_id param_id) {
  for (uint32_t i = 0; i < instance->param_count; i++) {
    if (instance->param_infos[i].id == param_id)
      return instance->param_infos[i].cookie;
  }
  return NULL;
}

int32_t daw_clap_param_set(daw_clap_instance *instance, uint32_t param_id,
                           double value) {
  if (!instance->params) {
    set_error("plug-in has no parameters extension");
    return 0;
  }
  clap_event_param_value_t event;
  memset(&event, 0, sizeof(event));
  event.header.size = sizeof(event);
  event.header.type = CLAP_EVENT_PARAM_VALUE;
  event.param_id = param_id;
  event.cookie = cookie_of(instance, param_id);
  event.note_id = -1;
  event.port_index = -1;
  event.channel = -1;
  event.key = -1;
  event.value = value;
  const clap_event_header_t *events[] = {&event.header};
  event_list_t list = {events, 1};
  clap_input_events_t in = {&list, event_list_size, event_list_get};
  clap_output_events_t out = {NULL, output_try_push};
  instance->params->flush(instance->plugin, &in, &out);
  serve_callback(instance);
  return 1;
}

/* ---- state streams ---- */

typedef struct {
  uint8_t *data;
  size_t length;
  size_t capacity;
  size_t position;
} memory_stream_t;

static int64_t stream_write(const clap_ostream_t *stream, const void *buffer,
                            uint64_t size) {
  memory_stream_t *memory = stream->ctx;
  if (memory->length + size > memory->capacity) {
    size_t capacity = (memory->length + size) * 2 + 64;
    uint8_t *data = realloc(memory->data, capacity);
    if (!data) return -1;
    memory->data = data;
    memory->capacity = capacity;
  }
  memcpy(memory->data + memory->length, buffer, size);
  memory->length += size;
  return (int64_t)size;
}

static int64_t stream_read(const clap_istream_t *stream, void *buffer,
                           uint64_t size) {
  memory_stream_t *memory = stream->ctx;
  size_t available = memory->length - memory->position;
  size_t count = size < available ? (size_t)size : available;
  memcpy(buffer, memory->data + memory->position, count);
  memory->position += count;
  return (int64_t)count;
}

daw_clap_buffer *daw_clap_state_save(daw_clap_instance *instance) {
  if (!instance->state) {
    set_error("plug-in has no state extension");
    return NULL;
  }
  memory_stream_t memory = {NULL, 0, 0, 0};
  clap_ostream_t stream = {&memory, stream_write};
  bool ok = instance->state->save(instance->plugin, &stream);
  daw_clap_buffer *buffer = ok ? buffer_of(memory.data, memory.length) : NULL;
  if (!ok) set_error("state save failed");
  free(memory.data);
  serve_callback(instance);
  return buffer;
}

int32_t daw_clap_state_load(daw_clap_instance *instance, const uint8_t *data,
                            int32_t length) {
  if (!instance->state) {
    set_error("plug-in has no state extension");
    return 0;
  }
  memory_stream_t memory = {(uint8_t *)data, (size_t)length, (size_t)length, 0};
  clap_istream_t stream = {&memory, stream_read};
  bool ok = instance->state->load(instance->plugin, &stream);
  if (!ok) set_error("state load failed");
  refresh_params(instance);
  if (ok && instance->params) {
    /* Sync the restored values into the DSP. Some plug-ins
     * (DPF-based ones, measured with Nekobi) update their
     * parameter values on state load but only apply them
     * to the audio path when the values are flushed. */
    clap_event_param_value_t *events =
        calloc(instance->param_count ? instance->param_count : 1,
               sizeof(clap_event_param_value_t));
    const clap_event_header_t **headers =
        calloc(instance->param_count ? instance->param_count : 1,
               sizeof(void *));
    if (events && headers) {
      for (uint32_t i = 0; i < instance->param_count; i++) {
        double value = instance->param_infos[i].default_value;
        instance->params->get_value(instance->plugin,
                                    instance->param_infos[i].id, &value);
        events[i].header.size = sizeof(clap_event_param_value_t);
        events[i].header.type = CLAP_EVENT_PARAM_VALUE;
        events[i].param_id = instance->param_infos[i].id;
        events[i].cookie = instance->param_infos[i].cookie;
        events[i].note_id = -1;
        events[i].port_index = -1;
        events[i].channel = -1;
        events[i].key = -1;
        events[i].value = value;
        headers[i] = &events[i].header;
      }
      event_list_t list = {headers, instance->param_count};
      clap_input_events_t in = {&list, event_list_size, event_list_get};
      clap_output_events_t out = {NULL, output_try_push};
      instance->params->flush(instance->plugin, &in, &out);
    }
    free(events);
    free(headers);
  }
  serve_callback(instance);
  return ok ? 1 : 0;
}

/* ---- streaming and offline render ---- */

/* One processing session: activate, start, process blocks
 * with state carried across blocks, stop, deactivate. The
 * offline render is a session that runs as fast as it can;
 * real-time playback is the same session paced by a device.
 * Buffers are allocated at session start, not per block. */

static uint32_t read_u32(const uint8_t *data) {
  return (uint32_t)data[0] | ((uint32_t)data[1] << 8) |
         ((uint32_t)data[2] << 16) | ((uint32_t)data[3] << 24);
}
static double read_f32(const uint8_t *data) {
  uint32_t bits = read_u32(data);
  float value;
  memcpy(&value, &bits, sizeof(value));
  return value;
}

typedef union {
  clap_event_note_t note;
  clap_event_note_expression_t expression;
  clap_event_param_value_t param;
  clap_event_midi_t midi;
} any_event_t;

/* One MIDI pitch bend event for a cents deviation,
 * assuming the default bend range of two semitones. */
static void push_pitch_bend(any_event_t *converted, uint32_t *event_samples,
                            uint32_t *out, uint32_t sample, double cents) {
  int bend = 8192 + (int)(cents * 8192.0 / 200.0 + 0.5);
  if (bend < 0) bend = 0;
  if (bend > 16383) bend = 16383;
  any_event_t *event = &converted[*out];
  event_samples[(*out)++] = sample;
  event->midi.header.size = sizeof(clap_event_midi_t);
  event->midi.header.type = CLAP_EVENT_MIDI;
  event->midi.port_index = 0;
  event->midi.data[0] = 0xE0;
  event->midi.data[1] = (uint8_t)(bend & 0x7f);
  event->midi.data[2] = (uint8_t)((bend >> 7) & 0x7f);
}

/* Convert encoded event records to CLAP events. Times are
 * left as encoded; the caller rebases them per block.
 *
 * A note with nonzero cents carries its microtonal
 * deviation with it. In the CLAP dialect the note gets a
 * fresh note id and a tuning note expression (value in
 * semitones) at the same sample, right after the note-on,
 * so overlapping notes on one key stay separate. In the
 * MIDI dialect there is no per-note tuning, so the host
 * sends a channel pitch bend before the note-on and
 * restores the centre after the note-off, assuming the
 * default bend range of two semitones; simultaneous notes
 * with different cents on the channel cannot both be
 * right, which is a limit of the dialect, not of the
 * model. Either way the plug-in may ignore the tuning;
 * plugin_cli's tuning check measures whether it does. */
static bool convert_events(daw_clap_instance *instance,
                           const uint8_t *events_data,
                           int32_t events_length, any_event_t **converted,
                           uint32_t **event_samples, uint32_t *event_count) {
  uint32_t record_count =
      events_length > 0 ? (uint32_t)events_length / DAW_CLAP_EVENT_BYTES : 0;
  /* Each record expands to at most two CLAP events: the
   * note and its tuning, or a pitch bend and the note. */
  uint32_t capacity = record_count ? record_count * 2 : 1;
  *converted = calloc(capacity, sizeof(any_event_t));
  *event_samples = calloc(capacity, sizeof(uint32_t));
  if (!*converted || !*event_samples) {
    set_error("out of memory");
    free(*converted);
    free(*event_samples);
    *converted = NULL;
    *event_samples = NULL;
    *event_count = 0;
    return false;
  }
  bool use_midi = (instance->note_dialects & CLAP_NOTE_DIALECT_MIDI) &&
                  !(instance->note_dialects & CLAP_NOTE_DIALECT_CLAP);
  uint32_t out = 0;
  int32_t next_note_id = 1;
  for (uint32_t i = 0; i < record_count; i++) {
    const uint8_t *record = events_data + (size_t)i * DAW_CLAP_EVENT_BYTES;
    uint32_t sample = read_u32(record);
    uint32_t kind = read_u32(record + 4);
    int32_t key = (int32_t)read_u32(record + 8);
    uint32_t param_id = read_u32(record + 12);
    double value = read_f32(record + 16);
    double cents = read_f32(record + 20);
    if (kind == DAW_CLAP_EVENT_PARAM) {
      any_event_t *event = &(*converted)[out];
      (*event_samples)[out++] = sample;
      event->param.header.size = sizeof(clap_event_param_value_t);
      event->param.header.type = CLAP_EVENT_PARAM_VALUE;
      event->param.param_id = param_id;
      event->param.cookie = cookie_of(instance, param_id);
      event->param.note_id = -1;
      event->param.port_index = -1;
      event->param.channel = -1;
      event->param.key = -1;
      event->param.value = value;
    } else if (use_midi) {
      /* Pitch bend before the note-on, centre restored
       * after the note-off, at the same sample. */
      if (cents != 0.0 && kind == DAW_CLAP_EVENT_NOTE_ON)
        push_pitch_bend(*converted, *event_samples, &out, sample, cents);
      any_event_t *event = &(*converted)[out];
      (*event_samples)[out++] = sample;
      event->midi.header.size = sizeof(clap_event_midi_t);
      event->midi.header.type = CLAP_EVENT_MIDI;
      event->midi.port_index = 0;
      event->midi.data[0] = kind == DAW_CLAP_EVENT_NOTE_ON ? 0x90 : 0x80;
      event->midi.data[1] = (uint8_t)(key & 0x7f);
      int velocity = (int)(value * 127.0 + 0.5);
      if (velocity < 0) velocity = 0;
      if (velocity > 127) velocity = 127;
      event->midi.data[2] = (uint8_t)velocity;
      if (cents != 0.0 && kind != DAW_CLAP_EVENT_NOTE_ON)
        push_pitch_bend(*converted, *event_samples, &out, sample, 0.0);
    } else {
      int32_t note_id = -1;
      if (kind == DAW_CLAP_EVENT_NOTE_ON && cents != 0.0)
        note_id = next_note_id++;
      any_event_t *event = &(*converted)[out];
      (*event_samples)[out++] = sample;
      event->note.header.size = sizeof(clap_event_note_t);
      event->note.header.type =
          kind == DAW_CLAP_EVENT_NOTE_ON ? CLAP_EVENT_NOTE_ON
                                         : CLAP_EVENT_NOTE_OFF;
      event->note.note_id = note_id;
      event->note.port_index = 0;
      event->note.channel = 0;
      event->note.key = (int16_t)key;
      event->note.velocity = value;
      if (note_id >= 0) {
        any_event_t *expression = &(*converted)[out];
        (*event_samples)[out++] = sample;
        expression->expression.header.size =
            sizeof(clap_event_note_expression_t);
        expression->expression.header.type = CLAP_EVENT_NOTE_EXPRESSION;
        expression->expression.expression_id =
            CLAP_NOTE_EXPRESSION_TUNING;
        expression->expression.note_id = note_id;
        expression->expression.port_index = 0;
        expression->expression.channel = 0;
        expression->expression.key = (int16_t)key;
        expression->expression.value = cents / 100.0;
      }
    }
  }
  *event_count = out;
  return true;
}

static void free_stream_buffers(daw_clap_instance *instance) {
  free(instance->stream_in_storage);
  free(instance->stream_out_storage);
  free(instance->stream_in_pointers);
  free(instance->stream_out_pointers);
  free(instance->stream_audio_inputs);
  free(instance->stream_audio_outputs);
  instance->stream_in_storage = NULL;
  instance->stream_out_storage = NULL;
  instance->stream_in_pointers = NULL;
  instance->stream_out_pointers = NULL;
  instance->stream_audio_inputs = NULL;
  instance->stream_audio_outputs = NULL;
}

static bool stream_start_internal(daw_clap_instance *instance,
                                  int32_t sample_rate, int32_t block_frames,
                                  bool reset) {
  if (instance->streaming) {
    set_error("stream already started");
    return false;
  }
  if (sample_rate <= 0 || block_frames <= 0) {
    set_error("sample_rate and block_frames must be positive");
    return false;
  }
  if (instance->audio_outputs == 0) {
    set_error("plug-in has no audio output port");
    return false;
  }
  uint32_t total_in = 0;
  uint32_t total_out = 0;
  for (uint32_t i = 0; i < instance->audio_inputs; i++)
    total_in += instance->input_channels[i];
  for (uint32_t i = 0; i < instance->audio_outputs; i++)
    total_out += instance->output_channels[i];
  instance->stream_total_in = total_in;
  instance->stream_total_out = total_out;
  instance->stream_block_frames = block_frames;
  instance->stream_in_storage =
      calloc((size_t)(total_in ? total_in : 1) * block_frames, sizeof(float));
  instance->stream_out_storage = calloc(
      (size_t)(total_out ? total_out : 1) * block_frames, sizeof(float));
  instance->stream_in_pointers =
      calloc(total_in ? total_in : 1, sizeof(float *));
  instance->stream_out_pointers =
      calloc(total_out ? total_out : 1, sizeof(float *));
  instance->stream_audio_inputs =
      calloc(instance->audio_inputs ? instance->audio_inputs : 1,
             sizeof(clap_audio_buffer_t));
  instance->stream_audio_outputs =
      calloc(instance->audio_outputs, sizeof(clap_audio_buffer_t));
  if (!instance->stream_in_storage || !instance->stream_out_storage ||
      !instance->stream_in_pointers || !instance->stream_out_pointers ||
      !instance->stream_audio_inputs || !instance->stream_audio_outputs) {
    set_error("out of memory");
    free_stream_buffers(instance);
    return false;
  }
  uint32_t offset = 0;
  for (uint32_t port = 0; port < instance->audio_inputs; port++) {
    instance->stream_audio_inputs[port].data32 =
        instance->stream_in_pointers + offset;
    instance->stream_audio_inputs[port].channel_count =
        instance->input_channels[port];
    for (uint32_t ch = 0; ch < instance->input_channels[port]; ch++)
      instance->stream_in_pointers[offset + ch] =
          instance->stream_in_storage + (size_t)(offset + ch) * block_frames;
    offset += instance->input_channels[port];
  }
  offset = 0;
  for (uint32_t port = 0; port < instance->audio_outputs; port++) {
    instance->stream_audio_outputs[port].data32 =
        instance->stream_out_pointers + offset;
    instance->stream_audio_outputs[port].channel_count =
        instance->output_channels[port];
    for (uint32_t ch = 0; ch < instance->output_channels[port]; ch++)
      instance->stream_out_pointers[offset + ch] =
          instance->stream_out_storage + (size_t)(offset + ch) * block_frames;
    offset += instance->output_channels[port];
  }
  if (!instance->plugin->activate(instance->plugin, sample_rate, 1,
                                  (uint32_t)block_frames)) {
    set_error("plugin activate failed");
    free_stream_buffers(instance);
    return false;
  }
  instance->processing = true;
  if (!instance->plugin->start_processing(instance->plugin)) {
    instance->processing = false;
    instance->plugin->deactivate(instance->plugin);
    set_error("plugin start_processing failed");
    free_stream_buffers(instance);
    return false;
  }
  if (reset) {
    /* Offline renders are deterministic: clear voices and
     * filter state so the same events and state always give
     * the same samples. A real-time stream does not reset;
     * state loaded before the stream must sound. */
    instance->plugin->reset(instance->plugin);
  }
  instance->stream_steady_time = 0;
  instance->streaming = true;
  return true;
}

void daw_clap_stream_stop(daw_clap_instance *instance) {
  if (!instance->streaming) return;
  instance->plugin->stop_processing(instance->plugin);
  instance->processing = false;
  instance->plugin->deactivate(instance->plugin);
  instance->streaming = false;
  free_stream_buffers(instance);
  serve_callback(instance);
}

int32_t daw_clap_stream_start(daw_clap_instance *instance, int32_t sample_rate,
                              int32_t block_frames) {
  return stream_start_internal(instance, sample_rate, block_frames, false)
             ? 1
             : 0;
}

/* Process one block of converted events whose times are
 * already relative to the block. Input is interleaved
 * stereo float32 starting at input_offset frames; output
 * is interleaved stereo written at output_offset frames. */
static bool stream_process_converted(
    daw_clap_instance *instance, any_event_t *converted, uint32_t event_count,
    const uint8_t *input_data, int32_t input_frames, int32_t input_offset,
    float *output, int32_t output_offset, int32_t frames) {
  const clap_event_header_t **block_events =
      calloc(event_count ? event_count : 1, sizeof(void *));
  if (!block_events) {
    set_error("out of memory");
    return false;
  }
  for (uint32_t i = 0; i < event_count; i++)
    block_events[i] = &converted[i].note.header;
  if (input_data && instance->stream_total_in > 0) {
    for (int32_t i = 0; i < frames; i++) {
      int32_t at = input_offset + i;
      float left = 0.0f;
      float right = 0.0f;
      if (at < input_frames) {
        memcpy(&left, input_data + (size_t)at * 8, sizeof(float));
        memcpy(&right, input_data + (size_t)at * 8 + 4, sizeof(float));
      }
      for (uint32_t ch = 0; ch < instance->stream_total_in; ch++)
        instance->stream_in_pointers[ch][i] = ch == 1 ? right : left;
    }
  } else if (instance->stream_total_in > 0) {
    memset(instance->stream_in_storage, 0,
           (size_t)instance->stream_total_in * instance->stream_block_frames *
               sizeof(float));
  }
  memset(instance->stream_out_storage, 0,
         (size_t)(instance->stream_total_out ? instance->stream_total_out : 1) *
             instance->stream_block_frames * sizeof(float));
  event_list_t list = {block_events, event_count};
  clap_input_events_t in_events = {&list, event_list_size, event_list_get};
  clap_output_events_t out_events = {NULL, output_try_push};
  clap_process_t process = {
      .steady_time = instance->stream_steady_time,
      .frames_count = (uint32_t)frames,
      .transport = NULL,
      .audio_inputs = instance->stream_audio_inputs,
      .audio_outputs = instance->stream_audio_outputs,
      .audio_inputs_count = instance->audio_inputs,
      .audio_outputs_count = instance->audio_outputs,
      .in_events = &in_events,
      .out_events = &out_events,
  };
  int32_t status = instance->plugin->process(instance->plugin, &process);
  free(block_events);
  if (status == 0) {
    set_error("plugin process returned CLAP_PROCESS_ERROR");
    return false;
  }
  instance->stream_steady_time += frames;
  uint32_t channels = instance->output_channels[0];
  for (int32_t i = 0; i < frames; i++) {
    float left = channels > 0 ? instance->stream_out_pointers[0][i] : 0.0f;
    float right = channels > 1 ? instance->stream_out_pointers[1][i] : left;
    output[((size_t)output_offset + i) * 2] = left;
    output[((size_t)output_offset + i) * 2 + 1] = right;
  }
  return true;
}

daw_clap_buffer *daw_clap_stream_process(daw_clap_instance *instance,
                                         const uint8_t *events_data,
                                         int32_t events_length,
                                         const uint8_t *input_data,
                                         int32_t input_length,
                                         int32_t frames) {
  if (!instance->streaming) {
    set_error("stream not started");
    return NULL;
  }
  if (frames <= 0 || frames > instance->stream_block_frames) {
    set_error("frames must be within the stream block size");
    return NULL;
  }
  any_event_t *converted = NULL;
  uint32_t *event_samples = NULL;
  uint32_t event_count = 0;
  if (!convert_events(instance, events_data, events_length, &converted,
                      &event_samples, &event_count))
    return NULL;
  for (uint32_t i = 0; i < event_count; i++)
    converted[i].note.header.time = event_samples[i];
  float *output = calloc((size_t)frames * 2, sizeof(float));
  if (!output) {
    set_error("out of memory");
    free(converted);
    free(event_samples);
    return NULL;
  }
  bool ok = stream_process_converted(instance, converted, event_count,
                                     input_data, input_length / 8, 0, output,
                                     0, frames);
  free(converted);
  free(event_samples);
  if (!ok) {
    free(output);
    return NULL;
  }
  daw_clap_buffer *buffer =
      buffer_of(output, (size_t)frames * 2 * sizeof(float));
  free(output);
  return buffer;
}

daw_clap_buffer *daw_clap_render(daw_clap_instance *instance,
                                 const uint8_t *events_data,
                                 int32_t events_length,
                                 const uint8_t *input_data,
                                 int32_t input_length, int32_t frames,
                                 int32_t sample_rate, int32_t block_frames) {
  if (frames <= 0) {
    set_error("frames must be positive");
    return NULL;
  }
  any_event_t *converted = NULL;
  uint32_t *event_samples = NULL;
  uint32_t event_count = 0;
  if (!convert_events(instance, events_data, events_length, &converted,
                      &event_samples, &event_count))
    return NULL;
  float *output = calloc((size_t)frames * 2, sizeof(float));
  if (!output) {
    set_error("out of memory");
    free(converted);
    free(event_samples);
    return NULL;
  }
  if (!stream_start_internal(instance, sample_rate, block_frames, true)) {
    free(converted);
    free(event_samples);
    free(output);
    return NULL;
  }
  uint32_t next_event = 0;
  bool ok = true;
  for (int32_t start = 0; start < frames && ok; start += block_frames) {
    int32_t count =
        frames - start < block_frames ? frames - start : block_frames;
    uint32_t block_start_event = next_event;
    while (next_event < event_count &&
           event_samples[next_event] < (uint32_t)(start + count)) {
      any_event_t *event = &converted[next_event];
      event->note.header.time =
          event_samples[next_event] >= (uint32_t)start
              ? event_samples[next_event] - (uint32_t)start
              : 0;
      next_event++;
    }
    ok = stream_process_converted(
        instance, converted + block_start_event,
        next_event - block_start_event, input_data, input_length / 8, start,
        output, start, count);
  }
  daw_clap_stream_stop(instance);
  free(converted);
  free(event_samples);
  if (!ok) {
    free(output);
    return NULL;
  }
  daw_clap_buffer *buffer =
      buffer_of(output, (size_t)frames * 2 * sizeof(float));
  free(output);
  return buffer;
}
