#include <moonbit.h>

#ifdef __linux__

#include <gio/gio.h>
#include <gio/gdesktopappinfo.h>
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
  MOUI_LINUX_ASSOCIATION_OK = 1,
  MOUI_LINUX_ASSOCIATION_UNAVAILABLE = -1,
  MOUI_LINUX_ASSOCIATION_REJECTED = -2,
};

static gchar *moui_linux_association_string(const char *bytes,
                                             int32_t length) {
  if (bytes == NULL || length <= 0) {
    return g_strdup("");
  }
  gchar *value = g_malloc_n((gsize)length + 1, sizeof(gchar));
  memcpy(value, bytes, (gsize)length);
  value[length] = '\0';
  return value;
}

static gboolean moui_linux_association_valid_stable_id(const char *value) {
  if (value == NULL || value[0] == '\0' || value[0] == '.' ||
      strstr(value, "..") != NULL || strchr(value, '/') != NULL ||
      strchr(value, '\\') != NULL) {
    return FALSE;
  }
  for (const char *cursor = value; *cursor != '\0'; cursor++) {
    unsigned char ch = (unsigned char)*cursor;
    if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') ||
          (ch >= '0' && ch <= '9') || ch == '.' || ch == '_' || ch == '-' ||
          ch == '!')) {
      return FALSE;
    }
  }
  return TRUE;
}

static gboolean moui_linux_association_valid_extension(const char *value) {
  if (value == NULL || value[0] == '\0' || value[0] == '.' ||
      strlen(value) > 32) {
    return FALSE;
  }
  for (const char *cursor = value; *cursor != '\0'; cursor++) {
    unsigned char ch = (unsigned char)*cursor;
    if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') ||
          (ch >= '0' && ch <= '9') || ch == '_' || ch == '+' || ch == '-')) {
      return FALSE;
    }
  }
  return TRUE;
}

