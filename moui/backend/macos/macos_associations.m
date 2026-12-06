#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <moonbit.h>

#include <stdint.h>

// Native result codes shared with `dispatch_macos_platform_channel`.
enum {
  MOUI_MACOS_ASSOCIATION_OK = 1,
  MOUI_MACOS_ASSOCIATION_UNAVAILABLE = -1,
  MOUI_MACOS_ASSOCIATION_REJECTED = -2,
};

static NSString *moui_macos_association_string(moonbit_bytes_t bytes) {
  int32_t length = (int32_t)Moonbit_array_length(bytes);
  if (length <= 0) {
    return @"";
  }
  return [[NSString alloc] initWithBytes:(const void *)bytes
                                  length:(NSUInteger)length
                                encoding:NSUTF8StringEncoding];
}

static BOOL moui_macos_association_bundle_available(NSString *bundle_id) {
  NSBundle *bundle = [NSBundle mainBundle];
  NSString *identifier = bundle.bundleIdentifier;
  NSString *bundle_path = bundle.bundlePath;
  if (identifier.length == 0 || bundle_path == nil ||
      ![[bundle_path pathExtension] isEqualToString:@"app"]) {
    return NO;
  }
  return [identifier isEqualToString:bundle_id];
}

static BOOL moui_macos_association_contains_string(NSArray *values,
                                                   NSString *needle,
                                                   BOOL case_insensitive) {
  if (![values isKindOfClass:[NSArray class]]) {
    return NO;
  }
  for (id value in values) {
    if (![value isKindOfClass:[NSString class]]) {
      continue;
    }
    NSComparisonResult result =
        case_insensitive
            ? [(NSString *)value caseInsensitiveCompare:needle]
            : [(NSString *)value compare:needle];
    if (result == NSOrderedSame) {
      return YES;
    }
  }
  return NO;
}

static BOOL moui_macos_association_document_declared(NSString *extension,
                                                      NSString *mime_type) {
  NSArray *document_types =
      [[NSBundle mainBundle].infoDictionary objectForKey:@"CFBundleDocumentTypes"];
  if (![document_types isKindOfClass:[NSArray class]]) {
    return NO;
  }
  for (id entry in document_types) {
    if (![entry isKindOfClass:[NSDictionary class]]) {
      continue;
    }
    NSDictionary *type = (NSDictionary *)entry;
    if (moui_macos_association_contains_string(
            type[@"CFBundleTypeExtensions"], extension, YES) ||
        moui_macos_association_contains_string(
            type[@"CFBundleTypeMIMETypes"], mime_type, YES)) {
      return YES;
    }
  }
  return NO;
}

static BOOL moui_macos_association_scheme_declared(NSString *scheme) {
  NSArray *url_types =
      [[NSBundle mainBundle].infoDictionary objectForKey:@"CFBundleURLTypes"];
  if (![url_types isKindOfClass:[NSArray class]]) {
    return NO;
  }
  for (id entry in url_types) {
    if (![entry isKindOfClass:[NSDictionary class]]) {
      continue;
    }
    NSDictionary *type = (NSDictionary *)entry;
    if (moui_macos_association_contains_string(
            type[@"CFBundleURLSchemes"], scheme, YES)) {
      return YES;
    }
  }
  return NO;
}

static CFStringRef moui_macos_association_resolve_uti(NSString *extension,
                                                      NSString *mime_type) {
  CFStringRef uti = UTTypeCreatePreferredIdentifierForTag(
      kUTTagClassFilenameExtension, (__bridge CFStringRef)extension, NULL);
  if (uti == NULL && mime_type.length > 0) {
    uti = UTTypeCreatePreferredIdentifierForTag(
        kUTTagClassMIMEType, (__bridge CFStringRef)mime_type, NULL);
  }
  return uti;
}

static BOOL moui_macos_association_cf_string_equals(CFStringRef value,
                                                    NSString *expected) {
  return value != NULL &&
         CFStringCompare(value, (__bridge CFStringRef)expected, 0) ==
             kCFCompareEqualTo;
}

// LaunchServices rejects a NULL handler with paramErr(-50) on current macOS
// releases. Its own preference store represents "no preferred handler" with
// the "none" sentinel, so use that as a fallback while preserving the
// documented NULL behavior on releases that still accept it.
static OSStatus moui_macos_association_clear_content_handler(
    CFStringRef uti) {
  OSStatus status =
      LSSetDefaultRoleHandlerForContentType(uti, kLSRolesAll, NULL);
  if (status == paramErr) {
    status = LSSetDefaultRoleHandlerForContentType(
        uti, kLSRolesAll, CFSTR("none"));
  }
  return status;
}

