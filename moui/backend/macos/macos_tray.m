#import <AppKit/AppKit.h>
#import <moonbit.h>
#import <stdint.h>
#include <string.h>

// Native result codes shared with `dispatch_macos_platform_channel`.
enum {
  MOUI_MACOS_TRAY_OK = 1,
  MOUI_MACOS_TRAY_FAILED = 0,
  MOUI_MACOS_TRAY_UNAVAILABLE = -1,
  MOUI_MACOS_TRAY_UNSUPPORTED = -2,
};

static NSString *moui_tray_string(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return @"";
  }
  NSString *string = [[NSString alloc] initWithBytes:(const void *)bytes
                                               length:(NSUInteger)len
                                             encoding:NSUTF8StringEncoding];
  return string != nil ? [string autorelease] : @"";
}

static moonbit_bytes_t moui_tray_bytes(NSString *value) {
  if (value == nil) {
    return moonbit_make_bytes(0, 0);
  }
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

typedef void (*moui_macos_tray_event_trampoline_t)(
    void *closure, moonbit_bytes_t tray_id, int32_t kind,
    moonbit_bytes_t action_id);

static moui_macos_tray_event_trampoline_t g_moui_tray_event_trampoline = NULL;
static void *g_moui_tray_event_closure = NULL;

static void moui_macos_tray_emit(NSString *tray_id, int32_t kind,
                                 NSString *action_id) {
  if (g_moui_tray_event_trampoline == NULL ||
      g_moui_tray_event_closure == NULL || tray_id.length == 0) {
    return;
  }
  moonbit_bytes_t id_bytes = moui_tray_bytes(tray_id);
  moonbit_bytes_t action_bytes = moui_tray_bytes(action_id);
  g_moui_tray_event_trampoline(g_moui_tray_event_closure, id_bytes, kind,
                               action_bytes);
  moonbit_decref(id_bytes);
  moonbit_decref(action_bytes);
}

@interface MouiMacosTrayActionTarget : NSObject {
  NSString *_trayId;
  NSString *_actionId;
}
- (instancetype)initWithTrayId:(NSString *)trayId actionId:(NSString *)actionId;
- (void)performAction:(id)sender;
@end

@implementation MouiMacosTrayActionTarget
- (instancetype)initWithTrayId:(NSString *)trayId actionId:(NSString *)actionId {
  self = [super init];
  if (self != nil) {
    _trayId = [trayId copy];
    _actionId = [actionId copy];
  }
  return self;
}

- (void)dealloc {
  [_trayId release];
  [_actionId release];
  [super dealloc];
}

- (void)performAction:(id)sender {
  (void)sender;
  moui_macos_tray_emit(_trayId, 3, _actionId);
}
@end

@interface MouiMacosTrayMenuDelegate : NSObject <NSMenuDelegate> {
  NSString *_trayId;
}
- (instancetype)initWithTrayId:(NSString *)trayId;
- (void)menuWillOpen:(NSMenu *)menu;
@end

@implementation MouiMacosTrayMenuDelegate
- (instancetype)initWithTrayId:(NSString *)trayId {
  self = [super init];
  if (self != nil) {
    _trayId = [trayId copy];
  }
  return self;
}

- (void)dealloc {
  [_trayId release];
  [super dealloc];
}

- (void)menuWillOpen:(NSMenu *)menu {
  (void)menu;
  moui_macos_tray_emit(_trayId, 2, nil);
}
@end

@interface MouiMacosTrayEntry : NSObject {
@public
  NSStatusItem *_statusItem;
  NSMenu *_menu;
  MouiMacosTrayMenuDelegate *_menuDelegate;
  NSMutableArray *_menuTargets;
  NSString *_trayId;
  BOOL _hasActions;
}
- (void)activateTray:(id)sender;
- (void)applyId:(NSString *)trayId
           label:(NSString *)label
         tooltip:(NSString *)tooltip
            icon:(NSString *)icon
       actionIds:(NSArray<NSString *> *)actionIds
     actionLabels:(NSArray<NSString *> *)actionLabels;
- (void)teardown;
@end

@implementation MouiMacosTrayEntry
- (instancetype)initWithTrayId:(NSString *)trayId {
  self = [super init];
  if (self != nil) {
    _trayId = [trayId copy];
    _statusItem =
        [[[NSStatusBar systemStatusBar]
            statusItemWithLength:NSVariableStatusItemLength] retain];
    _menuTargets = [[NSMutableArray alloc] init];
  }
  return self;
}

- (void)dealloc {
  [self teardown];
  [_trayId release];
  [_menuTargets release];
  [super dealloc];
}

- (void)activateTray:(id)sender {
  (void)sender;
  if (!_hasActions) {
    moui_macos_tray_emit(_trayId, 0, nil);
  }
}

- (void)teardown {
  if (_statusItem != nil) {
    _statusItem.menu = nil;
    [[NSStatusBar systemStatusBar] removeStatusItem:_statusItem];
    [_statusItem release];
    _statusItem = nil;
  }
  if (_menu != nil) {
    _menu.delegate = nil;
    [_menu release];
    _menu = nil;
  }
  [_menuDelegate release];
  _menuDelegate = nil;
  [_menuTargets removeAllObjects];
}

- (void)applyId:(NSString *)trayId
           label:(NSString *)label
         tooltip:(NSString *)tooltip
            icon:(NSString *)icon
       actionIds:(NSArray<NSString *> *)actionIds
     actionLabels:(NSArray<NSString *> *)actionLabels {
  if (_statusItem == nil) {
    _statusItem =
        [[[NSStatusBar systemStatusBar]
            statusItemWithLength:NSVariableStatusItemLength] retain];
  }
  NSStatusBarButton *button = _statusItem.button;
  button.accessibilityLabel = label;
  NSString *tip = tooltip.length > 0 ? tooltip : label;
  button.toolTip = tip;
  NSImage *image = nil;
  if (icon.length > 0 && [icon isAbsolutePath]) {
    image = [[NSImage alloc] initWithContentsOfFile:icon];
  }
  if (image != nil) {
    button.image = image;
    button.title = @"";
    [image release];
  } else {
    button.image = nil;
    button.title = label;
  }
  BOOL hasActions = actionIds.count > 0;
  _hasActions = hasActions;
  if (_menu != nil) {
    _menu.delegate = nil;
    [_menu release];
    _menu = nil;
  }
  [_menuDelegate release];
  _menuDelegate = nil;
  [_menuTargets removeAllObjects];
  if (hasActions) {
    _menu = [[NSMenu alloc] initWithTitle:@""];
    [_menu setAutoenablesItems:NO];
    _menuDelegate = [[MouiMacosTrayMenuDelegate alloc] initWithTrayId:_trayId];
    _menu.delegate = _menuDelegate;
    for (NSUInteger index = 0; index < actionIds.count; index++) {
      NSString *actionId = [actionIds objectAtIndex:index];
      NSString *actionLabel = [actionLabels objectAtIndex:index];
      MouiMacosTrayActionTarget *target =
          [[MouiMacosTrayActionTarget alloc] initWithTrayId:_trayId
                                                   actionId:actionId];
      [_menuTargets addObject:target];
      NSMenuItem *item =
          [[NSMenuItem alloc] initWithTitle:actionLabel
                                    action:@selector(performAction:)
                             keyEquivalent:@""];
      item.target = target;
      [_menu addItem:item];
      [item release];
      [target release];
    }
    _statusItem.menu = _menu;
    button.target = nil;
    button.action = nil;
  } else {
    _statusItem.menu = nil;
    button.target = self;
    button.action = @selector(activateTray:);
  }
}
@end

static NSMutableDictionary<NSString *, MouiMacosTrayEntry *> *g_moui_trays = nil;

static BOOL moui_tray_read_i32(const uint8_t **cursor, const uint8_t *end,
                               int32_t *value) {
  if ((size_t)(end - *cursor) < sizeof(int32_t)) {
    return NO;
  }
  memcpy(value, *cursor, sizeof(int32_t));
  *cursor += sizeof(int32_t);
  return YES;
}

static BOOL moui_tray_read_string(const uint8_t **cursor, const uint8_t *end,
                                  NSString **value) {
  int32_t length = 0;
  if (!moui_tray_read_i32(cursor, end, &length) || length < 0 ||
      (size_t)(end - *cursor) < (size_t)length) {
    return NO;
  }
  NSData *data = [NSData dataWithBytes:*cursor length:(NSUInteger)length];
  NSString *string = [[NSString alloc] initWithData:data
                                           encoding:NSUTF8StringEncoding];
  if (string == nil) {
    return NO;
  }
  *cursor += length;
  *value = string;
  return YES;
}

static void moui_macos_tray_apply(moonbit_bytes_t tray_id_bytes,
                                  moonbit_bytes_t label_bytes,
                                  moonbit_bytes_t tooltip_bytes,
                                  moonbit_bytes_t actions_blob,
                                  moonbit_bytes_t icon_bytes) {
  @autoreleasepool {
    NSString *trayId = moui_tray_string(tray_id_bytes);
    NSString *label = moui_tray_string(label_bytes);
    NSString *tooltip = moui_tray_string(tooltip_bytes);
    NSString *icon = moui_tray_string(icon_bytes);
    NSMutableArray<NSString *> *actionIds = [[NSMutableArray alloc] init];
    NSMutableArray<NSString *> *actionLabels = [[NSMutableArray alloc] init];
    const uint8_t *cursor = (const uint8_t *)actions_blob;
    const uint8_t *end = cursor + (int32_t)Moonbit_array_length(actions_blob);
    while (cursor < end) {
      NSString *actionId = nil;
      NSString *actionLabel = nil;
      if (!moui_tray_read_string(&cursor, end, &actionId) ||
          !moui_tray_read_string(&cursor, end, &actionLabel)) {
        break;
      }
      [actionIds addObject:actionId];
      [actionLabels addObject:actionLabel];
      [actionId release];
      [actionLabel release];
    }
    if (g_moui_trays == nil) {
      g_moui_trays = [[NSMutableDictionary alloc] init];
    }
    MouiMacosTrayEntry *entry = [g_moui_trays objectForKey:trayId];
    if (entry == nil) {
      entry = [[MouiMacosTrayEntry alloc] initWithTrayId:trayId];
      [g_moui_trays setObject:entry forKey:trayId];
      [entry release];
    }
    [entry applyId:trayId
             label:label
           tooltip:tooltip
              icon:icon
         actionIds:actionIds
       actionLabels:actionLabels];
    [actionIds release];
    [actionLabels release];
  }
}

int32_t moui_macos_tray_set(moonbit_bytes_t tray_id,
                            moonbit_bytes_t label,
                            moonbit_bytes_t tooltip,
                            moonbit_bytes_t actions_blob,
                            moonbit_bytes_t icon) {
  @autoreleasepool {
    if (NSApp == nil) {
      return MOUI_MACOS_TRAY_UNAVAILABLE;
    }
    if (Moonbit_array_length(tray_id) <= 0 || Moonbit_array_length(label) <= 0) {
      return MOUI_MACOS_TRAY_FAILED;
    }
    if ([NSThread isMainThread]) {
      moui_macos_tray_apply(tray_id, label, tooltip, actions_blob, icon);
    } else {
      dispatch_sync(dispatch_get_main_queue(), ^{
        moui_macos_tray_apply(tray_id, label, tooltip, actions_blob, icon);
      });
    }
    return MOUI_MACOS_TRAY_OK;
  }
}

int32_t moui_macos_tray_remove(moonbit_bytes_t tray_id) {
  @autoreleasepool {
    NSString *trayId = moui_tray_string(tray_id);
    if (trayId.length == 0) {
      return MOUI_MACOS_TRAY_FAILED;
    }
    if (g_moui_trays == nil) {
      return MOUI_MACOS_TRAY_OK;
    }
    if ([NSThread isMainThread]) {
      MouiMacosTrayEntry *entry = [g_moui_trays objectForKey:trayId];
      if (entry != nil) {
        [entry teardown];
        [g_moui_trays removeObjectForKey:trayId];
      }
    } else {
      dispatch_sync(dispatch_get_main_queue(), ^{
        MouiMacosTrayEntry *entry = [g_moui_trays objectForKey:trayId];
        if (entry != nil) {
          [entry teardown];
          [g_moui_trays removeObjectForKey:trayId];
        }
      });
    }
    return MOUI_MACOS_TRAY_OK;
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_tray_events_install(
    moui_macos_tray_event_trampoline_t trampoline, void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return MOUI_MACOS_TRAY_UNAVAILABLE;
  }
  if (g_moui_tray_event_closure != NULL) {
    moonbit_decref(g_moui_tray_event_closure);
  }
  g_moui_tray_event_trampoline = trampoline;
  g_moui_tray_event_closure = closure;
  moonbit_incref(closure);
  return MOUI_MACOS_TRAY_OK;
}
