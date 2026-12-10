#ifdef __linux__

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <unistd.h>
#include <sys/wait.h>
#include <glib.h>
#include <gio/gio.h>
#include <moonbit.h>

static char *capture_command(const char *command);

MOONBIT_FFI_EXPORT int32_t moui_linux_accessibility_high_contrast(void) {
  const char *value = getenv("MOUI_ACCESSIBILITY_CONTRAST");
  if (value) {
    return strcmp(value, "high") == 0 || strcmp(value, "1") == 0 ? 1 : 0;
  }
  char *theme = capture_command(
      "gsettings get org.gnome.desktop.a11y.interface high-contrast 2>/dev/null");
  int32_t enabled = theme && strcmp(theme, "true") == 0 ? 1 : 0;
  free(theme);
  return enabled;
}

MOONBIT_FFI_EXPORT int32_t moui_linux_accessibility_reduce_motion(void) {
  const char *value = getenv("MOUI_REDUCED_MOTION");
  if (value) {
    return strcmp(value, "1") == 0 || strcmp(value, "true") == 0 ? 1 : 0;
  }
  char *animations = capture_command(
      "gsettings get org.gnome.desktop.interface enable-animations 2>/dev/null");
  int32_t reduced = animations && strcmp(animations, "false") == 0 ? 1 : 0;
  free(animations);
  return reduced;
}

MOONBIT_FFI_EXPORT double moui_linux_accessibility_text_scale(void) {
  const char *override = getenv("MOUI_TEXT_SCALE");
  char *value = override ? strdup(override) : capture_command(
      "gsettings get org.gnome.desktop.interface text-scaling-factor 2>/dev/null");
  if (!value) return 0.0;
  char *end = NULL;
  double scale = strtod(value, &end);
  int valid = end && *end == '\0' && scale > 0.0;
  free(value);
  return valid ? scale : 0.0;
}

static char *copy_bytes(const uint8_t *bytes, int32_t len,
                        const char *fallback) {
  if (!bytes || len <= 0) {
    return strdup(fallback);
  }
  char *out = (char *)malloc((size_t)len + 1);
  if (!out) {
    return NULL;
  }
  memcpy(out, bytes, (size_t)len);
  out[len] = '\0';
  return out;
}

static char *shell_quote(const char *text) {
  if (!text) {
    return strdup("''");
  }
  size_t len = strlen(text);
  char *out = (char *)malloc(len * 4 + 3);
  if (!out) {
    return NULL;
  }
  char *dst = out;
  *dst++ = '\'';
  for (size_t i = 0; i < len; ++i) {
    if (text[i] == '\'') {
      memcpy(dst, "'\\''", 4);
      dst += 4;
    } else {
      *dst++ = text[i];
    }
  }
  *dst++ = '\'';
  *dst = '\0';
  return out;
}

static char *gvariant_quote_string(const char *text) {
  if (!text) {
    return strdup("''");
  }
  size_t len = strlen(text);
  char *out = (char *)malloc(len * 2 + 3);
  if (!out) {
    return NULL;
  }
  char *dst = out;
  *dst++ = '\'';
  for (size_t i = 0; i < len; ++i) {
    if (text[i] == '\'' || text[i] == '\\') {
      *dst++ = '\\';
    }
    *dst++ = text[i];
  }
  *dst++ = '\'';
  *dst = '\0';
  return out;
}