static OSStatus moui_macos_association_clear_url_handler(
    CFStringRef scheme) {
  OSStatus status = LSSetDefaultHandlerForURLScheme(scheme, NULL);
  if (status == paramErr) {
    status = LSSetDefaultHandlerForURLScheme(scheme, CFSTR("none"));
  }
  return status;
}

// LSCopyDefault* returns the sole registered claimant when no explicit
// preference exists. That fallback is not our preference; accept it only when
// the current app is the only application claiming the type/scheme.
static BOOL moui_macos_association_content_preference_cleared(
    CFStringRef uti, NSString *bundle_id) {
  CFStringRef current = LSCopyDefaultRoleHandlerForContentType(uti,
                                                               kLSRolesAll);
  if (current == NULL) {
    return YES;
  }
  BOOL same = moui_macos_association_cf_string_equals(current, bundle_id);
  CFRelease(current);
  if (!same) {
    return YES;
  }
  CFArrayRef handlers = LSCopyAllRoleHandlersForContentType(uti, kLSRolesAll);
  BOOL sole_ours = NO;
  if (handlers != NULL) {
    if (CFArrayGetCount(handlers) == 1) {
      CFStringRef only = CFArrayGetValueAtIndex(handlers, 0);
      sole_ours = moui_macos_association_cf_string_equals(only, bundle_id);
    }
    CFRelease(handlers);
  }
  return sole_ours;
}

