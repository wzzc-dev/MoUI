#import <AppKit/AppKit.h>
#import <UserNotifications/UserNotifications.h>
#import <moonbit.h>
#import <stdint.h>
#include <string.h>

// Native result codes shared with `dispatch_macos_platform_channel`.
enum {
  MOUI_MACOS_NOTIFICATION_OK = 1,
  MOUI_MACOS_NOTIFICATION_FAILED = 0,
  MOUI_MACOS_NOTIFICATION_UNAVAILABLE = -1,
  MOUI_MACOS_NOTIFICATION_DENIED = -2,
  MOUI_MACOS_NOTIFICATION_PENDING = 2,
};

static NSString *moui_notification_string(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return @"";
  }
  NSString *string = [[NSString alloc] initWithBytes:(const void *)bytes
                                               length:(NSUInteger)len
                                             encoding:NSUTF8StringEncoding];
  return string != nil ? string : @"";
}

static moonbit_bytes_t moui_notification_bytes(NSString *value) {
  NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
  if (data == nil || data.length > INT32_MAX) {
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)data.length, 0);
  if (bytes != NULL && data.length > 0) {
    memcpy(bytes, data.bytes, data.length);
  }
  return bytes;
}

static NSString *const kMouiNotificationActionPrefix = @"moui.action.";

typedef void (*moui_macos_notification_event_trampoline_t)(
    void *closure, moonbit_bytes_t notification_id, int32_t kind,
    moonbit_bytes_t action_id);

static moui_macos_notification_event_trampoline_t
    g_moui_notification_event_trampoline = NULL;
static void *g_moui_notification_event_closure = NULL;

static NSArray<UNNotificationAction *> *moui_notification_actions(
    moonbit_bytes_t actions_json) {
  NSData *data = [NSData dataWithBytes:(const void *)actions_json
                                length:(NSUInteger)Moonbit_array_length(
                                           actions_json)];
  id decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
  if (![decoded isKindOfClass:[NSArray class]]) {
    return @[];
  }
  NSMutableArray<UNNotificationAction *> *actions = [NSMutableArray array];
  NSMutableSet<NSString *> *seen = [NSMutableSet set];
  for (id value in (NSArray *)decoded) {
    if (![value isKindOfClass:[NSDictionary class]]) {
      continue;
    }
    NSDictionary *fields = (NSDictionary *)value;
    NSString *action_id = fields[@"id"];
    NSString *label = fields[@"label"];
    if (![action_id isKindOfClass:[NSString class]] ||
        ![label isKindOfClass:[NSString class]] || action_id.length == 0 ||
        label.length == 0 || [seen containsObject:action_id]) {
      continue;
    }
    [seen addObject:action_id];
    NSString *identifier =
        [kMouiNotificationActionPrefix stringByAppendingString:action_id];
    UNNotificationAction *action =
        [UNNotificationAction actionWithIdentifier:identifier
                                             title:label
                                           options:UNNotificationActionOptionForeground];
    [actions addObject:action];
  }
  return actions;
}

static NSString *moui_notification_category_identifier(
    NSArray<UNNotificationAction *> *actions, moonbit_bytes_t actions_json) {
  if (actions.count == 0) {
    return @"moui.notification.default";
  }
  uint32_t hash = 2166136261u;
  const uint8_t *bytes = (const uint8_t *)actions_json;
  int32_t len = (int32_t)Moonbit_array_length(actions_json);
  for (int32_t i = 0; i < len; i++) {
    hash ^= bytes[i];
    hash *= 16777619u;
  }
  return [NSString stringWithFormat:@"moui.notification.%u", hash];
}

static NSMutableDictionary<NSString *, UNNotificationCategory *>
    *g_moui_notification_categories = nil;

static void moui_notification_register_category(
    UNUserNotificationCenter *center, NSString *category_identifier,
    NSArray<UNNotificationAction *> *actions) {
  UNNotificationCategory *category =
      [UNNotificationCategory categoryWithIdentifier:category_identifier
                                             actions:actions
                                   intentIdentifiers:@[]
                                             options:UNNotificationCategoryOptionCustomDismissAction];
  if (g_moui_notification_categories == nil) {
    g_moui_notification_categories = [[NSMutableDictionary alloc] init];
  }
  g_moui_notification_categories[category_identifier] = category;
  [center
      setNotificationCategories:[NSSet
                                     setWithArray:g_moui_notification_categories
                                                        .allValues]];
}

