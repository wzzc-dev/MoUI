#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <moonbit.h>

#include <cstdint>
#include <cstdlib>
#include <cstring>

enum {
  MOUI_WINDOWS_CLIPBOARD_EVENTS_OK = 1,
  MOUI_WINDOWS_CLIPBOARD_EVENTS_FAILED = 0,
  MOUI_WINDOWS_CLIPBOARD_EVENTS_UNAVAILABLE = -1,
};

enum {
  MOUI_CLIPBOARD_EVENT_TEXT_PRESENT = 1,
  MOUI_CLIPBOARD_EVENT_MIME_PRESENT = 2,
};

static const wchar_t *kMouiClipboardWindowClass =
    L"MoUI.ClipboardChangeMessageWindow";

typedef void (*moui_windows_clipboard_event_trampoline_t)(
    void *closure, int32_t kind, int32_t flags, moonbit_bytes_t text,
    moonbit_bytes_t mime_type);

extern "C" int32_t moui_windows_clipboard_has_text(void);
extern "C" moonbit_bytes_t moui_windows_clipboard_read_text(void);

static HWND g_moui_clipboard_window = NULL;
static DWORD g_moui_clipboard_thread = 0;
static bool g_moui_clipboard_listener_registered = false;
static bool g_moui_clipboard_atexit_installed = false;
static moui_windows_clipboard_event_trampoline_t
    g_moui_clipboard_event_trampoline = NULL;
static void *g_moui_clipboard_event_closure = NULL;

static moonbit_bytes_t moui_clipboard_bytes_from_literal(const char *value) {
  int32_t length = (int32_t)std::strlen(value);
  moonbit_bytes_t bytes = moonbit_make_bytes(length, 0);
  if (length > 0) {
    std::memcpy(bytes, value, (size_t)length);
  }
  return bytes;
}

static void moui_clipboard_emit_update(void) {
  if (g_moui_clipboard_event_trampoline == NULL ||
      g_moui_clipboard_event_closure == NULL) {
    return;
  }
  int32_t kind = 2;
  int32_t flags = 0;
  moonbit_bytes_t text_bytes = moonbit_make_bytes(0, 0);
  moonbit_bytes_t mime_bytes = moonbit_make_bytes(0, 0);
  if (moui_windows_clipboard_has_text() != 0) {
    kind = 0;
    flags |= MOUI_CLIPBOARD_EVENT_TEXT_PRESENT;
    text_bytes = moui_windows_clipboard_read_text();
    flags |= MOUI_CLIPBOARD_EVENT_MIME_PRESENT;
    mime_bytes = moui_clipboard_bytes_from_literal("text/plain");
  } else if (IsClipboardFormatAvailable(CF_DIBV5) ||
             IsClipboardFormatAvailable(CF_DIB)) {
    kind = 1;
    flags |= MOUI_CLIPBOARD_EVENT_MIME_PRESENT;
    mime_bytes = moui_clipboard_bytes_from_literal("image/bmp");
  }
  g_moui_clipboard_event_trampoline(
      g_moui_clipboard_event_closure, kind, flags, text_bytes, mime_bytes);
  moonbit_decref(text_bytes);
  moonbit_decref(mime_bytes);
}

static LRESULT CALLBACK moui_clipboard_window_proc(HWND window, UINT message,
                                                   WPARAM wparam,
                                                   LPARAM lparam) {
  if (message == WM_CLIPBOARDUPDATE) {
    moui_clipboard_emit_update();
    return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

static bool moui_clipboard_ensure_window(void) {
  if (g_moui_clipboard_window != NULL) {
    return true;
  }
  WNDCLASSEXW window_class = {};
  window_class.cbSize = sizeof(window_class);
  window_class.lpfnWndProc = moui_clipboard_window_proc;
  window_class.hInstance = GetModuleHandleW(NULL);
  window_class.lpszClassName = kMouiClipboardWindowClass;
  if (RegisterClassExW(&window_class) == 0 &&
      GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    return false;
  }
  g_moui_clipboard_window =
      CreateWindowExW(WS_EX_TOOLWINDOW, kMouiClipboardWindowClass, L"", WS_POPUP,
                      0, 0, 0, 0, NULL, NULL, window_class.hInstance, NULL);
  return g_moui_clipboard_window != NULL;
}

static void moui_clipboard_teardown_all(void) {
  if (g_moui_clipboard_window != NULL &&
      g_moui_clipboard_listener_registered) {
    RemoveClipboardFormatListener(g_moui_clipboard_window);
  }
  g_moui_clipboard_listener_registered = false;
  if (g_moui_clipboard_window != NULL &&
      GetCurrentThreadId() == g_moui_clipboard_thread) {
    DestroyWindow(g_moui_clipboard_window);
  }
  g_moui_clipboard_window = NULL;
  g_moui_clipboard_thread = 0;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_clipboard_events_install(
    moui_windows_clipboard_event_trampoline_t trampoline, void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return MOUI_WINDOWS_CLIPBOARD_EVENTS_UNAVAILABLE;
  }
  if (g_moui_clipboard_thread != 0 &&
      GetCurrentThreadId() != g_moui_clipboard_thread) {
    return MOUI_WINDOWS_CLIPBOARD_EVENTS_UNAVAILABLE;
  }
  DWORD current_thread = GetCurrentThreadId();
  if (g_moui_clipboard_thread == 0) {
    g_moui_clipboard_thread = current_thread;
  }
  if (!moui_clipboard_ensure_window()) {
    g_moui_clipboard_thread = 0;
    return MOUI_WINDOWS_CLIPBOARD_EVENTS_UNAVAILABLE;
  }
  if (!g_moui_clipboard_listener_registered) {
    if (!AddClipboardFormatListener(g_moui_clipboard_window)) {
      if (GetCurrentThreadId() == g_moui_clipboard_thread) {
        DestroyWindow(g_moui_clipboard_window);
      }
      g_moui_clipboard_window = NULL;
      g_moui_clipboard_thread = 0;
      return MOUI_WINDOWS_CLIPBOARD_EVENTS_FAILED;
    }
    g_moui_clipboard_listener_registered = true;
    if (!g_moui_clipboard_atexit_installed) {
      atexit(moui_clipboard_teardown_all);
      g_moui_clipboard_atexit_installed = true;
    }
  }
  if (g_moui_clipboard_event_closure != NULL) {
    moonbit_decref(g_moui_clipboard_event_closure);
  }
  g_moui_clipboard_event_trampoline = trampoline;
  g_moui_clipboard_event_closure = closure;
  moonbit_incref(closure);
  return MOUI_WINDOWS_CLIPBOARD_EVENTS_OK;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_clipboard_events_teardown(void) {
  if (g_moui_clipboard_thread == 0 ||
      GetCurrentThreadId() == g_moui_clipboard_thread) {
    moui_clipboard_teardown_all();
  }
}

#else

#include <cstdint>
#include <moonbit.h>

typedef void (*moui_windows_clipboard_event_trampoline_t)(
    void *closure, int32_t kind, int32_t flags, moonbit_bytes_t text,
    moonbit_bytes_t mime_type);

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_clipboard_events_install(
    moui_windows_clipboard_event_trampoline_t trampoline, void *closure) {
  (void)trampoline;
  (void)closure;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_clipboard_events_teardown(void) {}

#endif
