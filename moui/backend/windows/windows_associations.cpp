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
  MOUI_WINDOWS_ASSOCIATION_OK = 1,
  MOUI_WINDOWS_ASSOCIATION_UNAVAILABLE = -1,
  MOUI_WINDOWS_ASSOCIATION_REJECTED = -2,
};

static std::wstring moui_windows_association_wide_from_bytes(
    moonbit_bytes_t bytes) {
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

static bool moui_windows_association_stable_id_valid(
    const std::wstring &value) {
  if (value.empty() || value[0] == L'.' ||
      value.find(L"..") != std::wstring::npos) {
    return false;
  }
  for (wchar_t ch : value) {
    if (!((ch >= L'A' && ch <= L'Z') || (ch >= L'a' && ch <= L'z') ||
          (ch >= L'0' && ch <= L'9') || ch == L'.' || ch == L'_' ||
          ch == L'-' || ch == L'!')) {
      return false;
    }
  }
  return true;
}

static bool moui_windows_association_extension_valid(
    const std::wstring &value) {
  if (value.empty() || value.size() > 32 || value[0] == L'.') {
    return false;
  }
  for (wchar_t ch : value) {
    if (!((ch >= L'A' && ch <= L'Z') || (ch >= L'a' && ch <= L'z') ||
          (ch >= L'0' && ch <= L'9') || ch == L'_' || ch == L'+' ||
          ch == L'-')) {
      return false;
    }
  }
  return true;
}

static bool moui_windows_association_scheme_valid(
    const std::wstring &value) {
  if (value.empty() || value.size() > 64 ||
      !(value[0] >= L'a' && value[0] <= L'z')) {
    return false;
  }
  for (wchar_t ch : value) {
    if (!((ch >= L'a' && ch <= L'z') || (ch >= L'0' && ch <= L'9') ||
          ch == L'+' || ch == L'-' || ch == L'.')) {
      return false;
    }
  }
  return true;
}

static std::wstring moui_windows_association_executable_path() {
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
  if (path.find(L'"') != std::wstring::npos) {
    return std::wstring();
  }
  return path;
}

static std::wstring moui_windows_association_command() {
  std::wstring executable = moui_windows_association_executable_path();
  if (executable.empty()) {
    return std::wstring();
  }
  return L"\"" + executable + L"\" \"%1\"";
}

static std::wstring moui_windows_association_classes_path(
    const std::wstring &suffix) {
  return L"Software\\Classes\\" + suffix;
}

static int32_t moui_windows_association_map_registry_error(LONG result) {
  if (result == ERROR_ACCESS_DENIED || result == ERROR_NOT_ALL_ASSIGNED) {
    return MOUI_WINDOWS_ASSOCIATION_UNAVAILABLE;
  }
  return MOUI_WINDOWS_ASSOCIATION_REJECTED;
}

static int32_t moui_windows_association_write_string(
    const std::wstring &subkey, const wchar_t *value_name,
    const std::wstring &value) {
  HKEY key = NULL;
  LONG result = RegCreateKeyExW(HKEY_CURRENT_USER, subkey.c_str(), 0, NULL, 0,
                                KEY_SET_VALUE, NULL, &key, NULL);
  if (result != ERROR_SUCCESS) {
    return moui_windows_association_map_registry_error(result);
  }
  result = RegSetValueExW(
      key, value_name, 0, REG_SZ, (const BYTE *)value.c_str(),
      (DWORD)((value.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(key);
  if (result != ERROR_SUCCESS) {
    return moui_windows_association_map_registry_error(result);
  }
  return MOUI_WINDOWS_ASSOCIATION_OK;
}

static bool moui_windows_association_read_string(
    const std::wstring &subkey, const wchar_t *value_name,
    std::wstring *out) {
  std::vector<wchar_t> buffer(4096);
  DWORD size = (DWORD)(buffer.size() * sizeof(wchar_t));
  LONG result = RegGetValueW(HKEY_CURRENT_USER, subkey.c_str(), value_name,
                             RRF_RT_REG_SZ, NULL, buffer.data(), &size);
  if (result != ERROR_SUCCESS) {
    return false;
  }
  if (size < sizeof(wchar_t)) {
    out->clear();
    return true;
  }
  *out = std::wstring(buffer.data(), size / sizeof(wchar_t) - 1);
  return true;
}

static LONG moui_windows_association_delete_key(const std::wstring &subkey) {
  LONG result = RegDeleteTreeW(HKEY_CURRENT_USER, subkey.c_str());
  if (result != ERROR_SUCCESS && result != ERROR_FILE_NOT_FOUND &&
      result != ERROR_PATH_NOT_FOUND) {
    return result;
  }
  result = RegDeleteKeyW(HKEY_CURRENT_USER, subkey.c_str());
  if (result == ERROR_FILE_NOT_FOUND || result == ERROR_PATH_NOT_FOUND) {
    return ERROR_SUCCESS;
  }
  return result;
}

static int32_t moui_windows_association_register_file_wide(
    const std::wstring &stable_id, const std::wstring &extension) {
  if (!moui_windows_association_stable_id_valid(stable_id) ||
      !moui_windows_association_extension_valid(extension)) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  std::wstring command = moui_windows_association_command();
  if (command.empty()) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  std::wstring prog_id = stable_id + L"." + extension;
  std::wstring prog_key = moui_windows_association_classes_path(prog_id);
  std::wstring command_key = prog_key + L"\\shell\\open\\command";
  std::wstring extension_key =
      moui_windows_association_classes_path(L"." + extension);

  std::wstring previous;
  if (moui_windows_association_read_string(extension_key, NULL, &previous) &&
      previous != prog_id) {
    OutputDebugStringW(
        (L"MoUI file association: replacing existing ProgID " + previous +
         L" with " + prog_id + L"\n")
            .c_str());
  }

  int32_t result =
      moui_windows_association_write_string(prog_key, NULL, prog_id);
  if (result != MOUI_WINDOWS_ASSOCIATION_OK) {
    return result;
  }
  result =
      moui_windows_association_write_string(command_key, NULL, command);
  if (result != MOUI_WINDOWS_ASSOCIATION_OK) {
    return result;
  }
  result =
      moui_windows_association_write_string(extension_key, NULL, prog_id);
  if (result != MOUI_WINDOWS_ASSOCIATION_OK) {
    return result;
  }

  std::wstring observed_prog;
  std::wstring observed_command;
  if (!moui_windows_association_read_string(extension_key, NULL,
                                            &observed_prog) ||
      observed_prog != prog_id ||
      !moui_windows_association_read_string(command_key, NULL,
                                            &observed_command) ||
      observed_command != command) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  return MOUI_WINDOWS_ASSOCIATION_OK;
}

static int32_t moui_windows_association_register_protocol_wide(
    const std::wstring &stable_id, const std::wstring &scheme) {
  if (!moui_windows_association_stable_id_valid(stable_id) ||
      !moui_windows_association_scheme_valid(scheme)) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  std::wstring command = moui_windows_association_command();
  if (command.empty()) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  std::wstring scheme_key = moui_windows_association_classes_path(scheme);
  std::wstring command_key = scheme_key + L"\\shell\\open\\command";
  int32_t result =
      moui_windows_association_write_string(scheme_key, NULL, stable_id);
  if (result != MOUI_WINDOWS_ASSOCIATION_OK) {
    return result;
  }
  result = moui_windows_association_write_string(scheme_key, L"URL Protocol",
                                                 L"");
  if (result != MOUI_WINDOWS_ASSOCIATION_OK) {
    return result;
  }
  result =
      moui_windows_association_write_string(command_key, NULL, command);
  if (result != MOUI_WINDOWS_ASSOCIATION_OK) {
    return result;
  }
  std::wstring observed_protocol;
  std::wstring observed_command;
  if (!moui_windows_association_read_string(scheme_key, L"URL Protocol",
                                            &observed_protocol) ||
      !observed_protocol.empty() ||
      !moui_windows_association_read_string(command_key, NULL,
                                            &observed_command) ||
      observed_command != command) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  return MOUI_WINDOWS_ASSOCIATION_OK;
}

static int32_t moui_windows_association_unregister_file_wide(
    const std::wstring &stable_id, const std::wstring &extension) {
  if (!moui_windows_association_stable_id_valid(stable_id) ||
      !moui_windows_association_extension_valid(extension)) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  std::wstring prog_id = stable_id + L"." + extension;
  std::wstring extension_key =
      moui_windows_association_classes_path(L"." + extension);
  std::wstring observed;
  if (!moui_windows_association_read_string(extension_key, NULL, &observed)) {
    std::wstring missing_path = moui_windows_association_classes_path(prog_id);
    LONG deleted = moui_windows_association_delete_key(missing_path);
    return deleted == ERROR_SUCCESS ? MOUI_WINDOWS_ASSOCIATION_OK
                                    : moui_windows_association_map_registry_error(
                                          deleted);
  }
  if (observed == prog_id) {
    LONG deleted = moui_windows_association_delete_key(extension_key);
    if (deleted != ERROR_SUCCESS) {
      return moui_windows_association_map_registry_error(deleted);
    }
  }
  std::wstring prog_key = moui_windows_association_classes_path(prog_id);
  LONG deleted = moui_windows_association_delete_key(prog_key);
  if (deleted != ERROR_SUCCESS) {
    return moui_windows_association_map_registry_error(deleted);
  }
  return MOUI_WINDOWS_ASSOCIATION_OK;
}

static int32_t moui_windows_association_unregister_protocol_wide(
    const std::wstring &scheme) {
  if (!moui_windows_association_scheme_valid(scheme)) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  std::wstring scheme_key = moui_windows_association_classes_path(scheme);
  std::wstring command_key = scheme_key + L"\\shell\\open\\command";
  std::wstring observed;
  if (!moui_windows_association_read_string(command_key, NULL, &observed)) {
    std::wstring missing_scheme = scheme_key;
    LONG deleted = moui_windows_association_delete_key(missing_scheme);
    return deleted == ERROR_SUCCESS ? MOUI_WINDOWS_ASSOCIATION_OK
                                    : moui_windows_association_map_registry_error(
                                          deleted);
  }
  std::wstring expected = moui_windows_association_command();
  if (!expected.empty() && observed != expected) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  LONG deleted = moui_windows_association_delete_key(scheme_key);
  if (deleted != ERROR_SUCCESS) {
    return moui_windows_association_map_registry_error(deleted);
  }
  std::wstring absent;
  if (moui_windows_association_read_string(scheme_key, NULL, &absent)) {
    return MOUI_WINDOWS_ASSOCIATION_REJECTED;
  }
  return MOUI_WINDOWS_ASSOCIATION_OK;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_register_file(moonbit_bytes_t stable_id_bytes,
                                               moonbit_bytes_t extension_bytes,
                                               moonbit_bytes_t mime_type_bytes) {
  (void)mime_type_bytes;
  return moui_windows_association_register_file_wide(
      moui_windows_association_wide_from_bytes(stable_id_bytes),
      moui_windows_association_wide_from_bytes(extension_bytes));
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_register_protocol(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t scheme_bytes) {
  return moui_windows_association_register_protocol_wide(
      moui_windows_association_wide_from_bytes(stable_id_bytes),
      moui_windows_association_wide_from_bytes(scheme_bytes));
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_unregister_file(
    moonbit_bytes_t extension_bytes, moonbit_bytes_t stable_id_bytes) {
  return moui_windows_association_unregister_file_wide(
      moui_windows_association_wide_from_bytes(stable_id_bytes),
      moui_windows_association_wide_from_bytes(extension_bytes));
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_unregister_protocol(
    moonbit_bytes_t scheme_bytes) {
  return moui_windows_association_unregister_protocol_wide(
      moui_windows_association_wide_from_bytes(scheme_bytes));
}

#else

// Non-Windows builds keep the native symbols available for package-level
// contract tests. They never fabricate current-user registry entries.
extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_register_file(moonbit_bytes_t stable_id_bytes,
                                               moonbit_bytes_t extension_bytes,
                                               moonbit_bytes_t mime_type_bytes) {
  (void)stable_id_bytes;
  (void)extension_bytes;
  (void)mime_type_bytes;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_register_protocol(
    moonbit_bytes_t stable_id_bytes, moonbit_bytes_t scheme_bytes) {
  (void)stable_id_bytes;
  (void)scheme_bytes;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_unregister_file(
    moonbit_bytes_t extension_bytes, moonbit_bytes_t stable_id_bytes) {
  (void)extension_bytes;
  (void)stable_id_bytes;
  return -1;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_windows_association_unregister_protocol(
    moonbit_bytes_t scheme_bytes) {
  (void)scheme_bytes;
  return -1;
}

#endif
