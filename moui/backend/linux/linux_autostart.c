#include <moonbit.h>

#ifdef __linux__

#include <glib.h>
#include <glib/gstdio.h>

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// Native result codes shared with `dispatch_linux_platform_channel`.
enum {
  MOUI_LINUX_AUTOSTART_ENABLED = 1,
  MOUI_LINUX_AUTOSTART_DISABLED = 0,
  MOUI_LINUX_AUTOSTART_UNAVAILABLE = -1,
  MOUI_LINUX_AUTOSTART_REJECTED = -2,
};

static int32_t moui_linux_autostart_status_path(const gchar *path);

static gchar *moui_linux_autostart_string(const char *bytes, int32_t length) {
  if (bytes == NULL || length <= 0) {
    return g_strdup("");
  }
  gchar *value = g_malloc_n((gsize)length + 1, sizeof(gchar));
  memcpy(value, bytes, (gsize)length);
  value[length] = '\0';
  return value;
}

static gboolean moui_linux_autostart_valid_id(const char *stable_id) {
  if (stable_id == NULL || stable_id[0] == '\0' || stable_id[0] == '.' ||
      strstr(stable_id, "..") != NULL || strchr(stable_id, '/') != NULL) {
    return FALSE;
  }
  for (const char *cursor = stable_id; *cursor != '\0'; cursor++) {
    unsigned char ch = (unsigned char)*cursor;
    if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') ||
          (ch >= '0' && ch <= '9') || ch == '.' || ch == '_' || ch == '-')) {
      return FALSE;
    }
  }
  return TRUE;
}

static gchar *moui_linux_autostart_file_path(const char *stable_id) {
  gchar *file_name =
      g_str_has_suffix(stable_id, ".desktop")
          ? g_strdup(stable_id)
          : g_strconcat(stable_id, ".desktop", NULL);
  gchar *directory =
      g_build_filename(g_get_user_config_dir(), "autostart", NULL);
  gchar *path = g_build_filename(directory, file_name, NULL);
  g_free(file_name);
  g_free(directory);
  return path;
}

static gchar *moui_linux_autostart_executable_path(void) {
#ifdef __linux__
  gsize size = 4096;
  while (size <= 1024 * 1024) {
    gchar *buffer = g_malloc(size);
    ssize_t length = readlink("/proc/self/exe", buffer, size - 1);
    if (length < 0) {
      g_free(buffer);
      return NULL;
    }
    if ((gsize)length < size - 1) {
      buffer[length] = '\0';
      if (strchr(buffer, '\n') != NULL || strchr(buffer, '\r') != NULL) {
        g_free(buffer);
        return NULL;
      }
      return buffer;
    }
    g_free(buffer);
    size *= 2;
  }
#endif
  return NULL;
}

static gchar *moui_linux_autostart_clean_name(const char *display_name,
                                               const char *fallback) {
  const gchar *source =
      (display_name != NULL && display_name[0] != '\0') ? display_name
                                                        : fallback;
  gchar *clean = g_strdup(source);
  for (gchar *cursor = clean; *cursor != '\0'; cursor++) {
    if (*cursor == '\n' || *cursor == '\r') {
      *cursor = ' ';
    }
  }
  return clean;
}

static gchar *moui_linux_autostart_quote_exec(const char *path) {
  GString *quoted = g_string_new("\"");
  for (const char *cursor = path; *cursor != '\0'; cursor++) {
    switch (*cursor) {
    case '\\':
    case '"':
    case '`':
    case '$':
      g_string_append_c(quoted, '\\');
      g_string_append_c(quoted, *cursor);
      break;
    case '%':
      g_string_append(quoted, "%%");
      break;
    default:
      g_string_append_c(quoted, *cursor);
      break;
    }
  }
  g_string_append_c(quoted, '"');
  return g_string_free(quoted, FALSE);
}

