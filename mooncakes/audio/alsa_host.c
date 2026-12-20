/* Real-time audio output and capture through ALSA, plus
 * the clock and the lock-free edit queue. ALSA is loaded
 * at run time
 * (libasound.so.2 is part of the base system; its headers
 * are not installed) and the entry points used here are
 * declared from the ALSA API documentation. On a typical
 * desktop the default device is PipeWire through the ALSA
 * plugin, so "default" reaches the desktop audio server
 * and "null" discards playback samples and returns capture
 * silence, both without pacing.
 *
 * Threading: the audio loop runs on the calling thread and
 * is paced by the blocking device write (or by absolute
 * sleep for the null device). The editor thread only pushes
 * into the SPSC queue; it never touches the device or the
 * project. That is the whole real-time design at this
 * stage: no callback thread owned by the device, no
 * priority scheduling, no process isolation.
 */

#define _POSIX_C_SOURCE 200809L

#include "daw_audio.h"

#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

/* ---- buffers and errors, same shape as the plug-in hosts ---- */

struct daw_audio_buffer {
  uint8_t *data;
  int32_t length;
};

static char last_error[512];

static void set_error(const char *message) {
  snprintf(last_error, sizeof(last_error), "%s",
           message ? message : "unknown error");
}

static daw_audio_buffer *buffer_of(const void *data, size_t length) {
  daw_audio_buffer *buffer = malloc(sizeof(*buffer));
  if (!buffer) return NULL;
  buffer->data = malloc(length ? length : 1);
  if (!buffer->data) {
    free(buffer);
    return NULL;
  }
  memcpy(buffer->data, data, length);
  buffer->length = (int32_t)length;
  return buffer;
}

static daw_audio_buffer *buffer_of_text(const char *text) {
  return buffer_of(text, strlen(text));
}

int32_t daw_audio_is_null(const void *ptr) { return ptr == NULL; }

daw_audio_buffer *daw_audio_last_error(void) {
  return buffer_of_text(last_error);
}

int32_t daw_audio_buffer_length(const daw_audio_buffer *buffer) {
  return buffer ? buffer->length : 0;
}

void daw_audio_buffer_copy(const daw_audio_buffer *buffer, uint8_t *dest,
                           int32_t length) {
  if (!buffer || !dest) return;
  int32_t count = length < buffer->length ? length : buffer->length;
  memcpy(dest, buffer->data, (size_t)count);
}

void daw_audio_buffer_free(daw_audio_buffer *buffer) {
  if (!buffer) return;
  free(buffer->data);
  free(buffer);
}

/* ---- clock ---- */

int64_t daw_now_ns(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
}

void daw_sleep_until_ns(int64_t deadline_ns) {
  struct timespec ts;
  ts.tv_sec = (time_t)(deadline_ns / 1000000000LL);
  ts.tv_nsec = (long)(deadline_ns % 1000000000LL);
  while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &ts, NULL) == EINTR) {
  }
}

void daw_sleep_ns(int64_t duration_ns) {
  if (duration_ns <= 0) return;
  daw_sleep_until_ns(daw_now_ns() + duration_ns);
}

/* ---- ALSA, loaded at run time ---- */

/* snd_pcm_format_t and snd_pcm_access_t values from the
 * ALSA API: S16_LE is 2, RW_INTERLEAVED is 3, playback
 * stream is 0. */
enum {
  DAW_PCM_STREAM_PLAYBACK = 0,
  DAW_PCM_STREAM_CAPTURE = 1,
  DAW_PCM_FORMAT_S16_LE = 2,
  DAW_PCM_ACCESS_RW_INTERLEAVED = 3
};

typedef struct snd_pcm snd_pcm_t;
typedef struct snd_pcm_hw_params snd_pcm_hw_params_t;
typedef unsigned long snd_pcm_uframes_t;
typedef long snd_pcm_sframes_t;