static BOOL moui_macos_association_url_preference_cleared(
    CFStringRef scheme, NSString *bundle_id) {
  CFStringRef current = LSCopyDefaultHandlerForURLScheme(scheme);
  if (current == NULL) {
    return YES;
  }
  BOOL same = moui_macos_association_cf_string_equals(current, bundle_id);
  CFRelease(current);
  if (!same) {
    return YES;
  }
  CFArrayRef handlers = LSCopyAllHandlersForURLScheme(scheme);
  BOOL sole_ours = NO;
  if (handlers != NULL) {
    if (CFArrayGetCount(handlers) == 1) {
      CFStringRef only = CFArrayGetValueAtIndex(handlers, 0);
      sole_ours = moui_macos_association_cf_string_equals(only, bundle_id);
    }
    CFRelease(handlers);
  }
  return sole_ours;
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_association_register_file(moonbit_bytes_t extension_bytes,
                                             moonbit_bytes_t mime_type_bytes,
                                             moonbit_bytes_t bundle_id_bytes) {
  if (![NSThread isMainThread]) {
    return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
  }
  @autoreleasepool {
    NSString *extension = moui_macos_association_string(extension_bytes);
    NSString *mime_type = moui_macos_association_string(mime_type_bytes);
    NSString *bundle_id = moui_macos_association_string(bundle_id_bytes);
    if (extension.length == 0 || mime_type.length == 0 ||
        bundle_id.length == 0) {
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    if (!moui_macos_association_bundle_available(bundle_id)) {
      return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
    }
    if (!moui_macos_association_document_declared(extension, mime_type)) {
      NSLog(@"MoUI file association rejected: Info.plist does not declare "
            @"extension %@ or MIME type %@. Add fileAssociations to "
            @"moui.project.json and rebuild/rerun the app.",
            extension, mime_type);
      return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
    }
    CFStringRef uti =
        moui_macos_association_resolve_uti(extension, mime_type);
    if (uti == NULL) {
      NSLog(@"MoUI file association rejected: no UTI for %@ (%@)", extension,
            mime_type);
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    OSStatus status = LSSetDefaultRoleHandlerForContentType(
        uti, kLSRolesAll, (__bridge CFStringRef)bundle_id);
    if (status != noErr) {
      NSLog(@"MoUI file association failed: LSSetDefaultRoleHandlerForContentType "
            @"returned %d",
            (int)status);
      CFRelease(uti);
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    CFStringRef current = LSCopyDefaultRoleHandlerForContentType(uti,
                                                                 kLSRolesAll);
    BOOL verified = moui_macos_association_cf_string_equals(current, bundle_id);
    if (current != NULL) {
      CFRelease(current);
    }
    CFRelease(uti);
    if (!verified) {
      NSLog(@"MoUI file association failed: LaunchServices did not accept %@ "
            @"as the default handler",
            bundle_id);
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    return MOUI_MACOS_ASSOCIATION_OK;
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_association_register_protocol(
    moonbit_bytes_t scheme_bytes, moonbit_bytes_t bundle_id_bytes) {
  if (![NSThread isMainThread]) {
    return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
  }
  @autoreleasepool {
    NSString *scheme = moui_macos_association_string(scheme_bytes);
    NSString *bundle_id = moui_macos_association_string(bundle_id_bytes);
    if (scheme.length == 0 || bundle_id.length == 0) {
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    if (!moui_macos_association_bundle_available(bundle_id)) {
      return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
    }
    if (!moui_macos_association_scheme_declared(scheme)) {
      NSLog(@"MoUI URL protocol association rejected: Info.plist does not "
            @"declare URL scheme %@. Add urlSchemes to moui.project.json and "
            @"rebuild/rerun the app.",
            scheme);
      return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
    }
    OSStatus status = LSSetDefaultHandlerForURLScheme(
        (__bridge CFStringRef)scheme, (__bridge CFStringRef)bundle_id);
    if (status != noErr) {
      NSLog(@"MoUI URL protocol association failed: "
            @"LSSetDefaultHandlerForURLScheme returned %d",
            (int)status);
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    CFStringRef current =
        LSCopyDefaultHandlerForURLScheme((__bridge CFStringRef)scheme);
    BOOL verified = moui_macos_association_cf_string_equals(current, bundle_id);
    if (current != NULL) {
      CFRelease(current);
    }
    if (!verified) {
      NSLog(@"MoUI URL protocol association failed: LaunchServices did not "
            @"accept %@ as the default handler",
            bundle_id);
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    return MOUI_MACOS_ASSOCIATION_OK;
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_association_unregister_file(moonbit_bytes_t extension_bytes,
                                               moonbit_bytes_t mime_type_bytes,
                                               moonbit_bytes_t bundle_id_bytes) {
  if (![NSThread isMainThread]) {
    return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
  }
  @autoreleasepool {
    NSString *extension = moui_macos_association_string(extension_bytes);
    NSString *mime_type = moui_macos_association_string(mime_type_bytes);
    NSString *bundle_id = moui_macos_association_string(bundle_id_bytes);
    if (extension.length == 0 || bundle_id.length == 0) {
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    if (!moui_macos_association_bundle_available(bundle_id)) {
      return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
    }
    CFStringRef uti =
        moui_macos_association_resolve_uti(extension, mime_type);
    if (uti == NULL) {
      // An absent UTI means LaunchServices has no binding to remove.
      return MOUI_MACOS_ASSOCIATION_OK;
    }
    OSStatus status = moui_macos_association_clear_content_handler(uti);
    if (status != noErr) {
      NSLog(@"MoUI file association removal failed: "
            @"LSSetDefaultRoleHandlerForContentType returned %d",
            (int)status);
      CFRelease(uti);
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    BOOL cleared =
        moui_macos_association_content_preference_cleared(uti, bundle_id);
    CFRelease(uti);
    return cleared ? MOUI_MACOS_ASSOCIATION_OK
                   : MOUI_MACOS_ASSOCIATION_REJECTED;
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_association_unregister_protocol(
    moonbit_bytes_t scheme_bytes, moonbit_bytes_t bundle_id_bytes) {
  if (![NSThread isMainThread]) {
    return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
  }
  @autoreleasepool {
    NSString *scheme = moui_macos_association_string(scheme_bytes);
    NSString *bundle_id = moui_macos_association_string(bundle_id_bytes);
    if (scheme.length == 0 || bundle_id.length == 0) {
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    if (!moui_macos_association_bundle_available(bundle_id)) {
      return MOUI_MACOS_ASSOCIATION_UNAVAILABLE;
    }
    OSStatus status = moui_macos_association_clear_url_handler(
        (__bridge CFStringRef)scheme);
    if (status != noErr) {
      NSLog(@"MoUI URL protocol association removal failed: "
            @"LSSetDefaultHandlerForURLScheme returned %d",
            (int)status);
      return MOUI_MACOS_ASSOCIATION_REJECTED;
    }
    BOOL cleared = moui_macos_association_url_preference_cleared(
        (__bridge CFStringRef)scheme, bundle_id);
    return cleared ? MOUI_MACOS_ASSOCIATION_OK
                   : MOUI_MACOS_ASSOCIATION_REJECTED;
  }
}
