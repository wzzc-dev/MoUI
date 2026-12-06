#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <moonbit.h>

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>

enum {
  MOUI_WINDOWS_SINGLE_UNAVAILABLE = 0,
  MOUI_WINDOWS_SINGLE_PRIMARY = 1,
  MOUI_WINDOWS_SINGLE_SECONDARY_FORWARDED = 2,
  MOUI_WINDOWS_SINGLE_INVALID_KEY = -1,
  MOUI_WINDOWS_SINGLE_SECONDARY_FORWARD_FAILED = -2,
};

enum {
  MOUI_WINDOWS_NATIVE_BATCH = 0,
  MOUI_WINDOWS_NATIVE_OPEN_URL = 1,
  MOUI_WINDOWS_NATIVE_OPEN_FILE = 2,
  MOUI_WINDOWS_NATIVE_REOPEN = 3,
};

static const uint32_t kMouiWinSingleMaxPayload = 8192;
static const ULONG_PTR kMouiWinSingleCopyDataMagic = 0x4D6F5549; // "MoUI"

typedef void (*moui_windows_single_trampoline_t)(
    void *closure, int32_t kind, moonbit_bytes_t payload);

struct MouiWindowsSingleState {
  HANDLE mutex = NULL;
  HWND window = NULL;
  ATOM window_class = 0;
  HINSTANCE instance = NULL;
  HMODULE module = NULL;
  std::wstring class_name;
  moui_windows_single_trampoline_t trampoline = NULL;
  void *closure = NULL;
  bool active = false;
};

static MouiWindowsSingleState g_moui_win_single;

static std::string moui_win_single_utf8(moonbit_bytes_t bytes) {
  int32_t length = (int32_t)Moonbit_array_length(bytes);
  if (length <= 0) {
    return std::string();
  }
  return std::string((const char *)bytes, (size_t)length);
}

static std::wstring moui_win_single_wide(const std::string &value) {
  if (value.empty()) {
    return std::wstring();
  }
  int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                   value.data(), (int)value.size(), NULL, 0);
  if (length <= 0) {
    return std::wstring();
  }
  std::wstring wide;
  wide.resize((size_t)length);
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
                      (int)value.size(), &wide[0], length);
  return wide;
}

static std::string moui_win_single_hash_hex(const std::string &key) {
  uint64_t hash = 1469598103934665603ull;
  for (size_t index = 0; index < key.size(); index++) {
    hash ^= (uint8_t)key[index];
    hash *= 1099511628211ull;
  }
  char buffer[32] = {0};
  std::snprintf(buffer, sizeof(buffer), "%016llx",
                (unsigned long long)hash);
  return std::string(buffer);
}

static void moui_win_single_focus_primary(HWND endpoint) {
  if (endpoint == NULL) {
    return;
  }
  DWORD primary_pid = 0;
  GetWindowThreadProcessId(endpoint, &primary_pid);
  if (primary_pid == 0) {
    return;
  }
  struct FocusContext {
    DWORD pid;
    HWND found;
  };
  FocusContext context = {primary_pid, NULL};
  EnumWindows(
      [](HWND window, LPARAM raw) -> BOOL {
        FocusContext *context = (FocusContext *)raw;
        DWORD pid = 0;
        GetWindowThreadProcessId(window, &pid);
        if (pid != context->pid || !IsWindowVisible(window)) {
          return TRUE;
        }
        if (GetWindow(window, GW_OWNER) != NULL) {
          return TRUE;
        }
        context->found = window;
        if (IsIconic(window)) {
          ShowWindow(window, SW_RESTORE);
        }
        SetForegroundWindow(window);
        return FALSE;
      },
      (LPARAM)&context);
}

static bool moui_win_single_invoke(int32_t kind, const uint8_t *payload,
                                   size_t payload_length) {
  if (!g_moui_win_single.active ||
      g_moui_win_single.trampoline == NULL ||
      g_moui_win_single.closure == NULL) {
    return false;
  }
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)payload_length, 0);
  if (bytes == NULL) {
    return false;
  }
  if (payload_length > 0) {
    std::memcpy(bytes, payload, payload_length);
  }
  moui_win_single_focus_primary(g_moui_win_single.window);
  g_moui_win_single.trampoline(g_moui_win_single.closure, kind, bytes);
  moonbit_decref(bytes);
  return true;
}

