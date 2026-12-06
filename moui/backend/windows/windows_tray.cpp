#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <moonbit.h>

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <map>
#include <string>
#include <vector>

// Native result codes shared with `dispatch_windows_platform_channel`.
enum {
  MOUI_WINDOWS_TRAY_OK = 1,
  MOUI_WINDOWS_TRAY_FAILED = 0,
  MOUI_WINDOWS_TRAY_UNAVAILABLE = -1,
  MOUI_WINDOWS_TRAY_UNSUPPORTED = -2,
};

static const UINT kMouiTrayCallback = WM_APP + 0x51;
static const wchar_t *kMouiTrayWindowClass = L"MoUI.TrayMessageWindow";

typedef void (*moui_windows_tray_event_trampoline_t)(
    void *closure, moonbit_bytes_t tray_id, int32_t kind,
    moonbit_bytes_t action_id);

struct MouiWindowsTrayAction {
  std::wstring id;
  std::wstring label;
};

struct MouiWindowsTrayEntry {
  UINT uid = 0;
  HICON icon = NULL;
  bool owns_icon = false;
  bool added = false;
  std::wstring id;
  std::wstring label;
  std::wstring tooltip;
  std::vector<MouiWindowsTrayAction> actions;
};

static std::map<std::wstring, MouiWindowsTrayEntry *> g_moui_trays;
static std::map<UINT, std::wstring> g_moui_tray_uids;
static UINT g_moui_next_uid = 1;
static HWND g_moui_tray_window = NULL;
static DWORD g_moui_tray_thread = 0;
static bool g_moui_tray_atexit_installed = false;
static moui_windows_tray_event_trampoline_t g_moui_tray_event_trampoline = NULL;
static void *g_moui_tray_event_closure = NULL;

static std::wstring moui_tray_wide_from_bytes(moonbit_bytes_t bytes) {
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

static moonbit_bytes_t moui_tray_bytes_from_wide(const std::wstring &value) {
  if (value.empty()) {
    return moonbit_make_bytes(0, 0);
  }
  int len = WideCharToMultiByte(CP_UTF8, 0, value.data(),
                                (int)value.size(), NULL, 0, NULL, NULL);
  if (len <= 0) {
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)len, 0);
  WideCharToMultiByte(CP_UTF8, 0, value.data(), (int)value.size(),
                      (char *)bytes, len, NULL, NULL);
  return bytes;
}

static void moui_tray_emit(MouiWindowsTrayEntry *entry, int32_t kind,
                           const std::wstring *action_id) {
  if (g_moui_tray_event_trampoline == NULL ||
      g_moui_tray_event_closure == NULL || entry == NULL) {
    return;
  }
  moonbit_bytes_t id_bytes = moui_tray_bytes_from_wide(entry->id);
  moonbit_bytes_t action_bytes =
      action_id == NULL ? moonbit_make_bytes(0, 0)
                        : moui_tray_bytes_from_wide(*action_id);
  g_moui_tray_event_trampoline(g_moui_tray_event_closure, id_bytes, kind,
                               action_bytes);
  moonbit_decref(id_bytes);
  moonbit_decref(action_bytes);
}

static MouiWindowsTrayEntry *moui_tray_entry_for_uid(UINT uid) {
  std::map<UINT, std::wstring>::iterator found = g_moui_tray_uids.find(uid);
  if (found == g_moui_tray_uids.end()) {
    return NULL;
  }
  std::map<std::wstring, MouiWindowsTrayEntry *>::iterator entry =
      g_moui_trays.find(found->second);
  return entry == g_moui_trays.end() ? NULL : entry->second;
}

static void moui_tray_destroy_entry_icon(MouiWindowsTrayEntry *entry) {
  if (entry != NULL && entry->owns_icon && entry->icon != NULL) {
    DestroyIcon(entry->icon);
  }
  if (entry != NULL) {
    entry->icon = NULL;
    entry->owns_icon = false;
  }
}