static gboolean moui_linux_association_valid_scheme(const char *value) {
  if (value == NULL || value[0] == '\0' || strlen(value) > 64 ||
      value[0] < 'a' || value[0] > 'z') {
    return FALSE;
  }
  for (const char *cursor = value; *cursor != '\0'; cursor++) {
    unsigned char ch = (unsigned char)*cursor;
    if (!((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') ||
          ch == '+' || ch == '-' || ch == '.')) {
      return FALSE;
    }
  }
  return TRUE;
}

static gchar *moui_linux_association_desktop_id(const char *stable_id) {
  if (g_str_has_suffix(stable_id, ".desktop")) {
    return g_strdup(stable_id);
  }
  return g_strconcat(stable_id, ".desktop", NULL);
}

static gchar *moui_linux_association_desktop_path(const char *stable_id) {
  gchar *desktop_id = moui_linux_association_desktop_id(stable_id);
  gchar *directory = g_build_filename(g_get_user_data_dir(), "applications",
                                      NULL);
  gchar *path = g_build_filename(directory, desktop_id, NULL);
  g_free(desktop_id);
  g_free(directory);
  return path;
}

static gboolean moui_linux_association_desktop_session_available(void) {
  return g_getenv("XDG_CURRENT_DESKTOP") != NULL ||
         g_getenv("DISPLAY") != NULL || g_getenv("WAYLAND_DISPLAY") != NULL;
}

static gchar *moui_linux_association_executable_path(void) {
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
  return NULL;
}

static gchar *moui_linux_association_clean_name(const char *display_name,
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

static gchar *moui_linux_association_quote_exec(const char *path) {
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

static int32_t moui_linux_association_write_atomic(const char *path,
                                                   const char *contents) {
  gchar *directory = g_path_get_dirname(path);
  if (g_mkdir_with_parents(directory, 0700) != 0) {
    g_free(directory);
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  g_free(directory);

  gchar *temporary = g_strdup_printf("%s.tmp.%ld", path, (long)getpid());
  int descriptor =
      open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
  if (descriptor < 0) {
    g_free(temporary);
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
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
      return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
    }
    cursor += written;
    remaining -= (gsize)written;
  }
  if (fsync(descriptor) != 0 || close(descriptor) != 0) {
    g_remove(temporary);
    g_free(temporary);
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  if (rename(temporary, path) != 0) {
    g_remove(temporary);
    g_free(temporary);
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  g_free(temporary);
  return MOUI_LINUX_ASSOCIATION_OK;
}

static GPtrArray *moui_linux_association_get_list(GKeyFile *key_file,
                                                  const char *group,
                                                  const char *key) {
  GPtrArray *list = g_ptr_array_new_with_free_func(g_free);
  GError *error = NULL;
  gchar **values =
      g_key_file_get_string_list(key_file, group, key, NULL, &error);
  if (values == NULL) {
    if (error != NULL) {
      g_error_free(error);
    }
    return list;
  }
  for (gchar **cursor = values; *cursor != NULL; cursor++) {
    if (**cursor != '\0') {
      g_ptr_array_add(list, g_strdup(*cursor));
    }
  }
  g_strfreev(values);
  return list;
}

static gboolean moui_linux_association_list_contains(GPtrArray *list,
                                                     const char *value) {
  for (guint index = 0; index < list->len; index++) {
    if (g_strcmp0((const gchar *)g_ptr_array_index(list, index), value) == 0) {
      return TRUE;
    }
  }
  return FALSE;
}

static void moui_linux_association_list_add_unique(GPtrArray *list,
                                                  const char *value) {
  if (!moui_linux_association_list_contains(list, value)) {
    g_ptr_array_add(list, g_strdup(value));
  }
}

static gboolean moui_linux_association_list_remove(GPtrArray *list,
                                                   const gchar *value) {
  gboolean removed = FALSE;
  for (gint index = (gint)list->len - 1; index >= 0; index--) {
    if (g_strcmp0((const gchar *)g_ptr_array_index(list, (guint)index),
                  value) == 0) {
      g_ptr_array_remove_index(list, (guint)index);
      removed = TRUE;
    }
  }
  return removed;
}

static gchar **moui_linux_association_list_to_array(GPtrArray *list) {
  gchar **values = g_new0(gchar *, list->len + 1);
  for (guint index = 0; index < list->len; index++) {
    values[index] =
        g_strdup((const gchar *)g_ptr_array_index(list, index));
  }
  return values;
}

static int32_t moui_linux_association_save_key_file(GKeyFile *key_file,
                                                    const char *path,
                                                    gboolean keep_flags) {
  if (keep_flags) {
    GError *error = NULL;
    if (!g_key_file_load_from_file(key_file, path,
                                   G_KEY_FILE_KEEP_COMMENTS |
                                       G_KEY_FILE_KEEP_TRANSLATIONS,
                                   &error)) {
      if (error != NULL) {
        g_error_free(error);
      }
      return MOUI_LINUX_ASSOCIATION_REJECTED;
    }
  }
  gsize length = 0;
  gchar *data = g_key_file_to_data(key_file, &length, NULL);
  int32_t result = moui_linux_association_write_atomic(path, data);
  g_free(data);
  return result;
}

static int32_t moui_linux_association_install_desktop_entry(
    const char *stable_id, const char *display_name, const char *mime_type) {
  gchar *executable = moui_linux_association_executable_path();
  if (executable == NULL) {
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  gchar *clean_name = moui_linux_association_clean_name(display_name, stable_id);
  gchar *quoted_exec = moui_linux_association_quote_exec(executable);
  gchar *exec_line = g_strdup_printf("%s %%U", quoted_exec);
  gchar *path = moui_linux_association_desktop_path(stable_id);

  GKeyFile *key_file = g_key_file_new();
  if (g_file_test(path, G_FILE_TEST_EXISTS)) {
    GError *error = NULL;
    if (!g_key_file_load_from_file(key_file, path,
                                   G_KEY_FILE_KEEP_COMMENTS |
                                       G_KEY_FILE_KEEP_TRANSLATIONS,
                                   &error)) {
      if (error != NULL) {
        g_error_free(error);
      }
      g_key_file_free(key_file);
      g_free(path);
      g_free(exec_line);
      g_free(quoted_exec);
      g_free(clean_name);
      g_free(executable);
      return MOUI_LINUX_ASSOCIATION_REJECTED;
    }
  }
  g_key_file_set_string(key_file, "Desktop Entry", "Type", "Application");
  g_key_file_set_string(key_file, "Desktop Entry", "Name", clean_name);
  g_key_file_set_string(key_file, "Desktop Entry", "Exec", exec_line);
  g_key_file_set_boolean(key_file, "Desktop Entry", "Terminal", FALSE);

  GPtrArray *mime_types =
      moui_linux_association_get_list(key_file, "Desktop Entry", "MimeType");
  moui_linux_association_list_add_unique(mime_types, mime_type);
  gchar **mime_values = moui_linux_association_list_to_array(mime_types);
  g_key_file_set_string_list(key_file, "Desktop Entry", "MimeType",
                            (const gchar *const *)mime_values,
                            (gsize)mime_types->len);
  g_strfreev(mime_values);
  g_ptr_array_free(mime_types, TRUE);

  int32_t result =
      moui_linux_association_save_key_file(key_file, path, FALSE);
  g_key_file_free(key_file);
  g_free(path);
  g_free(exec_line);
  g_free(quoted_exec);
  g_free(clean_name);
  g_free(executable);
  return result;
}

static int32_t moui_linux_association_set_default(const char *stable_id,
                                                  const char *mime_type) {
  gchar *path = moui_linux_association_desktop_path(stable_id);
  GDesktopAppInfo *app_info = g_desktop_app_info_new_from_filename(path);
  g_free(path);
  if (app_info == NULL) {
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  GError *error = NULL;
  gboolean result = g_app_info_set_as_default_for_type(
      G_APP_INFO(app_info), mime_type, &error);
  g_object_unref(app_info);
  if (!result) {
    if (error != NULL) {
      g_error_free(error);
    }
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  return MOUI_LINUX_ASSOCIATION_OK;
}

static int32_t moui_linux_association_remove_mimeapps(
    const char *mime_type, const char *desktop_id) {
  gchar *path =
      g_build_filename(g_get_user_config_dir(), "mimeapps.list", NULL);
  if (!g_file_test(path, G_FILE_TEST_EXISTS)) {
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_OK;
  }
  GKeyFile *key_file = g_key_file_new();
  GError *error = NULL;
  if (!g_key_file_load_from_file(key_file, path,
                                 G_KEY_FILE_KEEP_COMMENTS |
                                     G_KEY_FILE_KEEP_TRANSLATIONS,
                                 &error)) {
    if (error != NULL) {
      g_error_free(error);
    }
    g_key_file_free(key_file);
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  const char *sections[] = {"Default Applications", "Added Associations"};
  gboolean changed = FALSE;
  for (size_t section_index = 0;
       section_index < sizeof(sections) / sizeof(sections[0]);
       section_index++) {
    GError *list_error = NULL;
    gchar **values = g_key_file_get_string_list(
        key_file, sections[section_index], mime_type, NULL, &list_error);
    if (values == NULL) {
      if (list_error != NULL) {
        g_error_free(list_error);
      }
      continue;
    }
    GPtrArray *remaining = g_ptr_array_new_with_free_func(g_free);
    for (gchar **cursor = values; *cursor != NULL; cursor++) {
      if (g_strcmp0(*cursor, desktop_id) != 0) {
        g_ptr_array_add(remaining, g_strdup(*cursor));
      } else {
        changed = TRUE;
      }
    }
    g_strfreev(values);
    if (remaining->len == 0) {
      g_key_file_remove_key(key_file, sections[section_index], mime_type, NULL);
    } else {
      gchar **remaining_values =
          moui_linux_association_list_to_array(remaining);
      g_key_file_set_string_list(
          key_file, sections[section_index], mime_type,
          (const gchar *const *)remaining_values, (gsize)remaining->len);
      g_strfreev(remaining_values);
    }
    g_ptr_array_free(remaining, TRUE);
  }
  int32_t result = MOUI_LINUX_ASSOCIATION_OK;
  if (changed) {
    result = moui_linux_association_save_key_file(key_file, path, FALSE);
  }
  g_key_file_free(key_file);
  g_free(path);
  return result;
}

static int32_t moui_linux_association_uninstall_mime(
    const char *stable_id, const char *mime_type) {
  gchar *desktop_id = moui_linux_association_desktop_id(stable_id);
  int32_t mimeapps_result =
      moui_linux_association_remove_mimeapps(mime_type, desktop_id);
  g_free(desktop_id);
  if (mimeapps_result != MOUI_LINUX_ASSOCIATION_OK) {
    return mimeapps_result;
  }

  gchar *path = moui_linux_association_desktop_path(stable_id);
  if (!g_file_test(path, G_FILE_TEST_EXISTS)) {
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_OK;
  }
  GKeyFile *key_file = g_key_file_new();
  GError *error = NULL;
  if (!g_key_file_load_from_file(key_file, path,
                                 G_KEY_FILE_KEEP_COMMENTS |
                                     G_KEY_FILE_KEEP_TRANSLATIONS,
                                 &error)) {
    if (error != NULL) {
      g_error_free(error);
    }
    g_key_file_free(key_file);
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  GPtrArray *mime_types =
      moui_linux_association_get_list(key_file, "Desktop Entry", "MimeType");
  moui_linux_association_list_remove(mime_types, mime_type);
  if (mime_types->len == 0) {
    g_key_file_free(key_file);
    if (g_remove(path) != 0 && errno != ENOENT) {
      g_free(path);
      g_ptr_array_free(mime_types, TRUE);
      return MOUI_LINUX_ASSOCIATION_REJECTED;
    }
    g_ptr_array_free(mime_types, TRUE);
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_OK;
  }
  gchar **mime_values = moui_linux_association_list_to_array(mime_types);
  g_key_file_set_string_list(key_file, "Desktop Entry", "MimeType",
                            (const gchar *const *)mime_values,
                            (gsize)mime_types->len);
  g_strfreev(mime_values);
  g_ptr_array_free(mime_types, TRUE);
  int32_t result =
      moui_linux_association_save_key_file(key_file, path, FALSE);
  g_key_file_free(key_file);
  g_free(path);
  return result;
}

static int32_t moui_linux_association_register_file_impl(
    const char *stable_id, const char *extension, const char *mime_type,
    const char *display_name) {
  if (!moui_linux_association_valid_stable_id(stable_id) ||
      !moui_linux_association_valid_extension(extension) ||
      mime_type == NULL || mime_type[0] == '\0' || strchr(mime_type, ';')) {
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  if (!moui_linux_association_desktop_session_available()) {
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  int32_t result =
      moui_linux_association_install_desktop_entry(stable_id, display_name,
                                                   mime_type);
  if (result != MOUI_LINUX_ASSOCIATION_OK) {
    return result;
  }

  gchar *path = moui_linux_association_desktop_path(stable_id);
  GKeyFile *key_file = g_key_file_new();
  GError *error = NULL;
  if (!g_key_file_load_from_file(key_file, path,
                                 G_KEY_FILE_KEEP_COMMENTS |
                                     G_KEY_FILE_KEEP_TRANSLATIONS,
                                 &error)) {
    if (error != NULL) {
      g_error_free(error);
    }
    g_key_file_free(key_file);
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  g_free(path);
  GPtrArray *metadata = moui_linux_association_get_list(
      key_file, "Desktop Entry", "X-MoUI-File-Associations");
  for (gint index = (gint)metadata->len - 1; index >= 0; index--) {
    const gchar *pair =
        (const gchar *)g_ptr_array_index(metadata, (guint)index);
    const gchar *separator = strchr(pair, ':');
    if (separator != NULL &&
        (gsize)(separator - pair) == strlen(extension) &&
        strncmp(pair, extension, strlen(extension)) == 0) {
      g_ptr_array_remove_index(metadata, (guint)index);
    }
  }
  gchar *metadata_pair = g_strdup_printf("%s:%s", extension, mime_type);
  moui_linux_association_list_add_unique(metadata, metadata_pair);
  g_free(metadata_pair);
  gchar **metadata_values = moui_linux_association_list_to_array(metadata);
  g_key_file_set_string_list(
      key_file, "Desktop Entry", "X-MoUI-File-Associations",
      (const gchar *const *)metadata_values, (gsize)metadata->len);
  g_strfreev(metadata_values);
  g_ptr_array_free(metadata, TRUE);
  result = moui_linux_association_save_key_file(key_file, path, FALSE);
  g_key_file_free(key_file);
  if (result != MOUI_LINUX_ASSOCIATION_OK) {
    return result;
  }
  return moui_linux_association_set_default(stable_id, mime_type);
}

static int32_t moui_linux_association_register_protocol_impl(
    const char *stable_id, const char *scheme, const char *display_name) {
  if (!moui_linux_association_valid_stable_id(stable_id) ||
      !moui_linux_association_valid_scheme(scheme)) {
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  if (!moui_linux_association_desktop_session_available()) {
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  gchar *mime_type = g_strdup_printf("x-scheme-handler/%s", scheme);
  int32_t result =
      moui_linux_association_install_desktop_entry(stable_id, display_name,
                                                   mime_type);
  if (result == MOUI_LINUX_ASSOCIATION_OK) {
    result = moui_linux_association_set_default(stable_id, mime_type);
  }
  g_free(mime_type);
  return result;
}

static int32_t moui_linux_association_unregister_file_impl(
    const char *stable_id, const char *extension) {
  if (!moui_linux_association_valid_stable_id(stable_id) ||
      !moui_linux_association_valid_extension(extension)) {
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  if (!moui_linux_association_desktop_session_available()) {
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  gchar *path = moui_linux_association_desktop_path(stable_id);
  if (!g_file_test(path, G_FILE_TEST_EXISTS)) {
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_OK;
  }
  GKeyFile *key_file = g_key_file_new();
  GError *error = NULL;
  if (!g_key_file_load_from_file(key_file, path,
                                 G_KEY_FILE_KEEP_COMMENTS |
                                     G_KEY_FILE_KEEP_TRANSLATIONS,
                                 &error)) {
    if (error != NULL) {
      g_error_free(error);
    }
    g_key_file_free(key_file);
    g_free(path);
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  GPtrArray *mime_types =
      moui_linux_association_get_list(key_file, "Desktop Entry", "MimeType");
  GPtrArray *metadata = moui_linux_association_get_list(
      key_file, "Desktop Entry", "X-MoUI-File-Associations");
  GPtrArray *removed_mimes = g_ptr_array_new_with_free_func(g_free);
  for (gint index = (gint)metadata->len - 1; index >= 0; index--) {
    const gchar *pair =
        (const gchar *)g_ptr_array_index(metadata, (guint)index);
    const gchar *separator = strchr(pair, ':');
    if (separator == NULL) {
      continue;
    }
    gsize extension_length = (gsize)(separator - pair);
    if (extension_length == strlen(extension) &&
        strncmp(pair, extension, extension_length) == 0) {
      moui_linux_association_list_add_unique(removed_mimes, separator + 1);
      g_ptr_array_remove_index(metadata, (guint)index);
    }
  }
  if (metadata->len == 0) {
    g_key_file_remove_key(key_file, "Desktop Entry",
                          "X-MoUI-File-Associations", NULL);
  } else {
    gchar **metadata_values = moui_linux_association_list_to_array(metadata);
    g_key_file_set_string_list(
        key_file, "Desktop Entry", "X-MoUI-File-Associations",
        (const gchar *const *)metadata_values, (gsize)metadata->len);
    g_strfreev(metadata_values);
  }
  g_ptr_array_free(metadata, TRUE);
  for (guint index = 0; index < removed_mimes->len; index++) {
    moui_linux_association_list_remove(
        mime_types,
        (const gchar *)g_ptr_array_index(removed_mimes, index));
  }
  if (mime_types->len == 0) {
    g_key_file_free(key_file);
    if (g_remove(path) != 0 && errno != ENOENT) {
      g_ptr_array_free(mime_types, TRUE);
      g_ptr_array_free(removed_mimes, TRUE);
      g_free(path);
      return MOUI_LINUX_ASSOCIATION_REJECTED;
    }
  } else {
    gchar **mime_values = moui_linux_association_list_to_array(mime_types);
    g_key_file_set_string_list(key_file, "Desktop Entry", "MimeType",
                              (const gchar *const *)mime_values,
                              (gsize)mime_types->len);
    g_strfreev(mime_values);
    int32_t result =
        moui_linux_association_save_key_file(key_file, path, FALSE);
    g_key_file_free(key_file);
    if (result != MOUI_LINUX_ASSOCIATION_OK) {
      g_ptr_array_free(mime_types, TRUE);
      g_ptr_array_free(removed_mimes, TRUE);
      g_free(path);
      return result;
    }
  }
  g_ptr_array_free(mime_types, TRUE);
  g_free(path);
  gchar *desktop_id = moui_linux_association_desktop_id(stable_id);
  for (guint index = 0; index < removed_mimes->len; index++) {
    int32_t result = moui_linux_association_remove_mimeapps(
        (const gchar *)g_ptr_array_index(removed_mimes, index), desktop_id);
    if (result != MOUI_LINUX_ASSOCIATION_OK) {
      g_ptr_array_free(removed_mimes, TRUE);
      g_free(desktop_id);
      return result;
    }
  }
  g_ptr_array_free(removed_mimes, TRUE);
  g_free(desktop_id);
  return MOUI_LINUX_ASSOCIATION_OK;
}

static int32_t moui_linux_association_unregister_protocol_impl(
    const char *stable_id, const char *scheme) {
  if (!moui_linux_association_valid_stable_id(stable_id) ||
      !moui_linux_association_valid_scheme(scheme)) {
    return MOUI_LINUX_ASSOCIATION_REJECTED;
  }
  if (!moui_linux_association_desktop_session_available()) {
    return MOUI_LINUX_ASSOCIATION_UNAVAILABLE;
  }
  gchar *mime_type = g_strdup_printf("x-scheme-handler/%s", scheme);
  int32_t result =
      moui_linux_association_uninstall_mime(stable_id, mime_type);
  g_free(mime_type);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_association_register_file(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t extension_bytes,
    moonbit_bytes_t mime_type_bytes, moonbit_bytes_t display_name_bytes) {
  gchar *stable_id = moui_linux_association_string(
      (const char *)stable_id_bytes,
      (int32_t)Moonbit_array_length(stable_id_bytes));
  gchar *extension = moui_linux_association_string(
      (const char *)extension_bytes,
      (int32_t)Moonbit_array_length(extension_bytes));
  gchar *mime_type = moui_linux_association_string(
      (const char *)mime_type_bytes,
      (int32_t)Moonbit_array_length(mime_type_bytes));
  gchar *display_name = moui_linux_association_string(
      (const char *)display_name_bytes,
      (int32_t)Moonbit_array_length(display_name_bytes));
  int32_t result = moui_linux_association_register_file_impl(
      stable_id, extension, mime_type, display_name);
  g_free(display_name);
  g_free(mime_type);
  g_free(extension);
  g_free(stable_id);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_association_register_protocol(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t scheme_bytes,
    moonbit_bytes_t display_name_bytes) {
  gchar *stable_id = moui_linux_association_string(
      (const char *)stable_id_bytes,
      (int32_t)Moonbit_array_length(stable_id_bytes));
  gchar *scheme = moui_linux_association_string(
      (const char *)scheme_bytes,
      (int32_t)Moonbit_array_length(scheme_bytes));
  gchar *display_name = moui_linux_association_string(
      (const char *)display_name_bytes,
      (int32_t)Moonbit_array_length(display_name_bytes));
  int32_t result = moui_linux_association_register_protocol_impl(
      stable_id, scheme, display_name);
  g_free(display_name);
  g_free(scheme);
  g_free(stable_id);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_association_unregister_file(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t extension_bytes) {
  gchar *stable_id = moui_linux_association_string(
      (const char *)stable_id_bytes,
      (int32_t)Moonbit_array_length(stable_id_bytes));
  gchar *extension = moui_linux_association_string(
      (const char *)extension_bytes,
      (int32_t)Moonbit_array_length(extension_bytes));
  int32_t result = moui_linux_association_unregister_file_impl(
      stable_id, extension);
  g_free(extension);
  g_free(stable_id);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_association_unregister_protocol(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t scheme_bytes) {
  gchar *stable_id = moui_linux_association_string(
      (const char *)stable_id_bytes,
      (int32_t)Moonbit_array_length(stable_id_bytes));
  gchar *scheme = moui_linux_association_string(
      (const char *)scheme_bytes,
      (int32_t)Moonbit_array_length(scheme_bytes));
  int32_t result = moui_linux_association_unregister_protocol_impl(
      stable_id, scheme);
  g_free(scheme);
  g_free(stable_id);
  return result;
}

#else

// Non-Linux builds keep the native symbols available for package-level
// contract tests. They never fabricate XDG desktop entries.
MOONBIT_FFI_EXPORT
int32_t moui_linux_association_register_file(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t extension_bytes,
    moonbit_bytes_t mime_type_bytes, moonbit_bytes_t display_name_bytes) {
  (void)stable_id_bytes;
  (void)extension_bytes;
  (void)mime_type_bytes;
  (void)display_name_bytes;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_association_register_protocol(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t scheme_bytes,
    moonbit_bytes_t display_name_bytes) {
  (void)stable_id_bytes;
  (void)scheme_bytes;
  (void)display_name_bytes;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_association_unregister_file(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t extension_bytes) {
  (void)stable_id_bytes;
  (void)extension_bytes;
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_association_unregister_protocol(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t scheme_bytes) {
  (void)stable_id_bytes;
  (void)scheme_bytes;
  return -1;
}

#endif
