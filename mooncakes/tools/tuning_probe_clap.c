/* A minimal CLAP instrument that honours tuning note
 * expressions, written for this repository as a test
 * fixture. The real instruments at hand (Nekobi and Kars,
 * both DPF) accept only the MIDI note dialect and ignore
 * pitch bend, so without this probe the CLAP-dialect
 * tuning path in the host would never be exercised by a
 * plug-in that listens. This probe speaks only the CLAP
 * dialect, plays a sine per note, and applies the tuning
 * expression (semitones) to the note it names.
 *
 * Build and measure with `just tuning-probe`. The ABI
 * declarations are the same minimal transcription as in
 * mooncakes/clap/clap_host.c, from the CLAP specification
 * (https://github.com/free-audio/clap, MIT). */

#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  uint32_t major;
  uint32_t minor;
  uint32_t revision;
} clap_version_t;

typedef uint32_t clap_id;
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
  CLAP_EVENT_NOTE_EXPRESSION = 4
};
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

/* ---- the instrument ---- */

#define MAX_VOICES 32

typedef struct {
  bool active;
  bool releasing;
  int32_t note_id;
  int16_t key;
  double tuning; /* semitones */
  double phase;
  double gain;
} voice_t;

typedef struct {
  clap_plugin_t plugin;
  double sample_rate;
  voice_t voices[MAX_VOICES];
} probe_t;

static const char *const probe_features[] = {"instrument", NULL};

static const clap_plugin_descriptor_t probe_descriptor = {
    .clap_version = {1, 2, 2},
    .id = "maya0513.dawapp.tuning-probe",
    .name = "Tuning Probe",
    .vendor = "maya0513",
    .url = "",
    .manual_url = "",
    .support_url = "",
    .version = "1.0",
    .description = "Sine instrument honouring tuning note expressions",
    .features = probe_features,
};

static bool probe_init(const clap_plugin_t *plugin) {
  (void)plugin;
  return true;
}

static void probe_destroy(const clap_plugin_t *plugin) {
  free(plugin->plugin_data);
}

static bool probe_activate(const clap_plugin_t *plugin, double sample_rate,
                           uint32_t min_frames, uint32_t max_frames) {
  (void)min_frames;
  (void)max_frames;
  probe_t *probe = plugin->plugin_data;
  probe->sample_rate = sample_rate;
  memset(probe->voices, 0, sizeof(probe->voices));
  return true;
}

static void probe_deactivate(const clap_plugin_t *plugin) { (void)plugin; }
static bool probe_start(const clap_plugin_t *plugin) {
  (void)plugin;
  return true;
}
static void probe_stop(const clap_plugin_t *plugin) { (void)plugin; }

static void probe_reset(const clap_plugin_t *plugin) {
  probe_t *probe = plugin->plugin_data;
  memset(probe->voices, 0, sizeof(probe->voices));
}

static void probe_on_main_thread(const clap_plugin_t *plugin) {
  (void)plugin;
}

static void handle_event(probe_t *probe, const clap_event_header_t *header) {
  if (header->type == CLAP_EVENT_NOTE_ON) {
    const clap_event_note_t *note = (const clap_event_note_t *)header;
    for (int i = 0; i < MAX_VOICES; i++) {
      if (!probe->voices[i].active) {
        probe->voices[i] = (voice_t){.active = true,
                                     .releasing = false,
                                     .note_id = note->note_id,
                                     .key = note->key,
                                     .tuning = 0.0,
                                     .phase = 0.0,
                                     .gain = note->velocity * 0.5};
        return;
      }
    }
  } else if (header->type == CLAP_EVENT_NOTE_OFF) {
    const clap_event_note_t *note = (const clap_event_note_t *)header;
    for (int i = 0; i < MAX_VOICES; i++) {
      voice_t *voice = &probe->voices[i];
      if (voice->active && voice->key == note->key &&
          (note->note_id < 0 || voice->note_id == note->note_id))
        voice->releasing = true;
    }
  } else if (header->type == CLAP_EVENT_NOTE_EXPRESSION) {
    const clap_event_note_expression_t *expression =
        (const clap_event_note_expression_t *)header;
    if (expression->expression_id != CLAP_NOTE_EXPRESSION_TUNING) return;
    for (int i = 0; i < MAX_VOICES; i++) {
      voice_t *voice = &probe->voices[i];
      if (voice->active && voice->note_id == expression->note_id)
        voice->tuning = expression->value;
    }
  }
}