@interface MouiNotificationDelegate : NSObject <UNUserNotificationCenterDelegate>
@end

@implementation MouiNotificationDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:
             (void (^)(UNNotificationPresentationOptions))completionHandler {
  (void)center;
  (void)notification;
  // Foreground apps otherwise suppress banners; the platform service should
  // behave like the notification center while the app is active.
  completionHandler(UNNotificationPresentationOptionBanner |
                    UNNotificationPresentationOptionList |
                    UNNotificationPresentationOptionSound);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
  (void)center;
  completionHandler();
  if (g_moui_notification_event_trampoline == NULL ||
      g_moui_notification_event_closure == NULL) {
    return;
  }
  NSString *notification_id = response.notification.request.identifier;
  if (notification_id.length == 0) {
    return;
  }
  NSString *action_identifier = response.actionIdentifier;
  int32_t kind = 1;
  NSString *action_id = action_identifier;
  if ([action_identifier
          isEqualToString:UNNotificationDefaultActionIdentifier]) {
    kind = 0;
    action_id = @"";
  } else if ([action_identifier
                 isEqualToString:UNNotificationDismissActionIdentifier]) {
    kind = 2;
    action_id = @"";
  } else if ([action_identifier
                  hasPrefix:kMouiNotificationActionPrefix]) {
    action_id = [action_identifier
        substringFromIndex:kMouiNotificationActionPrefix.length];
  }
  moonbit_bytes_t id_bytes = moui_notification_bytes(notification_id);
  moonbit_bytes_t action_bytes = moui_notification_bytes(action_id);
  g_moui_notification_event_trampoline(
      g_moui_notification_event_closure, id_bytes, kind, action_bytes);
  moonbit_decref(id_bytes);
  moonbit_decref(action_bytes);
}
@end

static MouiNotificationDelegate *moui_notification_delegate = nil;

// `UNUserNotificationCenter` raises for processes without a bundle proxy, so
// raw `moon run` binaries must get an explicit unavailable result instead of
// crashing. `moui run` and `moui package` launch from an app bundle.
static UNUserNotificationCenter *moui_notification_center(void) {
  if ([NSBundle mainBundle].bundleIdentifier.length == 0) {
    return nil;
  }
  @try {
    UNUserNotificationCenter *center =
        [UNUserNotificationCenter currentNotificationCenter];
    if (center == nil) {
      return nil;
    }
    if (moui_notification_delegate == nil) {
      moui_notification_delegate = [[MouiNotificationDelegate alloc] init];
    }
    center.delegate = moui_notification_delegate;
    return center;
  } @catch (__unused NSException *exception) {
    return nil;
  }
}

static BOOL moui_notification_authorization_status(
    UNUserNotificationCenter *center,
    UNAuthorizationStatus *result) {
  dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
  __block UNAuthorizationStatus status = UNAuthorizationStatusNotDetermined;
  [center getNotificationSettingsWithCompletionHandler:^(
              UNNotificationSettings *settings) {
    status = settings.authorizationStatus;
    dispatch_semaphore_signal(semaphore);
  }];
  if (dispatch_semaphore_wait(
          semaphore, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) != 0) {
    return NO;
  }
  *result = status;
  return YES;
}

static BOOL moui_notification_is_authorized(UNAuthorizationStatus status) {
  switch (status) {
  case UNAuthorizationStatusAuthorized:
  case UNAuthorizationStatusProvisional:
    return YES;
  default:
    return NO;
  }
}

static void moui_notification_request_authorization(
    UNUserNotificationCenter *center) {
  [center
      requestAuthorizationWithOptions:(UNAuthorizationOptionAlert |
                                      UNAuthorizationOptionSound |
                                      UNAuthorizationOptionBadge)
                    completionHandler:^(__unused BOOL granted,
                                        __unused NSError *error) {
                      // The next permission query or notification send reads
                      // the settled status; no callback bridge is needed.
                    }];
}

