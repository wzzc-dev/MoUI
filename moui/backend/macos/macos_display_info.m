#import <AppKit/AppKit.h>
#include <stdbool.h>
#import <ColorSync/ColorSyncDevice.h>
#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
#import <moonbit.h>
#import <stdint.h>
#import <stdlib.h>
#import <string.h>

static moonbit_bytes_t empty_bytes() { return moonbit_make_bytes(0, 0); }

static NSScreen *screen_for_display(CGDirectDisplayID display_id) {
  for (NSScreen *screen in [NSScreen screens]) {
    NSNumber *number =
        [screen.deviceDescription objectForKey:@"NSScreenNumber"];
    if (number != nil && number.unsignedIntValue == display_id) {
      return screen;
    }
  }
  return nil;
}

static NSString *stable_display_id(CGDirectDisplayID display_id) {
  CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(display_id);
  if (uuid == NULL) return nil;
  CFStringRef text = CFUUIDCreateString(NULL, uuid);
  CFRelease(uuid);
  if (text == NULL) return nil;
  NSString *value = [NSString stringWithString:(__bridge NSString *)text];
  CFRelease(text);
  return value.length > 0 ? value : nil;
}

static moonbit_bytes_t json_bytes(NSData *data) {
  if (data == nil || data.length > (NSUInteger)INT32_MAX) return empty_bytes();
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)data.length, 0);
  memcpy(bytes, data.bytes, data.length);
  return bytes;
}


MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_macos_display_list_read(void) {
  if (![NSThread isMainThread]) return empty_bytes();
  @autoreleasepool {
    uint32_t count = 0;
    if (CGGetActiveDisplayList(0, NULL, &count) != kCGErrorSuccess ||
        count == 0) {
      return empty_bytes();
    }

    CGDirectDisplayID *ids = (CGDirectDisplayID *)calloc(
        count, sizeof(CGDirectDisplayID));
    if (ids == NULL) return empty_bytes();
    uint32_t actual = count;
    if (CGGetActiveDisplayList(count, ids, &actual) != kCGErrorSuccess ||
        actual == 0) {
      free(ids);
      return empty_bytes();
    }

    NSScreen *primary_screen =
        [NSScreen screens].count > 0 ? [NSScreen screens][0] : nil;
    if (primary_screen == nil) {
      free(ids);
      return empty_bytes();
    }
    double primary_height = primary_screen.frame.size.height;

    NSMutableArray<NSDictionary *> *displays =
        [NSMutableArray arrayWithCapacity:actual];
    for (uint32_t index = 0; index < actual; index += 1) {
      CGDirectDisplayID display_id = ids[index];
      CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display_id);
      if (mode == NULL) {
        free(ids);
        return empty_bytes();
      }
      int32_t pixel_width = (int32_t)CGDisplayModeGetPixelWidth(mode);
      int32_t pixel_height = (int32_t)CGDisplayModeGetPixelHeight(mode);
      double refresh_hz = CGDisplayModeGetRefreshRate(mode);
      CGDisplayModeRelease(mode);
      if (pixel_width <= 0 || pixel_height <= 0 || refresh_hz <= 0.0) {
        free(ids);
        return empty_bytes();
      }

      NSScreen *screen = screen_for_display(display_id);
      if (screen == nil) {
        free(ids);
        return empty_bytes();
      }
      NSString *identifier = stable_display_id(display_id);
      NSString *name = screen.localizedName;
      if (identifier == nil || name == nil || name.length == 0) {
        free(ids);
        return empty_bytes();
      }

      NSRect bounds = CGDisplayBounds(display_id);
      NSRect visible = screen.visibleFrame;
      int32_t work_x = (int32_t)llround(visible.origin.x);
      int32_t work_y =
          (int32_t)llround(primary_height -
                           (visible.origin.y + visible.size.height));
      int32_t work_width = (int32_t)llround(visible.size.width);
      int32_t work_height = (int32_t)llround(visible.size.height);
      if (work_width <= 0 || work_height <= 0) {
        free(ids);
        return empty_bytes();
      }

      double scale = screen.backingScaleFactor;
      int32_t scale_percent = scale > 0.0 ? (int32_t)llround(scale * 100.0) : 0;
      if (scale_percent <= 0) {
        free(ids);
        return empty_bytes();
      }

      int32_t refresh_millihz = (int32_t)llround(refresh_hz * 1000.0);
      if (refresh_millihz <= 0) {
        free(ids);
        return empty_bytes();
      }

      [displays addObject:@{
        @"id" : identifier,
        @"name" : name,
        @"is_primary" :
            [NSNumber numberWithBool:CGDisplayIsMain(display_id) != 0],
        @"width" : @(pixel_width),
        @"height" : @(pixel_height),
        @"scale_percent" : @(scale_percent),
        @"refresh_millihz" : @(refresh_millihz),
        @"work_area" : @{
          @"x" : @(work_x),
          @"y" : @(work_y),
          @"width" : @(work_width),
          @"height" : @(work_height),
        },
      }];
      (void)bounds;
    }
    free(ids);

    NSError *error = nil;
    NSData *data = [NSJSONSerialization
        dataWithJSONObject:@{@"displays" : displays}
                   options:0
                     error:&error];
    return json_bytes(data);
  }
}
