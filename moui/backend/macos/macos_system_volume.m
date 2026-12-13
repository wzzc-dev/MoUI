#import <CoreAudio/CoreAudio.h>
#include <stdbool.h>
#import <CoreFoundation/CoreFoundation.h>
#import <moonbit.h>
#import <math.h>
#import <stdint.h>
#import <stdio.h>
#import <string.h>

static moonbit_bytes_t empty_bytes() { return moonbit_make_bytes(0, 0); }

static moonbit_bytes_t json_state(int32_t level_percent, bool muted) {
  char text[96];
  int written = snprintf(text, sizeof(text),
                         "{\"level_percent\":%d,\"muted\":%s}", level_percent,
                         muted ? "true" : "false");
  if (written <= 0 || written >= (int)sizeof(text)) return empty_bytes();
  moonbit_bytes_t bytes = moonbit_make_bytes(written, 0);
  memcpy(bytes, text, written);
  return bytes;
}

static OSStatus default_output_device(AudioDeviceID *device) {
  AudioObjectPropertyAddress address = {
      kAudioHardwarePropertyDefaultOutputDevice,
      kAudioObjectPropertyScopeGlobal,
      kAudioObjectPropertyElementMain,
  };
  UInt32 size = sizeof(*device);
  *device = kAudioObjectUnknown;
  OSStatus status = AudioObjectGetPropertyData(kAudioObjectSystemObject,
                                                &address, 0, NULL, &size,
                                                device);
  if (status != noErr || *device == kAudioObjectUnknown) return status;
  return noErr;
}

static OSStatus read_float(AudioDeviceID device,
                           AudioObjectPropertySelector selector,
                           AudioObjectPropertyElement element, Float32 *value) {
  AudioObjectPropertyAddress address = {
      selector,
      kAudioObjectPropertyScopeOutput,
      element,
  };
  if (!AudioObjectHasProperty(device, &address)) {
    return kAudioHardwareUnsupportedOperationError;
  }
  UInt32 size = sizeof(*value);
  OSStatus status =
      AudioObjectGetPropertyData(device, &address, 0, NULL, &size, value);
  if (status != noErr || size != sizeof(*value)) {
    return status == noErr ? kAudioHardwareUnsupportedOperationError : status;
  }
  return noErr;
}

static OSStatus read_uint32(AudioDeviceID device,
                            AudioObjectPropertySelector selector,
                            AudioObjectPropertyElement element,
                            UInt32 *value) {
  AudioObjectPropertyAddress address = {
      selector,
      kAudioObjectPropertyScopeOutput,
      element,
  };
  if (!AudioObjectHasProperty(device, &address)) {
    return kAudioHardwareUnsupportedOperationError;
  }
  UInt32 size = sizeof(*value);
  OSStatus status =
      AudioObjectGetPropertyData(device, &address, 0, NULL, &size, value);
  if (status != noErr || size != sizeof(*value)) {
    return status == noErr ? kAudioHardwareUnsupportedOperationError : status;
  }
  return noErr;
}

static OSStatus read_volume_scalar(AudioDeviceID device, Float32 *value) {
  OSStatus status =
      read_float(device, kAudioDevicePropertyVolumeScalar,
                 kAudioObjectPropertyElementMain, value);
  if (status == noErr) return noErr;

  Float32 sum = 0.0f;
  int count = 0;
  for (AudioObjectPropertyElement element = 1; element <= 2; element += 1) {
    Float32 channel = 0.0f;
    if (read_float(device, kAudioDevicePropertyVolumeScalar, element,
                   &channel) == noErr) {
      sum += channel;
      count += 1;
    }
  }
  if (count == 0) return kAudioHardwareUnsupportedOperationError;
  *value = sum / (Float32)count;
  return noErr;
}

static OSStatus read_mute(AudioDeviceID device, UInt32 *value) {
  OSStatus status = read_uint32(device, kAudioDevicePropertyMute,
                                kAudioObjectPropertyElementMain, value);
  if (status == noErr) return noErr;

  for (AudioObjectPropertyElement element = 1; element <= 2; element += 1) {
    if (read_uint32(device, kAudioDevicePropertyMute, element, value) ==
        noErr) {
      return noErr;
    }
  }
  return kAudioHardwareUnsupportedOperationError;
}