static int32_t moui_linux_autostart_write_atomic(const char *path,
                                                  const char *contents) {
  gchar *directory = g_path_get_dirname(path);
  if (g_mkdir_with_parents(directory, 0700) != 0) {
    g_free(directory);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  g_free(directory);

  gchar *temporary =
      g_strdup_printf("%s.tmp.%ld", path, (long)getpid());
  int descriptor = open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC,
                        0600);
  if (descriptor < 0) {
    g_free(temporary);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  const char *cursor = contents;
  gsize remaining = strlen(contents);
  while (remaining > 0) {
    ssize_t written = write(descriptor, cursor, remaining);
    if (written < 0) {
      if (errno == EINTR) {
        continue;
      }
      close(descriptor);
      g_remove(temporary);
      g_free(temporary);
      return MOUI_LINUX_AUTOSTART_REJECTED;
    }
    cursor += written;
    remaining -= (gsize)written;
  }
  if (fsync(descriptor) != 0 || close(descriptor) != 0) {
    g_remove(temporary);
    g_free(temporary);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  if (rename(temporary, path) != 0) {
    g_remove(temporary);
    g_free(temporary);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  g_free(temporary);
  return MOUI_LINUX_AUTOSTART_ENABLED;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_autostart_status(moonbit_bytes_t stable_id_bytes) {
  gchar *stable_id =
      moui_linux_autostart_string((const char *)stable_id_bytes,
                                  (int32_t)Moonbit_array_length(stable_id_bytes));
  if (!moui_linux_autostart_valid_id(stable_id)) {
    g_free(stable_id);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  gchar *path = moui_linux_autostart_file_path(stable_id);
  g_free(stable_id);
  int32_t result = moui_linux_autostart_status_path(path);
  g_free(path);
  return result;
}

static int32_t moui_linux_autostart_status_path(const gchar *path) {
  struct stat metadata;
  if (g_stat(path, &metadata) != 0) {
    return errno == ENOENT ? MOUI_LINUX_AUTOSTART_DISABLED
                           : MOUI_LINUX_AUTOSTART_REJECTED;
  }
  if (!S_ISREG(metadata.st_mode)) {
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  GKeyFile *key_file = g_key_file_new();
  GError *error = NULL;
  if (!g_key_file_load_from_file(key_file, path, G_KEY_FILE_NONE, &error)) {
    if (error != NULL) {
      g_error_free(error);
    }
    g_key_file_free(key_file);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  if (!g_key_file_has_group(key_file, "Desktop Entry")) {
    g_key_file_free(key_file);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  if (g_key_file_has_key(key_file, "Desktop Entry", "Hidden", NULL)) {
    gboolean hidden =
        g_key_file_get_boolean(key_file, "Desktop Entry", "Hidden", &error);
    if (error != NULL) {
      g_error_free(error);
      g_key_file_free(key_file);
      return MOUI_LINUX_AUTOSTART_REJECTED;
    }
    if (hidden) {
      g_key_file_free(key_file);
      return MOUI_LINUX_AUTOSTART_DISABLED;
    }
  }
  if (g_key_file_has_key(key_file, "Desktop Entry",
                         "X-GNOME-Autostart-enabled", NULL)) {
    gboolean enabled = g_key_file_get_boolean(
        key_file, "Desktop Entry", "X-GNOME-Autostart-enabled", &error);
    if (error != NULL) {
      g_error_free(error);
      g_key_file_free(key_file);
      return MOUI_LINUX_AUTOSTART_REJECTED;
    }
    if (!enabled) {
      g_key_file_free(key_file);
      return MOUI_LINUX_AUTOSTART_DISABLED;
    }
  }
  g_key_file_free(key_file);
  return MOUI_LINUX_AUTOSTART_ENABLED;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_autostart_set(moonbit_bytes_t stable_id_bytes,
                                 moonbit_bytes_t display_name_bytes,
                                 int32_t enabled) {
  gchar *stable_id =
      moui_linux_autostart_string((const char *)stable_id_bytes,
                                  (int32_t)Moonbit_array_length(stable_id_bytes));
  if (!moui_linux_autostart_valid_id(stable_id) ||
      (enabled != 0 && enabled != 1)) {
    g_free(stable_id);
    return MOUI_LINUX_AUTOSTART_REJECTED;
  }
  gchar *path = moui_linux_autostart_file_path(stable_id);
  if (enabled == 0) {
    if (g_remove(path) != 0 && errno != ENOENT) {
      g_free(path);
      g_free(stable_id);
      return MOUI_LINUX_AUTOSTART_REJECTED;
    }
    g_free(path);
    g_free(stable_id);
    return MOUI_LINUX_AUTOSTART_DISABLED;
  }

  gchar *executable = moui_linux_autostart_executable_path();
  if (executable == NULL) {
    g_free(path);
    g_free(stable_id);
    return MOUI_LINUX_AUTOSTART_UNAVAILABLE;
  }
  gchar *display_name = moui_linux_autostart_string(
      (const char *)display_name_bytes,
      (int32_t)Moonbit_array_length(display_name_bytes));
  gchar *name = moui_linux_autostart_clean_name(display_name, stable_id);
  gchar *quoted_exec = moui_linux_autostart_quote_exec(executable);
  gchar *contents = g_strdup_printf("[Desktop Entry]\n"
                                    "Type=Application\n"
                                    "Name=%s\n"
                                    "Exec=%s\n"
                                    "Terminal=false\n"
                                    "X-GNOME-Autostart-enabled=true\n",
                                    name, quoted_exec);
  int32_t result = moui_linux_autostart_write_atomic(path, contents);
  if (result == MOUI_LINUX_AUTOSTART_ENABLED) {
    int32_t observed = moui_linux_autostart_status_path(path);
    result = observed == MOUI_LINUX_AUTOSTART_ENABLED
                 ? MOUI_LINUX_AUTOSTART_ENABLED
                 : observed == MOUI_LINUX_AUTOSTART_UNAVAILABLE
                     ? MOUI_LINUX_AUTOSTART_UNAVAILABLE
                     : MOUI_LINUX_AUTOSTART_REJECTED;
  }
  g_free(contents);
  g_free(quoted_exec);
  g_free(name);
  g_free(display_name);
  g_free(executable);
  g_free(path);
  g_free(stable_id);
  return result;
}

#else

// Non-Linux builds keep the native symbols available for package-level
// contract tests. They must not fabricate an XDG desktop entry.
MOONBIT_FFI_EXPORT
int32_t moui_linux_autostart_status(moonbit_bytes_t stable_id_bytes) {
  (void)stable_id_bytes;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_autostart_set(moonbit_bytes_t stable_id_bytes,
                                 moonbit_bytes_t display_name_bytes,
                                 int32_t enabled) {
  (void)stable_id_bytes;
  (void)display_name_bytes;
  (void)enabled;
  return -1;
}

#endif
