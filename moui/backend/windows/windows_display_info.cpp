#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <moonbit.h>

#include <cstdio>
#include <cstring>
#include <set>
#include <string>

namespace {

typedef HRESULT(WINAPI *MouiGetDpiForMonitor)(
    HMONITOR monitor, int dpi_type, UINT *dpi_x, UINT *dpi_y);

static const int kMonitorDpiTypeEffective = 0;

static std::string utf8_from_wide(const wchar_t *wide) {
  if (wide == nullptr || wide[0] == L'\0') return std::string();
  int length = WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr,
                                   nullptr);
  if (length <= 1) return std::string();
  std::string value;
  value.resize(static_cast<size_t>(length - 1));
  WideCharToMultiByte(CP_UTF8, 0, wide, -1, &value[0], length, nullptr,
                      nullptr);
  return value;
}

static std::string json_escape(const std::string &value) {
  static const char hex[] = "0123456789abcdef";
  std::string escaped;
  escaped.reserve(value.size());
  for (unsigned char c : value) {
    if (c == '"' || c == '\\') {
      escaped.push_back('\\');
      escaped.push_back(static_cast<char>(c));
    } else if (c < 0x20) {
      escaped += "\\u00";
      escaped.push_back(hex[c >> 4]);
      escaped.push_back(hex[c & 0x0f]);
    } else {
      escaped.push_back(static_cast<char>(c));
    }
  }
  return escaped;
}

static MouiGetDpiForMonitor get_dpi_for_monitor() {
  static MouiGetDpiForMonitor function = nullptr;
  static bool attempted = false;
  if (!attempted) {
    attempted = true;
    HMODULE shcore = LoadLibraryW(L"shcore.dll");
    if (shcore != nullptr) {
      function = reinterpret_cast<MouiGetDpiForMonitor>(
          GetProcAddress(shcore, "GetDpiForMonitor"));
    }
  }
  return function;
}

static int32_t scale_percent(HMONITOR monitor) {
  MouiGetDpiForMonitor get_dpi = get_dpi_for_monitor();
  UINT dpi_x = 96;
  UINT dpi_y = 96;
  if (get_dpi != nullptr &&
      FAILED(get_dpi(monitor, kMonitorDpiTypeEffective, &dpi_x, &dpi_y))) {
    dpi_x = 96;
  }
  if (dpi_x == 0) dpi_x = 96;
  long percent = (static_cast<long>(dpi_x) * 100L + 48L) / 96L;
  if (percent < 1) percent = 1;
  return static_cast<int32_t>(percent);
}

struct DisplayEnumeration {
  std::string json;
  std::set<std::string> ids;
  int count = 0;
  bool failed = false;
};

static BOOL CALLBACK enumerate_display(HMONITOR monitor, HDC, LPRECT,
                                        LPARAM context_pointer) {
  DisplayEnumeration *context =
      reinterpret_cast<DisplayEnumeration *>(context_pointer);
  MONITORINFOEXW info;
  std::memset(&info, 0, sizeof(info));
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) {
    context->failed = true;
    return FALSE;
  }

  std::string id = utf8_from_wide(info.szDevice);
  if (id.empty() || context->ids.find(id) != context->ids.end()) {
    context->failed = true;
    return FALSE;
  }
  context->ids.insert(id);

  std::string name = id;
  DISPLAY_DEVICEW device;
  std::memset(&device, 0, sizeof(device));
  device.cb = sizeof(device);
  if (EnumDisplayDevicesW(info.szDevice, 0, &device, 0)) {
    std::string friendly = utf8_from_wide(device.DeviceString);
    if (!friendly.empty()) name = friendly;
  }

  DEVMODEW mode;
  std::memset(&mode, 0, sizeof(mode));
  mode.dmSize = sizeof(mode);
  bool has_mode = EnumDisplaySettingsW(info.szDevice, ENUM_CURRENT_SETTINGS,
                                       &mode) != FALSE;
  int64_t width = has_mode ? static_cast<int64_t>(mode.dmPelsWidth)
                           : static_cast<int64_t>(info.rcMonitor.right -
                                                   info.rcMonitor.left);
  int64_t height = has_mode ? static_cast<int64_t>(mode.dmPelsHeight)
                            : static_cast<int64_t>(info.rcMonitor.bottom -
                                                    info.rcMonitor.top);
  int64_t refresh_millihz =
      has_mode && mode.dmDisplayFrequency > 0
          ? static_cast<int64_t>(mode.dmDisplayFrequency) * 1000LL
          : 0LL;
  int64_t work_width = static_cast<int64_t>(info.rcWork.right - info.rcWork.left);
  int64_t work_height = static_cast<int64_t>(info.rcWork.bottom - info.rcWork.top);
  if (width <= 0 || height <= 0 || refresh_millihz <= 0 || work_width <= 0 ||
      work_height <= 0) {
    context->failed = true;
    return FALSE;
  }

  char numbers[384];
  int written = std::snprintf(
      numbers, sizeof(numbers),
      "{\"id\":\"%s\",\"name\":\"%s\",\"is_primary\":%s,"
      "\"width\":%lld,\"height\":%lld,\"scale_percent\":%d,"
      "\"refresh_millihz\":%lld,"
      "\"work_area\":{\"x\":%ld,\"y\":%ld,\"width\":%lld,\"height\":%lld}}",
      json_escape(id).c_str(), json_escape(name).c_str(),
      (info.dwFlags & MONITORINFOF_PRIMARY) != 0 ? "true" : "false",
      static_cast<long long>(width), static_cast<long long>(height),
      scale_percent(monitor), static_cast<long long>(refresh_millihz),
      static_cast<long>(info.rcWork.left),
      static_cast<long>(info.rcWork.top), static_cast<long long>(work_width),
      static_cast<long long>(work_height));
  if (written <= 0 || written >= static_cast<int>(sizeof(numbers))) {
    context->failed = true;
    return FALSE;
  }
  if (context->count > 0) context->json.push_back(',');
  context->json.append(numbers, static_cast<size_t>(written));
  context->count += 1;
  return TRUE;
}

static moonbit_bytes_t empty_bytes() { return moonbit_make_bytes(0, 0); }

}  // namespace

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_display_info_read(void) {
  DisplayEnumeration context;
  if (!EnumDisplayMonitors(nullptr, nullptr, enumerate_display,
                          reinterpret_cast<LPARAM>(&context)) ||
      context.failed || context.count <= 0) {
    return empty_bytes();
  }
  std::string json = "{\"displays\":[";
  json += context.json;
  json += "]}";
  moonbit_bytes_t bytes = moonbit_make_bytes(static_cast<int32_t>(json.size()),
                                             0);
  std::memcpy(bytes, json.data(), json.size());
  return bytes;
}

#else

#include <moonbit.h>

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_display_info_read(void) {
  return moonbit_make_bytes(0, 0);
}

#endif
