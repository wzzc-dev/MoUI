#ifdef __linux__

#define _GNU_SOURCE

#include <errno.h>
#include <gio/gio.h>
#include <glib.h>
#include <math.h>
#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifdef MOUI_LINUX_HAVE_WAYLAND
#include <wayland-client.h>
#endif

#if defined(MOUI_LINUX_HAVE_X11) && defined(MOUI_LINUX_HAVE_XRANDR)
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#endif

#if defined(MOUI_LINUX_HAVE_X11) && defined(MOUI_LINUX_HAVE_XRANDR)
#include <X11/extensions/Xrandr.h>
#endif

#ifdef MOUI_LINUX_HAVE_PULSE
#include <pulse/mainloop.h>
#include <pulse/pulseaudio.h>
#endif

static moonbit_bytes_t moui_linux_empty_bytes(void) {
  return moonbit_make_bytes(0, 0);
}

static moonbit_bytes_t moui_linux_bytes_from_text(const char *text) {
  if (text == NULL) {
    return moui_linux_empty_bytes();
  }
  size_t length = strlen(text);
  if (length > (size_t)INT32_MAX) {
    return moui_linux_empty_bytes();
  }
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)length, 0);
  memcpy(bytes, text, length);
  return bytes;
}

static void moui_linux_json_string(GString *out, const char *text) {
  static const char hex[] = "0123456789abcdef";
  g_string_append_c(out, '"');
  if (text != NULL) {
    for (const unsigned char *cursor = (const unsigned char *)text;
         *cursor != '\0'; cursor++) {
      unsigned char value = *cursor;
      if (value == '"' || value == '\\') {
        g_string_append_c(out, '\\');
        g_string_append_c(out, (char)value);
      } else if (value < 0x20) {
        g_string_append_printf(out, "\\u00%c%c", hex[value >> 4],
                               hex[value & 0x0f]);
      } else {
        g_string_append_c(out, (char)value);
      }
    }
  }
  g_string_append_c(out, '"');
}

#ifdef MOUI_LINUX_HAVE_PULSE

typedef struct {
  pa_mainloop *loop;
  pa_context *context;
  int context_failed;
  int context_ready;
  int operation_done;
  int operation_failed;
  int have_sink;
  int muted;
  int channels;
  pa_volume_t average_volume;
  char *default_sink;
} MouiPulseQuery;

static void moui_pulse_state_cb(pa_context *context, void *userdata) {
  MouiPulseQuery *query = (MouiPulseQuery *)userdata;
  pa_context_state_t state = pa_context_get_state(context);
  if (state == PA_CONTEXT_READY) {
    query->context_ready = 1;
  } else if (state == PA_CONTEXT_FAILED || state == PA_CONTEXT_TERMINATED) {
    query->context_failed = 1;
    query->operation_done = 1;
  }
}

static void moui_pulse_server_cb(pa_context *context,
                                 const pa_server_info *info, void *userdata) {
  (void)context;
  MouiPulseQuery *query = (MouiPulseQuery *)userdata;
  if (info == NULL || info->default_sink_name == NULL ||
      info->default_sink_name[0] == '\0') {
    query->operation_failed = 1;
  } else {
    free(query->default_sink);
    query->default_sink = strdup(info->default_sink_name);
    if (query->default_sink == NULL) {
      query->operation_failed = 1;
    }
  }
  query->operation_done = 1;
}

static void moui_pulse_sink_cb(pa_context *context, const pa_sink_info *info,
                               int end_of_list, void *userdata) {
  (void)context;
  MouiPulseQuery *query = (MouiPulseQuery *)userdata;
  if (end_of_list < 0) {
    query->operation_failed = 1;
  } else if (end_of_list == 0 && info != NULL) {
    if (info->volume.channels == 0) {
      query->operation_failed = 1;
    } else {
      query->average_volume = pa_cvolume_avg(&info->volume);
      query->muted = info->mute ? 1 : 0;
      query->channels = (int)info->volume.channels;
      query->have_sink = 1;
    }
  }
  query->operation_done = 1;
}

static void moui_pulse_success_cb(pa_context *context, int success,
                                  void *userdata) {
  (void)context;
  MouiPulseQuery *query = (MouiPulseQuery *)userdata;
  query->operation_done = 1;
  if (!success) {
    query->operation_failed = 1;
  }
}

static int moui_pulse_wait_ready(MouiPulseQuery *query) {
  for (int index = 0; index < 500; index++) {
    int retval = 0;
    if (pa_mainloop_iterate(query->loop, 0, &retval) < 0) {
      return 0;
    }
    if (query->context_failed) {
      return 0;
    }
    if (query->context_ready) {
      return 1;
    }
    usleep(10000);
  }
  return 0;
}

