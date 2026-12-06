#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <moonbit.h>

#include <cstdint>
#include <cstdlib>
#include <map>
#include <string>

// Native result codes shared with `dispatch_windows_platform_channel`.
enum {
  MOUI_WINDOWS_GLOBAL_SHORTCUT_OK = 1,
  MOUI_WINDOWS_GLOBAL_SHORTCUT_CONFLICT = 2,
  MOUI_WINDOWS_GLOBAL_SHORTCUT_FAILED = 0,
  MOUI_WINDOWS_GLOBAL_SHORTCUT_UNAVAILABLE = -1,
  MOUI_WINDOWS_GLOBAL_SHORTCUT_INVALID = -2,
};

#ifndef MOD_NOREPEAT
#define MOD_NOREPEAT 0x4000
#endif

static const wchar_t *kMouiShortcutWindowClass = L"MoUI.GlobalShortcutMessageWindow";

typedef void (*moui_windows_global_shortcut_event_trampoline_t)(
    void *closure, moonbit_bytes_t shortcut_id);

static std::map<std::wstring, UINT> g_moui_shortcut_ids_by_name;
static std::map<UINT, std::wstring> g_moui_shortcut_names_by_id;
static UINT g_moui_next_shortcut_id = 1;
static HWND g_moui_shortcut_window = NULL;
static DWORD g_moui_shortcut_thread = 0;
static bool g_moui_shortcut_atexit_installed = false;
static moui_windows_global_shortcut_event_trampoline_t
    g_moui_shortcut_event_trampoline = NULL;
static void *g_moui_shortcut_event_closure = NULL;

static std::wstring moui_shortcut_wide_from_bytes(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return std::wstring();
  }
  int wide_len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                     (const char *)bytes, len, NULL, 0);
  if (wide_len <= 0) {
    return std::wstring();
  }
  std::wstring value;
  value.resize((size_t)wide_len);
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)bytes, len,
                      &value[0], wide_len);
  return value;
}

static moonbit_bytes_t moui_shortcut_bytes_from_wide(
    const std::wstring &value) {
  if (value.empty()) {
    return moonbit_make_bytes(0, 0);
  }
  int len = WideCharToMultiByte(CP_UTF8, 0, value.data(), (int)value.size(),
                                NULL, 0, NULL, NULL);
  if (len <= 0) {
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)len, 0);
  WideCharToMultiByte(CP_UTF8, 0, value.data(), (int)value.size(),
                      (char *)bytes, len, NULL, NULL);
  return bytes;
}

static void moui_shortcut_emit(const std::wstring &shortcut_id) {
  if (shortcut_id.empty() || g_moui_shortcut_event_trampoline == NULL ||
      g_moui_shortcut_event_closure == NULL) {
    return;
  }
  moonbit_bytes_t id_bytes = moui_shortcut_bytes_from_wide(shortcut_id);
  g_moui_shortcut_event_trampoline(g_moui_shortcut_event_closure, id_bytes);
  moonbit_decref(id_bytes);
}

