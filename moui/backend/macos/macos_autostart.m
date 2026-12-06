#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#import <moonbit.h>

#include <stdbool.h>
#include <stdint.h>

// Native result codes shared with `dispatch_macos_platform_channel`.
enum {
  MOUI_MACOS_AUTOSTART_ENABLED = 1,
  MOUI_MACOS_AUTOSTART_DISABLED = 0,
  MOUI_MACOS_AUTOSTART_REQUIRES_APPROVAL = 2,
  MOUI_MACOS_AUTOSTART_UNAVAILABLE = -1,
  MOUI_MACOS_AUTOSTART_REJECTED = -2,
};

static bool moui_macos_autostart_bundle_available(void) {
  NSBundle *bundle = [NSBundle mainBundle];
  NSString *identifier = bundle.bundleIdentifier;
  NSString *bundle_path = bundle.bundlePath;
  return identifier.length > 0 && bundle_path != nil &&
         [[bundle_path pathExtension] isEqualToString:@"app"];
}

static int32_t moui_macos_autostart_status_on_main(void) {
  if (!moui_macos_autostart_bundle_available()) {
    return MOUI_MACOS_AUTOSTART_UNAVAILABLE;
  }
  if (@available(macOS 13.0, *)) {
    SMAppService *service = [SMAppService mainAppService];
    switch (service.status) {
    case SMAppServiceStatusEnabled:
      return MOUI_MACOS_AUTOSTART_ENABLED;
    case SMAppServiceStatusNotRegistered:
      return MOUI_MACOS_AUTOSTART_DISABLED;
    case SMAppServiceStatusRequiresApproval:
      return MOUI_MACOS_AUTOSTART_REQUIRES_APPROVAL;
    case SMAppServiceStatusNotFound:
      return MOUI_MACOS_AUTOSTART_UNAVAILABLE;
    default:
      return MOUI_MACOS_AUTOSTART_REJECTED;
    }
  }
  return MOUI_MACOS_AUTOSTART_UNAVAILABLE;
}

static void moui_macos_autostart_log_error(NSString *operation,
                                           NSError *error) {
  if (error != nil) {
    NSLog(@"MoUI autostart %@ failed: %@ (%@)", operation,
          error.localizedDescription, error.domain);
  } else {
    NSLog(@"MoUI autostart %@ failed without an NSError", operation);
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_autostart_status(void) {
  if (![NSThread isMainThread]) {
    return MOUI_MACOS_AUTOSTART_UNAVAILABLE;
  }
  @autoreleasepool {
    return moui_macos_autostart_status_on_main();
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_autostart_set(int32_t enabled) {
  if (![NSThread isMainThread]) {
    return MOUI_MACOS_AUTOSTART_UNAVAILABLE;
  }
  if (enabled != 0 && enabled != 1) {
    return MOUI_MACOS_AUTOSTART_REJECTED;
  }
  @autoreleasepool {
    if (!moui_macos_autostart_bundle_available()) {
      return MOUI_MACOS_AUTOSTART_UNAVAILABLE;
    }
    if (@available(macOS 13.0, *)) {
      SMAppService *service = [SMAppService mainAppService];
      NSError *error = nil;
      if (enabled == 1) {
        if (![service registerAndReturnError:&error]) {
          moui_macos_autostart_log_error(@"registration", error);
          return MOUI_MACOS_AUTOSTART_REJECTED;
        }
        int32_t status = moui_macos_autostart_status_on_main();
        if (status == MOUI_MACOS_AUTOSTART_ENABLED ||
            status == MOUI_MACOS_AUTOSTART_REQUIRES_APPROVAL) {
          return status;
        }
        NSLog(@"MoUI autostart registration did not produce an active state");
        return status == MOUI_MACOS_AUTOSTART_UNAVAILABLE
                   ? MOUI_MACOS_AUTOSTART_UNAVAILABLE
                   : MOUI_MACOS_AUTOSTART_REJECTED;
      }

      int32_t before = moui_macos_autostart_status_on_main();
      if (before == MOUI_MACOS_AUTOSTART_DISABLED) {
        return MOUI_MACOS_AUTOSTART_DISABLED;
      }
      if (before == MOUI_MACOS_AUTOSTART_UNAVAILABLE) {
        // `SMAppServiceStatusNotFound` is the fresh development-bundle
        // state before any login item exists. Unregistering nothing is
        // idempotent success, not an unavailable backend.
        return MOUI_MACOS_AUTOSTART_DISABLED;
      }
      if (![service unregisterAndReturnError:&error]) {
        moui_macos_autostart_log_error(@"unregistration", error);
        return MOUI_MACOS_AUTOSTART_REJECTED;
      }
      int32_t after = moui_macos_autostart_status_on_main();
      if (after != MOUI_MACOS_AUTOSTART_DISABLED) {
        NSLog(@"MoUI autostart unregistration did not return to NotRegistered");
        return after == MOUI_MACOS_AUTOSTART_UNAVAILABLE
                   ? MOUI_MACOS_AUTOSTART_UNAVAILABLE
                   : MOUI_MACOS_AUTOSTART_REJECTED;
      }
      return MOUI_MACOS_AUTOSTART_DISABLED;
    }
    return MOUI_MACOS_AUTOSTART_UNAVAILABLE;
  }
}