static void moui_tray_teardown_all(void) {
  for (std::map<std::wstring, MouiWindowsTrayEntry *>::iterator it =
           g_moui_trays.begin();
       it != g_moui_trays.end(); ++it) {
    MouiWindowsTrayEntry *entry = it->second;
    if (entry == NULL) {
      continue;
    }
    if (entry->added && entry->uid != 0) {
      NOTIFYICONDATAW data = {};
      data.cbSize = sizeof(data);
      data.hWnd = g_moui_tray_window;
      data.uID = entry->uid;
      Shell_NotifyIconW(NIM_DELETE, &data);
    }
    moui_tray_destroy_entry_icon(entry);
    delete entry;
  }
  g_moui_trays.clear();
  g_moui_tray_uids.clear();
  if (g_moui_tray_window != NULL) {
    DestroyWindow(g_moui_tray_window);
    g_moui_tray_window = NULL;
  }
}

static void moui_tray_show_action_menu(MouiWindowsTrayEntry *entry) {
  if (entry == NULL || entry->actions.empty()) {
    return;
  }
  HMENU menu = CreatePopupMenu();
  if (menu == NULL) {
    return;
  }
  for (size_t index = 0; index < entry->actions.size(); index++) {
    AppendMenuW(menu, MF_STRING, (UINT)(index + 1),
                entry->actions[index].label.c_str());
  }
  POINT point = {0, 0};
  GetCursorPos(&point);
  SetForegroundWindow(g_moui_tray_window);
  UINT command = TrackPopupMenuEx(menu,
                                  TPM_RETURNCMD | TPM_NONOTIFY | TPM_LEFTALIGN |
                                      TPM_TOPALIGN,
                                  point.x, point.y, g_moui_tray_window, NULL);
  if (command > 0 && command <= entry->actions.size()) {
    moui_tray_emit(entry, 3, &entry->actions[command - 1].id);
  }
  DestroyMenu(menu);
  PostMessageW(g_moui_tray_window, WM_NULL, 0, 0);
}

static LRESULT CALLBACK moui_tray_window_proc(HWND window, UINT message,
                                              WPARAM wparam, LPARAM lparam) {
  if (message == kMouiTrayCallback) {
    MouiWindowsTrayEntry *entry = moui_tray_entry_for_uid((UINT)wparam);
    if (entry != NULL) {
      switch ((UINT)lparam) {
      case WM_LBUTTONUP:
      case WM_LBUTTONDBLCLK:
        moui_tray_emit(entry, 0, NULL);
        break;
      case WM_MBUTTONUP:
        moui_tray_emit(entry, 1, NULL);
        break;
      case WM_RBUTTONUP:
      case WM_CONTEXTMENU:
        moui_tray_emit(entry, 2, NULL);
        moui_tray_show_action_menu(entry);
        break;
      default:
        break;
      }
    }
    return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

static bool moui_tray_ensure_window(void) {
  if (g_moui_tray_window != NULL) {
    return true;
  }
  WNDCLASSEXW window_class = {};
  window_class.cbSize = sizeof(window_class);
  window_class.lpfnWndProc = moui_tray_window_proc;
  window_class.hInstance = GetModuleHandleW(NULL);
  window_class.lpszClassName = kMouiTrayWindowClass;
  if (RegisterClassExW(&window_class) == 0 &&
      GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    return false;
  }
  g_moui_tray_window =
      CreateWindowExW(WS_EX_TOOLWINDOW, kMouiTrayWindowClass, L"", WS_POPUP,
                      0, 0, 0, 0, NULL, NULL, window_class.hInstance, NULL);
  return g_moui_tray_window != NULL;
}

static bool moui_tray_read_i32(const uint8_t **cursor, const uint8_t *end,
                               int32_t *value) {
  if ((size_t)(end - *cursor) < sizeof(int32_t)) {
    return false;
  }
  memcpy(value, *cursor, sizeof(int32_t));
  *cursor += sizeof(int32_t);
  return true;
}

static bool moui_tray_read_wide(const uint8_t **cursor, const uint8_t *end,
                                std::wstring *value) {
  int32_t length = 0;
  if (!moui_tray_read_i32(cursor, end, &length) || length < 0 ||
      (size_t)(end - *cursor) < (size_t)length) {
    return false;
  }
  if (length == 0) {
    value->clear();
    return true;
  }
  int wide_len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                     (const char *)*cursor, length, NULL, 0);
  if (wide_len <= 0) {
    return false;
  }
  value->resize((size_t)wide_len);
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)*cursor,
                      length, &(*value)[0], wide_len);
  *cursor += length;
  return true;
}