static LRESULT CALLBACK moui_shortcut_window_proc(HWND window, UINT message,
                                                   WPARAM wparam,
                                                   LPARAM lparam) {
  if (message == WM_HOTKEY) {
    std::map<UINT, std::wstring>::iterator found =
        g_moui_shortcut_names_by_id.find((UINT)wparam);
    if (found != g_moui_shortcut_names_by_id.end()) {
      moui_shortcut_emit(found->second);
    }
    return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

static bool moui_shortcut_ensure_window(void) {
  if (g_moui_shortcut_window != NULL) {
    return true;
  }
  WNDCLASSEXW window_class = {};
  window_class.cbSize = sizeof(window_class);
  window_class.lpfnWndProc = moui_shortcut_window_proc;
  window_class.hInstance = GetModuleHandleW(NULL);
  window_class.lpszClassName = kMouiShortcutWindowClass;
  if (RegisterClassExW(&window_class) == 0 &&
      GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    return false;
  }
  g_moui_shortcut_window =
      CreateWindowExW(WS_EX_TOOLWINDOW, kMouiShortcutWindowClass, L"",
                      WS_POPUP, 0, 0, 0, 0, NULL, NULL, window_class.hInstance,
                      NULL);
  return g_moui_shortcut_window != NULL;
}

static UINT moui_shortcut_next_id(void) {
  UINT candidate = g_moui_next_shortcut_id++;
  if (candidate == 0) {
    candidate = g_moui_next_shortcut_id++;
  }
  while (g_moui_shortcut_names_by_id.find(candidate) !=
         g_moui_shortcut_names_by_id.end()) {
    candidate = g_moui_next_shortcut_id++;
  }
  return candidate;
}

static UINT moui_shortcut_win32_modifiers(int32_t modifier_mask) {
  UINT modifiers = 0;
  if ((modifier_mask & 1) != 0) {
    modifiers |= MOD_SHIFT;
  }
  if ((modifier_mask & 2) != 0) {
    modifiers |= MOD_CONTROL;
  }
  if ((modifier_mask & 4) != 0) {
    modifiers |= MOD_ALT;
  }
  if ((modifier_mask & 8) != 0) {
    modifiers |= MOD_WIN;
  }
  return modifiers | MOD_NOREPEAT;
}

static void moui_shortcut_remove_binding(const std::wstring &shortcut_id) {
  std::map<std::wstring, UINT>::iterator found =
      g_moui_shortcut_ids_by_name.find(shortcut_id);
  if (found == g_moui_shortcut_ids_by_name.end()) {
    return;
  }
  UINT hotkey_id = found->second;
  if (g_moui_shortcut_window != NULL) {
    UnregisterHotKey(g_moui_shortcut_window, hotkey_id);
  }
  g_moui_shortcut_ids_by_name.erase(found);
  g_moui_shortcut_names_by_id.erase(hotkey_id);
}

static void moui_shortcut_teardown_all(void) {
  for (std::map<UINT, std::wstring>::iterator it =
           g_moui_shortcut_names_by_id.begin();
       it != g_moui_shortcut_names_by_id.end(); ++it) {
    if (g_moui_shortcut_window != NULL) {
      UnregisterHotKey(g_moui_shortcut_window, it->first);
    }
  }
  g_moui_shortcut_names_by_id.clear();
  g_moui_shortcut_ids_by_name.clear();
  if (g_moui_shortcut_window != NULL &&
      GetCurrentThreadId() == g_moui_shortcut_thread) {
    DestroyWindow(g_moui_shortcut_window);
  }
  g_moui_shortcut_window = NULL;
}

static int32_t moui_shortcut_register_on_thread(const std::wstring &shortcut_id,
                                                 int32_t key_code,
                                                 int32_t modifier_mask) {
  if (g_moui_shortcut_thread == 0 ||
      GetCurrentThreadId() != g_moui_shortcut_thread) {
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (shortcut_id.empty() || key_code <= 0 || key_code > 0xFF ||
      modifier_mask == 0) {
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_INVALID;
  }
  if (!moui_shortcut_ensure_window()) {
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (!g_moui_shortcut_atexit_installed) {
    atexit(moui_shortcut_teardown_all);
    g_moui_shortcut_atexit_installed = true;
  }
  moui_shortcut_remove_binding(shortcut_id);
  UINT hotkey_id = moui_shortcut_next_id();
  UINT modifiers = moui_shortcut_win32_modifiers(modifier_mask);
  if (!RegisterHotKey(g_moui_shortcut_window, hotkey_id, modifiers,
                      (UINT)key_code)) {
    DWORD error = GetLastError();
    if (error == ERROR_HOTKEY_ALREADY_REGISTERED) {
      return MOUI_WINDOWS_GLOBAL_SHORTCUT_CONFLICT;
    }
    if (error == ERROR_INVALID_PARAMETER) {
      return MOUI_WINDOWS_GLOBAL_SHORTCUT_INVALID;
    }
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_FAILED;
  }
  g_moui_shortcut_ids_by_name[shortcut_id] = hotkey_id;
  g_moui_shortcut_names_by_id[hotkey_id] = shortcut_id;
  return MOUI_WINDOWS_GLOBAL_SHORTCUT_OK;
}

static int32_t moui_shortcut_unregister_on_thread(
    const std::wstring &shortcut_id) {
  if (g_moui_shortcut_thread == 0 ||
      GetCurrentThreadId() != g_moui_shortcut_thread) {
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (shortcut_id.empty()) {
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_INVALID;
  }
  moui_shortcut_remove_binding(shortcut_id);
  return MOUI_WINDOWS_GLOBAL_SHORTCUT_OK;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_global_shortcut_register(
    moonbit_bytes_t shortcut_id, int32_t key_code, int32_t modifier_mask) {
  std::wstring identifier = moui_shortcut_wide_from_bytes(shortcut_id);
  return moui_shortcut_register_on_thread(identifier, key_code, modifier_mask);
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_global_shortcut_unregister(
    moonbit_bytes_t shortcut_id) {
  std::wstring identifier = moui_shortcut_wide_from_bytes(shortcut_id);
  return moui_shortcut_unregister_on_thread(identifier);
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_global_shortcut_teardown(void) {
  if (g_moui_shortcut_thread == 0 ||
      GetCurrentThreadId() == g_moui_shortcut_thread) {
    moui_shortcut_teardown_all();
  }
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_global_shortcut_events_install(
    moui_windows_global_shortcut_event_trampoline_t trampoline,
    void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (g_moui_shortcut_thread != 0 &&
      GetCurrentThreadId() != g_moui_shortcut_thread) {
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  g_moui_shortcut_thread = GetCurrentThreadId();
  if (!moui_shortcut_ensure_window()) {
    g_moui_shortcut_thread = 0;
    return MOUI_WINDOWS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (g_moui_shortcut_event_closure != NULL) {
    moonbit_decref(g_moui_shortcut_event_closure);
  }
  g_moui_shortcut_event_trampoline = trampoline;
  g_moui_shortcut_event_closure = closure;
  moonbit_incref(closure);
  return MOUI_WINDOWS_GLOBAL_SHORTCUT_OK;
}

#else

#include <cstdint>
#include <moonbit.h>

typedef void (*moui_windows_global_shortcut_event_trampoline_t)(
    void *closure, moonbit_bytes_t shortcut_id);

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_global_shortcut_register(
    moonbit_bytes_t shortcut_id, int32_t key_code, int32_t modifier_mask) {
  (void)shortcut_id;
  (void)key_code;
  (void)modifier_mask;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_global_shortcut_unregister(
    moonbit_bytes_t shortcut_id) {
  (void)shortcut_id;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_global_shortcut_teardown(void) {}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_global_shortcut_events_install(
    moui_windows_global_shortcut_event_trampoline_t trampoline,
    void *closure) {
  (void)trampoline;
  (void)closure;
  return -1;
}

#endif