int32_t moui_macos_notification_send(moonbit_bytes_t identifier,
                                     moonbit_bytes_t title,
                                     moonbit_bytes_t body,
                                     moonbit_bytes_t actions_json) {
  @autoreleasepool {
    UNUserNotificationCenter *center = moui_notification_center();
    if (center == nil) {
      return MOUI_MACOS_NOTIFICATION_UNAVAILABLE;
    }
    NSString *notification_id = moui_notification_string(identifier);
    if (notification_id.length == 0) {
      return MOUI_MACOS_NOTIFICATION_FAILED;
    }
    UNAuthorizationStatus status;
    if (!moui_notification_authorization_status(center, &status)) {
      return MOUI_MACOS_NOTIFICATION_FAILED;
    }
    if (status == UNAuthorizationStatusNotDetermined) {
      moui_notification_request_authorization(center);
      return MOUI_MACOS_NOTIFICATION_PENDING;
    }
    if (!moui_notification_is_authorized(status)) {
      return MOUI_MACOS_NOTIFICATION_DENIED;
    }
    UNMutableNotificationContent *content =
        [[UNMutableNotificationContent alloc] init];
    content.title = moui_notification_string(title);
    content.body = moui_notification_string(body);
    content.sound = [UNNotificationSound defaultSound];
    NSArray<UNNotificationAction *> *actions =
        moui_notification_actions(actions_json);
    NSString *category_identifier =
        moui_notification_category_identifier(actions, actions_json);
    moui_notification_register_category(center, category_identifier, actions);
    content.categoryIdentifier = category_identifier;
    UNNotificationRequest *request =
        [UNNotificationRequest requestWithIdentifier:notification_id
                                             content:content
                                             trigger:nil];
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSError *add_error = nil;
    [center addNotificationRequest:request
             withCompletionHandler:^(NSError *error) {
               add_error = error;
               dispatch_semaphore_signal(semaphore);
             }];
    if (dispatch_semaphore_wait(
            semaphore, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) !=
        0) {
      return MOUI_MACOS_NOTIFICATION_FAILED;
    }
    return add_error == nil ? MOUI_MACOS_NOTIFICATION_OK
                            : MOUI_MACOS_NOTIFICATION_FAILED;
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_notification_events_install(
    moui_macos_notification_event_trampoline_t trampoline, void *closure) {
  @autoreleasepool {
    UNUserNotificationCenter *center = moui_notification_center();
    if (center == nil || trampoline == NULL || closure == NULL) {
      return MOUI_MACOS_NOTIFICATION_UNAVAILABLE;
    }
    if (g_moui_notification_event_closure != NULL) {
      moonbit_decref(g_moui_notification_event_closure);
    }
    g_moui_notification_event_trampoline = trampoline;
    g_moui_notification_event_closure = closure;
    moonbit_incref(closure);
    center.delegate = moui_notification_delegate;
    return MOUI_MACOS_NOTIFICATION_OK;
  }
}

int32_t moui_macos_notification_cancel(moonbit_bytes_t identifier) {
  @autoreleasepool {
    UNUserNotificationCenter *center = moui_notification_center();
    if (center == nil) {
      return MOUI_MACOS_NOTIFICATION_UNAVAILABLE;
    }
    NSString *notification_id = moui_notification_string(identifier);
    if (notification_id.length == 0) {
      return MOUI_MACOS_NOTIFICATION_FAILED;
    }
    NSArray<NSString *> *identifiers = @[ notification_id ];
    [center removeDeliveredNotificationsWithIdentifiers:identifiers];
    [center removePendingNotificationRequestsWithIdentifiers:identifiers];
    return MOUI_MACOS_NOTIFICATION_OK;
  }
}

int32_t moui_macos_permission_request(moonbit_bytes_t kind) {
  @autoreleasepool {
    NSString *value = moui_notification_string(kind);
    // Notification authorization is the only macOS permission implemented in
    // v1. Camera, microphone, location, photos, and files stay restricted.
    if ([value caseInsensitiveCompare:@"notifications"] != NSOrderedSame &&
        [value caseInsensitiveCompare:@"notification"] != NSOrderedSame) {
      return MOUI_MACOS_NOTIFICATION_PENDING;
    }
    UNUserNotificationCenter *center = moui_notification_center();
    if (center == nil) {
      return MOUI_MACOS_NOTIFICATION_UNAVAILABLE;
    }
    UNAuthorizationStatus status;
    if (!moui_notification_authorization_status(center, &status)) {
      return MOUI_MACOS_NOTIFICATION_PENDING;
    }
    if (status == UNAuthorizationStatusNotDetermined) {
      moui_notification_request_authorization(center);
      return MOUI_MACOS_NOTIFICATION_PENDING;
    }
    return moui_notification_is_authorized(status)
               ? MOUI_MACOS_NOTIFICATION_OK
               : MOUI_MACOS_NOTIFICATION_FAILED;
  }
}