static bool moui_tray_decode_actions(moonbit_bytes_t actions_blob,
                                     std::vector<MouiWindowsTrayAction> *out) {
  out->clear();
  const uint8_t *cursor = (const uint8_t *)actions_blob;
  const uint8_t *end = cursor + (int32_t)Moonbit_array_length(actions_blob);
  while (cursor < end) {
    MouiWindowsTrayAction action;
    if (!moui_tray_read_wide(&cursor, end, &action.id) ||
        !moui_tray_read_wide(&cursor, end, &action.label)) {
      return false;
    }
    if (action.id.empty() || action.label.empty()) {
      return false;
    }
    out->push_back(action);
  }
  return true;
}

static HICON moui_tray_load_icon(const std::wstring &path, bool *owned) {
  *owned = false;
  if (!path.empty()) {
    HICON icon = (HICON)LoadImageW(NULL, path.c_str(), IMAGE_ICON, 0, 0,
                                    LR_LOADFROMFILE | LR_DEFAULTSIZE);
    if (icon != NULL) {
      *owned = true;
      return icon;
    }
  }
  return LoadIconW(NULL, MAKEINTRESOURCEW(32512));
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_tray_set(moonbit_bytes_t tray_id,
                              moonbit_bytes_t label,
                              moonbit_bytes_t tooltip,
                              moonbit_bytes_t actions_blob,
                              moonbit_bytes_t icon_path) {
  if (g_moui_tray_thread != 0 &&
      GetCurrentThreadId() != g_moui_tray_thread) {
    return MOUI_WINDOWS_TRAY_UNAVAILABLE;
  }
  std::wstring id = moui_tray_wide_from_bytes(tray_id);
  std::wstring title = moui_tray_wide_from_bytes(label);
  if (id.empty() || title.empty()) {
    return MOUI_WINDOWS_TRAY_FAILED;
  }
  std::wstring tip = moui_tray_wide_from_bytes(tooltip);
  std::wstring path = moui_tray_wide_from_bytes(icon_path);
  std::vector<MouiWindowsTrayAction> actions;
  if (!moui_tray_decode_actions(actions_blob, &actions)) {
    return MOUI_WINDOWS_TRAY_FAILED;
  }
  if (!moui_tray_ensure_window()) {
    return MOUI_WINDOWS_TRAY_UNAVAILABLE;
  }
  if (!g_moui_tray_atexit_installed) {
    atexit(moui_tray_teardown_all);
    g_moui_tray_atexit_installed = true;
  }
  MouiWindowsTrayEntry *entry = NULL;
  std::map<std::wstring, MouiWindowsTrayEntry *>::iterator found =
      g_moui_trays.find(id);
  if (found == g_moui_trays.end()) {
    entry = new MouiWindowsTrayEntry();
    entry->uid = g_moui_next_uid++;
    entry->id = id;
    g_moui_trays[id] = entry;
    g_moui_tray_uids[entry->uid] = id;
  } else {
    entry = found->second;
  }
  entry->label = title;
  entry->tooltip = tip;
  entry->actions = actions;
  bool owned = false;
  HICON icon = moui_tray_load_icon(path, &owned);
  if (icon == NULL) {
    return MOUI_WINDOWS_TRAY_FAILED;
  }
  moui_tray_destroy_entry_icon(entry);
  entry->icon = icon;
  entry->owns_icon = owned;

  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = g_moui_tray_window;
  data.uID = entry->uid;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kMouiTrayCallback;
  data.hIcon = entry->icon;
  std::wstring display_tip = entry->tooltip.empty() ? entry->label : entry->tooltip;
  const size_t tip_capacity = sizeof(data.szTip) / sizeof(data.szTip[0]);
  const size_t tip_length =
      display_tip.size() < tip_capacity ? display_tip.size() : tip_capacity - 1;
  if (tip_length > 0) {
    wmemcpy(data.szTip, display_tip.data(), tip_length);
  }
  data.szTip[tip_length] = L'\0';
  BOOL changed = Shell_NotifyIconW(entry->added ? NIM_MODIFY : NIM_ADD, &data);
  if (!changed) {
    return MOUI_WINDOWS_TRAY_FAILED;
  }
  entry->added = true;
  return MOUI_WINDOWS_TRAY_OK;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_tray_remove(moonbit_bytes_t tray_id) {
  if (g_moui_tray_thread != 0 &&
      GetCurrentThreadId() != g_moui_tray_thread) {
    return MOUI_WINDOWS_TRAY_UNAVAILABLE;
  }
  std::wstring id = moui_tray_wide_from_bytes(tray_id);
  if (id.empty()) {
    return MOUI_WINDOWS_TRAY_FAILED;
  }
  std::map<std::wstring, MouiWindowsTrayEntry *>::iterator found =
      g_moui_trays.find(id);
  if (found == g_moui_trays.end()) {
    return MOUI_WINDOWS_TRAY_OK;
  }
  MouiWindowsTrayEntry *entry = found->second;
  if (entry != NULL && entry->added) {
    NOTIFYICONDATAW data = {};
    data.cbSize = sizeof(data);
    data.hWnd = g_moui_tray_window;
    data.uID = entry->uid;
    Shell_NotifyIconW(NIM_DELETE, &data);
  }
  if (entry != NULL) {
    moui_tray_destroy_entry_icon(entry);
    g_moui_tray_uids.erase(entry->uid);
    delete entry;
  }
  g_moui_trays.erase(found);
  return MOUI_WINDOWS_TRAY_OK;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_tray_events_install(
    moui_windows_tray_event_trampoline_t trampoline, void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return MOUI_WINDOWS_TRAY_UNAVAILABLE;
  }
  if (g_moui_tray_event_closure != NULL) {
    moonbit_decref(g_moui_tray_event_closure);
  }
  g_moui_tray_event_trampoline = trampoline;
  g_moui_tray_event_closure = closure;
  g_moui_tray_thread = GetCurrentThreadId();
  moonbit_incref(closure);
  return MOUI_WINDOWS_TRAY_OK;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_tray_teardown(void) { moui_tray_teardown_all(); }

#else

#include <stdint.h>
#include <moonbit.h>

typedef void (*moui_windows_tray_event_trampoline_t)(
    void *closure, moonbit_bytes_t tray_id, int32_t kind,
    moonbit_bytes_t action_id);

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_tray_set(moonbit_bytes_t tray_id,
                              moonbit_bytes_t label,
                              moonbit_bytes_t tooltip,
                              moonbit_bytes_t actions_blob,
                              moonbit_bytes_t icon_path) {
  (void)tray_id;
  (void)label;
  (void)tooltip;
  (void)actions_blob;
  (void)icon_path;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_tray_remove(moonbit_bytes_t tray_id) {
  (void)tray_id;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_tray_events_install(
    moui_windows_tray_event_trampoline_t trampoline, void *closure) {
  (void)trampoline;
  (void)closure;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
void moui_windows_tray_teardown(void) {}

#endif