static int run_command(const char *command) {
  int status = system(command);
  return status != -1 && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

static char *capture_command(const char *command) {
  FILE *pipe = popen(command, "r");
  if (!pipe) {
    return NULL;
  }
  size_t capacity = 4096;
  size_t length = 0;
  char *buffer = (char *)malloc(capacity);
  if (!buffer) {
    pclose(pipe);
    return NULL;
  }
  while (!feof(pipe)) {
    char chunk[2048];
    size_t count = fread(chunk, 1, sizeof(chunk), pipe);
    if (count > 0) {
      if (length + count + 1 > capacity) {
        size_t next_capacity = capacity * 2;
        while (length + count + 1 > next_capacity) {
          next_capacity *= 2;
        }
        char *next = (char *)realloc(buffer, next_capacity);
        if (!next) {
          free(buffer);
          pclose(pipe);
          return NULL;
        }
        buffer = next;
        capacity = next_capacity;
      }
      memcpy(buffer + length, chunk, count);
      length += count;
    }
  }
  int status = pclose(pipe);
  if (status == -1 || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
    free(buffer);
    return NULL;
  }
  while (length > 0 && (buffer[length - 1] == '\n' ||
                        buffer[length - 1] == '\r')) {
    length--;
  }
  buffer[length] = '\0';
  return buffer;
}

static moonbit_bytes_t read_binary_command(const char *command) {
  FILE *pipe = popen(command, "r");
  if (!pipe) {
    return moonbit_make_bytes(0, 0);
  }
  size_t capacity = 4096;
  size_t length = 0;
  uint8_t *buffer = (uint8_t *)malloc(capacity);
  if (!buffer) {
    pclose(pipe);
    return moonbit_make_bytes(0, 0);
  }
  while (!feof(pipe)) {
    if (length + 2048 > capacity) {
      size_t next_capacity = capacity * 2;
      uint8_t *next = (uint8_t *)realloc(buffer, next_capacity);
      if (!next) {
        free(buffer);
        pclose(pipe);
        return moonbit_make_bytes(0, 0);
      }
      buffer = next;
      capacity = next_capacity;
    }
    size_t n = fread(buffer + length, 1, capacity - length, pipe);
    if (n == 0) {
      break;
    }
    length += n;
  }
  int status = pclose(pipe);
  if (status != 0 || length == 0) {
    free(buffer);
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t result = moonbit_make_bytes((int32_t)length, 0);
  memcpy(result, buffer, length);
  free(buffer);
  return result;
}

static int hex_digit(char c) {
  if (c >= '0' && c <= '9') {
    return c - '0';
  }
  if (c >= 'a' && c <= 'f') {
    return 10 + c - 'a';
  }
  if (c >= 'A' && c <= 'F') {
    return 10 + c - 'A';
  }
  return -1;
}

static char *decode_file_uri(const char *uri, size_t len) {
  const char *prefix = "file://";
  size_t prefix_len = strlen(prefix);
  if (!uri || len < prefix_len || strncmp(uri, prefix, prefix_len) != 0) {
    return NULL;
  }
  const char *cursor = uri + prefix_len;
  size_t remaining = len - prefix_len;
  if (remaining >= 10 && strncmp(cursor, "localhost/", 10) == 0) {
    cursor += 9;
    remaining -= 9;
  } else if (remaining > 0 && cursor[0] != '/') {
    const char *slash = memchr(cursor, '/', remaining);
    if (!slash) {
      return NULL;
    }
    remaining -= (size_t)(slash - cursor);
    cursor = slash;
  }
  char *out = (char *)malloc(remaining + 1);
  if (!out) {
    return NULL;
  }
  size_t out_len = 0;
  for (size_t i = 0; i < remaining; ++i) {
    if (cursor[i] == '%' && i + 2 < remaining) {
      int hi = hex_digit(cursor[i + 1]);
      int lo = hex_digit(cursor[i + 2]);
      if (hi >= 0 && lo >= 0) {
        out[out_len++] = (char)((hi << 4) | lo);
        i += 2;
        continue;
      }
    }
    out[out_len++] = cursor[i];
  }
  out[out_len] = '\0';
  return out;
}

static char *append_line(char *text, size_t *len, size_t *capacity,
                         const char *line) {
  if (!line || !line[0]) {
    return text;
  }
  size_t line_len = strlen(line);
  size_t needed = *len + line_len + 2;
  if (needed > *capacity) {
    size_t next_capacity = *capacity ? *capacity * 2 : 256;
    while (needed > next_capacity) {
      next_capacity *= 2;
    }
    char *next = (char *)realloc(text, next_capacity);
    if (!next) {
      free(text);
      return NULL;
    }
    text = next;
    *capacity = next_capacity;
  }
  if (*len > 0) {
    text[(*len)++] = '\n';
  }
  memcpy(text + *len, line, line_len);
  *len += line_len;
  text[*len] = '\0';
  return text;
}

static char *append_text(char *text, size_t *len, size_t *capacity,
                         const char *chunk) {
  if (!chunk) {
    return text;
  }
  size_t chunk_len = strlen(chunk);
  size_t needed = *len + chunk_len + 1;
  if (needed > *capacity) {
    size_t next_capacity = *capacity ? *capacity * 2 : 256;
    while (needed > next_capacity) {
      next_capacity *= 2;
    }
    char *next = (char *)realloc(text, next_capacity);
    if (!next) {
      free(text);
      return NULL;
    }
    text = next;
    *capacity = next_capacity;
  }
  memcpy(text + *len, chunk, chunk_len);
  *len += chunk_len;
  text[*len] = '\0';
  return text;
}

typedef struct MouiLinuxMenuCommand {
  int enabled;
  char *label;
} MouiLinuxMenuCommand;

static void free_menu_commands(MouiLinuxMenuCommand *commands, int32_t count) {
  if (!commands) {
    return;
  }
  for (int32_t i = 0; i < count; ++i) {
    free(commands[i].label);
  }
  free(commands);
}

static int parse_menu_command(const char *bytes, int32_t length,
                              int32_t *offset,
                              MouiLinuxMenuCommand *command) {
  if (*offset >= length) {
    return 0;
  }
  char enabled_char = bytes[*offset];
  if (enabled_char != '0' && enabled_char != '1') {
    return 0;
  }
  command->enabled = enabled_char == '1';
  *offset += 1;
  if (*offset >= length || bytes[*offset] != ':') {
    return 0;
  }
  *offset += 1;
  int32_t label_length = 0;
  while (*offset < length && bytes[*offset] >= '0' && bytes[*offset] <= '9') {
    int32_t digit = bytes[*offset] - '0';
    if (label_length > (INT32_MAX - digit) / 10) {
      return 0;
    }
    label_length = label_length * 10 + digit;
    *offset += 1;
  }
  if (*offset >= length || bytes[*offset] != ':') {
    return 0;
  }
  *offset += 1;
  if (label_length < 0 || label_length > length - *offset) {
    return 0;
  }
  command->label = (char *)malloc((size_t)label_length + 1);
  if (!command->label) {
    return 0;
  }
  memcpy(command->label, bytes + *offset, (size_t)label_length);
  command->label[label_length] = '\0';
  *offset += label_length;
  if (*offset < length && bytes[*offset] == '\n') {
    *offset += 1;
  }
  return 1;
}

static MouiLinuxMenuCommand *parse_menu_commands(const char *bytes,
                                                 int32_t length,
                                                 int32_t *count_out) {
  int32_t count = 1;
  for (int32_t i = 0; i < length; ++i) {
    if (bytes[i] == '\n') {
      count += 1;
    }
  }
  MouiLinuxMenuCommand *commands =
      (MouiLinuxMenuCommand *)calloc((size_t)count, sizeof(MouiLinuxMenuCommand));
  if (!commands) {
    return NULL;
  }
  int32_t offset = 0;
  int32_t parsed = 0;
  while (offset < length) {
    if (!parse_menu_command(bytes, length, &offset, &commands[parsed])) {
      free_menu_commands(commands, parsed + 1);
      return NULL;
    }
    parsed += 1;
  }
  *count_out = parsed;
  return commands;
}

static int command_exists(const char *name) {
  size_t command_len = strlen(name) + 32;
  char *command = (char *)malloc(command_len);
  if (!command) {
    return 0;
  }
  snprintf(command, command_len, "command -v %s >/dev/null 2>&1", name);
  int ok = run_command(command);
  free(command);
  return ok;
}

static char *menu_display_label(const MouiLinuxMenuCommand *command) {
  if (command->enabled) {
    return strdup(command->label ? command->label : "");
  }
  const char *label = command->label ? command->label : "";
  size_t len = strlen(label) + 12;
  char *display = (char *)malloc(len);
  if (!display) {
    return NULL;
  }
  snprintf(display, len, "%s (disabled)", label);
  return display;
}

static char *build_zenity_menu_command(MouiLinuxMenuCommand *commands,
                                       int32_t count) {
  size_t len = 0;
  size_t capacity = 0;
  char *command = NULL;
  command = append_text(command, &len, &capacity,
                        "zenity --list --title='MoUI Menu' --hide-header "
                        "--hide-column=1 --print-column=1 "
                        "--column='Index' --column='Command'");
  for (int32_t i = 0; i < count && command; ++i) {
    char index[32];
    snprintf(index, sizeof(index), "%d", i);
    char *display = menu_display_label(&commands[i]);
    char *quoted_index = shell_quote(index);
    char *quoted_label = shell_quote(display ? display : "");
    free(display);
    if (!quoted_index || !quoted_label) {
      free(quoted_index);
      free(quoted_label);
      free(command);
      return NULL;
    }
    command = append_text(command, &len, &capacity, " ");
    command = append_text(command, &len, &capacity, quoted_index);
    command = append_text(command, &len, &capacity, " ");
    command = append_text(command, &len, &capacity, quoted_label);
    free(quoted_index);
    free(quoted_label);
  }
  if (command) {
    command = append_text(command, &len, &capacity, " 2>/dev/null");
  }
  return command;
}

static char *build_kdialog_menu_command(MouiLinuxMenuCommand *commands,
                                        int32_t count) {
  size_t len = 0;
  size_t capacity = 0;
  char *command = NULL;
  command = append_text(command, &len, &capacity, "kdialog --menu 'MoUI Menu'");
  for (int32_t i = 0; i < count && command; ++i) {
    char index[32];
    snprintf(index, sizeof(index), "%d", i);
    char *display = menu_display_label(&commands[i]);
    char *quoted_index = shell_quote(index);
    char *quoted_label = shell_quote(display ? display : "");
    free(display);
    if (!quoted_index || !quoted_label) {
      free(quoted_index);
      free(quoted_label);
      free(command);
      return NULL;
    }
    command = append_text(command, &len, &capacity, " ");
    command = append_text(command, &len, &capacity, quoted_index);
    command = append_text(command, &len, &capacity, " ");
    command = append_text(command, &len, &capacity, quoted_label);
    free(quoted_index);
    free(quoted_label);
  }
  if (command) {
    command = append_text(command, &len, &capacity, " 2>/dev/null");
  }
  return command;
}

static int32_t parse_selected_menu_index(const char *selection, int32_t count) {
  if (!selection || !selection[0]) {
    return -1;
  }
  errno = 0;
  char *end = NULL;
  long value = strtol(selection, &end, 10);
  if (errno != 0 || end == selection || value < 0 || value >= count) {
    return -1;
  }
  while (*end == ' ' || *end == '\t' || *end == '\n' || *end == '\r') {
    end++;
  }
  if (*end != '\0') {
    return -1;
  }
  return (int32_t)value;
}

static int32_t show_menu_with_command(char *command, int32_t count) {
  if (!command) {
    return -2;
  }
  char *selection = capture_command(command);
  free(command);
  int32_t selected = parse_selected_menu_index(selection, count);
  free(selection);
  return selected;
}

static moonbit_bytes_t bytes_from_string(const char *text) {
  if (!text || !text[0]) {
    return moonbit_make_bytes(0, 0);
  }
  int32_t len = (int32_t)strlen(text);
  moonbit_bytes_t bytes = moonbit_make_bytes(len, 0);
  memcpy(bytes, text, (size_t)len);
  return bytes;
}

static char *moui_linux_settings_directory(void) {
  const char *xdg = getenv("XDG_CONFIG_HOME");
  const char *home = getenv("HOME");
  char *base = NULL;
  if (xdg && xdg[0]) {
    base = strdup(xdg);
  } else if (home && home[0]) {
    size_t length = strlen(home) + strlen("/.config") + 1;
    base = (char *)malloc(length);
    if (base) {
      snprintf(base, length, "%s/.config", home);
    }
  }
  if (!base) {
    return NULL;
  }
  size_t moui_length = strlen(base) + strlen("/moui") + 1;
  char *moui = (char *)malloc(moui_length);
  if (!moui) {
    free(base);
    return NULL;
  }
  snprintf(moui, moui_length, "%s/moui", base);
  size_t settings_length = strlen(moui) + strlen("/settings") + 1;
  char *settings = (char *)malloc(settings_length);
  if (!settings) {
    free(moui);
    free(base);
    return NULL;
  }
  snprintf(settings, settings_length, "%s/settings", moui);
  if ((mkdir(base, 0700) != 0 && errno != EEXIST) ||
      (mkdir(moui, 0700) != 0 && errno != EEXIST) ||
      (mkdir(settings, 0700) != 0 && errno != EEXIST)) {
    free(settings);
    settings = NULL;
  }
  free(moui);
  free(base);
  return settings;
}

static char *moui_linux_settings_path(moonbit_bytes_t key) {
  int32_t key_length = (int32_t)Moonbit_array_length(key);
  if (key_length <= 0) {
    return NULL;
  }
  char *directory = moui_linux_settings_directory();
  if (!directory) {
    return NULL;
  }
  static const char digits[] = "0123456789abcdef";
  size_t directory_length = strlen(directory);
  size_t path_length = directory_length + 1 + (size_t)key_length * 2 + 1;
  char *path = (char *)malloc(path_length);
  if (!path) {
    free(directory);
    return NULL;
  }
  memcpy(path, directory, directory_length);
  path[directory_length] = '/';
  for (int32_t i = 0; i < key_length; ++i) {
    uint8_t byte = ((const uint8_t *)key)[i];
    path[directory_length + 1 + (size_t)i * 2] = digits[byte >> 4];
    path[directory_length + 2 + (size_t)i * 2] = digits[byte & 0x0f];
  }
  path[path_length - 1] = '\0';
  free(directory);
  return path;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_settings_has_value(moonbit_bytes_t key) {
  char *path = moui_linux_settings_path(key);
  if (!path) {
    return 0;
  }
  int exists = access(path, F_OK) == 0 ? 1 : 0;
  free(path);
  return exists;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_settings_read(moonbit_bytes_t key) {
  char *path = moui_linux_settings_path(key);
  if (!path) {
    return moonbit_make_bytes(0, 0);
  }
  FILE *file = fopen(path, "rb");
  free(path);
  if (!file || fseek(file, 0, SEEK_END) != 0) {
    if (file) fclose(file);
    return moonbit_make_bytes(0, 0);
  }
  long size = ftell(file);
  if (size < 0 || size > INT32_MAX || fseek(file, 0, SEEK_SET) != 0) {
    fclose(file);
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t result = moonbit_make_bytes((int32_t)size, 0);
  if (size > 0 && fread(result, 1, (size_t)size, file) != (size_t)size) {
    fclose(file);
    return moonbit_make_bytes(0, 0);
  }
  fclose(file);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_settings_write(moonbit_bytes_t key, moonbit_bytes_t value) {
  char *path = moui_linux_settings_path(key);
  if (!path) {
    return 0;
  }
  size_t temp_length = strlen(path) + 48;
  char *temp = (char *)malloc(temp_length);
  if (!temp) {
    free(path);
    return 0;
  }
  snprintf(temp, temp_length, "%s.tmp.%ld", path, (long)getpid());
  FILE *file = fopen(temp, "wb");
  int32_t value_length = (int32_t)Moonbit_array_length(value);
  int ok = file != NULL;
  if (ok && value_length > 0) {
    ok = fwrite(value, 1, (size_t)value_length, file) == (size_t)value_length;
  }
  if (file && fclose(file) != 0) {
    ok = 0;
  }
  if (ok) {
    chmod(temp, 0600);
    ok = rename(temp, path) == 0;
  }
  if (!ok) {
    unlink(temp);
  }
  free(temp);
  free(path);
  return ok ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_settings_remove(moonbit_bytes_t key) {
  char *path = moui_linux_settings_path(key);
  if (!path) {
    return 0;
  }
  int ok = unlink(path) == 0 || errno == ENOENT;
  free(path);
  return ok ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_open_url(const uint8_t *url, int32_t url_len) {
  char *url_text = copy_bytes(url, url_len, "");
  if (!url_text || !url_text[0]) {
    free(url_text);
    return 0;
  }
  char *quoted = shell_quote(url_text);
  if (!quoted) {
    free(url_text);
    return 0;
  }
  size_t portal_len =
      strlen(quoted) + 220;
  char *portal = (char *)malloc(portal_len);
  if (!portal) {
    free(quoted);
    free(url_text);
    return 0;
  }
  snprintf(portal, portal_len,
           "gdbus call --session --dest org.freedesktop.portal.Desktop "
           "--object-path /org/freedesktop/portal/desktop "
           "--method org.freedesktop.portal.OpenURI.OpenURI '' %s '{}' "
           ">/dev/null 2>&1",
           quoted);
  int ok = run_command(portal);
  if (!ok) {
    size_t fallback_len = strlen(quoted) + 40;
    char *fallback = (char *)malloc(fallback_len);
    if (fallback) {
      snprintf(fallback, fallback_len, "xdg-open %s >/dev/null 2>&1", quoted);
      ok = run_command(fallback);
      free(fallback);
    }
  }
  free(portal);
  free(quoted);
  free(url_text);
  return ok ? 1 : 0;
}

typedef struct {
  GMainLoop *loop;
  guint response;
  GVariant *results;
  gboolean received;
  gboolean timed_out;
} PortalFileDialogWait;

static void portal_file_dialog_on_response(
    GDBusConnection *connection, const gchar *sender_name,
    const gchar *object_path, const gchar *interface_name,
    const gchar *signal_name, GVariant *parameters, gpointer user_data) {
  (void)connection;
  (void)sender_name;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  PortalFileDialogWait *wait = (PortalFileDialogWait *)user_data;
  if (wait->received) {
    return;
  }
  guint response = 2;
  GVariant *results = NULL;
  g_variant_get(parameters, "(u@a{sv})", &response, &results);
  wait->response = response;
  wait->results = results;
  wait->received = TRUE;
  g_main_loop_quit(wait->loop);
}

static gboolean portal_file_dialog_on_timeout(gpointer user_data) {
  PortalFileDialogWait *wait = (PortalFileDialogWait *)user_data;
  wait->timed_out = TRUE;
  g_main_loop_quit(wait->loop);
  return G_SOURCE_REMOVE;
}

static char *portal_file_dialog(int32_t kind, const char *title,
                                const char *default_name) {
  GError *error = NULL;
  GDBusConnection *connection = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
  if (!connection) {
    g_clear_error(&error);
    return NULL;
  }

  const char *method = "OpenFile";
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE("a{sv}"));
  if (kind == 2) {
    method = "OpenFolder";
    g_variant_builder_add(&options, "{sv}", "multiple",
                          g_variant_new_boolean(TRUE));
  } else if (kind == 1) {
    method = "SaveFile";
    g_variant_builder_add(&options, "{sv}", "current_name",
                          g_variant_new_string(default_name ? default_name : ""));
  } else {
    g_variant_builder_add(&options, "{sv}", "multiple",
                          g_variant_new_boolean(TRUE));
  }

  GVariant *reply = g_dbus_connection_call_sync(
      connection,
      "org.freedesktop.portal.Desktop",
      "/org/freedesktop/portal/desktop",
      "org.freedesktop.portal.FileChooser",
      method,
      g_variant_new("(ssa{sv})", "", title ? title : "", &options),
      G_VARIANT_TYPE("(o)"),
      G_DBUS_CALL_FLAGS_NONE,
      30000,
      NULL,
      &error);
  if (!reply) {
    g_clear_error(&error);
    g_object_unref(connection);
    return NULL;
  }

  const gchar *request_path_literal = NULL;
  g_variant_get(reply, "(&o)", &request_path_literal);
  gchar *request_path = g_strdup(request_path_literal);
  g_variant_unref(reply);
  if (!request_path) {
    g_object_unref(connection);
    return NULL;
  }

  PortalFileDialogWait wait = {
      .loop = g_main_loop_new(NULL, FALSE),
      .response = 2,
      .results = NULL,
      .received = FALSE,
      .timed_out = FALSE,
  };
  guint subscription = g_dbus_connection_signal_subscribe(
      connection,
      NULL,
      "org.freedesktop.portal.Request",
      "Response",
      request_path,
      NULL,
      G_DBUS_SIGNAL_FLAGS_NONE,
      portal_file_dialog_on_response,
      &wait,
      NULL);
  guint timeout_source = g_timeout_add_seconds(
      300, portal_file_dialog_on_timeout, &wait);
  g_main_loop_run(wait.loop);
  if (timeout_source != 0) {
    g_source_remove(timeout_source);
  }
  g_dbus_connection_signal_unsubscribe(connection, subscription);
  g_main_loop_unref(wait.loop);

  char *paths = NULL;
  if (wait.received && wait.response == 0 && wait.results) {
    GVariant *uris = g_variant_lookup_value(
        wait.results, "uris", G_VARIANT_TYPE_STRING_ARRAY);
    if (uris) {
      size_t capacity = 256;
      size_t length = 0;
      paths = (char *)calloc(capacity, 1);
      gsize count = g_variant_n_children(uris);
      for (gsize index = 0; index < count; ++index) {
        GVariant *uri_value = g_variant_get_child_value(uris, index);
        const gchar *uri = g_variant_get_string(uri_value, NULL);
        char *path = decode_file_uri(uri, strlen(uri));
        if (path) {
          paths = append_line(paths, &length, &capacity, path);
          free(path);
        }
        g_variant_unref(uri_value);
        if (!paths) {
          break;
        }
      }
      g_variant_unref(uris);
      if (length == 0) {
        free(paths);
        paths = NULL;
      }
    }
  }
  if (!paths && wait.received && !wait.timed_out) {
    paths = strdup("");
  }
  if (wait.results) {
    g_variant_unref(wait.results);
  }
  g_free(request_path);
  g_object_unref(connection);
  return paths;
}

static char *zenity_file_dialog(int32_t kind, const char *title,
                                const char *default_name) {
  char *quoted_title = shell_quote(title ? title : "");
  char *quoted_default = shell_quote(default_name ? default_name : "");
  if (!quoted_title || !quoted_default) {
    free(quoted_title);
    free(quoted_default);
    return NULL;
  }
  size_t command_len = strlen(quoted_title) + strlen(quoted_default) + 180;
  char *command = (char *)malloc(command_len);
  if (!command) {
    free(quoted_title);
    free(quoted_default);
    return NULL;
  }
  if (kind == 2) {
    snprintf(command, command_len,
             "zenity --file-selection --directory --title=%s 2>/dev/null",
             quoted_title);
  } else if (kind == 1) {
    snprintf(command, command_len,
             "zenity --file-selection --save --confirm-overwrite "
             "--filename=%s --title=%s 2>/dev/null",
             quoted_default, quoted_title);
  } else {
    snprintf(command, command_len,
             "zenity --file-selection --multiple --separator='\\n' "
             "--title=%s 2>/dev/null",
             quoted_title);
  }
  char *selection = capture_command(command);
  free(command);
  free(quoted_title);
  free(quoted_default);
  return selection;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_file_dialog(int32_t kind, const uint8_t *title,
                                       int32_t title_len,
                                       const uint8_t *filters,
                                       int32_t filters_len,
                                       const uint8_t *default_name,
                                       int32_t default_name_len) {
  (void)filters;
  (void)filters_len;
  char *title_text = copy_bytes(title, title_len, "");
  char *default_text = copy_bytes(default_name, default_name_len, "");
  char *selection =
      portal_file_dialog(kind, title_text ? title_text : "",
                         default_text ? default_text : "");
  if (!selection) {
    selection = zenity_file_dialog(kind, title_text ? title_text : "",
                                   default_text ? default_text : "");
  }
  moonbit_bytes_t bytes = bytes_from_string(selection);
  free(selection);
  free(title_text);
  free(default_text);
  return bytes;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_show_menu(moonbit_bytes_t commands_bytes) {
  int32_t length = (int32_t)Moonbit_array_length(commands_bytes);
  if (length <= 0) {
    return -1;
  }
  int32_t count = 0;
  MouiLinuxMenuCommand *commands =
      parse_menu_commands((const char *)commands_bytes, length, &count);
  if (!commands || count <= 0) {
    free_menu_commands(commands, count);
    return -2;
  }

  int32_t selected = -2;
  if (command_exists("zenity")) {
    selected = show_menu_with_command(build_zenity_menu_command(commands, count),
                                      count);
  }
  if (selected == -2 && command_exists("kdialog")) {
    selected = show_menu_with_command(build_kdialog_menu_command(commands, count),
                                      count);
  }
  free_menu_commands(commands, count);
  return selected;
}

///|
/// Clipboard image support.
/// Uses wl-clipboard (wl-paste/wl-copy) to read/write PNG images.
MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_clipboard_read_image() {
  // Read binary clipboard image data with a dynamic buffer.
  // Primary: wl-paste for PNG images.
  moonbit_bytes_t result = read_binary_command(
    "wl-paste --type image/png 2>/dev/null");
  if (result && Moonbit_array_length(result) > 0) {
    return result;
  }
  // Fallback: try GTK for older environments.
  result = read_binary_command(
    "gdbus call --session --dest org.gtk.Clipboard "
    "--object-path /org/gtk/Clipboard "
    "--method org.gtk.Clipboard.ReadImage 2>/dev/null");
  if (result) {
    return result;
  }
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_clipboard_write_image(moonbit_bytes_t mime,
                                         moonbit_bytes_t data) {
  if (!data) {
    return 0;
  }
  int32_t data_len = (int32_t)Moonbit_array_length(data);
  if (data_len <= 0) {
    return 0;
  }
  // Choose MIME type: use the provided mime or default to image/png.
  const char *mime_type = "image/png";
  if (mime) {
    int32_t mime_len = (int32_t)Moonbit_array_length(mime);
    if (mime_len > 0) {
      // Accept common image MIME types passed from MoonBit.
      const char *mime_cstr = (const char *)mime;
      if (strncmp(mime_cstr, "image/", 6) == 0) {
        mime_type = mime_cstr;
      }
    }
  }
  // Primary: wl-copy with the resolved MIME type.
  size_t cmd_len = strlen(mime_type) + 64;
  char *cmd = (char *)malloc(cmd_len);
  if (!cmd) {
    return 0;
  }
  snprintf(cmd, cmd_len, "wl-copy --type %s 2>/dev/null", mime_type);
  FILE *pipe = popen(cmd, "w");
  free(cmd);
  if (!pipe) {
    return 0;
  }
  size_t written = fwrite(data, 1, (size_t)data_len, pipe);
  int status = pclose(pipe);
  if (written != (size_t)data_len || status != 0) {
    return 0;
  }
  return 1;
}

typedef void (*moui_linux_notification_event_trampoline_t)(
    void *closure, moonbit_bytes_t notification_id, int32_t kind,
    moonbit_bytes_t action_id);

typedef struct MouiLinuxNotificationEvent {
  gchar *notification_id;
  int32_t kind;
  gchar *action_id;
} MouiLinuxNotificationEvent;

static GDBusConnection *g_moui_notification_connection = NULL;
static guint g_moui_notification_action_subscription = 0;
static guint g_moui_notification_closed_subscription = 0;
static GHashTable *g_moui_notification_server_ids = NULL;
static GHashTable *g_moui_notification_app_ids = NULL;
static moui_linux_notification_event_trampoline_t
    g_moui_notification_event_trampoline = NULL;
static void *g_moui_notification_event_closure = NULL;

static void moui_linux_notification_ensure_maps(void) {
  if (g_moui_notification_server_ids == NULL) {
    g_moui_notification_server_ids = g_hash_table_new_full(
        g_direct_hash, g_direct_equal, NULL, g_free);
  }
  if (g_moui_notification_app_ids == NULL) {
    g_moui_notification_app_ids = g_hash_table_new_full(
        g_str_hash, g_str_equal, g_free, NULL);
  }
}

static GDBusConnection *moui_linux_notification_connection(void) {
  if (g_moui_notification_connection != NULL) {
    return g_moui_notification_connection;
  }
  GError *error = NULL;
  g_moui_notification_connection =
      g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
  if (error != NULL) {
    g_error_free(error);
  }
  return g_moui_notification_connection;
}

static gboolean moui_linux_notification_fire(gpointer data) {
  MouiLinuxNotificationEvent *event = (MouiLinuxNotificationEvent *)data;
  if (event == NULL) {
    return G_SOURCE_REMOVE;
  }
  if (g_moui_notification_event_trampoline != NULL &&
      g_moui_notification_event_closure != NULL) {
    size_t id_len = strlen(event->notification_id);
    moonbit_bytes_t id_bytes =
        moonbit_make_bytes((int32_t)id_len, 0);
    if (id_len > 0) {
      memcpy(id_bytes, event->notification_id, id_len);
    }
    size_t action_len = event->action_id != NULL ? strlen(event->action_id) : 0;
    moonbit_bytes_t action_bytes =
        moonbit_make_bytes((int32_t)action_len, 0);
    if (action_len > 0) {
      memcpy(action_bytes, event->action_id, action_len);
    }
    g_moui_notification_event_trampoline(
        g_moui_notification_event_closure, id_bytes, event->kind, action_bytes);
    moonbit_decref(id_bytes);
    moonbit_decref(action_bytes);
  }
  g_free(event->notification_id);
  g_free(event->action_id);
  g_free(event);
  return G_SOURCE_REMOVE;
}

static void moui_linux_notification_queue_event(const gchar *notification_id,
                                                 int32_t kind,
                                                 const gchar *action_id) {
  if (g_moui_notification_event_trampoline == NULL ||
      g_moui_notification_event_closure == NULL || notification_id == NULL ||
      notification_id[0] == '\0') {
    return;
  }
  MouiLinuxNotificationEvent *event =
      g_new0(MouiLinuxNotificationEvent, 1);
  event->notification_id = g_strdup(notification_id);
  event->kind = kind;
  event->action_id = action_id != NULL ? g_strdup(action_id) : NULL;
  g_idle_add(moui_linux_notification_fire, event);
}

static void moui_linux_notification_on_action(
    GDBusConnection *connection, const gchar *sender, const gchar *object_path,
    const gchar *interface_name, const gchar *signal_name, GVariant *parameters,
    gpointer user_data) {
  (void)connection;
  (void)sender;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  (void)user_data;
  guint32 server_id = 0;
  const gchar *action_id = "";
  g_variant_get(parameters, "(u&s)", &server_id, &action_id);
  moui_linux_notification_ensure_maps();
  const gchar *notification_id = (const gchar *)g_hash_table_lookup(
      g_moui_notification_server_ids, GUINT_TO_POINTER(server_id));
  if (notification_id == NULL) {
    return;
  }
  if (g_strcmp0(action_id, "default") == 0) {
    moui_linux_notification_queue_event(notification_id, 0, NULL);
  } else {
    moui_linux_notification_queue_event(notification_id, 1, action_id);
  }
}

static void moui_linux_notification_on_closed(
    GDBusConnection *connection, const gchar *sender, const gchar *object_path,
    const gchar *interface_name, const gchar *signal_name, GVariant *parameters,
    gpointer user_data) {
  (void)connection;
  (void)sender;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  (void)user_data;
  guint32 server_id = 0;
  guint32 reason = 0;
  g_variant_get(parameters, "(uu)", &server_id, &reason);
  (void)reason;
  moui_linux_notification_ensure_maps();
  const gchar *notification_id = (const gchar *)g_hash_table_lookup(
      g_moui_notification_server_ids, GUINT_TO_POINTER(server_id));
  if (notification_id == NULL) {
    return;
  }
  gchar *copy = g_strdup(notification_id);
  g_hash_table_remove(g_moui_notification_server_ids,
                      GUINT_TO_POINTER(server_id));
  g_hash_table_remove(g_moui_notification_app_ids, copy);
  moui_linux_notification_queue_event(copy, 2, NULL);
  g_free(copy);
}

static gboolean moui_linux_notification_subscribe(void) {
  GDBusConnection *connection = moui_linux_notification_connection();
  if (connection == NULL) {
    return FALSE;
  }
  if (g_moui_notification_action_subscription == 0) {
    g_moui_notification_action_subscription =
        g_dbus_connection_signal_subscribe(
            connection, "org.freedesktop.Notifications",
            "org.freedesktop.Notifications", "ActionInvoked",
            "/org/freedesktop/Notifications", NULL, G_DBUS_SIGNAL_FLAGS_NONE,
            moui_linux_notification_on_action, NULL, NULL);
  }
  if (g_moui_notification_closed_subscription == 0) {
    g_moui_notification_closed_subscription =
        g_dbus_connection_signal_subscribe(
            connection, "org.freedesktop.Notifications",
            "org.freedesktop.Notifications", "NotificationClosed",
            "/org/freedesktop/Notifications", NULL, G_DBUS_SIGNAL_FLAGS_NONE,
            moui_linux_notification_on_closed, NULL, NULL);
  }
  return g_moui_notification_action_subscription != 0 &&
         g_moui_notification_closed_subscription != 0;
}

static GVariant *moui_linux_notification_actions(const gchar *actions_text) {
  GVariantBuilder builder;
  g_variant_builder_init(&builder, G_VARIANT_TYPE("as"));
  GVariant *parsed = NULL;
  if (actions_text != NULL && actions_text[0] != '\0') {
    parsed = g_variant_parse(G_VARIANT_TYPE("as"), actions_text, NULL, NULL,
                             NULL);
  }
  if (parsed != NULL) {
    g_variant_ref_sink(parsed);
  }
  gboolean has_default = FALSE;
  gsize count = parsed != NULL ? g_variant_n_children(parsed) : 0;
  for (gsize index = 0; index + 1 < count; index += 2) {
    const gchar *action_id = NULL;
    g_variant_get_child(parsed, index, "&s", &action_id);
    if (g_strcmp0(action_id, "default") == 0) {
      has_default = TRUE;
      break;
    }
  }
  if (!has_default) {
    g_variant_builder_add(&builder, "s", "default");
    g_variant_builder_add(&builder, "s", "");
  }
  for (gsize index = 0; index + 1 < count; index += 2) {
    const gchar *action_id = NULL;
    const gchar *label = NULL;
    g_variant_get_child(parsed, index, "&s", &action_id);
    g_variant_get_child(parsed, index + 1, "&s", &label);
    if (action_id == NULL || action_id[0] == '\0' || label == NULL ||
        label[0] == '\0') {
      continue;
    }
    g_variant_builder_add(&builder, "s", action_id);
    g_variant_builder_add(&builder, "s", label);
  }
  if (parsed != NULL) {
    g_variant_unref(parsed);
  }
  return g_variant_builder_end(&builder);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_notification_send(moonbit_bytes_t identifier,
                                     moonbit_bytes_t title,
                                     moonbit_bytes_t body,
                                     moonbit_bytes_t actions,
                                     moonbit_bytes_t app_name,
                                     moonbit_bytes_t desktop_id) {
  GDBusConnection *connection = moui_linux_notification_connection();
  if (connection == NULL) {
    return -1;
  }
  gchar *notification_id = copy_bytes(
      (const uint8_t *)identifier, (int32_t)Moonbit_array_length(identifier),
      "");
  if (notification_id == NULL || notification_id[0] == '\0') {
    g_free(notification_id);
    return 0;
  }
  gchar *notification_title = copy_bytes(
      (const uint8_t *)title, (int32_t)Moonbit_array_length(title), "");
  gchar *notification_body = copy_bytes(
      (const uint8_t *)body, (int32_t)Moonbit_array_length(body), "");
  gchar *actions_text = copy_bytes(
      (const uint8_t *)actions, (int32_t)Moonbit_array_length(actions), "[]");
  gchar *application_name = copy_bytes(
      (const uint8_t *)app_name, (int32_t)Moonbit_array_length(app_name),
      "MoUI");
  if (application_name == NULL || application_name[0] == '\0') {
    g_free(application_name);
    application_name = g_strdup("MoUI");
  }
  gchar *desktop_entry = copy_bytes(
      (const uint8_t *)desktop_id, (int32_t)Moonbit_array_length(desktop_id),
      "");

  moui_linux_notification_ensure_maps();
  guint32 replaces_id = 0;
  gpointer prior = g_hash_table_lookup(g_moui_notification_app_ids,
                                       notification_id);
  if (prior != NULL) {
    replaces_id = GPOINTER_TO_UINT(prior);
  }

  GVariantBuilder hints;
  g_variant_builder_init(&hints, G_VARIANT_TYPE("a{sv}"));
  if (desktop_entry != NULL && desktop_entry[0] != '\0') {
    g_variant_builder_add(&hints, "{sv}", "desktop-entry",
                          g_variant_new_string(desktop_entry));
  }

  GError *error = NULL;
  GVariant *reply = g_dbus_connection_call_sync(
      connection, "org.freedesktop.Notifications",
      "/org/freedesktop/Notifications", "org.freedesktop.Notifications",
      "Notify",
      g_variant_new("(susss@as@a{sv}i)", application_name, replaces_id, "",
                    notification_title, notification_body,
                    moui_linux_notification_actions(actions_text),
                    g_variant_builder_end(&hints), -1),
      G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &error);
  if (reply == NULL) {
    gint result = -1;
    if (error != NULL &&
        !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) &&
        !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_DISCONNECTED) &&
        !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_ACCESS_DENIED)) {
      result = 0;
    }
    if (error != NULL) {
      g_error_free(error);
    }
    g_free(notification_id);
    g_free(notification_title);
    g_free(notification_body);
    g_free(actions_text);
    g_free(application_name);
    g_free(desktop_entry);
    return result;
  }
  guint32 server_id = 0;
  g_variant_get(reply, "(u)", &server_id);
  g_variant_unref(reply);
  if (prior != NULL) {
    g_hash_table_remove(g_moui_notification_server_ids,
                        GUINT_TO_POINTER(replaces_id));
  }
  g_hash_table_replace(g_moui_notification_app_ids, g_strdup(notification_id),
                       GUINT_TO_POINTER(server_id));
  g_hash_table_replace(g_moui_notification_server_ids,
                       GUINT_TO_POINTER(server_id),
                       g_strdup(notification_id));
  g_free(notification_id);
  g_free(notification_title);
  g_free(notification_body);
  g_free(actions_text);
  g_free(application_name);
  g_free(desktop_entry);
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_notification_cancel(moonbit_bytes_t identifier) {
  GDBusConnection *connection = moui_linux_notification_connection();
  if (connection == NULL) {
    return -1;
  }
  gchar *notification_id = copy_bytes(
      (const uint8_t *)identifier, (int32_t)Moonbit_array_length(identifier),
      "");
  if (notification_id == NULL || notification_id[0] == '\0') {
    g_free(notification_id);
    return 0;
  }
  moui_linux_notification_ensure_maps();
  gpointer value = g_hash_table_lookup(g_moui_notification_app_ids,
                                       notification_id);
  if (value == NULL) {
    g_free(notification_id);
    return 1;
  }
  guint32 server_id = GPOINTER_TO_UINT(value);
  GError *error = NULL;
  GVariant *reply = g_dbus_connection_call_sync(
      connection, "org.freedesktop.Notifications",
      "/org/freedesktop/Notifications", "org.freedesktop.Notifications",
      "CloseNotification", g_variant_new("(u)", server_id), NULL,
      G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &error);
  if (reply == NULL) {
    gint result = -1;
    if (error != NULL &&
        !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) &&
        !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_DISCONNECTED) &&
        !g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_ACCESS_DENIED)) {
      result = 0;
    }
    if (error != NULL) {
      g_error_free(error);
    }
    g_free(notification_id);
    return result;
  }
  g_variant_unref(reply);
  g_hash_table_remove(g_moui_notification_app_ids, notification_id);
  g_hash_table_remove(g_moui_notification_server_ids,
                      GUINT_TO_POINTER(server_id));
  g_free(notification_id);
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_notification_events_install(
    moui_linux_notification_event_trampoline_t trampoline, void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return -1;
  }
  if (g_moui_notification_event_closure != NULL) {
    moonbit_decref(g_moui_notification_event_closure);
  }
  g_moui_notification_event_trampoline = trampoline;
  g_moui_notification_event_closure = closure;
  moonbit_incref(closure);
  return moui_linux_notification_subscribe() ? 1 : -1;
}

// ---------------------------------------------------------------------------
// StatusNotifierItem tray backend.
//
// This batch wires SNI icon lifecycle plus Activate/SecondaryActivate/
// ContextMenu events. The com.canonical.dbusmenu action path is intentionally
// not claimed: tray.set with actions returns -2 and the platform channel
// reports Unavailable instead of silently dropping actions.

typedef void (*moui_linux_tray_event_trampoline_t)(
    void *closure, moonbit_bytes_t tray_id, int32_t kind,
    moonbit_bytes_t action_id);

typedef struct MouiLinuxTrayEntry {
  gchar *id;
  gchar *app_id;
  gchar *label;
  gchar *tooltip;
  gchar *icon_name;
  gchar *object_path;
  guint registration_id;
  gboolean has_actions;
} MouiLinuxTrayEntry;

typedef struct MouiLinuxTrayEvent {
  gchar *tray_id;
  int32_t kind;
  gchar *action_id;
} MouiLinuxTrayEvent;

static const gchar *g_moui_sni_xml =
    "<node>"
    "<interface name='org.kde.StatusNotifierItem'>"
    "<method name='Activate'><arg name='pos' type='(ii)' direction='in'/>"
    "</method>"
    "<method name='SecondaryActivate'><arg name='pos' type='(ii)' "
    "direction='in'/></method>"
    "<method name='ContextMenu'><arg name='pos' type='(ii)' "
    "direction='in'/></method>"
    "<method name='Scroll'><arg name='delta' type='(ii)' direction='in'/>"
    "<arg name='orientation' type='s' direction='in'/></method>"
    "<signal name='NewIcon'/>"
    "<signal name='NewToolTip'/>"
    "<signal name='NewStatus'><arg name='status' type='s'/></signal>"
    "<property name='Category' type='s' access='read'/>"
    "<property name='Id' type='s' access='read'/>"
    "<property name='Title' type='s' access='read'/>"
    "<property name='Status' type='s' access='read'/>"
    "<property name='IconName' type='s' access='read'/>"
    "<property name='IconPixmap' type='a(iiay)' access='read'/>"
    "<property name='ToolTip' type='(sa(iiay)ss)' access='read'/>"
    "<property name='Menu' type='o' access='read'/>"
    "</interface>"
    "</node>";

static GDBusConnection *g_moui_tray_connection = NULL;
static GDBusNodeInfo *g_moui_sni_node_info = NULL;
static GDBusInterfaceInfo *g_moui_sni_interface_info = NULL;
static GHashTable *g_moui_trays = NULL;
static moui_linux_tray_event_trampoline_t g_moui_tray_event_trampoline =
    NULL;
static void *g_moui_tray_event_closure = NULL;

static gchar *moui_linux_tray_dup_bytes(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return g_strdup("");
  }
  return g_strndup((const char *)bytes, (gsize)len);
}

static gboolean moui_linux_tray_ensure_interface(void) {
  if (g_moui_sni_node_info != NULL) {
    return TRUE;
  }
  GError *error = NULL;
  g_moui_sni_node_info =
      g_dbus_node_info_new_for_xml(g_moui_sni_xml, &error);
  if (error != NULL) {
    g_error_free(error);
    return FALSE;
  }
  if (g_moui_sni_node_info == NULL) {
    return FALSE;
  }
  g_moui_sni_interface_info = g_dbus_node_info_lookup_interface(
      g_moui_sni_node_info, "org.kde.StatusNotifierItem");
  return g_moui_sni_interface_info != NULL;
}

static GDBusConnection *moui_linux_tray_connection(void) {
  if (g_moui_tray_connection != NULL) {
    return g_moui_tray_connection;
  }
  GError *error = NULL;
  g_moui_tray_connection = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
  if (error != NULL) {
    g_error_free(error);
    g_moui_tray_connection = NULL;
  }
  return g_moui_tray_connection;
}

static gchar *moui_linux_tray_object_path(const gchar *id) {
  return g_strdup_printf("/org/kde/StatusNotifierItem/moui_%u",
                         g_str_hash(id));
}

static gboolean moui_linux_tray_fire_event(gpointer data) {
  MouiLinuxTrayEvent *event = (MouiLinuxTrayEvent *)data;
  if (event == NULL) {
    return G_SOURCE_REMOVE;
  }
  if (g_moui_tray_event_trampoline != NULL &&
      g_moui_tray_event_closure != NULL) {
    size_t id_len = strlen(event->tray_id);
    moonbit_bytes_t id_bytes = moonbit_make_bytes((int32_t)id_len, 0);
    if (id_len > 0) {
      memcpy(id_bytes, event->tray_id, id_len);
    }
    size_t action_len =
        event->action_id != NULL ? strlen(event->action_id) : 0;
    moonbit_bytes_t action_bytes = moonbit_make_bytes((int32_t)action_len, 0);
    if (action_len > 0) {
      memcpy(action_bytes, event->action_id, action_len);
    }
    g_moui_tray_event_trampoline(g_moui_tray_event_closure, id_bytes,
                                 event->kind, action_bytes);
    moonbit_decref(id_bytes);
    moonbit_decref(action_bytes);
  }
  g_free(event->tray_id);
  g_free(event->action_id);
  g_free(event);
  return G_SOURCE_REMOVE;
}

static void moui_linux_tray_queue_event(const gchar *tray_id, int32_t kind,
                                        const gchar *action_id) {
  if (g_moui_tray_event_trampoline == NULL ||
      g_moui_tray_event_closure == NULL || tray_id == NULL ||
      tray_id[0] == '\0') {
    return;
  }
  MouiLinuxTrayEvent *event = g_new0(MouiLinuxTrayEvent, 1);
  event->tray_id = g_strdup(tray_id);
  event->kind = kind;
  event->action_id = action_id != NULL ? g_strdup(action_id) : NULL;
  g_idle_add(moui_linux_tray_fire_event, event);
}

static GVariant *moui_linux_tray_pixmaps_empty(void) {
  return g_variant_new_array(G_VARIANT_TYPE("(iiay)"), NULL, 0);
}

static GVariant *moui_linux_tray_tooltip(MouiLinuxTrayEntry *entry) {
  return g_variant_new("(s@a(iiay)ss)", entry->icon_name,
                       moui_linux_tray_pixmaps_empty(), entry->label,
                       entry->tooltip);
}

static GVariant *moui_linux_tray_get_property(
    GDBusConnection *connection, const gchar *sender,
    const gchar *object_path, const gchar *interface_name,
    const gchar *property_name, GError **error, gpointer user_data) {
  (void)connection;
  (void)sender;
  (void)object_path;
  (void)interface_name;
  MouiLinuxTrayEntry *entry = (MouiLinuxTrayEntry *)user_data;
  if (entry == NULL) {
    g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_FAILED,
                "tray entry is not available");
    return NULL;
  }
  if (g_strcmp0(property_name, "Category") == 0) {
    return g_variant_new_string("ApplicationStatus");
  }
  if (g_strcmp0(property_name, "Id") == 0) {
    return g_variant_new_string(entry->app_id);
  }
  if (g_strcmp0(property_name, "Title") == 0) {
    return g_variant_new_string(entry->label);
  }
  if (g_strcmp0(property_name, "Status") == 0) {
    return g_variant_new_string("Active");
  }
  if (g_strcmp0(property_name, "IconName") == 0) {
    return g_variant_new_string(entry->icon_name);
  }
  if (g_strcmp0(property_name, "IconPixmap") == 0) {
    return moui_linux_tray_pixmaps_empty();
  }
  if (g_strcmp0(property_name, "ToolTip") == 0) {
    return moui_linux_tray_tooltip(entry);
  }
  if (g_strcmp0(property_name, "Menu") == 0) {
    return g_variant_new_object_path("/");
  }
  g_set_error(error, G_DBUS_ERROR, G_DBUS_ERROR_FAILED,
              "unknown StatusNotifierItem property: %s", property_name);
  return NULL;
}

static void moui_linux_tray_method_call(
    GDBusConnection *connection, const gchar *sender,
    const gchar *object_path, const gchar *interface_name,
    const gchar *method_name, GVariant *parameters,
    GDBusMethodInvocation *invocation, gpointer user_data) {
  (void)connection;
  (void)sender;
  (void)object_path;
  (void)interface_name;
  (void)parameters;
  MouiLinuxTrayEntry *entry = (MouiLinuxTrayEntry *)user_data;
  if (entry != NULL) {
    if (g_strcmp0(method_name, "Activate") == 0) {
      moui_linux_tray_queue_event(entry->id, 0, NULL);
    } else if (g_strcmp0(method_name, "SecondaryActivate") == 0) {
      moui_linux_tray_queue_event(entry->id, 1, NULL);
    } else if (g_strcmp0(method_name, "ContextMenu") == 0) {
      moui_linux_tray_queue_event(entry->id, 2, NULL);
    }
  }
  g_dbus_method_invocation_return_value(invocation, NULL);
}

static const GDBusInterfaceVTable g_moui_sni_vtable = {
    moui_linux_tray_method_call,
    moui_linux_tray_get_property,
    NULL,
};

static void moui_linux_tray_entry_free(gpointer data) {
  MouiLinuxTrayEntry *entry = (MouiLinuxTrayEntry *)data;
  if (entry == NULL) {
    return;
  }
  if (entry->registration_id != 0 && g_moui_tray_connection != NULL) {
    g_dbus_connection_unregister_object(g_moui_tray_connection,
                                        entry->registration_id);
  }
  g_free(entry->id);
  g_free(entry->app_id);
  g_free(entry->label);
  g_free(entry->tooltip);
  g_free(entry->icon_name);
  g_free(entry->object_path);
  g_free(entry);
}

static void moui_linux_tray_ensure_table(void) {
  if (g_moui_trays == NULL) {
    g_moui_trays = g_hash_table_new_full(g_str_hash, g_str_equal, g_free,
                                         moui_linux_tray_entry_free);
  }
}

static void moui_linux_tray_emit_properties(MouiLinuxTrayEntry *entry) {
  GDBusConnection *connection = moui_linux_tray_connection();
  if (connection == NULL) {
    return;
  }
  GVariantBuilder changed;
  g_variant_builder_init(&changed, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&changed, "{sv}", "Title",
                        g_variant_new_string(entry->label));
  g_variant_builder_add(&changed, "{sv}", "IconName",
                        g_variant_new_string(entry->icon_name));
  GVariantBuilder invalidated;
  g_variant_builder_init(&invalidated, G_VARIANT_TYPE("as"));
  g_variant_builder_add(&invalidated, "s", "ToolTip");
  g_dbus_connection_emit_signal(
      connection, NULL, entry->object_path,
      "org.freedesktop.DBus.Properties", "PropertiesChanged",
      g_variant_new("(sa{sv}as)", "org.kde.StatusNotifierItem", &changed,
                    &invalidated),
      NULL);
  g_dbus_connection_emit_signal(connection, NULL, entry->object_path,
                                "org.kde.StatusNotifierItem", "NewIcon", NULL,
                                NULL);
  g_dbus_connection_emit_signal(connection, NULL, entry->object_path,
                                "org.kde.StatusNotifierItem", "NewToolTip",
                                NULL, NULL);
}

static gboolean moui_linux_tray_register_watcher(const gchar *object_path) {
  GDBusConnection *connection = moui_linux_tray_connection();
  if (connection == NULL) {
    return FALSE;
  }
  GError *error = NULL;
  GVariant *reply = g_dbus_connection_call_sync(
      connection, "org.kde.StatusNotifierWatcher",
      "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
      "RegisterStatusNotifierItem", g_variant_new("(s)", object_path), NULL,
      G_DBUS_CALL_FLAGS_NONE, 2000, NULL, &error);
  if (reply != NULL) {
    g_variant_unref(reply);
    return TRUE;
  }
  if (error != NULL) {
    g_error_free(error);
    error = NULL;
  }
  // Some implementations accept the unique bus name instead of the object
  // path. Try it once so registration works across KDE/ayatana watchers.
  const gchar *bus_name = g_dbus_connection_get_unique_name(connection);
  if (bus_name == NULL) {
    return FALSE;
  }
  reply = g_dbus_connection_call_sync(
      connection, "org.kde.StatusNotifierWatcher",
      "/StatusNotifierWatcher", "org.kde.StatusNotifierWatcher",
      "RegisterStatusNotifierItem", g_variant_new("(s)", bus_name), NULL,
      G_DBUS_CALL_FLAGS_NONE, 2000, NULL, &error);
  if (reply != NULL) {
    g_variant_unref(reply);
    return TRUE;
  }
  if (error != NULL) {
    g_error_free(error);
  }
  return FALSE;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_tray_set(moonbit_bytes_t tray_id,
                            moonbit_bytes_t label,
                            moonbit_bytes_t tooltip,
                            moonbit_bytes_t actions_blob,
                            moonbit_bytes_t icon_name,
                            moonbit_bytes_t app_id) {
  if (Moonbit_array_length(actions_blob) > 0) {
    return -2;
  }
  gchar *id = moui_linux_tray_dup_bytes(tray_id);
  gchar *title = moui_linux_tray_dup_bytes(label);
  if (id[0] == '\0' || title[0] == '\0') {
    g_free(id);
    g_free(title);
    return 0;
  }
  gchar *tip = moui_linux_tray_dup_bytes(tooltip);
  gchar *icon = moui_linux_tray_dup_bytes(icon_name);
  if (icon[0] == '\0') {
    g_free(icon);
    icon = g_strdup("application-x-executable");
  } else if (icon[0] == '/') {
    g_free(id);
    g_free(title);
    g_free(tip);
    g_free(icon);
    return -2;
  }
  gchar *identity = moui_linux_tray_dup_bytes(app_id);
  if (identity[0] == '\0') {
    g_free(identity);
    identity = g_strdup(id);
  }
  if (!moui_linux_tray_ensure_interface()) {
    g_free(id);
    g_free(title);
    g_free(tip);
    g_free(icon);
    g_free(identity);
    return 0;
  }
  GDBusConnection *connection = moui_linux_tray_connection();
  if (connection == NULL) {
    g_free(id);
    g_free(title);
    g_free(tip);
    g_free(icon);
    g_free(identity);
    return -1;
  }
  moui_linux_tray_ensure_table();
  MouiLinuxTrayEntry *entry =
      (MouiLinuxTrayEntry *)g_hash_table_lookup(g_moui_trays, id);
  if (entry != NULL) {
    g_free(entry->label);
    entry->label = g_strdup(title);
    g_free(entry->tooltip);
    entry->tooltip = g_strdup(tip);
    g_free(entry->icon_name);
    entry->icon_name = g_strdup(icon);
    g_free(entry->app_id);
    entry->app_id = g_strdup(identity);
    moui_linux_tray_emit_properties(entry);
    g_free(id);
    g_free(title);
    g_free(tip);
    g_free(icon);
    g_free(identity);
    return 1;
  }
  entry = g_new0(MouiLinuxTrayEntry, 1);
  entry->id = g_strdup(id);
  entry->app_id = g_strdup(identity);
  entry->label = g_strdup(title);
  entry->tooltip = g_strdup(tip);
  entry->icon_name = g_strdup(icon);
  entry->object_path = moui_linux_tray_object_path(id);
  entry->has_actions = FALSE;
  entry->registration_id = g_dbus_connection_register_object(
      connection, entry->object_path, g_moui_sni_interface_info,
      &g_moui_sni_vtable,
      entry, NULL, NULL);
  if (entry->registration_id == 0) {
    moui_linux_tray_entry_free(entry);
    g_free(id);
    g_free(title);
    g_free(tip);
    g_free(icon);
    g_free(identity);
    return 0;
  }
  g_hash_table_insert(g_moui_trays, g_strdup(id), entry);
  if (!moui_linux_tray_register_watcher(entry->object_path)) {
    g_hash_table_remove(g_moui_trays, id);
    g_free(id);
    g_free(title);
    g_free(tip);
    g_free(icon);
    g_free(identity);
    return -1;
  }
  g_free(id);
  g_free(title);
  g_free(tip);
  g_free(icon);
  g_free(identity);
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_tray_remove(moonbit_bytes_t tray_id) {
  gchar *id = moui_linux_tray_dup_bytes(tray_id);
  if (id[0] == '\0') {
    g_free(id);
    return 0;
  }
  if (g_moui_trays == NULL || !g_hash_table_remove(g_moui_trays, id)) {
    g_free(id);
    return 1;
  }
  g_free(id);
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_tray_events_install(
    moui_linux_tray_event_trampoline_t trampoline, void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return -1;
  }
  if (g_moui_tray_event_closure != NULL) {
    moonbit_decref(g_moui_tray_event_closure);
  }
  g_moui_tray_event_trampoline = trampoline;
  g_moui_tray_event_closure = closure;
  moonbit_incref(closure);
  return 1;
}

// ---------------------------------------------------------------------------
// org.freedesktop.portal.GlobalShortcuts backend.
//
// Registration creates one portal session per application-owned shortcut id
// and binds exactly one shortcut into it. Re-registering an id closes the old
// session before the new binding is attempted; if the new binding fails, the
// id has no active binding and the old binding is not restored. The portal may
// show a user-authorization dialog, so this synchronous path can block the
// calling thread while waiting for Request.Response.

typedef void (*moui_linux_global_shortcut_event_trampoline_t)(
    void *closure, moonbit_bytes_t shortcut_id);

typedef struct MouiLinuxGlobalShortcutBinding {
  gchar *id;
  gchar *trigger;
  gchar *session_handle;
} MouiLinuxGlobalShortcutBinding;

typedef struct MouiLinuxGlobalShortcutEvent {
  gchar *shortcut_id;
} MouiLinuxGlobalShortcutEvent;

typedef struct MouiLinuxPortalRequest {
  GMainLoop *loop;
  guint32 response;
  GVariant *results;
  gboolean replied;
  guint timeout_source;
} MouiLinuxPortalRequest;

static GHashTable *g_moui_global_shortcuts = NULL;
static GDBusConnection *g_moui_global_shortcut_connection = NULL;
static guint g_moui_global_shortcut_activated_subscription = 0;
static moui_linux_global_shortcut_event_trampoline_t
    g_moui_global_shortcut_event_trampoline = NULL;
static void *g_moui_global_shortcut_event_closure = NULL;
static guint g_moui_global_shortcut_token = 0;

static GDBusConnection *moui_linux_global_shortcut_bus(void) {
  if (g_moui_global_shortcut_connection != NULL) {
    return g_moui_global_shortcut_connection;
  }
  GError *error = NULL;
  g_moui_global_shortcut_connection =
      g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
  if (error != NULL) {
    g_error_free(error);
    g_moui_global_shortcut_connection = NULL;
  }
  return g_moui_global_shortcut_connection;
}

static gboolean moui_linux_global_shortcut_unavailable_error(GError *error) {
  if (error == NULL) {
    return FALSE;
  }
  return g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
         g_error_matches(error, G_DBUS_ERROR,
                         G_DBUS_ERROR_NAME_HAS_NO_OWNER) ||
         g_error_matches(error, G_DBUS_ERROR,
                         G_DBUS_ERROR_UNKNOWN_INTERFACE) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_DISCONNECTED) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_ACCESS_DENIED);
}

static void moui_linux_global_shortcut_close_session_path(
    GDBusConnection *connection, const gchar *session_handle) {
  if (connection == NULL || session_handle == NULL || session_handle[0] == '\0') {
    return;
  }
  GError *error = NULL;
  GVariant *reply = g_dbus_connection_call_sync(
      connection, "org.freedesktop.portal.Desktop", session_handle,
      "org.freedesktop.portal.Session", "Close", NULL, NULL,
      G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &error);
  if (reply != NULL) {
    g_variant_unref(reply);
  }
  if (error != NULL) {
    g_error_free(error);
  }
}

static void moui_linux_global_shortcut_binding_free(gpointer data) {
  MouiLinuxGlobalShortcutBinding *binding =
      (MouiLinuxGlobalShortcutBinding *)data;
  if (binding == NULL) {
    return;
  }
  moui_linux_global_shortcut_close_session_path(
      moui_linux_global_shortcut_bus(), binding->session_handle);
  g_free(binding->id);
  g_free(binding->trigger);
  g_free(binding->session_handle);
  g_free(binding);
}

static void moui_linux_global_shortcut_ensure_table(void) {
  if (g_moui_global_shortcuts == NULL) {
    g_moui_global_shortcuts = g_hash_table_new_full(
        g_str_hash, g_str_equal, g_free,
        moui_linux_global_shortcut_binding_free);
  }
}

static void moui_linux_portal_on_response(
    GDBusConnection *connection, const gchar *sender,
    const gchar *object_path, const gchar *interface_name,
    const gchar *signal_name, GVariant *parameters, gpointer user_data) {
  (void)connection;
  (void)sender;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  MouiLinuxPortalRequest *request = (MouiLinuxPortalRequest *)user_data;
  if (request == NULL || request->replied) {
    return;
  }
  guint32 response = 2;
  GVariant *results = NULL;
  g_variant_get(parameters, "(u@a{sv})", &response, &results);
  request->response = response;
  request->results = results;
  request->replied = TRUE;
  if (request->timeout_source != 0) {
    g_source_remove(request->timeout_source);
    request->timeout_source = 0;
  }
  g_main_loop_quit(request->loop);
}

static gboolean moui_linux_portal_on_timeout(gpointer data) {
  MouiLinuxPortalRequest *request = (MouiLinuxPortalRequest *)data;
  if (request != NULL) {
    request->timeout_source = 0;
    g_main_loop_quit(request->loop);
  }
  return G_SOURCE_REMOVE;
}

// Calls a GlobalShortcuts method that returns a portal Request handle and
// waits for the Request.Response signal. The response code is returned via
// out_response so callers can distinguish success, cancellation, and other
// errors.
static int32_t moui_linux_portal_call_and_wait(
    GDBusConnection *connection, const gchar *method, GVariant *parameters,
    guint32 *out_response, GVariant **out_results) {
  if (connection == NULL || method == NULL || out_response == NULL ||
      out_results == NULL) {
    return -1;
  }
  *out_response = 2;
  *out_results = NULL;
  GError *error = NULL;
  GVariant *reply = g_dbus_connection_call_sync(
      connection, "org.freedesktop.portal.Desktop",
      "/org/freedesktop/portal/desktop",
      "org.freedesktop.portal.GlobalShortcuts", method, parameters,
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, NULL, &error);
  if (reply == NULL) {
    int32_t result =
        moui_linux_global_shortcut_unavailable_error(error) ? -1 : 0;
    if (error != NULL) {
      g_error_free(error);
    }
    return result;
  }
  const gchar *request_path = NULL;
  g_variant_get(reply, "(&o)", &request_path);
  gchar *request_path_copy =
      request_path != NULL ? g_strdup(request_path) : NULL;
  g_variant_unref(reply);
  if (request_path_copy == NULL || request_path_copy[0] == '\0') {
    g_free(request_path_copy);
    return 0;
  }
  MouiLinuxPortalRequest request = {
      .loop = g_main_loop_new(NULL, FALSE),
      .response = 2,
      .results = NULL,
      .replied = FALSE,
      .timeout_source = 0,
  };
  if (request.loop == NULL) {
    g_free(request_path_copy);
    return 0;
  }
  guint subscription = g_dbus_connection_signal_subscribe(
      connection, "org.freedesktop.portal.Desktop",
      "org.freedesktop.portal.Request", "Response", request_path_copy, NULL,
      G_DBUS_SIGNAL_FLAGS_NONE, moui_linux_portal_on_response, &request,
      NULL);
  if (subscription == 0) {
    g_main_loop_unref(request.loop);
    g_free(request_path_copy);
    return 0;
  }
  request.timeout_source = g_timeout_add(12000, moui_linux_portal_on_timeout,
                                         &request);
  g_main_loop_run(request.loop);
  if (request.timeout_source != 0) {
    g_source_remove(request.timeout_source);
    request.timeout_source = 0;
  }
  g_dbus_connection_signal_unsubscribe(connection, subscription);
  g_main_loop_unref(request.loop);
  g_free(request_path_copy);
  if (!request.replied) {
    return 0;
  }
  *out_response = request.response;
  *out_results = request.results;
  return 1;
}

static gchar *moui_linux_global_shortcut_new_token(void) {
  g_moui_global_shortcut_token++;
  return g_strdup_printf("moui_shortcut_%u", g_moui_global_shortcut_token);
}

static int32_t moui_linux_global_shortcut_create_session(
    GDBusConnection *connection, gchar **out_session_handle) {
  *out_session_handle = NULL;
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE("a{sv}"));
  gchar *token = moui_linux_global_shortcut_new_token();
  g_variant_builder_add(&options, "{sv}", "handle_token",
                        g_variant_new_string(token));
  g_free(token);
  guint32 response = 2;
  GVariant *results = NULL;
  int32_t status = moui_linux_portal_call_and_wait(
      connection, "CreateSession",
      g_variant_new("(@a{sv})", g_variant_builder_end(&options)), &response,
      &results);
  if (status != 1) {
    if (results != NULL) {
      g_variant_unref(results);
    }
    return status;
  }
  if (response != 0) {
    if (results != NULL) {
      g_variant_unref(results);
    }
    return response == 1 ? -2 : 0;
  }
  const gchar *session_handle = NULL;
  gboolean found = FALSE;
  if (results != NULL) {
    found = g_variant_lookup(results, "session_handle", "&s",
                             &session_handle);
    if (!found) {
      found = g_variant_lookup(results, "session_handle", "&o",
                               &session_handle);
    }
  }
  if (!found || session_handle == NULL || session_handle[0] == '\0') {
    if (results != NULL) {
      g_variant_unref(results);
    }
    return 0;
  }
  *out_session_handle = g_strdup(session_handle);
  g_variant_unref(results);
  return 1;
}

static int32_t moui_linux_global_shortcut_bind(
    GDBusConnection *connection, const gchar *session_handle,
    const gchar *shortcut_id, const gchar *trigger) {
  GVariantBuilder properties;
  g_variant_builder_init(&properties, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&properties, "{sv}", "description",
                        g_variant_new_string(shortcut_id));
  g_variant_builder_add(&properties, "{sv}", "preferred_trigger",
                        g_variant_new_string(trigger));
  GVariantBuilder shortcuts;
  g_variant_builder_init(&shortcuts, G_VARIANT_TYPE("a(sa{sv})"));
  g_variant_builder_add(&shortcuts, "(s@a{sv})", shortcut_id,
                        g_variant_builder_end(&properties));
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE("a{sv}"));
  guint32 response = 2;
  GVariant *results = NULL;
  int32_t status = moui_linux_portal_call_and_wait(
      connection, "BindShortcuts",
      g_variant_new("(o@a(sa{sv})s@a{sv})", session_handle,
                    g_variant_builder_end(&shortcuts), "",
                    g_variant_builder_end(&options)),
      &response, &results);
  if (results != NULL) {
    g_variant_unref(results);
  }
  if (status != 1) {
    return status;
  }
  if (response == 0) {
    return 1;
  }
  if (response == 1) {
    return -2;
  }
  return 0;
}

static int32_t moui_linux_global_shortcut_register_bytes(
    moonbit_bytes_t shortcut_id, moonbit_bytes_t trigger) {
  gchar *id = moui_linux_tray_dup_bytes(shortcut_id);
  gchar *preferred_trigger = moui_linux_tray_dup_bytes(trigger);
  if (id[0] == '\0' || preferred_trigger[0] == '\0') {
    g_free(id);
    g_free(preferred_trigger);
    return -2;
  }
  GDBusConnection *connection = moui_linux_global_shortcut_bus();
  if (connection == NULL) {
    g_free(id);
    g_free(preferred_trigger);
    return -1;
  }
  moui_linux_global_shortcut_ensure_table();
  // Replace semantics: release the old binding for this id first. A failed
  // update leaves the id without an active binding.
  g_hash_table_remove(g_moui_global_shortcuts, id);
  GHashTableIter iter;
  gpointer key = NULL;
  gpointer value = NULL;
  g_hash_table_iter_init(&iter, g_moui_global_shortcuts);
  while (g_hash_table_iter_next(&iter, &key, &value)) {
    (void)key;
    MouiLinuxGlobalShortcutBinding *active =
        (MouiLinuxGlobalShortcutBinding *)value;
    if (active != NULL && g_strcmp0(active->trigger, preferred_trigger) == 0) {
      g_free(id);
      g_free(preferred_trigger);
      return 2;
    }
  }
  gchar *session_handle = NULL;
  int32_t status = moui_linux_global_shortcut_create_session(
      connection, &session_handle);
  if (status != 1) {
    g_free(id);
    g_free(preferred_trigger);
    return status;
  }
  status = moui_linux_global_shortcut_bind(connection, session_handle, id,
                                           preferred_trigger);
  if (status != 1) {
    moui_linux_global_shortcut_close_session_path(connection, session_handle);
    g_free(session_handle);
    g_free(id);
    g_free(preferred_trigger);
    return status;
  }
  MouiLinuxGlobalShortcutBinding *binding =
      g_new0(MouiLinuxGlobalShortcutBinding, 1);
  binding->id = g_strdup(id);
  binding->trigger = g_strdup(preferred_trigger);
  binding->session_handle = g_strdup(session_handle);
  g_hash_table_insert(g_moui_global_shortcuts, g_strdup(id), binding);
  g_free(session_handle);
  g_free(id);
  g_free(preferred_trigger);
  return 1;
}

static gboolean moui_linux_global_shortcut_fire_event(gpointer data) {
  MouiLinuxGlobalShortcutEvent *event = (MouiLinuxGlobalShortcutEvent *)data;
  if (event == NULL) {
    return G_SOURCE_REMOVE;
  }
  if (g_moui_global_shortcut_event_trampoline != NULL &&
      g_moui_global_shortcut_event_closure != NULL &&
      event->shortcut_id != NULL) {
    size_t len = strlen(event->shortcut_id);
    moonbit_bytes_t id_bytes = moonbit_make_bytes((int32_t)len, 0);
    if (len > 0) {
      memcpy(id_bytes, event->shortcut_id, len);
    }
    g_moui_global_shortcut_event_trampoline(
        g_moui_global_shortcut_event_closure, id_bytes);
    moonbit_decref(id_bytes);
  }
  g_free(event->shortcut_id);
  g_free(event);
  return G_SOURCE_REMOVE;
}

static void moui_linux_global_shortcut_queue_event(const gchar *shortcut_id) {
  if (g_moui_global_shortcut_event_trampoline == NULL ||
      g_moui_global_shortcut_event_closure == NULL || shortcut_id == NULL ||
      shortcut_id[0] == '\0') {
    return;
  }
  MouiLinuxGlobalShortcutEvent *event =
      g_new0(MouiLinuxGlobalShortcutEvent, 1);
  event->shortcut_id = g_strdup(shortcut_id);
  g_idle_add(moui_linux_global_shortcut_fire_event, event);
}

static void moui_linux_global_shortcut_on_activated(
    GDBusConnection *connection, const gchar *sender,
    const gchar *object_path, const gchar *interface_name,
    const gchar *signal_name, GVariant *parameters, gpointer user_data) {
  (void)connection;
  (void)sender;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  (void)user_data;
  const gchar *session_handle = NULL;
  const gchar *shortcut_id = NULL;
  guint64 timestamp = 0;
  GVariant *options = NULL;
  g_variant_get(parameters, "(&o&st@a{sv})", &session_handle, &shortcut_id,
                &timestamp, &options);
  (void)timestamp;
  if (options != NULL) {
    g_variant_unref(options);
  }
  if (session_handle == NULL || shortcut_id == NULL ||
      g_moui_global_shortcuts == NULL) {
    return;
  }
  GHashTableIter iter;
  gpointer key = NULL;
  gpointer value = NULL;
  g_hash_table_iter_init(&iter, g_moui_global_shortcuts);
  while (g_hash_table_iter_next(&iter, &key, &value)) {
    (void)key;
    MouiLinuxGlobalShortcutBinding *binding =
        (MouiLinuxGlobalShortcutBinding *)value;
    if (binding != NULL &&
        g_strcmp0(binding->session_handle, session_handle) == 0 &&
        g_strcmp0(binding->id, shortcut_id) == 0) {
      moui_linux_global_shortcut_queue_event(binding->id);
      return;
    }
  }
}

static gboolean moui_linux_global_shortcut_subscribe_activated(
    GDBusConnection *connection) {
  if (connection == NULL) {
    return FALSE;
  }
  if (g_moui_global_shortcut_activated_subscription == 0) {
    g_moui_global_shortcut_activated_subscription =
        g_dbus_connection_signal_subscribe(
            connection, "org.freedesktop.portal.Desktop",
            "org.freedesktop.portal.GlobalShortcuts", "Activated", NULL,
            NULL, G_DBUS_SIGNAL_FLAGS_NONE,
            moui_linux_global_shortcut_on_activated, NULL, NULL);
  }
  return g_moui_global_shortcut_activated_subscription != 0;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_global_shortcut_register(moonbit_bytes_t shortcut_id,
                                            moonbit_bytes_t trigger) {
  return moui_linux_global_shortcut_register_bytes(shortcut_id, trigger);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_global_shortcut_unregister(moonbit_bytes_t shortcut_id) {
  gchar *id = moui_linux_tray_dup_bytes(shortcut_id);
  if (id[0] == '\0') {
    g_free(id);
    return -2;
  }
  if (g_moui_global_shortcuts != NULL) {
    g_hash_table_remove(g_moui_global_shortcuts, id);
  }
  g_free(id);
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_global_shortcut_events_install(
    moui_linux_global_shortcut_event_trampoline_t trampoline, void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return -1;
  }
  if (g_moui_global_shortcut_event_closure != NULL) {
    moonbit_decref(g_moui_global_shortcut_event_closure);
  }
  g_moui_global_shortcut_event_trampoline = trampoline;
  g_moui_global_shortcut_event_closure = closure;
  moonbit_incref(closure);
  GDBusConnection *connection = moui_linux_global_shortcut_bus();
  if (connection == NULL) {
    return -1;
  }
  return moui_linux_global_shortcut_subscribe_activated(connection) ? 1 : -1;
}

static char *moui_linux_json_escape_utf8(const char *text) {
  size_t length = strlen(text);
  size_t escaped_length = 0;
  for (size_t index = 0; index < length; index++) {
    unsigned char value = (unsigned char)text[index];
    if (value == '"' || value == '\\') {
      escaped_length += 2;
    } else if (value < 0x20) {
      escaped_length += 6;
    } else {
      escaped_length += 1;
    }
  }
  char *escaped = (char *)malloc(escaped_length + 1);
  if (escaped == NULL) {
    return NULL;
  }
  static const char hex[] = "0123456789abcdef";
  char *cursor = escaped;
  for (size_t index = 0; index < length; index++) {
    unsigned char value = (unsigned char)text[index];
    if (value == '"' || value == '\\') {
      *cursor++ = '\\';
      *cursor++ = (char)value;
    } else if (value < 0x20) {
      *cursor++ = '\\';
      *cursor++ = 'u';
      *cursor++ = '0';
      *cursor++ = '0';
      *cursor++ = hex[value >> 4];
      *cursor++ = hex[value & 0x0f];
    } else {
      *cursor++ = (char)value;
    }
  }
  *cursor = '\0';
  return escaped;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_system_info_read(void) {
  struct utsname info;
  if (uname(&info) != 0 || info.release[0] == '\0' ||
      info.machine[0] == '\0') {
    return moonbit_make_bytes(0, 0);
  }
  const gchar *locale = NULL;
  const gchar *const *names = g_get_language_names();
  if (names != NULL) {
    for (size_t index = 0; names[index] != NULL; index++) {
      if (names[index][0] != '\0') {
        locale = names[index];
        break;
      }
    }
  }
  if (locale == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  char *escaped_version = moui_linux_json_escape_utf8(info.release);
  char *escaped_architecture = moui_linux_json_escape_utf8(info.machine);
  char *escaped_locale = moui_linux_json_escape_utf8(locale);
  if (escaped_version == NULL || escaped_architecture == NULL ||
      escaped_locale == NULL) {
    free(escaped_version);
    free(escaped_architecture);
    free(escaped_locale);
    return moonbit_make_bytes(0, 0);
  }
  static const char format[] =
      "{\"platform\":\"linux\",\"os_name\":\"Linux\","
      "\"os_version\":\"%s\",\"architecture\":\"%s\",\"locale\":\"%s\"}";
  int needed = snprintf(NULL, 0, format, escaped_version, escaped_architecture,
                        escaped_locale);
  if (needed < 0) {
    free(escaped_version);
    free(escaped_architecture);
    free(escaped_locale);
    return moonbit_make_bytes(0, 0);
  }
  char *json = (char *)malloc((size_t)needed + 1);
  if (json == NULL) {
    free(escaped_version);
    free(escaped_architecture);
    free(escaped_locale);
    return moonbit_make_bytes(0, 0);
  }
  int written = snprintf(json, (size_t)needed + 1, format, escaped_version,
                         escaped_architecture, escaped_locale);
  free(escaped_version);
  free(escaped_architecture);
  free(escaped_locale);
  if (written != needed) {
    free(json);
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t bytes = moonbit_make_bytes(needed, 0);
  memcpy(bytes, json, (size_t)needed);
  free(json);
  return bytes;
}

#else

#include <stdint.h>
#include <stdio.h>
#include <moonbit.h>

MOONBIT_FFI_EXPORT int32_t moui_linux_accessibility_high_contrast(void) { return 0; }
MOONBIT_FFI_EXPORT int32_t moui_linux_accessibility_reduce_motion(void) { return 0; }
MOONBIT_FFI_EXPORT double moui_linux_accessibility_text_scale(void) { return 0.0; }

MOONBIT_FFI_EXPORT
int32_t moui_linux_open_url(const uint8_t *url, int32_t url_len) {
  (void)url;
  (void)url_len;
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_settings_has_value(moonbit_bytes_t key) {
  (void)key;
  return 0;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_settings_read(moonbit_bytes_t key) {
  (void)key;
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_settings_write(moonbit_bytes_t key, moonbit_bytes_t value) {
  (void)key;
  (void)value;
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_settings_remove(moonbit_bytes_t key) {
  (void)key;
  return 0;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_file_dialog(int32_t kind, const uint8_t *title,
                                       int32_t title_len,
                                       const uint8_t *filters,
                                       int32_t filters_len,
                                       const uint8_t *default_name,
                                       int32_t default_name_len) {
  (void)kind;
  (void)title;
  (void)title_len;
  (void)filters;
  (void)filters_len;
  (void)default_name;
  (void)default_name_len;
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_show_menu(moonbit_bytes_t commands) {
  (void)commands;
  return -2;
}

///|
/// Clipboard image stubs.
/// These functions are only called on Linux; non-Linux stubs return empty.
MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_clipboard_read_image() {
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_clipboard_write_image(moonbit_bytes_t mime,
                                         moonbit_bytes_t data) {
  (void)mime;
  (void)data;
  return 0;
}

typedef void (*moui_linux_notification_event_trampoline_t)(
    void *closure, moonbit_bytes_t notification_id, int32_t kind,
    moonbit_bytes_t action_id);

MOONBIT_FFI_EXPORT
int32_t moui_linux_notification_send(moonbit_bytes_t identifier,
                                     moonbit_bytes_t title,
                                     moonbit_bytes_t body,
                                     moonbit_bytes_t actions,
                                     moonbit_bytes_t app_name,
                                     moonbit_bytes_t desktop_id) {
  (void)identifier;
  (void)title;
  (void)body;
  (void)actions;
  (void)app_name;
  (void)desktop_id;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_notification_cancel(moonbit_bytes_t identifier) {
  (void)identifier;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_notification_events_install(
    moui_linux_notification_event_trampoline_t trampoline, void *closure) {
  (void)trampoline;
  (void)closure;
  return -1;
}

typedef void (*moui_linux_tray_event_trampoline_t)(
    void *closure, moonbit_bytes_t tray_id, int32_t kind,
    moonbit_bytes_t action_id);

MOONBIT_FFI_EXPORT
int32_t moui_linux_tray_set(moonbit_bytes_t tray_id,
                            moonbit_bytes_t label,
                            moonbit_bytes_t tooltip,
                            moonbit_bytes_t actions_blob,
                            moonbit_bytes_t icon_name,
                            moonbit_bytes_t app_id) {
  (void)tray_id;
  (void)label;
  (void)tooltip;
  (void)actions_blob;
  (void)icon_name;
  (void)app_id;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_tray_remove(moonbit_bytes_t tray_id) {
  (void)tray_id;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_tray_events_install(
    moui_linux_tray_event_trampoline_t trampoline, void *closure) {
  (void)trampoline;
  (void)closure;
  return -1;
}

typedef void (*moui_linux_global_shortcut_event_trampoline_t)(
    void *closure, moonbit_bytes_t shortcut_id);

MOONBIT_FFI_EXPORT
int32_t moui_linux_global_shortcut_register(moonbit_bytes_t shortcut_id,
                                           moonbit_bytes_t trigger) {
  (void)shortcut_id;
  (void)trigger;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_global_shortcut_unregister(moonbit_bytes_t shortcut_id) {
  (void)shortcut_id;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_global_shortcut_events_install(
    moui_linux_global_shortcut_event_trampoline_t trampoline, void *closure) {
  (void)trampoline;
  (void)closure;
  return -1;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_linux_system_info_read(void) {
  return moonbit_make_bytes(0, 0);
}

#endif