static LRESULT CALLBACK moui_win_single_window_proc(HWND window,
                                                    UINT message,
                                                    WPARAM wparam,
                                                    LPARAM lparam) {
  if (message == WM_COPYDATA && g_moui_win_single.active) {
    const COPYDATASTRUCT *copy = (const COPYDATASTRUCT *)lparam;
    if (copy == NULL || copy->dwData != kMouiWinSingleCopyDataMagic ||
        copy->lpData == NULL || copy->cbData < 5 ||
        copy->cbData > kMouiWinSingleMaxPayload + 5) {
      return FALSE;
    }
    const uint8_t *frame = (const uint8_t *)copy->lpData;
    uint32_t frame_length = ((uint32_t)frame[0] << 24) |
                            ((uint32_t)frame[1] << 16) |
                            ((uint32_t)frame[2] << 8) |
                            (uint32_t)frame[3];
    if (frame_length < 1 ||
        frame_length > kMouiWinSingleMaxPayload + 1 ||
        copy->cbData != frame_length + 4) {
      return FALSE;
    }
    int32_t kind = (int32_t)frame[4];
    size_t payload_length = (size_t)frame_length - 1;
    if (kind < MOUI_WINDOWS_NATIVE_BATCH ||
        kind > MOUI_WINDOWS_NATIVE_REOPEN) {
      return FALSE;
    }
    if (kind == MOUI_WINDOWS_NATIVE_BATCH && payload_length == 0) {
      return FALSE;
    }
    (void)wparam;
    (void)window;
    return moui_win_single_invoke(kind, frame + 5, payload_length) ? TRUE
                                                                   : FALSE;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

static bool moui_win_single_install_primary(const std::wstring &class_name) {
  g_moui_win_single.module = GetModuleHandleW(NULL);
  if (g_moui_win_single.module == NULL) {
    return false;
  }
  g_moui_win_single.instance = (HINSTANCE)g_moui_win_single.module;
  WNDCLASSEXW window_class = {};
  window_class.cbSize = sizeof(window_class);
  window_class.lpfnWndProc = moui_win_single_window_proc;
  window_class.hInstance = g_moui_win_single.instance;
  window_class.lpszClassName = class_name.c_str();
  g_moui_win_single.window_class =
      RegisterClassExW(&window_class);
  if (g_moui_win_single.window_class == 0) {
    return false;
  }
  g_moui_win_single.window = CreateWindowExW(
      0, class_name.c_str(), L"MoUI Single Instance", 0, 0, 0, 0, 0,
      HWND_MESSAGE, NULL, g_moui_win_single.instance, NULL);
  if (g_moui_win_single.window == NULL) {
    UnregisterClassW(class_name.c_str(), g_moui_win_single.instance);
    g_moui_win_single.window_class = 0;
    return false;
  }
  g_moui_win_single.class_name = class_name;
  return true;
}

static bool moui_win_single_forward(
    const std::wstring &class_name, moonbit_bytes_t initial_payload) {
  int32_t initial_length = (int32_t)Moonbit_array_length(initial_payload);
  if (initial_length < 0 ||
      (uint32_t)initial_length > kMouiWinSingleMaxPayload) {
    return false;
  }
  HWND endpoint = NULL;
  for (int attempt = 0; attempt < 100; attempt++) {
    endpoint = FindWindowExW(HWND_MESSAGE, NULL, class_name.c_str(), NULL);
    if (endpoint != NULL) {
      break;
    }
    Sleep(20);
  }
  if (endpoint == NULL) {
    return false;
  }
  uint8_t frame[5 + (size_t)kMouiWinSingleMaxPayload];
  uint32_t frame_length = 1u + (uint32_t)initial_length;
  frame[0] = (uint8_t)((frame_length >> 24) & 0xFF);
  frame[1] = (uint8_t)((frame_length >> 16) & 0xFF);
  frame[2] = (uint8_t)((frame_length >> 8) & 0xFF);
  frame[3] = (uint8_t)(frame_length & 0xFF);
  frame[4] = (uint8_t)(initial_length > 0 ? MOUI_WINDOWS_NATIVE_BATCH
                                          : MOUI_WINDOWS_NATIVE_REOPEN);
  if (initial_length > 0) {
    std::memcpy(frame + 5, initial_payload, (size_t)initial_length);
  }
  COPYDATASTRUCT copy = {};
  copy.dwData = kMouiWinSingleCopyDataMagic;
  copy.cbData = frame_length + 4;
  copy.lpData = frame;
  AllowSetForegroundWindow(ASFW_ANY);
  DWORD_PTR result = 0;
  LRESULT sent = SendMessageTimeoutW(
      endpoint, WM_COPYDATA, (WPARAM)GetCurrentProcessId(), (LPARAM)&copy,
      SMTO_BLOCK | SMTO_ABORTIFHUNG, 2000, &result);
  return sent != 0;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_single_instance_start(
    moonbit_bytes_t key_bytes, moonbit_bytes_t initial_payload,
    moui_windows_single_trampoline_t trampoline, void *closure) {
  if (g_moui_win_single.active) {
    return MOUI_WINDOWS_SINGLE_UNAVAILABLE;
  }
  std::string key = moui_win_single_utf8(key_bytes);
  if (key.empty()) {
    wchar_t module_path[MAX_PATH * 2] = {0};
    DWORD length = GetModuleFileNameW(NULL, module_path,
                                      sizeof(module_path) / sizeof(wchar_t));
    if (length == 0) {
      return MOUI_WINDOWS_SINGLE_INVALID_KEY;
    }
    std::wstring wide_key(module_path, length);
    int utf8_length =
        WideCharToMultiByte(CP_UTF8, 0, wide_key.data(), (int)wide_key.size(),
                            NULL, 0, NULL, NULL);
    if (utf8_length <= 0) {
      return MOUI_WINDOWS_SINGLE_INVALID_KEY;
    }
    key.resize((size_t)utf8_length);
    WideCharToMultiByte(CP_UTF8, 0, wide_key.data(), (int)wide_key.size(),
                        &key[0], utf8_length, NULL, NULL);
  }
  if (key.empty()) {
    return MOUI_WINDOWS_SINGLE_INVALID_KEY;
  }
  std::string hash = moui_win_single_hash_hex(key);
  std::wstring mutex_name = moui_win_single_wide("Local\\MoUI.SingleInstance." +
                                                hash);
  std::wstring class_name =
      moui_win_single_wide("MoUI.SingleInstance.Window." + hash);
  if (mutex_name.empty() || class_name.empty()) {
    return MOUI_WINDOWS_SINGLE_INVALID_KEY;
  }
  HANDLE mutex = CreateMutexW(NULL, FALSE, mutex_name.c_str());
  if (mutex == NULL) {
    return MOUI_WINDOWS_SINGLE_UNAVAILABLE;
  }
  if (GetLastError() == ERROR_ALREADY_EXISTS) {
    CloseHandle(mutex);
    return moui_win_single_forward(class_name, initial_payload)
               ? MOUI_WINDOWS_SINGLE_SECONDARY_FORWARDED
               : MOUI_WINDOWS_SINGLE_SECONDARY_FORWARD_FAILED;
  }
  if (trampoline == NULL || closure == NULL ||
      !moui_win_single_install_primary(class_name)) {
    CloseHandle(mutex);
    return MOUI_WINDOWS_SINGLE_UNAVAILABLE;
  }
  g_moui_win_single.mutex = mutex;
  g_moui_win_single.trampoline = trampoline;
  g_moui_win_single.closure = closure;
  moonbit_incref(closure);
  g_moui_win_single.active = true;
  return MOUI_WINDOWS_SINGLE_PRIMARY;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_single_instance_stop(void) {
  if (!g_moui_win_single.active) {
    return;
  }
  g_moui_win_single.active = false;
  g_moui_win_single.trampoline = NULL;
  if (g_moui_win_single.window != NULL) {
    DestroyWindow(g_moui_win_single.window);
    g_moui_win_single.window = NULL;
  }
  if (g_moui_win_single.window_class != 0) {
    UnregisterClassW(g_moui_win_single.class_name.c_str(),
                     g_moui_win_single.instance);
    g_moui_win_single.window_class = 0;
  }
  g_moui_win_single.class_name.clear();
  if (g_moui_win_single.closure != NULL) {
    moonbit_decref(g_moui_win_single.closure);
    g_moui_win_single.closure = NULL;
  }
  if (g_moui_win_single.mutex != NULL) {
    CloseHandle(g_moui_win_single.mutex);
    g_moui_win_single.mutex = NULL;
  }
}

#else

#include <moonbit.h>
#include <stdint.h>

typedef void (*moui_windows_single_trampoline_t)(
    void *closure, int32_t kind, moonbit_bytes_t payload);

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_single_instance_start(
    moonbit_bytes_t key_bytes, moonbit_bytes_t initial_payload,
    moui_windows_single_trampoline_t trampoline, void *closure) {
  (void)key_bytes;
  (void)initial_payload;
  (void)trampoline;
  (void)closure;
  return 0;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_single_instance_stop(void) {}

#endif
