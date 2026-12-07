#ifdef _WIN32

#ifndef WINVER
#define WINVER 0x0A00
#elif WINVER < 0x0A00
#undef WINVER
#define WINVER 0x0A00
#endif

#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#elif _WIN32_WINNT < 0x0A00
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <objbase.h>
#include <commdlg.h>
#include <moonbit.h>
#include <cstdint>
#include <string>
#include <vector>

#pragma comment(lib, "comdlg32.lib")

enum {
  MOUI_WINDOWS_PRINT_OK = 1,
  MOUI_WINDOWS_PRINT_FAILED = 0,
  MOUI_WINDOWS_PRINT_UNAVAILABLE = -1,
  MOUI_WINDOWS_PRINT_CANCELLED = -2,
  MOUI_WINDOWS_PRINT_INVALID_TEXT = -3,
};

static bool moui_print_wide_from_bytes(moonbit_bytes_t bytes,
                                       std::wstring *out) {
  out->clear();
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return true;
  }
  int wide_len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                     (const char *)bytes, len, NULL, 0);
  if (wide_len <= 0) {
    return false;
  }
  out->resize((size_t)wide_len);
  return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)bytes,
                             len, &(*out)[0], wide_len) == wide_len;
}

static bool moui_print_window_usable(HWND window) {
  if (window == NULL || !IsWindow(window) || !IsWindowVisible(window)) {
    return false;
  }
  if (GetWindow(window, GW_OWNER) != NULL) {
    return false;
  }
  DWORD process_id = 0;
  DWORD thread_id = GetWindowThreadProcessId(window, &process_id);
  return thread_id == GetCurrentThreadId() &&
         process_id == GetCurrentProcessId();
}

struct MouiPrintWindowSearch {
  HWND first;
};

static BOOL CALLBACK moui_print_enum_window(HWND window, LPARAM raw_search) {
  MouiPrintWindowSearch *search =
      reinterpret_cast<MouiPrintWindowSearch *>(raw_search);
  if (moui_print_window_usable(window)) {
    search->first = window;
    return FALSE;
  }
  return TRUE;
}

static HWND moui_print_pick_window(void) {
  HWND foreground = GetForegroundWindow();
  if (moui_print_window_usable(foreground)) {
    return foreground;
  }
  MouiPrintWindowSearch search = {NULL};
  EnumThreadWindows(GetCurrentThreadId(), moui_print_enum_window,
                    reinterpret_cast<LPARAM>(&search));
  return search.first;
}

static void moui_print_release_dialog(PRINTDLGEXW *dialog) {
  if (dialog->hDC != NULL) {
    DeleteDC(dialog->hDC);
    dialog->hDC = NULL;
  }
  if (dialog->hDevMode != NULL) {
    GlobalFree(dialog->hDevMode);
    dialog->hDevMode = NULL;
  }
  if (dialog->hDevNames != NULL) {
    GlobalFree(dialog->hDevNames);
    dialog->hDevNames = NULL;
  }
}

static std::vector<std::wstring> moui_print_logical_lines(
    const std::wstring &text) {
  std::vector<std::wstring> lines;
  std::wstring current;
  for (size_t i = 0; i < text.size(); ++i) {
    wchar_t value = text[i];
    if (value == L'\r') {
      continue;
    }
    if (value == L'\n') {
      lines.push_back(current);
      current.clear();
      continue;
    }
    if (value == L'\t') {
      current.append(4, L' ');
      continue;
    }
    current.push_back(value);
  }
  lines.push_back(current);
  return lines;
}

static void moui_print_append_wrapped_line(HDC dc, const std::wstring &line,
                                           int max_width,
                                           std::vector<std::wstring> *out) {
  if (line.empty()) {
    out->push_back(std::wstring());
    return;
  }
  std::wstring remaining = line;
  while (!remaining.empty()) {
    int fit = 0;
    SIZE ignored = {0, 0};
    if (max_width > 0 &&
        GetTextExtentExPointW(dc, remaining.c_str(), (int)remaining.size(),
                              max_width, &fit, NULL, &ignored) != FALSE &&
        fit > 0) {
      if (fit >= (int)remaining.size()) {
        out->push_back(remaining);
        return;
      }
      int break_at = fit;
      for (int i = fit - 1; i > 0; --i) {
        if (remaining[(size_t)i] == L' ') {
          break_at = i;
          break;
        }
      }
      if (break_at <= 0) {
        break_at = fit;
      }
      out->push_back(remaining.substr(0, (size_t)break_at));
      size_t next = (size_t)break_at;
      while (next < remaining.size() && remaining[next] == L' ') {
        ++next;
      }
      remaining = remaining.substr(next);
      continue;
    }
    out->push_back(remaining.substr(0, 1));
    remaining = remaining.substr(1);
  }
}

