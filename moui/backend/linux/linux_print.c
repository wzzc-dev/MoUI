#ifdef __linux__

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <glib.h>
#include <glib/gstdio.h>
#include <gio/gio.h>
#include <moonbit.h>

enum {
  MOUI_LINUX_PRINT_OK = 1,
  MOUI_LINUX_PRINT_FAILED = 0,
  MOUI_LINUX_PRINT_UNAVAILABLE = -1,
  MOUI_LINUX_PRINT_UNSUPPORTED_TEXT = -2,
};

#define MOUI_PRINT_PAGE_WIDTH 595
#define MOUI_PRINT_PAGE_HEIGHT 842
#define MOUI_PRINT_MARGIN 50
#define MOUI_PRINT_LINE_HEIGHT 12
#define MOUI_PRINT_LINES_PER_PAGE 57
#define MOUI_PRINT_COLUMNS 80

static GDBusConnection *g_moui_print_connection = NULL;

static GDBusConnection *moui_linux_print_bus(void) {
  if (g_moui_print_connection != NULL) {
    return g_moui_print_connection;
  }
  GError *error = NULL;
  g_moui_print_connection = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
  if (error != NULL) {
    g_error_free(error);
    g_moui_print_connection = NULL;
  }
  return g_moui_print_connection;
}

static gboolean moui_linux_print_unavailable_error(GError *error) {
  if (error == NULL) {
    return FALSE;
  }
  return g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_INTERFACE) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_DISCONNECTED) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_ACCESS_DENIED);
}

static gboolean moui_linux_print_winansi(gunichar codepoint, guint8 *out) {
  if (codepoint >= 0x20 && codepoint <= 0x7E) {
    *out = (guint8)codepoint;
    return TRUE;
  }
  if (codepoint >= 0xA0 && codepoint <= 0xFF) {
    *out = (guint8)codepoint;
    return TRUE;
  }
  switch (codepoint) {
    case 0x20AC: *out = 0x80; return TRUE;
    case 0x201A: *out = 0x82; return TRUE;
    case 0x0192: *out = 0x83; return TRUE;
    case 0x201E: *out = 0x84; return TRUE;
    case 0x2026: *out = 0x85; return TRUE;
    case 0x2020: *out = 0x86; return TRUE;
    case 0x2021: *out = 0x87; return TRUE;
    case 0x02C6: *out = 0x88; return TRUE;
    case 0x2030: *out = 0x89; return TRUE;
    case 0x0160: *out = 0x8A; return TRUE;
    case 0x2039: *out = 0x8B; return TRUE;
    case 0x0152: *out = 0x8C; return TRUE;
    case 0x017D: *out = 0x8E; return TRUE;
    case 0x2018: *out = 0x91; return TRUE;
    case 0x2019: *out = 0x92; return TRUE;
    case 0x201C: *out = 0x93; return TRUE;
    case 0x201D: *out = 0x94; return TRUE;
    case 0x2022: *out = 0x95; return TRUE;
    case 0x2013: *out = 0x96; return TRUE;
    case 0x2014: *out = 0x97; return TRUE;
    case 0x02DC: *out = 0x98; return TRUE;
    case 0x2122: *out = 0x99; return TRUE;
    case 0x0161: *out = 0x9A; return TRUE;
    case 0x203A: *out = 0x9B; return TRUE;
    case 0x0153: *out = 0x9C; return TRUE;
    case 0x017E: *out = 0x9E; return TRUE;
    case 0x0178: *out = 0x9F; return TRUE;
    default: return FALSE;
  }
}

static void moui_linux_print_free_lines(GPtrArray *lines) {
  if (lines == NULL) {
    return;
  }
  for (guint i = 0; i < lines->len; ++i) {
    g_string_free((GString *)g_ptr_array_index(lines, i), TRUE);
  }
  g_ptr_array_free(lines, TRUE);
}

