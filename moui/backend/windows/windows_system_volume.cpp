#ifdef _WIN32

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <moonbit.h>

#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>

#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "uuid.lib")

namespace {

static bool ensure_com() {
  HRESULT result = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  return SUCCEEDED(result) || result == RPC_E_CHANGED_MODE;
}

static int32_t clamp_percent(float scalar) {
  long value = std::lround(static_cast<double>(scalar) * 100.0);
  if (value < 0) return 0;
  if (value > 100) return 100;
  return static_cast<int32_t>(value);
}

static bool acquire_endpoint(
    IMMDeviceEnumerator **enumerator_out, IAudioEndpointVolume **volume_out) {
  *enumerator_out = nullptr;
  *volume_out = nullptr;
  if (!ensure_com()) return false;
  IMMDeviceEnumerator *enumerator = nullptr;
  HRESULT result = CoCreateInstance(
      __uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
      __uuidof(IMMDeviceEnumerator),
      reinterpret_cast<void **>(&enumerator));
  if (FAILED(result) || enumerator == nullptr) return false;
  IMMDevice *endpoint = nullptr;
  result = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &endpoint);
  if (FAILED(result) || endpoint == nullptr) {
    enumerator->Release();
    return false;
  }
  IAudioEndpointVolume *volume = nullptr;
  result = endpoint->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL,
                              nullptr, reinterpret_cast<void **>(&volume));
  endpoint->Release();
  if (FAILED(result) || volume == nullptr) {
    enumerator->Release();
    return false;
  }
  *enumerator_out = enumerator;
  *volume_out = volume;
  return true;
}

static void release_endpoint(IMMDeviceEnumerator *enumerator,
                             IAudioEndpointVolume *volume) {
  if (volume != nullptr) volume->Release();
  if (enumerator != nullptr) enumerator->Release();
}

static moonbit_bytes_t empty_bytes() {
  return moonbit_make_bytes(0, 0);
}

static moonbit_bytes_t json_state(int32_t level_percent, bool muted) {
  char text[128];
  int written = std::snprintf(text, sizeof(text),
                              "{\"level_percent\":%d,\"muted\":%s}",
                              level_percent, muted ? "true" : "false");
  if (written <= 0 || written >= static_cast<int>(sizeof(text))) {
    return empty_bytes();
  }
  moonbit_bytes_t bytes = moonbit_make_bytes(written, 0);
  std::memcpy(bytes, text, static_cast<size_t>(written));
  return bytes;
}

static moonbit_bytes_t read_state(IAudioEndpointVolume *volume) {
  float scalar = 0.0f;
  BOOL mute = FALSE;
  if (FAILED(volume->GetMasterVolumeLevelScalar(&scalar)) ||
      FAILED(volume->GetMute(&mute))) {
    return empty_bytes();
  }
  return json_state(clamp_percent(scalar), mute != FALSE);
}

}  // namespace

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_system_volume_get(void) {
  IMMDeviceEnumerator *enumerator = nullptr;
  IAudioEndpointVolume *volume = nullptr;
  if (!acquire_endpoint(&enumerator, &volume)) return empty_bytes();
  moonbit_bytes_t result = read_state(volume);
  release_endpoint(enumerator, volume);
  return result;
}

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_system_volume_set_level(int32_t level_percent) {
  if (level_percent < 0 || level_percent > 100) return empty_bytes();
  IMMDeviceEnumerator *enumerator = nullptr;
  IAudioEndpointVolume *volume = nullptr;
  if (!acquire_endpoint(&enumerator, &volume)) return empty_bytes();
  float scalar = static_cast<float>(level_percent) / 100.0f;
  HRESULT result = volume->SetMasterVolumeLevelScalar(scalar, nullptr);
  moonbit_bytes_t state =
      FAILED(result) ? empty_bytes() : read_state(volume);
  release_endpoint(enumerator, volume);
  return state;
}

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_system_volume_set_muted(int32_t muted) {
  IMMDeviceEnumerator *enumerator = nullptr;
  IAudioEndpointVolume *volume = nullptr;
  if (!acquire_endpoint(&enumerator, &volume)) return empty_bytes();
  HRESULT result = volume->SetMute(muted != 0 ? TRUE : FALSE, nullptr);
  moonbit_bytes_t state =
      FAILED(result) ? empty_bytes() : read_state(volume);
  release_endpoint(enumerator, volume);
  return state;
}

#else

#include <moonbit.h>

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_system_volume_get(void) {
  return moonbit_make_bytes(0, 0);
}

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_system_volume_set_level(int32_t level_percent) {
  (void)level_percent;
  return moonbit_make_bytes(0, 0);
}

extern "C" MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_windows_system_volume_set_muted(int32_t muted) {
  (void)muted;
  return moonbit_make_bytes(0, 0);
}

#endif