typedef struct {
  void *dso;
  int (*pcm_open)(snd_pcm_t **, const char *, int, int);
  int (*pcm_close)(snd_pcm_t *);
  int (*pcm_prepare)(snd_pcm_t *);
  int (*pcm_drain)(snd_pcm_t *);
  snd_pcm_sframes_t (*pcm_writei)(snd_pcm_t *, const void *,
                                  snd_pcm_uframes_t);
  snd_pcm_sframes_t (*pcm_readi)(snd_pcm_t *, void *, snd_pcm_uframes_t);
  int (*pcm_delay)(snd_pcm_t *, snd_pcm_sframes_t *);
  int (*pcm_recover)(snd_pcm_t *, int, int);
  const char *(*strerror)(int);
  size_t (*hw_params_sizeof)(void);
  int (*hw_params_any)(snd_pcm_t *, snd_pcm_hw_params_t *);
  int (*hw_params_set_access)(snd_pcm_t *, snd_pcm_hw_params_t *, int);
  int (*hw_params_set_format)(snd_pcm_t *, snd_pcm_hw_params_t *, int);
  int (*hw_params_set_channels)(snd_pcm_t *, snd_pcm_hw_params_t *,
                                unsigned int);
  int (*hw_params_set_rate_near)(snd_pcm_t *, snd_pcm_hw_params_t *,
                                 unsigned int *, int *);
  int (*hw_params_set_period_size_near)(snd_pcm_t *, snd_pcm_hw_params_t *,
                                        snd_pcm_uframes_t *, int *);
  int (*hw_params_set_buffer_size_near)(snd_pcm_t *, snd_pcm_hw_params_t *,
                                        snd_pcm_uframes_t *);
  int (*hw_params)(snd_pcm_t *, snd_pcm_hw_params_t *);
  int (*hw_params_get_period_size)(const snd_pcm_hw_params_t *,
                                   snd_pcm_uframes_t *, int *);
  int (*hw_params_get_buffer_size)(const snd_pcm_hw_params_t *,
                                   snd_pcm_uframes_t *);
  int (*hw_params_get_rate)(const snd_pcm_hw_params_t *, unsigned int *,
                            int *);
  int (*hw_params_get_channels)(const snd_pcm_hw_params_t *,
                                unsigned int *);
} alsa_t;

static alsa_t alsa;
static bool alsa_loaded;

static bool load_alsa(void) {
  if (alsa_loaded) return alsa.dso != NULL;
  alsa_loaded = true;
  alsa.dso = dlopen("libasound.so.2", RTLD_NOW | RTLD_LOCAL);
  if (!alsa.dso) {
    set_error(dlerror());
    return false;
  }
#define LOAD(field, symbol)                                                  \
  do {                                                                       \
    *(void **)&alsa.field = dlsym(alsa.dso, symbol);                         \
    if (!alsa.field) {                                                       \
      set_error("missing ALSA symbol " symbol);                              \
      return false;                                                          \
    }                                                                        \
  } while (0)
  LOAD(pcm_open, "snd_pcm_open");
  LOAD(pcm_close, "snd_pcm_close");
  LOAD(pcm_prepare, "snd_pcm_prepare");
  LOAD(pcm_drain, "snd_pcm_drain");
  LOAD(pcm_writei, "snd_pcm_writei");
  LOAD(pcm_readi, "snd_pcm_readi");
  LOAD(pcm_delay, "snd_pcm_delay");
  LOAD(pcm_recover, "snd_pcm_recover");
  LOAD(strerror, "snd_strerror");
  LOAD(hw_params_sizeof, "snd_pcm_hw_params_sizeof");
  LOAD(hw_params_any, "snd_pcm_hw_params_any");
  LOAD(hw_params_set_access, "snd_pcm_hw_params_set_access");
  LOAD(hw_params_set_format, "snd_pcm_hw_params_set_format");
  LOAD(hw_params_set_channels, "snd_pcm_hw_params_set_channels");
  LOAD(hw_params_set_rate_near, "snd_pcm_hw_params_set_rate_near");
  LOAD(hw_params_set_period_size_near, "snd_pcm_hw_params_set_period_size_near");
  LOAD(hw_params_set_buffer_size_near, "snd_pcm_hw_params_set_buffer_size_near");
  LOAD(hw_params, "snd_pcm_hw_params");
  LOAD(hw_params_get_period_size, "snd_pcm_hw_params_get_period_size");
  LOAD(hw_params_get_buffer_size, "snd_pcm_hw_params_get_buffer_size");
  LOAD(hw_params_get_rate, "snd_pcm_hw_params_get_rate");
  LOAD(hw_params_get_channels, "snd_pcm_hw_params_get_channels");
#undef LOAD
  return true;
}