static void moui_linux_print_push_wrapped(GPtrArray *lines,
                                          const guint8 *data, gsize length) {
  if (length == 0) {
    g_ptr_array_add(lines, g_string_new_len("", 0));
    return;
  }
  gsize start = 0;
  while (start < length) {
    gsize end = start + MOUI_PRINT_COLUMNS;
    if (end > length) {
      end = length;
    }
    gsize break_at = end;
    if (end < length) {
      for (gsize i = end; i > start + 1; --i) {
        if (data[i - 1] == ' ') {
          break_at = i - 1;
          break;
        }
      }
    }
    g_ptr_array_add(lines, g_string_new_len((const gchar *)data + start,
                                            break_at - start));
    start = break_at;
    while (start < length && data[start] == ' ') {
      ++start;
    }
  }
}

static GPtrArray *moui_linux_print_lines(const gchar *text, gsize length) {
  GPtrArray *lines = g_ptr_array_new();
  GString *current = g_string_new(NULL);
  const gchar *cursor = text;
  const gchar *end = text + length;
  while (cursor < end) {
    gunichar codepoint = g_utf8_get_char_validated(cursor, end - cursor);
    if (codepoint == (gunichar)-1 || codepoint == (gunichar)-2) {
      g_string_free(current, TRUE);
      moui_linux_print_free_lines(lines);
      return NULL;
    }
    if (codepoint == '\r') {
      cursor = g_utf8_next_char(cursor);
      continue;
    }
    if (codepoint == '\n') {
      moui_linux_print_push_wrapped(lines, (const guint8 *)current->str,
                                    current->len);
      g_string_set_size(current, 0);
      cursor = g_utf8_next_char(cursor);
      continue;
    }
    if (codepoint == '\t') {
      g_string_append(current, "    ");
      cursor = g_utf8_next_char(cursor);
      continue;
    }
    guint8 mapped = 0;
    if (!moui_linux_print_winansi(codepoint, &mapped)) {
      g_string_free(current, TRUE);
      moui_linux_print_free_lines(lines);
      return NULL;
    }
    g_string_append_c(current, (gchar)mapped);
    cursor = g_utf8_next_char(cursor);
  }
  moui_linux_print_push_wrapped(lines, (const guint8 *)current->str,
                                current->len);
  g_string_free(current, TRUE);
  return lines;
}

static void moui_linux_print_literal(GString *out, const GString *line) {
  g_string_append_c(out, '(');
  for (gsize i = 0; i < line->len; ++i) {
    guint8 value = (guint8)line->str[i];
    if (value == '(' || value == ')' || value == '\\') {
      g_string_append_c(out, '\\');
      g_string_append_c(out, (gchar)value);
    } else if (value < 0x20 || value > 0x7E) {
      g_string_append_printf(out, "\\%03o", value);
    } else {
      g_string_append_c(out, (gchar)value);
    }
  }
  g_string_append_c(out, ')');
}

static void moui_linux_print_pdf_object(GString *pdf, goffset *offsets,
                                        guint number, const gchar *body) {
  offsets[number] = (goffset)pdf->len;
  g_string_append_printf(pdf, "%u 0 obj\n%s\nendobj\n", number, body);
}