static bool moui_print_draw_text(HDC dc, const std::wstring &title,
                                 const std::wstring &text) {
  int dpi_x = GetDeviceCaps(dc, LOGPIXELSX);
  int dpi_y = GetDeviceCaps(dc, LOGPIXELSY);
  int horizontal = GetDeviceCaps(dc, HORZRES);
  int vertical = GetDeviceCaps(dc, VERTRES);
  if (dpi_x <= 0 || dpi_y <= 0 || horizontal <= 0 || vertical <= 0) {
    return false;
  }
  int margin_x = MulDiv(36, dpi_x, 72);
  int margin_y = MulDiv(36, dpi_y, 72);
  int printable_width = horizontal - margin_x * 2;
  int printable_height = vertical - margin_y * 2;
  if (printable_width <= 0 || printable_height <= 0) {
    return false;
  }
  int font_height = -MulDiv(11, dpi_y, 72);
  HFONT font = CreateFontW(font_height, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                           DEFAULT_CHARSET, OUT_TT_PRECIS, CLIP_DEFAULT_PRECIS,
                           CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE,
                           L"Segoe UI");
  if (font == NULL) {
    return false;
  }
  HGDIOBJ old_font = SelectObject(dc, font);
  if (old_font == NULL || old_font == HGDI_ERROR) {
    DeleteObject(font);
    return false;
  }
  TEXTMETRICW metrics = {};
  bool metrics_ok = GetTextMetricsW(dc, &metrics) != FALSE;
  int line_height = metrics.tmHeight + metrics.tmExternalLeading;
  if (!metrics_ok || line_height <= 0) {
    SelectObject(dc, old_font);
    DeleteObject(font);
    return false;
  }
  std::vector<std::wstring> logical_lines = moui_print_logical_lines(text);
  std::vector<std::wstring> lines;
  for (const std::wstring &line : logical_lines) {
    moui_print_append_wrapped_line(dc, line, printable_width, &lines);
  }
  int lines_per_page = printable_height / line_height;
  if (lines_per_page <= 0) {
    lines_per_page = 1;
  }
  SetBkMode(dc, TRANSPARENT);
  SetTextColor(dc, RGB(0, 0, 0));
  SetTextAlign(dc, TA_TOP | TA_LEFT);
  DOCINFOW document = {};
  document.cbSize = sizeof(document);
  document.lpszDocName = title.empty() ? L"MoUI Print" : title.c_str();
  if (StartDocW(dc, &document) <= 0) {
    SelectObject(dc, old_font);
    DeleteObject(font);
    return false;
  }
  bool ok = true;
  size_t line_index = 0;
  while (line_index < lines.size()) {
    if (StartPage(dc) <= 0) {
      ok = false;
      break;
    }
    int y = margin_y;
    for (int row = 0; row < lines_per_page && line_index < lines.size();
         ++row, ++line_index) {
      const std::wstring &line = lines[line_index];
      if (!line.empty() &&
          TextOutW(dc, margin_x, y, line.c_str(), (int)line.size()) == FALSE) {
        ok = false;
        break;
      }
      y += line_height;
    }
    if (EndPage(dc) <= 0) {
      ok = false;
    }
    if (!ok) {
      break;
    }
  }
  if (ok) {
    if (EndDoc(dc) <= 0) {
      ok = false;
    }
  } else {
    AbortDoc(dc);
  }
  SelectObject(dc, old_font);
  DeleteObject(font);
  return ok;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_print_text(moonbit_bytes_t title_bytes,
                                moonbit_bytes_t text_bytes) {
  HWND window = moui_print_pick_window();
  if (window == NULL) {
    return MOUI_WINDOWS_PRINT_UNAVAILABLE;
  }
  std::wstring title;
  std::wstring text;
  if (!moui_print_wide_from_bytes(title_bytes, &title) ||
      !moui_print_wide_from_bytes(text_bytes, &text)) {
    return MOUI_WINDOWS_PRINT_INVALID_TEXT;
  }
  PRINTDLGEXW dialog = {};
  dialog.lStructSize = sizeof(dialog);
  dialog.hwndOwner = window;
  dialog.Flags = PD_RETURNDC | PD_NOPAGENUMS | PD_NOSELECTION |
                 PD_USEDEVMODECOPIESANDCOLLATE;
  dialog.NumCopies = 1;
  dialog.nPageRanges = 0;
  dialog.nMaxPageRanges = 1;
  dialog.nMinPage = 1;
  dialog.nMaxPage = 0xFFFF;
  dialog.nStartPage = START_PAGE_GENERAL;
  HRESULT result = PrintDlgExW(&dialog);
  if (FAILED(result)) {
    moui_print_release_dialog(&dialog);
    return MOUI_WINDOWS_PRINT_FAILED;
  }
  if (dialog.dwResultAction == PD_RESULT_CANCEL) {
    moui_print_release_dialog(&dialog);
    return MOUI_WINDOWS_PRINT_CANCELLED;
  }
  if (dialog.dwResultAction != PD_RESULT_PRINT || dialog.hDC == NULL) {
    moui_print_release_dialog(&dialog);
    return MOUI_WINDOWS_PRINT_UNAVAILABLE;
  }
  bool printed = moui_print_draw_text(dialog.hDC, title, text);
  moui_print_release_dialog(&dialog);
  return printed ? MOUI_WINDOWS_PRINT_OK : MOUI_WINDOWS_PRINT_FAILED;
}

#else

#include <moonbit.h>
#include <stdint.h>

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_print_text(moonbit_bytes_t title_bytes,
                                moonbit_bytes_t text_bytes) {
  (void)title_bytes;
  (void)text_bytes;
  return -1;
}

#endif