static int32_t probe_process(const clap_plugin_t *plugin,
                             const clap_process_t *process) {
  probe_t *probe = plugin->plugin_data;
  uint32_t event_count = process->in_events->size(process->in_events);
  uint32_t event_index = 0;
  for (uint32_t frame = 0; frame < process->frames_count; frame++) {
    while (event_index < event_count) {
      const clap_event_header_t *header =
          process->in_events->get(process->in_events, event_index);
      if (header->time > frame) break;
      handle_event(probe, header);
      event_index++;
    }
    double sample = 0.0;
    for (int i = 0; i < MAX_VOICES; i++) {
      voice_t *voice = &probe->voices[i];
      if (!voice->active) continue;
      double freq =
          440.0 * pow(2.0, (voice->key - 69 + voice->tuning) / 12.0);
      voice->phase += 2.0 * 3.141592653589793 * freq / probe->sample_rate;
      sample += sin(voice->phase) * voice->gain;
      if (voice->releasing) {
        voice->gain *= 0.9995;
        if (voice->gain < 0.0001) voice->active = false;
      }
    }
    if (process->audio_outputs_count > 0) {
      clap_audio_buffer_t *out = &process->audio_outputs[0];
      for (uint32_t channel = 0; channel < out->channel_count; channel++)
        out->data32[channel][frame] = (float)sample;
    }
  }
  return 1; /* CLAP_PROCESS_CONTINUE */
}

static uint32_t audio_ports_count(const clap_plugin_t *plugin, bool is_input) {
  (void)plugin;
  return is_input ? 0 : 1;
}

static bool audio_ports_get(const clap_plugin_t *plugin, uint32_t index,
                            bool is_input, clap_audio_port_info_t *info) {
  (void)plugin;
  if (is_input || index != 0) return false;
  memset(info, 0, sizeof(*info));
  info->id = 0;
  strcpy(info->name, "Out");
  info->flags = 1; /* main port */
  info->channel_count = 2;
  info->port_type = "stereo";
  info->in_place_pair = UINT32_MAX;
  return true;
}

static const clap_plugin_audio_ports_t audio_ports = {audio_ports_count,
                                                      audio_ports_get};

static uint32_t note_ports_count(const clap_plugin_t *plugin, bool is_input) {
  (void)plugin;
  return is_input ? 1 : 0;
}

static bool note_ports_get(const clap_plugin_t *plugin, uint32_t index,
                           bool is_input, clap_note_port_info_t *info) {
  (void)plugin;
  if (!is_input || index != 0) return false;
  memset(info, 0, sizeof(*info));
  info->id = 0;
  info->supported_dialects = 1; /* CLAP dialect only */
  info->preferred_dialect = 1;
  strcpy(info->name, "Notes");
  return true;
}

static const clap_plugin_note_ports_t note_ports = {note_ports_count,
                                                    note_ports_get};

static const void *probe_get_extension(const clap_plugin_t *plugin,
                                       const char *id) {
  (void)plugin;
  if (strcmp(id, "clap.audio-ports") == 0) return &audio_ports;
  if (strcmp(id, "clap.note-ports") == 0) return &note_ports;
  return NULL;
}

static uint32_t factory_count(const clap_plugin_factory_t *factory) {
  (void)factory;
  return 1;
}

static const clap_plugin_descriptor_t *
factory_descriptor(const clap_plugin_factory_t *factory, uint32_t index) {
  (void)factory;
  return index == 0 ? &probe_descriptor : NULL;
}

static const clap_plugin_t *factory_create(const clap_plugin_factory_t *factory,
                                           const clap_host_t *host,
                                           const char *plugin_id) {
  (void)factory;
  (void)host;
  if (strcmp(plugin_id, probe_descriptor.id) != 0) return NULL;
  probe_t *probe = calloc(1, sizeof(*probe));
  if (!probe) return NULL;
  probe->sample_rate = 44100.0;
  probe->plugin = (clap_plugin_t){
      .desc = &probe_descriptor,
      .plugin_data = probe,
      .init = probe_init,
      .destroy = probe_destroy,
      .activate = probe_activate,
      .deactivate = probe_deactivate,
      .start_processing = probe_start,
      .stop_processing = probe_stop,
      .reset = probe_reset,
      .process = probe_process,
      .get_extension = probe_get_extension,
      .on_main_thread = probe_on_main_thread,
  };
  return &probe->plugin;
}

static const clap_plugin_factory_t factory = {factory_count,
                                              factory_descriptor,
                                              factory_create};

static bool entry_init(const char *plugin_path) {
  (void)plugin_path;
  return true;
}

static void entry_deinit(void) {}

static const void *entry_get_factory(const char *factory_id) {
  if (strcmp(factory_id, "clap.plugin-factory") == 0) return &factory;
  return NULL;
}

__attribute__((visibility("default"))) const clap_plugin_entry_t clap_entry = {
    .clap_version = {1, 2, 2},
    .init = entry_init,
    .deinit = entry_deinit,
    .get_factory = entry_get_factory,
};