struct daw_audio_device {
  snd_pcm_t *pcm;
  int32_t capture;
  char name[128];
  int32_t sample_rate;
  int32_t channels;
  int32_t period_frames;
  int32_t buffer_frames;
  int32_t xruns;
  int16_t *converted;
  int32_t converted_capacity; /* frames */
};

static daw_audio_device *open_device(const uint8_t *name, int32_t sample_rate,
                                     int32_t channels, int32_t period_frames,
                                     int32_t periods, int32_t capture) {
  last_error[0] = '\0';
  if (!load_alsa()) return NULL;
  daw_audio_device *device = calloc(1, sizeof(*device));
  if (!device) {
    set_error("out of memory");
    return NULL;
  }
  snprintf(device->name, sizeof(device->name), "%s", (const char *)name);
  device->capture = capture;
  int err = alsa.pcm_open(
      &device->pcm, device->name,
      capture ? DAW_PCM_STREAM_CAPTURE : DAW_PCM_STREAM_PLAYBACK, 0);
  if (err < 0) {
    set_error(alsa.strerror(err));
    free(device);
    return NULL;
  }
  snd_pcm_hw_params_t *params = malloc(alsa.hw_params_sizeof());
  if (!params) {
    set_error("out of memory");
    alsa.pcm_close(device->pcm);
    free(device);
    return NULL;
  }
  unsigned int rate = (unsigned int)sample_rate;
  snd_pcm_uframes_t period = (snd_pcm_uframes_t)period_frames;
  snd_pcm_uframes_t buffer = period * (snd_pcm_uframes_t)periods;
  err = alsa.hw_params_any(device->pcm, params);
  if (err >= 0)
    err = alsa.hw_params_set_access(device->pcm, params,
                                    DAW_PCM_ACCESS_RW_INTERLEAVED);
  if (err >= 0)
    err = alsa.hw_params_set_format(device->pcm, params,
                                    DAW_PCM_FORMAT_S16_LE);
  if (err >= 0)
    err = alsa.hw_params_set_channels(device->pcm, params,
                                      (unsigned int)channels);
  if (err >= 0)
    err = alsa.hw_params_set_rate_near(device->pcm, params, &rate, NULL);
  if (err >= 0)
    err = alsa.hw_params_set_period_size_near(device->pcm, params, &period,
                                              NULL);
  if (err >= 0)
    err = alsa.hw_params_set_buffer_size_near(device->pcm, params, &buffer);
  if (err >= 0) err = alsa.hw_params(device->pcm, params);
  if (err < 0) {
    set_error(alsa.strerror(err));
    free(params);
    alsa.pcm_close(device->pcm);
    free(device);
    return NULL;
  }
  unsigned int got_channels = 0;
  alsa.hw_params_get_rate(params, &rate, NULL);
  alsa.hw_params_get_channels(params, &got_channels);
  alsa.hw_params_get_period_size(params, &period, NULL);
  alsa.hw_params_get_buffer_size(params, &buffer);
  free(params);
  device->sample_rate = (int32_t)rate;
  device->channels = (int32_t)got_channels;
  device->period_frames = (int32_t)period;
  device->buffer_frames = (int32_t)buffer;
  err = alsa.pcm_prepare(device->pcm);
  if (err < 0) {
    set_error(alsa.strerror(err));
    alsa.pcm_close(device->pcm);
    free(device);
    return NULL;
  }
  return device;
}

daw_audio_device *daw_audio_open(const uint8_t *name, int32_t sample_rate,
                                 int32_t channels, int32_t period_frames,
                                 int32_t periods) {
  return open_device(name, sample_rate, channels, period_frames, periods, 0);
}

daw_audio_device *daw_audio_open_capture(const uint8_t *name,
                                         int32_t sample_rate,
                                         int32_t channels,
                                         int32_t period_frames,
                                         int32_t periods) {
  return open_device(name, sample_rate, channels, period_frames, periods, 1);
}

