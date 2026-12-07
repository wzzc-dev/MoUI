#import <Foundation/Foundation.h>
#import <moonbit.h>
#import <stdint.h>
#import <string.h>
#import <sys/utsname.h>

MOONBIT_FFI_EXPORT
moonbit_bytes_t moui_macos_system_info_read(void) {
  @autoreleasepool {
    struct utsname info;
    if (uname(&info) != 0) {
      return moonbit_make_bytes(0, 0);
    }

    NSString *architecture =
        [[NSString alloc] initWithBytes:info.machine
                                 length:strlen(info.machine)
                               encoding:NSUTF8StringEncoding];
    NSString *os_version = [[NSProcessInfo processInfo] operatingSystemVersionString];
    NSString *locale = [[NSLocale currentLocale] localeIdentifier];
    if (architecture == nil || [architecture length] == 0 ||
        os_version == nil || [os_version length] == 0 ||
        locale == nil || [locale length] == 0) {
      return moonbit_make_bytes(0, 0);
    }

    NSDictionary<NSString *, NSString *> *payload = @{
      @"platform" : @"macos",
      @"os_name" : @"macOS",
      @"os_version" : os_version,
      @"architecture" : architecture,
      @"locale" : locale,
    };
    NSError *error = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:payload
                                                   options:0
                                                     error:&error];
    if (json == nil || [json length] > (NSUInteger)INT32_MAX) {
      return moonbit_make_bytes(0, 0);
    }

    moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)[json length], 0);
    [json getBytes:bytes length:[json length]];
    return bytes;
  }
}