static int moui_pulse_iterate(MouiPulseQuery *query, int limit) {
  for (int index = 0; index < limit; index++) {
    int retval = 0;
    if (pa_mainloop_iterate(query->loop, 0, &retval) < 0) {
      return 0;
    }
    if (query->context_failed) {
      return 0;
    }
    if (query->operation_done) {
      return 1;
    }
    usleep(10000);
  }
  return 0;
}

static int moui_pulse_wait_operation(MouiPulseQuery *query) {
  return moui_pulse_iterate(query, 500);
}

static void moui_pulse_destroy(MouiPulseQuery *query) {
  if (query->context != NULL) {
    pa_context_disconnect(query->context);
    pa_context_unref(query->context);
  }
  if (query->loop != NULL) {
    pa_mainloop_free(query->loop);
  }
  free(query->default_sink);
  memset(query, 0, sizeof(*query));
}

static int moui_pulse_connect(MouiPulseQuery *query) {
  memset(query, 0, sizeof(*query));
  query->loop = pa_mainloop_new();
  if (query->loop == NULL) {
    return 0;
  }
  pa_mainloop_api *api = pa_mainloop_get_api(query->loop);
  query->context = pa_context_new(api, "MoUI");
  if (query->context == NULL) {
    moui_pulse_destroy(query);
    return 0;
  }
  pa_context_set_state_callback(query->context, moui_pulse_state_cb, query);
  if (pa_context_connect(query->context, NULL, PA_CONTEXT_NOFLAGS, NULL) < 0) {
    moui_pulse_destroy(query);
    return 0;
  }
  if (!moui_pulse_wait_ready(query)) {
    moui_pulse_destroy(query);
    return 0;
  }
  return 1;
}

static int moui_pulse_resolve_default_sink(MouiPulseQuery *query) {
  query->operation_done = 0;
  query->operation_failed = 0;
  pa_operation *operation =
      pa_context_get_server_info(query->context, moui_pulse_server_cb, query);
  if (operation == NULL) {
    return 0;
  }
  if (!moui_pulse_wait_operation(query)) {
    pa_operation_unref(operation);
    return 0;
  }
  pa_operation_unref(operation);
  return query->default_sink != NULL && !query->operation_failed;
}

static int moui_pulse_get_sink(MouiPulseQuery *query) {
  if (!moui_pulse_resolve_default_sink(query)) {
    return 0;
  }
  query->operation_done = 0;
  query->operation_failed = 0;
  query->have_sink = 0;
  pa_operation *operation = pa_context_get_sink_info_by_name(
      query->context, query->default_sink, moui_pulse_sink_cb, query);
  if (operation == NULL) {
    return 0;
  }
  if (!moui_pulse_wait_operation(query)) {
    pa_operation_unref(operation);
    return 0;
  }
  pa_operation_unref(operation);
  return query->have_sink && !query->operation_failed;
}

static int moui_pulse_read(int *level_percent, int *muted) {
  MouiPulseQuery query;
  if (!moui_pulse_connect(&query)) {
    return 0;
  }
  if (!moui_pulse_get_sink(&query)) {
    moui_pulse_destroy(&query);
    return 0;
  }
  uint64_t scaled = (uint64_t)query.average_volume * 100u + PA_VOLUME_NORM / 2;
  int percent = (int)(scaled / PA_VOLUME_NORM);
  if (percent < 0) {
    percent = 0;
  } else if (percent > 100) {
    percent = 100;
  }
  *level_percent = percent;
  *muted = query.muted ? 1 : 0;
  moui_pulse_destroy(&query);
  return 1;
}

static int moui_pulse_set_level(int level_percent) {
  MouiPulseQuery query;
  if (!moui_pulse_connect(&query)) {
    return -1;
  }
  if (!moui_pulse_get_sink(&query)) {
    moui_pulse_destroy(&query);
    return -1;
  }
  uint64_t scaled = (uint64_t)level_percent * PA_VOLUME_NORM + 50u;
  pa_volume_t target = (pa_volume_t)(scaled / 100u);
  pa_cvolume volume;
  pa_cvolume_set(&volume, query.channels > 0 ? query.channels : 1, target);
  query.operation_done = 0;
  query.operation_failed = 0;
  pa_operation *operation = pa_context_set_sink_volume_by_name(
      query.context, query.default_sink, &volume, moui_pulse_success_cb,
      &query);
  if (operation == NULL || !moui_pulse_wait_operation(&query) ||
      query.operation_failed) {
    if (operation != NULL) {
      pa_operation_unref(operation);
    }
    moui_pulse_destroy(&query);
    return 0;
  }
  pa_operation_unref(operation);
  moui_pulse_destroy(&query);
  return 1;
}