daw_audio_buffer *daw_audio_info(daw_audio_device *device) {
  char text[512];
  snprintf(text, sizeof(text),
           "device\t%s\n"
           "sample_rate\t%d\n"
           "channels\t%d\n"
           "period_frames\t%d\n"
           "buffer_frames\t%d\n"
           "capture\t%d\n",
           device->name, device->sample_rate, device->channels,
           device->period_frames, device->buffer_frames, device->capture);
  return buffer_of_text(text);
}

int32_t daw_audio_write(daw_audio_device *device, const uint8_t *samples,
                        int32_t frames) {
  if (frames > device->converted_capacity) {
    int16_t *grown = realloc(
        device->converted, (size_t)frames * (size_t)device->channels * 2);
    if (!grown) {
      set_error("out of memory");
      return -1;
    }
    device->converted = grown;
    device->converted_capacity = frames;
  }
  const float *input = (const float *)samples;
  for (int32_t i = 0; i < frames * device->channels; i++) {
    float value = input[i];
    if (value > 1.0f) value = 1.0f;
    if (value < -1.0f) value = -1.0f;
    device->converted[i] = (int16_t)(value * 32767.0f);
  }
  int32_t written = 0;
  while (written < frames) {
    snd_pcm_sframes_t result = alsa.pcm_writei(
        device->pcm, device->converted + (size_t)written * device->channels,
        (snd_pcm_uframes_t)(frames - written));
    if (result < 0) {
      device->xruns++;
      int err = alsa.pcm_recover(device->pcm, (int)result, 1);
      if (err < 0) {
        set_error(alsa.strerror(err));
        return -1;
      }
      continue;
    }
    written += (int32_t)result;
  }
  return written;
}

daw_audio_buffer *daw_audio_read(daw_audio_device *device, int32_t frames) {
  if (frames < 0) {
    set_error("negative frame count");
    return NULL;
  }
  if (frames > device->converted_capacity) {
    int16_t *grown = realloc(
        device->converted, (size_t)frames * (size_t)device->channels * 2);
    if (!grown) {
      set_error("out of memory");
      return NULL;
    }
    device->converted = grown;
    device->converted_capacity = frames;
  }
  /* Zero the region first: the null capture device
   * reports frames read without writing samples, so an
   * untouched region would otherwise hand back whatever
   * the conversion buffer held before. Silence is the
   * honest value for frames no device filled. */
  memset(device->converted, 0,
         (size_t)frames * (size_t)device->channels * 2);
  int32_t read = 0;
  while (read < frames) {
    snd_pcm_sframes_t result = alsa.pcm_readi(
        device->pcm, device->converted + (size_t)read * device->channels,
        (snd_pcm_uframes_t)(frames - read));
    if (result < 0) {
      device->xruns++;
      int err = alsa.pcm_recover(device->pcm, (int)result, 1);
      if (err < 0) {
        set_error(alsa.strerror(err));
        return NULL;
      }
      continue;
    }
    if (result == 0) break; /* remainder stays silence */
    read += (int32_t)result;
  }
  daw_audio_buffer *buffer = malloc(sizeof(*buffer));
  if (!buffer) {
    set_error("out of memory");
    return NULL;
  }
  buffer->length = frames * device->channels * 4;
  buffer->data = malloc(buffer->length ? (size_t)buffer->length : 1);
  if (!buffer->data) {
    free(buffer);
    set_error("out of memory");
    return NULL;
  }
  float *output = (float *)buffer->data;
  for (int32_t i = 0; i < frames * device->channels; i++)
    output[i] = device->converted[i] / 32768.0f;
  return buffer;
}

int32_t daw_audio_xruns(daw_audio_device *device) { return device->xruns; }

int32_t daw_audio_delay(daw_audio_device *device) {
  snd_pcm_sframes_t delay = -1;
  if (alsa.pcm_delay(device->pcm, &delay) < 0) return -1;
  return (int32_t)delay;
}

void daw_audio_drain(daw_audio_device *device) {
  alsa.pcm_drain(device->pcm);
}

void daw_audio_close(daw_audio_device *device) {
  if (!device) return;
  if (device->pcm) alsa.pcm_close(device->pcm);
  free(device->converted);
  free(device);
}

/* ---- lock-free SPSC edit queue ---- */

typedef struct {
  int32_t kind;
  int32_t x;
  int32_t y;
  float value; /* float32 is the precision of the event
                  boundary the value ends up on anyway */
} edit_command_t;