static gboolean moui_linux_print_build_pdf(const gchar *text, gsize length,
                                           GString **out_pdf,
                                           GError **error) {
  GPtrArray *lines = moui_linux_print_lines(text, length);
  if (lines == NULL) {
    g_set_error_literal(
        error, G_IO_ERROR, G_IO_ERROR_NOT_SUPPORTED,
        "Linux print PDF generation only supports WinAnsi text (ASCII, "
        "Latin-1, and common typographic punctuation); the document contains "
        "unrenderable Unicode");
    return FALSE;
  }
  guint line_count = lines->len;
  guint page_count = (line_count + MOUI_PRINT_LINES_PER_PAGE - 1) /
                     MOUI_PRINT_LINES_PER_PAGE;
  if (page_count == 0) {
    page_count = 1;
  }
  guint object_count = 3 + page_count * 2;
  goffset *offsets = g_new0(goffset, object_count + 1);
  GString *pdf = g_string_new("%PDF-1.4\n");
  moui_linux_print_pdf_object(pdf, offsets, 1,
                              "<< /Type /Catalog /Pages 2 0 R >>");
  GString *kids = g_string_new("[");
  for (guint page = 0; page < page_count; ++page) {
    guint page_object = 4 + page * 2;
    if (page > 0) {
      g_string_append_c(kids, ' ');
    }
    g_string_append_printf(kids, "%u 0 R", page_object);
  }
  g_string_append_c(kids, ']');
  gchar *pages_body = g_strdup_printf(
      "<< /Type /Pages /Kids %s /Count %u >>", kids->str, page_count);
  moui_linux_print_pdf_object(pdf, offsets, 2, pages_body);
  g_free(pages_body);
  g_string_free(kids, TRUE);
  moui_linux_print_pdf_object(
      pdf, offsets, 3,
      "<< /Type /Font /Subtype /Type1 /BaseFont /Courier "
      "/Encoding /WinAnsiEncoding >>");
  for (guint page = 0; page < page_count; ++page) {
    guint page_object = 4 + page * 2;
    guint content_object = page_object + 1;
    GString *content = g_string_new("BT\n/F1 10 Tf\n");
    g_string_append_printf(content, "%d %d Td\n%d TL\n", MOUI_PRINT_MARGIN,
                           MOUI_PRINT_PAGE_HEIGHT - MOUI_PRINT_MARGIN,
                           MOUI_PRINT_LINE_HEIGHT);
    guint first = page * MOUI_PRINT_LINES_PER_PAGE;
    guint last = first + MOUI_PRINT_LINES_PER_PAGE;
    if (last > line_count) {
      last = line_count;
    }
    for (guint index = first; index < last; ++index) {
      moui_linux_print_literal(content,
                               (GString *)g_ptr_array_index(lines, index));
      g_string_append(content, " Tj\nT*\n");
    }
    g_string_append(content, "ET\n");
    gchar *page_body = g_strdup_printf(
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] "
        "/Resources << /Font << /F1 3 0 R >> >> /Contents %u 0 R >>",
        MOUI_PRINT_PAGE_WIDTH, MOUI_PRINT_PAGE_HEIGHT, content_object);
    moui_linux_print_pdf_object(pdf, offsets, page_object, page_body);
    g_free(page_body);
    offsets[content_object] = (goffset)pdf->len;
    g_string_append_printf(pdf, "%u 0 obj\n<< /Length %" G_GSIZE_FORMAT
                                " >>\nstream\n",
                           content_object, content->len);
    g_string_append_len(pdf, content->str, content->len);
    g_string_append(pdf, "endstream\nendobj\n");
    g_string_free(content, TRUE);
  }
  goffset xref_offset = (goffset)pdf->len;
  g_string_append_printf(pdf, "xref\n0 %u\n", object_count + 1);
  g_string_append(pdf, "0000000000 65535 f \n");
  for (guint object = 1; object <= object_count; ++object) {
    g_string_append_printf(pdf, "%010" G_GINT64_FORMAT " 00000 n \n",
                           offsets[object]);
  }
  g_string_append_printf(
      pdf,
      "trailer\n<< /Size %u /Root 1 0 R >>\nstartxref\n%" G_GINT64_FORMAT
      "\n%%%%EOF\n",
      object_count + 1, xref_offset);
  g_free(offsets);
  moui_linux_print_free_lines(lines);
  *out_pdf = pdf;
  return TRUE;
}

