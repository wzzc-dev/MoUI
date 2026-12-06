#include <moonbit.h>

#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

#pragma comment(lib, "advapi32.lib")

// Native result codes shared with `dispatch_windows_platform_channel`.
enum {
  MOUI_WINDOWS_AUTOSTART_ENABLED = 1,
  MOUI_WINDOWS_AUTOSTART_DISABLED = 0,
  MOUI_WINDOWS_AUTOSTART_UNAVAILABLE = -1,
  MOUI_WINDOWS_AUTOSTART_REJECTED = -2,
};

static const wchar_t *kMouiAutostartRunKey =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";

static std::wstring moui_autostart_wide_from_bytes(moonbit_bytes_t bytes) {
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

static int32_t moui_windows_autostart_status_wide(
    const std::wstring &value_name) {
  if (value_name.empty()) {
    return MOUI_WINDOWS_AUTOSTART_REJECTED;
  }
  DWORD size = 0;
  LONG result = RegGetValueW(HKEY_CURRENT_USER, kMouiAutostartRunKey,
                             value_name.c_str(), RRF_RT_REG_SZ, NULL, NULL,
                             &size);
  if (result == ERROR_FILE_NOT_FOUND || result == ERROR_PATH_NOT_FOUND) {
    return MOUI_WINDOWS_AUTOSTART_DISABLED;
  }
  if (result != ERROR_SUCCESS) {
    return MOUI_WINDOWS_AUTOSTART_REJECTED;
  }
  return MOUI_WINDOWS_AUTOSTART_ENABLED;
}

static std::wstring moui_windows_autostart_executable_path(void) {
  std::vector<wchar_t> buffer(32768);
  DWORD length =
      GetModuleFileNameW(NULL, buffer.data(), (DWORD)buffer.size());
  if (length == 0 || length >= buffer.size()) {
    return std::wstring();
  }
  std::wstring path(buffer.data(), length);
  if (path.compare(0, 8, L"\\\\?\\UNC\\") == 0) {
    path = L"\\\\" + path.substr(8);
  } else if (path.compare(0, 4, L"\\\\?\\") == 0) {
    path = path.substr(4);
  }
  return path;
}

static int32_t moui_windows_autostart_set_wide(
    const std::wstring &value_name, int32_t enabled) {
  if (value_name.empty() || (enabled != 0 && enabled != 1)) {
    return MOUI_WINDOWS_AUTOSTART_REJECTED;
  }
  if (enabled == 0) {
    LONG result =
        RegDeleteKeyValueW(HKEY_CURRENT_USER, kMouiAutostartRunKey,
                           value_name.c_str());
    if (result == ERROR_FILE_NOT_FOUND || result == ERROR_PATH_NOT_FOUND) {
      return MOUI_WINDOWS_AUTOSTART_DISABLED;
    }
    if (result != ERROR_SUCCESS) {
      return MOUI_WINDOWS_AUTOSTART_REJECTED;
    }
    return MOUI_WINDOWS_AUTOSTART_DISABLED;
  }

  std::wstring executable = moui_windows_autostart_executable_path();
  if (executable.empty() || executable.find(L'"') != std::wstring::npos) {
    return MOUI_WINDOWS_AUTOSTART_REJECTED;
  }
  std::wstring command = L"\"" + executable + L"\"";
  HKEY key = NULL;
  LONG result = RegCreateKeyExW(HKEY_CURRENT_USER, kMouiAutostartRunKey, 0, NULL,
                                0, KEY_SET_VALUE, NULL, &key, NULL);
  if (result != ERROR_SUCCESS) {
    return result == ERROR_ACCESS_DENIED ? MOUI_WINDOWS_AUTOSTART_UNAVAILABLE
                                         : MOUI_WINDOWS_AUTOSTART_REJECTED;
  }
  result = RegSetValueExW(
      key, value_name.c_str(), 0, REG_SZ, (const BYTE *)command.c_str(),
      (DWORD)((command.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(key);
  if (result != ERROR_SUCCESS) {
    return result == ERROR_ACCESS_DENIED ? MOUI_WINDOWS_AUTOSTART_UNAVAILABLE
                                         : MOUI_WINDOWS_AUTOSTART_REJECTED;
  }
  return moui_windows_autostart_status_wide(value_name) ==
                 MOUI_WINDOWS_AUTOSTART_ENABLED
             ? MOUI_WINDOWS_AUTOSTART_ENABLED
             : MOUI_WINDOWS_AUTOSTART_REJECTED;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_autostart_status(moonbit_bytes_t value_name) {
  return moui_windows_autostart_status_wide(
      moui_autostart_wide_from_bytes(value_name));
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_autostart_set(moonbit_bytes_t value_name,
                                   int32_t enabled) {
  return moui_windows_autostart_set_wide(
      moui_autostart_wide_from_bytes(value_name), enabled);
}

#else

// Non-Windows builds keep the native symbols available for package-level
// contract tests. They never fabricate a current-user Run entry.
extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_autostart_status(moonbit_bytes_t value_name) {
  (void)value_name;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_autostart_set(moonbit_bytes_t value_name,
                                   int32_t enabled) {
  (void)value_name;
  (void)enabled;
  return -1;
}

#endif