struct daw_edit_queue {
  edit_command_t *records;
  int32_t capacity; /* power of two */
  atomic_int head;  /* consumer position */
  atomic_int tail;  /* producer position */
};

daw_edit_queue *daw_edit_queue_create(int32_t capacity) {
  int32_t size = 16;
  while (size < capacity) size *= 2;
  daw_edit_queue *queue = calloc(1, sizeof(*queue));
  if (!queue) return NULL;
  queue->records = calloc((size_t)size, sizeof(edit_command_t));
  if (!queue->records) {
    free(queue);
    return NULL;
  }
  queue->capacity = size;
  atomic_init(&queue->head, 0);
  atomic_init(&queue->tail, 0);
  return queue;
}

void daw_edit_queue_free(daw_edit_queue *queue) {
  if (!queue) return;
  free(queue->records);
  free(queue);
}

int32_t daw_edit_push(daw_edit_queue *queue, int32_t kind, int32_t x,
                      int32_t y, double value) {
  int tail = atomic_load_explicit(&queue->tail, memory_order_relaxed);
  int head = atomic_load_explicit(&queue->head, memory_order_acquire);
  if (tail - head >= queue->capacity) return 0;
  edit_command_t *record = &queue->records[tail & (queue->capacity - 1)];
  record->kind = kind;
  record->x = x;
  record->y = y;
  record->value = (float)value;
  atomic_store_explicit(&queue->tail, tail + 1, memory_order_release);
  return 1;
}

daw_audio_buffer *daw_edit_pop(daw_edit_queue *queue) {
  int head = atomic_load_explicit(&queue->head, memory_order_relaxed);
  int tail = atomic_load_explicit(&queue->tail, memory_order_acquire);
  if (head == tail) return NULL;
  edit_command_t record = queue->records[head & (queue->capacity - 1)];
  atomic_store_explicit(&queue->head, head + 1, memory_order_release);
  uint8_t bytes[24];
  memset(bytes, 0, sizeof(bytes));
  memcpy(bytes, &record.kind, 4);
  memcpy(bytes + 4, &record.x, 4);
  memcpy(bytes + 8, &record.y, 4);
  memcpy(bytes + 16, &record.value, 4);
  return buffer_of(bytes, sizeof(bytes));
}

/* ---- editor thread ---- */

struct daw_editor {
  pthread_t thread;
  daw_edit_queue *queue;
  uint8_t *schedule;
  int32_t schedule_length;
};

static void *editor_main(void *arg) {
  daw_editor *editor = arg;
  int64_t start = daw_now_ns();
  for (int32_t offset = 0; offset + 32 <= editor->schedule_length;
       offset += 32) {
    const uint8_t *record = editor->schedule + offset;
    int64_t delay_ns;
    int32_t kind, x, y;
    float value;
    memcpy(&delay_ns, record, 8);
    memcpy(&kind, record + 8, 4);
    memcpy(&x, record + 12, 4);
    memcpy(&y, record + 16, 4);
    memcpy(&value, record + 24, 4);
    daw_sleep_until_ns(start + delay_ns);
    while (!daw_edit_push(editor->queue, kind, x, y, value)) {
      /* Queue full: the editor waits, the audio loop does
       * not. This is the asymmetry the queue exists for. */
      daw_sleep_ns(100000);
    }
  }
  return NULL;
}

daw_editor *daw_editor_start(daw_edit_queue *queue, const uint8_t *schedule,
                             int32_t schedule_length) {
  daw_editor *editor = calloc(1, sizeof(*editor));
  if (!editor) return NULL;
  editor->queue = queue;
  editor->schedule = malloc(schedule_length ? (size_t)schedule_length : 1);
  if (!editor->schedule) {
    free(editor);
    return NULL;
  }
  memcpy(editor->schedule, schedule, (size_t)schedule_length);
  editor->schedule_length = schedule_length;
  if (pthread_create(&editor->thread, NULL, editor_main, editor) != 0) {
    free(editor->schedule);
    free(editor);
    return NULL;
  }
  return editor;
}

void daw_editor_join(daw_editor *editor) {
  if (!editor) return;
  pthread_join(editor->thread, NULL);
  free(editor->schedule);
  free(editor);
}
