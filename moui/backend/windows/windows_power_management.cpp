#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <moonbit.h>

#include <cstdio>
#include <cstring>

namespace {

static bool g_sleep_inhibited = false;

static moonbit_bytes_t empty_bytes() { return moonbit_make_bytes(0, 0); }

static moonbit_bytes_t power_status_json() {
  SYSTEM_POWER_STATUS status;
  std::memset(&status, 0, sizeof(status));
  if (!GetSystemPowerStatus(&status) || status.ACLineStatus == 255) {
    return empty_bytes();
  }
  int battery = status.BatteryLifePercent;
  char text[192];
  int written = 0;
  if (battery == 255) {
    written = std::snprintf(
        text, sizeof(text),
        "{\"on_ac\":%s,\"battery_percent\":null,\"sleep_inhibited\":%s}",
        status.ACLineStatus == 1 ? "true" : "false",
        g_sleep_inhibited ? "true" : "false");
  } else {
    if (battery < 0) battery = 0;
    if (battery > 100) battery = 100;
    written = std::snprintf(
        text, sizeof(text),
        "{\"on_ac\":%s,\"battery_percent\":%d,\"sleep_inhibited\":%s}",
        status.ACLineStatus == 1 ? "true" : "false", battery,
        g_sleep_inhibited ? "true" : "false");
  }
  if (written <= 0 || written >= static_cast<int>(sizeof(text))) {
    return empty_bytes();
  }
  moonbit_bytes_t bytes = moonbit_make_bytes(written, 0);
  std::memcpy(bytes, text, static_cast<size_t>(written));
  return bytes;
}

}  // namespace

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_power_status_read(void) {
  return power_status_json();
}

// `SetThreadExecutionState` is scoped to the calling thread. The service is
// invoked from the host message-pump thread, and this flag reflects only the
// request held by this process. Clearing it restores ES_CONTINUOUS without
// claiming to control system-wide sleep policy.
extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_power_set_sleep_inhibited(int32_t inhibited) {
  EXECUTION_STATE requested =
      ES_CONTINUOUS | (inhibited != 0 ? ES_SYSTEM_REQUIRED : 0);
  if (SetThreadExecutionState(requested) == 0) return empty_bytes();
  g_sleep_inhibited = inhibited != 0;
  return power_status_json();
}

#else

#include <moonbit.h>

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_power_status_read(void) {
  return moonbit_make_bytes(0, 0);
}

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_power_set_sleep_inhibited(int32_t inhibited) {
  (void)inhibited;
  return moonbit_make_bytes(0, 0);
}

#endif