static gboolean moui_linux_print_write_all(gint fd, const gchar *data,
                                           gsize length) {
  while (length > 0) {
    ssize_t written = write(fd, data, length);
    if (written < 0) {
      if (errno == EINTR) {
        continue;
      }
      return FALSE;
    }
    if (written == 0) {
      return FALSE;
    }
    data += written;
    length -= (gsize)written;
  }
  return TRUE;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_print_text(moonbit_bytes_t title_bytes,
                              moonbit_bytes_t text_bytes) {
  int32_t title_length = (int32_t)Moonbit_array_length(title_bytes);
  int32_t text_length = (int32_t)Moonbit_array_length(text_bytes);
  if (title_length < 0 || text_length <= 0) {
    return MOUI_LINUX_PRINT_UNSUPPORTED_TEXT;
  }
  gchar *title = g_strndup((const gchar *)title_bytes, (gsize)title_length);
  gchar *text = g_strndup((const gchar *)text_bytes, (gsize)text_length);
  if (!g_utf8_validate(title, title_length, NULL) ||
      !g_utf8_validate(text, text_length, NULL)) {
    g_free(title);
    g_free(text);
    return MOUI_LINUX_PRINT_UNSUPPORTED_TEXT;
  }
  GError *error = NULL;
  GString *pdf = NULL;
  if (!moui_linux_print_build_pdf(text, (gsize)text_length, &pdf, &error)) {
    g_free(title);
    g_free(text);
    if (error != NULL) {
      g_error_free(error);
    }
    return MOUI_LINUX_PRINT_UNSUPPORTED_TEXT;
  }
  g_free(text);
  GDBusConnection *connection = moui_linux_print_bus();
  if (connection == NULL) {
    g_string_free(pdf, TRUE);
    g_free(title);
    return MOUI_LINUX_PRINT_UNAVAILABLE;
  }
  gchar *path = NULL;
  gint fd = g_file_open_tmp("moui-print-XXXXXX.pdf", &path, &error);
  if (fd < 0) {
    if (error != NULL) {
      g_error_free(error);
    }
    g_string_free(pdf, TRUE);
    g_free(title);
    return MOUI_LINUX_PRINT_UNAVAILABLE;
  }
  gboolean written = moui_linux_print_write_all(fd, pdf->str, pdf->len);
  g_string_free(pdf, TRUE);
  if (path != NULL) {
    g_unlink(path);
    g_free(path);
  }
  if (!written || lseek(fd, 0, SEEK_SET) < 0) {
    close(fd);
    g_free(title);
    return MOUI_LINUX_PRINT_UNSUPPORTED_TEXT;
  }
  GUnixFDList *fd_list = g_unix_fd_list_new();
  gint handle_index = g_unix_fd_list_append(fd_list, fd, &error);
  close(fd);
  if (handle_index < 0) {
    if (error != NULL) {
      g_error_free(error);
    }
    g_unix_fd_list_unref(fd_list);
    g_free(title);
    return MOUI_LINUX_PRINT_UNAVAILABLE;
  }
  const gchar *portal_title =
      title[0] == '\0' ? "MoUI Print" : (const gchar *)title;
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&options, "{sv}", "modal",
                        g_variant_new_boolean(TRUE));
  GVariant *reply = g_dbus_connection_call_with_unix_fd_list_sync(
      connection, "org.freedesktop.portal.Desktop",
      "/org/freedesktop/portal/desktop", "org.freedesktop.portal.Print",
      "Print", g_variant_new("(ssha{sv})", "", portal_title, handle_index,
                             &options),
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, fd_list, NULL, NULL,
      &error);
  g_unix_fd_list_unref(fd_list);
  g_free(title);
  if (reply == NULL) {
    int32_t result =
        moui_linux_print_unavailable_error(error) ? MOUI_LINUX_PRINT_UNAVAILABLE
                                                  : MOUI_LINUX_PRINT_FAILED;
    if (error != NULL) {
      g_error_free(error);
    }
    return result;
  }
  g_variant_unref(reply);
  return MOUI_LINUX_PRINT_OK;
}

#else

#include <moonbit.h>
#include <stdint.h>

MOONBIT_FFI_EXPORT
int32_t moui_linux_print_text(moonbit_bytes_t title_bytes,
                              moonbit_bytes_t text_bytes) {
  (void)title_bytes;
  (void)text_bytes;
  return -1;
}

#endif