static bool property_is_settable(AudioDeviceID device,
                                 AudioObjectPropertySelector selector,
                                 AudioObjectPropertyElement element) {
  AudioObjectPropertyAddress address = {
      selector,
      kAudioObjectPropertyScopeOutput,
      element,
  };
  Boolean settable = false;
  if (!AudioObjectHasProperty(device, &address)) return false;
  if (AudioObjectIsPropertySettable(device, &address, &settable) != noErr) {
    return false;
  }
  return settable != false;
}

static OSStatus write_float(AudioDeviceID device,
                            AudioObjectPropertySelector selector,
                            Float32 value) {
  bool wrote = false;
  if (property_is_settable(device, selector,
                           kAudioObjectPropertyElementMain)) {
    AudioObjectPropertyAddress address = {
        selector,
        kAudioObjectPropertyScopeOutput,
        kAudioObjectPropertyElementMain,
    };
    OSStatus status = AudioObjectSetPropertyData(device, &address, 0, NULL,
                                                 sizeof(value), &value);
    if (status != noErr) return status;
    wrote = true;
  }

  for (AudioObjectPropertyElement element = 1; element <= 2; element += 1) {
    if (!property_is_settable(device, selector, element)) continue;
    AudioObjectPropertyAddress address = {
        selector,
        kAudioObjectPropertyScopeOutput,
        element,
    };
    OSStatus status = AudioObjectSetPropertyData(device, &address, 0, NULL,
                                                 sizeof(value), &value);
    if (status != noErr) return status;
    wrote = true;
  }
  return wrote ? noErr : kAudioHardwareUnsupportedOperationError;
}

static OSStatus write_uint32(AudioDeviceID device,
                             AudioObjectPropertySelector selector,
                             UInt32 value) {
  bool wrote = false;
  if (property_is_settable(device, selector,
                           kAudioObjectPropertyElementMain)) {
    AudioObjectPropertyAddress address = {
        selector,
        kAudioObjectPropertyScopeOutput,
        kAudioObjectPropertyElementMain,
    };
    OSStatus status = AudioObjectSetPropertyData(device, &address, 0, NULL,
                                                 sizeof(value), &value);
    if (status != noErr) return status;
    wrote = true;
  }

  for (AudioObjectPropertyElement element = 1; element <= 2; element += 1) {
    if (!property_is_settable(device, selector, element)) continue;
    AudioObjectPropertyAddress address = {
        selector,
        kAudioObjectPropertyScopeOutput,
        element,
    };
    OSStatus status = AudioObjectSetPropertyData(device, &address, 0, NULL,
                                                 sizeof(value), &value);
    if (status != noErr) return status;
    wrote = true;
  }
  return wrote ? noErr : kAudioHardwareUnsupportedOperationError;
}

static moonbit_bytes_t read_state(AudioDeviceID device) {
  Float32 scalar = 0.0f;
  UInt32 muted = 0;
  if (read_volume_scalar(device, &scalar) != noErr) return empty_bytes();
  if (read_mute(device, &muted) != noErr) return empty_bytes();
  long rounded = lround((double)scalar * 100.0);
  if (rounded < 0) rounded = 0;
  if (rounded > 100) rounded = 100;
  return json_state((int32_t)rounded, muted != 0);
}


MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_macos_system_volume_read(void) {
  AudioDeviceID device = kAudioObjectUnknown;
  if (default_output_device(&device) != noErr) return empty_bytes();
  return read_state(device);
}

MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_macos_system_volume_set_level(int32_t level_percent) {
  if (level_percent < 0 || level_percent > 100) return empty_bytes();
  AudioDeviceID device = kAudioObjectUnknown;
  if (default_output_device(&device) != noErr) return empty_bytes();
  Float32 scalar = (Float32)level_percent / 100.0f;
  if (write_float(device, kAudioDevicePropertyVolumeScalar, scalar) != noErr) {
    return empty_bytes();
  }
  return read_state(device);
}

MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_macos_system_volume_set_muted(int32_t muted) {
  AudioDeviceID device = kAudioObjectUnknown;
  if (default_output_device(&device) != noErr) return empty_bytes();
  if (write_uint32(device, kAudioDevicePropertyMute,
                   muted != 0 ? 1 : 0) != noErr) {
    return empty_bytes();
  }
  return read_state(device);
}