static int moui_pulse_set_muted(int muted) {
  MouiPulseQuery query;
  if (!moui_pulse_connect(&query)) {
    return -1;
  }
  if (!moui_pulse_get_sink(&query)) {
    moui_pulse_destroy(&query);
    return -1;
  }
  query.operation_done = 0;
  query.operation_failed = 0;
  pa_operation *operation = pa_context_set_sink_mute_by_name(
      query.context, query.default_sink, muted ? 1 : 0, moui_pulse_success_cb,
      &query);
  if (operation == NULL || !moui_pulse_wait_operation(&query) ||
      query.operation_failed) {
    if (operation != NULL) {
      pa_operation_unref(operation);
    }
    moui_pulse_destroy(&query);
    return 0;
  }
  pa_operation_unref(operation);
  moui_pulse_destroy(&query);
  return 1;
}

#else

static int moui_pulse_read(int *level_percent, int *muted) {
  (void)level_percent;
  (void)muted;
  return 0;
}

static int moui_pulse_set_level(int level_percent) {
  (void)level_percent;
  return -1;
}

static int moui_pulse_set_muted(int muted) {
  (void)muted;
  return -1;
}

#endif

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_system_volume_read(void) {
  int level_percent = 0;
  int muted = 0;
  if (!moui_pulse_read(&level_percent, &muted)) {
    return moui_linux_empty_bytes();
  }
  char json[96];
  int written = snprintf(json, sizeof(json),
                         "{\"level_percent\":%d,\"muted\":%s}",
                         level_percent, muted ? "true" : "false");
  if (written < 0 || written >= (int)sizeof(json)) {
    return moui_linux_empty_bytes();
  }
  return moui_linux_bytes_from_text(json);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_system_volume_set_level(int32_t level_percent) {
  if (level_percent < 0 || level_percent > 100) {
    return 0;
  }
  return (int32_t)moui_pulse_set_level((int)level_percent);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_system_volume_set_muted(int32_t muted) {
  return (int32_t)moui_pulse_set_muted(muted != 0);
}

typedef struct {
  int32_t id;
  int32_t x;
  int32_t y;
  int32_t width;
  int32_t height;
  int32_t scale;
  int32_t refresh_millihz;
  int32_t work_x;
  int32_t work_y;
  int32_t work_width;
  int32_t work_height;
  int primary;
  char *name;
  char *description;
  char *make;
  char *model;
  int have_current_mode;
  int have_geometry;
  int have_scale;
} MouiDisplayEntry;

typedef struct {
  MouiDisplayEntry *entries;
  size_t length;
  size_t capacity;
} MouiDisplayList;

static void moui_display_list_free(MouiDisplayList *list) {
  for (size_t index = 0; index < list->length; index++) {
    free(list->entries[index].name);
    free(list->entries[index].description);
    free(list->entries[index].make);
    free(list->entries[index].model);
  }
  free(list->entries);
  memset(list, 0, sizeof(*list));
}

static MouiDisplayEntry *moui_display_list_append(MouiDisplayList *list) {
  if (list->length == list->capacity) {
    size_t next = list->capacity == 0 ? 4 : list->capacity * 2;
    MouiDisplayEntry *entries =
        (MouiDisplayEntry *)realloc(list->entries, next * sizeof(*entries));
    if (entries == NULL) {
      return NULL;
    }
    memset(entries + list->capacity, 0,
           (next - list->capacity) * sizeof(*entries));
    list->entries = entries;
    list->capacity = next;
  }
  MouiDisplayEntry *entry = &list->entries[list->length++];
  memset(entry, 0, sizeof(*entry));
  entry->scale = 0;
  entry->refresh_millihz = 0;
  entry->work_width = 0;
  entry->work_height = 0;
  entry->id = (int32_t)(list->length - 1);
  return entry;
}

static int moui_display_list_valid(const MouiDisplayList *list) {
  if (list->length == 0) {
    return 0;
  }
  for (size_t index = 0; index < list->length; index++) {
    const MouiDisplayEntry *entry = &list->entries[index];
    if (entry->width <= 0 || entry->height <= 0 || entry->scale <= 0 ||
        entry->refresh_millihz <= 0 || entry->work_width <= 0 ||
        entry->work_height <= 0 || entry->name == NULL ||
        entry->name[0] == '\0') {
      return 0;
    }
  }
  return 1;
}

static moonbit_bytes_t moui_display_json(const MouiDisplayList *list) {
  if (!moui_display_list_valid(list)) {
    return moui_linux_empty_bytes();
  }
  GString *json = g_string_new("{\"displays\":[");
  for (size_t index = 0; index < list->length; index++) {
    const MouiDisplayEntry *entry = &list->entries[index];
    if (index > 0) {
      g_string_append_c(json, ',');
    }
    g_string_append(json, "{\"id\":");
    moui_linux_json_string(json, entry->name);
    g_string_append(json, ",\"name\":");
    moui_linux_json_string(
        json, entry->description != NULL && entry->description[0] != '\0'
                  ? entry->description
                  : entry->name);
    g_string_append_printf(
        json,
        ",\"is_primary\":%s,\"width\":%d,\"height\":%d,\"scale_percent\":%d,"
        "\"refresh_millihz\":%d,\"work_area\":{\"x\":%d,\"y\":%d,"
        "\"width\":%d,\"height\":%d}}",
        entry->primary ? "true" : "false", entry->width, entry->height,
        entry->scale, entry->refresh_millihz, entry->work_x, entry->work_y,
        entry->work_width, entry->work_height);
  }
  g_string_append(json, "]}");
  moonbit_bytes_t bytes =
      moui_linux_bytes_from_text(json->str);
  g_string_free(json, TRUE);
  return bytes;
}

#ifdef MOUI_LINUX_HAVE_WAYLAND

struct MouiWaylandOutput {
  struct wl_output *output;
  MouiDisplayEntry *entry;
};

typedef struct {
  struct wl_display *display;
  struct wl_registry *registry;
  MouiDisplayList list;
  struct MouiWaylandOutput *outputs;
  size_t output_length;
  size_t output_capacity;
} MouiWaylandDisplay;

static void moui_wayland_geometry(void *data, struct wl_output *output,
                                  int32_t x, int32_t y,
                                  int32_t physical_width,
                                  int32_t physical_height, int32_t subpixel,
                                  const char *make, const char *model,
                                  int32_t transform) {
  (void)output;
  (void)physical_width;
  (void)physical_height;
  (void)subpixel;
  (void)transform;
  MouiDisplayEntry *entry = (MouiDisplayEntry *)data;
  entry->x = x;
  entry->y = y;
  free(entry->make);
  free(entry->model);
  entry->make = make == NULL ? NULL : strdup(make);
  entry->model = model == NULL ? NULL : strdup(model);
  entry->have_geometry = 1;
}

static void moui_wayland_mode(void *data, struct wl_output *output,
                              uint32_t flags, int32_t width, int32_t height,
                              int32_t refresh) {
  (void)output;
  if ((flags & WL_OUTPUT_MODE_CURRENT) == 0) {
    return;
  }
  MouiDisplayEntry *entry = (MouiDisplayEntry *)data;
  entry->width = width;
  entry->height = height;
  entry->refresh_millihz = refresh;
  entry->have_current_mode = 1;
}

static void moui_wayland_done(void *data, struct wl_output *output) {
  (void)data;
  (void)output;
}

static void moui_wayland_scale(void *data, struct wl_output *output,
                               int32_t factor) {
  (void)output;
  MouiDisplayEntry *entry = (MouiDisplayEntry *)data;
  entry->scale = factor * 100;
  entry->have_scale = 1;
}

static void moui_wayland_name(void *data, struct wl_output *output,
                              const char *name) {
  (void)output;
  MouiDisplayEntry *entry = (MouiDisplayEntry *)data;
  free(entry->name);
  entry->name = name == NULL ? NULL : strdup(name);
}

static void moui_wayland_description(void *data, struct wl_output *output,
                                     const char *description) {
  (void)output;
  MouiDisplayEntry *entry = (MouiDisplayEntry *)data;
  free(entry->description);
  entry->description = description == NULL ? NULL : strdup(description);
}

static const struct wl_output_listener moui_wayland_output_listener = {
    moui_wayland_geometry,
    moui_wayland_mode,
    moui_wayland_done,
    moui_wayland_scale,
    moui_wayland_name,
    moui_wayland_description,
};

static int moui_wayland_append_output(MouiWaylandDisplay *display,
                                      struct wl_output *output) {
  if (display->output_length == display->output_capacity) {
    size_t next = display->output_capacity == 0 ? 4 : display->output_capacity * 2;
    struct MouiWaylandOutput *outputs = (struct MouiWaylandOutput *)realloc(
        display->outputs, next * sizeof(*outputs));
    if (outputs == NULL) {
      return 0;
    }
    memset(outputs + display->output_capacity, 0,
           (next - display->output_capacity) * sizeof(*outputs));
    display->outputs = outputs;
    display->output_capacity = next;
  }
  struct MouiWaylandOutput *slot = &display->outputs[display->output_length++];
  memset(slot, 0, sizeof(*slot));
  slot->output = output;
  slot->entry = (MouiDisplayEntry *)calloc(1, sizeof(*slot->entry));
  if (slot->entry == NULL) {
    slot->output = NULL;
    display->output_length--;
    return 0;
  }
  return 1;
}

static void moui_wayland_registry_global(void *data, struct wl_registry *registry,
                                         uint32_t name, const char *interface,
                                         uint32_t version) {
  MouiWaylandDisplay *display = (MouiWaylandDisplay *)data;
  if (strcmp(interface, "wl_output") != 0) {
    return;
  }
  uint32_t bind_version = version < 4 ? version : 4;
  struct wl_output *output = (struct wl_output *)wl_registry_bind(
      registry, name, &wl_output_interface, bind_version);
  if (output == NULL || !moui_wayland_append_output(display, output)) {
    if (output != NULL) {
      wl_output_destroy(output);
    }
    return;
  }
  struct MouiWaylandOutput *slot = &display->outputs[display->output_length - 1];
  wl_output_add_listener(output, &moui_wayland_output_listener, slot->entry);
}

static void moui_wayland_registry_global_remove(void *data,
                                                struct wl_registry *registry,
                                                uint32_t name) {
  (void)data;
  (void)registry;
  (void)name;
}

static const struct wl_registry_listener moui_wayland_registry_listener = {
    moui_wayland_registry_global,
    moui_wayland_registry_global_remove,
};

static int moui_wayland_read(MouiDisplayList *list) {
  moui_display_list_free(list);
  MouiWaylandDisplay display;
  memset(&display, 0, sizeof(display));
  display.display = wl_display_connect(NULL);
  if (display.display == NULL) {
    return 0;
  }
  display.registry = wl_display_get_registry(display.display);
  if (display.registry == NULL) {
    wl_display_disconnect(display.display);
    return 0;
  }
  wl_registry_add_listener(display.registry, &moui_wayland_registry_listener,
                           &display);
  if (wl_display_roundtrip(display.display) < 0 ||
      wl_display_roundtrip(display.display) < 0) {
    for (size_t index = 0; index < display.output_length; index++) {
      if (display.outputs[index].output != NULL) {
        wl_output_destroy(display.outputs[index].output);
      }
      free(display.outputs[index].entry);
    }
    free(display.outputs);
    wl_registry_destroy(display.registry);
    wl_display_disconnect(display.display);
    return 0;
  }
  if (display.output_length == 0) {
    free(display.outputs);
    wl_registry_destroy(display.registry);
    wl_display_disconnect(display.display);
    return 0;
  }
  list->entries = (MouiDisplayEntry *)calloc(
      display.output_length, sizeof(*list->entries));
  if (list->entries == NULL) {
    for (size_t index = 0; index < display.output_length; index++) {
      if (display.outputs[index].output != NULL) {
        wl_output_destroy(display.outputs[index].output);
      }
      free(display.outputs[index].entry);
    }
    free(display.outputs);
    wl_registry_destroy(display.registry);
    wl_display_disconnect(display.display);
    return 0;
  }
  list->length = display.output_length;
  list->capacity = display.output_length;
  for (size_t index = 0; index < display.output_length; index++) {
    MouiDisplayEntry *source = display.outputs[index].entry;
    MouiDisplayEntry *target = &list->entries[index];
    *target = *source;
    source->name = NULL;
    source->description = NULL;
    source->make = NULL;
    source->model = NULL;
    if (target->name == NULL || target->name[0] == '\0') {
      char fallback[64];
      snprintf(fallback, sizeof(fallback), "wayland-output-%zu", index);
      free(target->name);
      target->name = strdup(fallback);
    }
    if (!target->have_current_mode || !target->have_geometry) {
      target->width = 0;
    }
    target->work_x = target->x;
    target->work_y = target->y;
    target->work_width = target->width;
    target->work_height = target->height;
    target->primary = 0;
    if (target->description == NULL) {
      if (target->make != NULL && target->model != NULL) {
        size_t length = strlen(target->make) + strlen(target->model) + 2;
        target->description = (char *)malloc(length);
        if (target->description != NULL) {
          snprintf(target->description, length, "%s %s", target->make,
                   target->model);
        }
      }
    }
    if (target->description == NULL || target->description[0] == '\0') {
      free(target->description);
      target->description = strdup(target->name);
    }
    if (target->scale == 0) {
      target->scale = 100;
    }
  }
  for (size_t index = 0; index < display.output_length; index++) {
    if (display.outputs[index].output != NULL) {
      wl_output_destroy(display.outputs[index].output);
    }
    free(display.outputs[index].entry);
  }
  free(display.outputs);
  wl_registry_destroy(display.registry);
  wl_display_disconnect(display.display);
  return moui_display_list_valid(list);
}

#else

static int moui_wayland_read(MouiDisplayList *list) {
  (void)list;
  return 0;
}

#endif

#if defined(MOUI_LINUX_HAVE_X11) && defined(MOUI_LINUX_HAVE_XRANDR)

static int moui_x11_work_area(Display *display, Window root, int32_t output_x,
                              int32_t output_y, int32_t output_width,
                              int32_t output_height, int32_t *x, int32_t *y,
                              int32_t *width, int32_t *height) {
  *x = output_x;
  *y = output_y;
  *width = output_width;
  *height = output_height;
  Atom work_area_atom = XInternAtom(display, "_NET_WORKAREA", True);
  Atom current_desktop_atom = XInternAtom(display, "_NET_CURRENT_DESKTOP", True);
  if (work_area_atom == None) {
    return 1;
  }
  Atom actual_type = None;
  int actual_format = 0;
  unsigned long item_count = 0;
  unsigned long bytes_after = 0;
  unsigned char *data = NULL;
  if (XGetWindowProperty(display, root, work_area_atom, 0, 32, False,
                         XA_CARDINAL, &actual_type, &actual_format, &item_count,
                         &bytes_after, &data) != Success ||
      data == NULL || actual_format != 32 || item_count < 4) {
    if (data != NULL) {
      XFree(data);
    }
    return 1;
  }
  unsigned long desktop = 0;
  if (current_desktop_atom != None) {
    Atom desktop_type = None;
    int desktop_format = 0;
    unsigned long desktop_items = 0;
    unsigned long desktop_after = 0;
    unsigned char *desktop_data = NULL;
    if (XGetWindowProperty(display, root, current_desktop_atom, 0, 1, False,
                           XA_CARDINAL, &desktop_type, &desktop_format,
                           &desktop_items, &desktop_after,
                           &desktop_data) == Success &&
        desktop_data != NULL && desktop_format == 32 &&
        desktop_items >= 1) {
      desktop = (unsigned long)((long *)desktop_data)[0];
    }
    if (desktop_data != NULL) {
      XFree(desktop_data);
    }
  }
  unsigned long offset = desktop * 4;
  if (offset + 4 > item_count) {
    offset = 0;
  }
  long *values = (long *)data;
  int32_t work_x = (int32_t)values[offset];
  int32_t work_y = (int32_t)values[offset + 1];
  int32_t work_width = (int32_t)values[offset + 2];
  int32_t work_height = (int32_t)values[offset + 3];
  XFree(data);
  int32_t left = output_x > work_x ? output_x : work_x;
  int32_t top = output_y > work_y ? output_y : work_y;
  int32_t right = output_x + output_width < work_x + work_width
                      ? output_x + output_width
                      : work_x + work_width;
  int32_t bottom = output_y + output_height < work_y + work_height
                       ? output_y + output_height
                       : work_y + work_height;
  if (right > left && bottom > top) {
    *x = left;
    *y = top;
    *width = right - left;
    *height = bottom - top;
  }
  return 1;
}

static int moui_x11_read(MouiDisplayList *list) {
  moui_display_list_free(list);
  Display *display = XOpenDisplay(NULL);
  if (display == NULL) {
    return 0;
  }
  int event_base = 0;
  int error_base = 0;
  if (!XRRQueryExtension(display, &event_base, &error_base)) {
    XCloseDisplay(display);
    return 0;
  }
  Window root = DefaultRootWindow(display);
  XRRScreenResources *resources = XRRGetScreenResourcesCurrent(display, root);
  if (resources == NULL) {
    XCloseDisplay(display);
    return 0;
  }
  RROutput primary_output = XRRGetOutputPrimary(display, root);
  size_t connected = 0;
  for (int index = 0; index < resources->noutput; index++) {
    XRROutputInfo *output_info =
        XRRGetOutputInfo(display, resources, resources->outputs[index]);
    if (output_info == NULL) {
      continue;
    }
    if (output_info->connection == RR_Connected && output_info->crtc != None) {
      XRRCrtcInfo *crtc_info =
          XRRGetCrtcInfo(display, resources, output_info->crtc);
      if (crtc_info == NULL) {
        XRRFreeOutputInfo(output_info);
        continue;
      }
      if (crtc_info->width > 0 && crtc_info->height > 0 &&
          crtc_info->mode != None) {
        connected++;
      }
      XRRFreeCrtcInfo(crtc_info);
    }
    XRRFreeOutputInfo(output_info);
  }
  if (connected == 0) {
    XRRFreeScreenResources(resources);
    XCloseDisplay(display);
    return 0;
  }
  list->entries =
      (MouiDisplayEntry *)calloc(connected, sizeof(*list->entries));
  if (list->entries == NULL) {
    XRRFreeScreenResources(resources);
    XCloseDisplay(display);
    return 0;
  }
  list->capacity = connected;
  for (int index = 0; index < resources->noutput; index++) {
    RROutput output_id = resources->outputs[index];
    XRROutputInfo *output_info =
        XRRGetOutputInfo(display, resources, output_id);
    if (output_info == NULL) {
      continue;
    }
    if (output_info->connection != RR_Connected || output_info->crtc == None) {
      XRRFreeOutputInfo(output_info);
      continue;
    }
    XRRCrtcInfo *crtc_info =
        XRRGetCrtcInfo(display, resources, output_info->crtc);
    if (crtc_info == NULL || crtc_info->width == 0 || crtc_info->height == 0 ||
        crtc_info->mode == None) {
      if (crtc_info != NULL) {
        XRRFreeCrtcInfo(crtc_info);
      }
      XRRFreeOutputInfo(output_info);
      continue;
    }
    XRRModeInfo *mode_info = NULL;
    for (int mode_index = 0; mode_index < resources->nmode; mode_index++) {
      if (resources->modes[mode_index].id == crtc_info->mode) {
        mode_info = &resources->modes[mode_index];
        break;
      }
    }
    if (mode_info == NULL || mode_info->hTotal == 0 ||
        mode_info->vTotal == 0 || mode_info->dotClock == 0) {
      XRRFreeCrtcInfo(crtc_info);
      XRRFreeOutputInfo(output_info);
      free(list->entries);
      memset(list, 0, sizeof(*list));
      XRRFreeScreenResources(resources);
      XCloseDisplay(display);
      return 0;
    }
    MouiDisplayEntry *entry = &list->entries[list->length++];
    memset(entry, 0, sizeof(*entry));
    entry->id = (int32_t)(list->length - 1);
    entry->x = crtc_info->x;
    entry->y = crtc_info->y;
    entry->width = (int32_t)crtc_info->width;
    entry->height = (int32_t)crtc_info->height;
    entry->scale = 100;
    entry->refresh_millihz = (int32_t)llround(
        1000.0 * (double)mode_info->dotClock /
        ((double)mode_info->hTotal * (double)mode_info->vTotal));
    entry->name = strndup(output_info->name, output_info->nameLen);
    entry->description = entry->name == NULL ? NULL : strdup(entry->name);
    entry->primary = output_id == primary_output ? 1 : 0;
    moui_x11_work_area(display, root, entry->x, entry->y, entry->width,
                       entry->height, &entry->work_x, &entry->work_y,
                       &entry->work_width, &entry->work_height);
    XRRFreeCrtcInfo(crtc_info);
    XRRFreeOutputInfo(output_info);
  }
  XRRFreeScreenResources(resources);
  XCloseDisplay(display);
  return moui_display_list_valid(list);
}

#else

static int moui_x11_read(MouiDisplayList *list) {
  (void)list;
  return 0;
}

#endif

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_display_list_read(void) {
  MouiDisplayList list;
  memset(&list, 0, sizeof(list));
  if (!moui_wayland_read(&list)) {
    moui_display_list_free(&list);
    if (!moui_x11_read(&list)) {
      moui_display_list_free(&list);
      return moui_linux_empty_bytes();
    }
  }
  moonbit_bytes_t bytes = moui_display_json(&list);
  moui_display_list_free(&list);
  return bytes;
}

static int moui_power_supply_read(int *on_ac, int *have_battery,
                                  int *battery_percent) {
  *on_ac = 0;
  *have_battery = 0;
  *battery_percent = 0;
  const char *root = "/sys/class/power_supply";
  GError *error = NULL;
  GDir *directory = g_dir_open(root, 0, &error);
  if (directory == NULL) {
    if (error != NULL) {
      g_error_free(error);
    }
    return 0;
  }
  int recognized = 0;
  int battery_sum = 0;
  int battery_count = 0;
  for (const gchar *name = g_dir_read_name(directory); name != NULL;
       name = g_dir_read_name(directory)) {
    gchar *type_path = g_build_filename(root, name, "type", NULL);
    gchar *type = NULL;
    if (!g_file_get_contents(type_path, &type, NULL, NULL)) {
      g_free(type_path);
      continue;
    }
    g_free(type_path);
    g_strstrip(type);
    if (strcmp(type, "Mains") == 0 || strcmp(type, "AC") == 0 ||
        strcmp(type, "USB") == 0) {
      gchar *online_path = g_build_filename(root, name, "online", NULL);
      gchar *online = NULL;
      if (!g_file_get_contents(online_path, &online, NULL, NULL)) {
        g_free(online_path);
        g_free(type);
        g_dir_close(directory);
        return 0;
      }
      g_free(online_path);
      g_strstrip(online);
      if (strcmp(online, "1") == 0) {
        *on_ac = 1;
      } else if (strcmp(online, "0") != 0) {
        g_free(online);
        g_free(type);
        g_dir_close(directory);
        return 0;
      }
      g_free(online);
      recognized++;
    } else if (strcmp(type, "Battery") == 0) {
      gchar *capacity_path = g_build_filename(root, name, "capacity", NULL);
      gchar *capacity = NULL;
      if (!g_file_get_contents(capacity_path, &capacity, NULL, NULL)) {
        g_free(capacity_path);
        g_free(type);
        g_dir_close(directory);
        return 0;
      }
      g_free(capacity_path);
      g_strstrip(capacity);
      char *end = NULL;
      long value = strtol(capacity, &end, 10);
      g_free(capacity);
      if (end == NULL || *end != '\0' || value < 0 || value > 100) {
        g_free(type);
        g_dir_close(directory);
        return 0;
      }
      battery_sum += (int)value;
      battery_count++;
      recognized++;
    }
    g_free(type);
  }
  g_dir_close(directory);
  if (recognized == 0) {
    return 0;
  }
  if (battery_count > 0) {
    *have_battery = 1;
    *battery_percent = (battery_sum + battery_count / 2) / battery_count;
  }
  return 1;
}

static int g_moui_power_inhibit_fd = -1;
static int g_moui_power_atexit_registered = 0;

static void moui_power_release_inhibit(void) {
  if (g_moui_power_inhibit_fd >= 0) {
    close(g_moui_power_inhibit_fd);
    g_moui_power_inhibit_fd = -1;
  }
}

static void moui_power_atexit(void) { moui_power_release_inhibit(); }

static int moui_power_acquire_inhibit(void) {
  if (g_moui_power_inhibit_fd >= 0) {
    return 1;
  }
  GError *error = NULL;
  GDBusConnection *connection = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
  if (connection == NULL) {
    if (error != NULL) {
      g_error_free(error);
    }
    return -1;
  }
  GUnixFDList *out_fd_list = NULL;
  GVariant *reply = g_dbus_connection_call_with_unix_fd_list_sync(
      connection, "org.freedesktop.login1", "/org/freedesktop/login1",
      "org.freedesktop.login1.Manager", "Inhibit",
      g_variant_new("(ssss)", "sleep", "MoUI",
                    "MoUI requested sleep inhibition", "block"),
      G_VARIANT_TYPE("(h)"), G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &out_fd_list,
      NULL, &error);
  g_object_unref(connection);
  if (reply == NULL) {
    if (error != NULL) {
      g_error_free(error);
    }
    if (out_fd_list != NULL) {
      g_object_unref(out_fd_list);
    }
    return -1;
  }
  gint handle = -1;
  g_variant_get(reply, "(h)", &handle);
  g_variant_unref(reply);
  if (out_fd_list == NULL) {
    return -1;
  }
  int fd = g_unix_fd_list_get(out_fd_list, handle, &error);
  g_object_unref(out_fd_list);
  if (fd < 0) {
    if (error != NULL) {
      g_error_free(error);
    }
    return -1;
  }
  if (!g_moui_power_atexit_registered) {
    atexit(moui_power_atexit);
    g_moui_power_atexit_registered = 1;
  }
  g_moui_power_inhibit_fd = fd;
  return 1;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_power_status_read(void) {
  int on_ac = 0;
  int have_battery = 0;
  int battery_percent = 0;
  if (!moui_power_supply_read(&on_ac, &have_battery, &battery_percent)) {
    return moui_linux_empty_bytes();
  }
  char json[128];
  if (have_battery) {
    snprintf(json, sizeof(json),
             "{\"on_ac\":%s,\"battery_percent\":%d,\"sleep_inhibited\":%s}",
             on_ac ? "true" : "false", battery_percent,
             g_moui_power_inhibit_fd >= 0 ? "true" : "false");
  } else {
    snprintf(json, sizeof(json),
             "{\"on_ac\":%s,\"battery_percent\":null,"
             "\"sleep_inhibited\":%s}",
             on_ac ? "true" : "false",
             g_moui_power_inhibit_fd >= 0 ? "true" : "false");
  }
  return moui_linux_bytes_from_text(json);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_power_set_sleep_inhibited(int32_t inhibited) {
  if (inhibited) {
    return (int32_t)moui_power_acquire_inhibit();
  }
  moui_power_release_inhibit();
  return 1;
}

#else

#include <moonbit.h>
#include <stdint.h>

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_system_volume_read(void) {
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_system_volume_set_level(int32_t level_percent) {
  (void)level_percent;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_system_volume_set_muted(int32_t muted) {
  (void)muted;
  return -1;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_display_list_read(void) {
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_power_status_read(void) {
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_power_set_sleep_inhibited(int32_t inhibited) {
  (void)inhibited;
  return -1;
}

#endif
