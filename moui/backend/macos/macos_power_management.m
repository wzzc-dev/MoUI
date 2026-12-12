#import <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#import <IOKit/ps/IOPSKeys.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <math.h>
#import <moonbit.h>
#import <stdint.h>
#import <stdio.h>
#import <string.h>

static IOPMAssertionID g_assertion_id = 0;

static moonbit_bytes_t empty_bytes() { return moonbit_make_bytes(0, 0); }

static moonbit_bytes_t power_status_json() {
  CFTypeRef info = IOPSCopyPowerSourcesInfo();
  if (info == NULL) return empty_bytes();
  CFStringRef source = IOPSGetProvidingPowerSourceType(info);
  if (source == NULL) {
    CFRelease(info);
    return empty_bytes();
  }
  bool on_ac = false;
  if (CFEqual(source, CFSTR(kIOPSACPowerValue))) {
    on_ac = true;
  } else if (CFEqual(source, CFSTR(kIOPSBatteryPowerValue))) {
    on_ac = false;
  } else {
    CFRelease(info);
    return empty_bytes();
  }

  int battery_percent = -1;
  CFArrayRef sources = IOPSCopyPowerSourcesList(info);
  if (sources != NULL) {
    for (CFIndex index = 0; index < CFArrayGetCount(sources); index += 1) {
      CFTypeRef power_source = CFArrayGetValueAtIndex(sources, index);
      CFDictionaryRef description =
          IOPSGetPowerSourceDescription(info, power_source);
      if (description == NULL) continue;
      CFStringRef type =
          CFDictionaryGetValue(description, CFSTR(kIOPSTypeKey));
      if (type == NULL || !CFEqual(type, CFSTR(kIOPSInternalBatteryType))) {
        continue;
      }
      CFNumberRef current =
          CFDictionaryGetValue(description, CFSTR(kIOPSCurrentCapacityKey));
      CFNumberRef max =
          CFDictionaryGetValue(description, CFSTR(kIOPSMaxCapacityKey));
      int current_value = 0;
      int max_value = 0;
      if (current != NULL && max != NULL &&
          CFNumberGetValue(current, kCFNumberIntType, &current_value) &&
          CFNumberGetValue(max, kCFNumberIntType, &max_value) &&
          max_value > 0 && current_value >= 0) {
        long percent =
            lround((double)current_value * 100.0 / (double)max_value);
        if (percent < 0) percent = 0;
        if (percent > 100) percent = 100;
        battery_percent = (int)percent;
      }
      break;
    }
    CFRelease(sources);
  }
  CFRelease(info);

  char text[192];
  int written = 0;
  if (battery_percent < 0) {
    written = snprintf(
        text, sizeof(text),
        "{\"on_ac\":%s,\"battery_percent\":null,\"sleep_inhibited\":%s}",
        on_ac ? "true" : "false", g_assertion_id != 0 ? "true" : "false");
  } else {
    written = snprintf(
        text, sizeof(text),
        "{\"on_ac\":%s,\"battery_percent\":%d,\"sleep_inhibited\":%s}",
        on_ac ? "true" : "false", battery_percent,
        g_assertion_id != 0 ? "true" : "false");
  }
  if (written <= 0 || written >= (int)sizeof(text)) return empty_bytes();
  moonbit_bytes_t bytes = moonbit_make_bytes(written, 0);
  memcpy(bytes, text, written);
  return bytes;
}


MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_macos_power_status_read(void) {
  return power_status_json();
}

MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_macos_power_set_sleep_inhibited(int32_t inhibited) {
  if (inhibited != 0) {
    if (g_assertion_id == 0) {
      IOReturn status = IOPMAssertionCreateWithName(
          kIOPMAssertionTypeNoIdleSleep, kIOPMAssertionLevelOn,
          CFSTR("MoUI app sleep inhibition"), &g_assertion_id);
      if (status != kIOReturnSuccess) {
        g_assertion_id = 0;
        return empty_bytes();
      }
    }
  } else if (g_assertion_id != 0) {
    IOReturn status = IOPMAssertionRelease(g_assertion_id);
    if (status != kIOReturnSuccess) return empty_bytes();
    g_assertion_id = 0;
  }
  return power_status_json();
}
