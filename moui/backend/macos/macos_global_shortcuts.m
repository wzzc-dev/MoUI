#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <dispatch/dispatch.h>
#import <moonbit.h>

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// Native result codes shared with `dispatch_macos_platform_channel`.
enum {
  MOUI_MACOS_GLOBAL_SHORTCUT_OK = 1,
  MOUI_MACOS_GLOBAL_SHORTCUT_CONFLICT = 2,
  MOUI_MACOS_GLOBAL_SHORTCUT_FAILED = 0,
  MOUI_MACOS_GLOBAL_SHORTCUT_UNAVAILABLE = -1,
  MOUI_MACOS_GLOBAL_SHORTCUT_INVALID = -2,
};

static const OSType kMouiGlobalShortcutSignature = 'MoUI';

typedef void (*moui_macos_global_shortcut_event_trampoline_t)(
    void *closure, moonbit_bytes_t shortcut_id);

typedef struct {
  EventHotKeyRef ref;
  UInt32 id;
} MouiMacosGlobalShortcutBinding;

static NSMutableDictionary<NSString *, NSValue *> *g_moui_shortcut_bindings =
    nil;
static NSMutableDictionary<NSNumber *, NSString *> *g_moui_shortcut_ids = nil;
static UInt32 g_moui_next_shortcut_id = 1;
static EventHandlerRef g_moui_shortcut_handler = NULL;
static moui_macos_global_shortcut_event_trampoline_t
    g_moui_shortcut_event_trampoline = NULL;
static void *g_moui_shortcut_event_closure = NULL;

static NSString *moui_shortcut_string(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return @"";
  }
  NSString *string = [[NSString alloc] initWithBytes:(const void *)bytes
                                               length:(NSUInteger)len
                                             encoding:NSUTF8StringEncoding];
  return string != nil ? [string autorelease] : @"";
}

static moonbit_bytes_t moui_shortcut_bytes(NSString *value) {
  if (value == nil || value.length == 0) {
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

static void moui_shortcut_emit(NSString *shortcut_id) {
  if (shortcut_id.length == 0 || g_moui_shortcut_event_trampoline == NULL ||
      g_moui_shortcut_event_closure == NULL) {
    return;
  }
  moonbit_bytes_t id_bytes = moui_shortcut_bytes(shortcut_id);
  g_moui_shortcut_event_trampoline(g_moui_shortcut_event_closure, id_bytes);
  moonbit_decref(id_bytes);
}

static void moui_shortcut_remove_binding_locked(NSString *shortcut_id) {
  NSValue *stored = [g_moui_shortcut_bindings objectForKey:shortcut_id];
  if (stored != nil) {
    MouiMacosGlobalShortcutBinding *binding =
        (MouiMacosGlobalShortcutBinding *)[stored pointerValue];
    if (binding != NULL) {
      if (binding->ref != NULL) {
        UnregisterEventHotKey(binding->ref);
      }
      [g_moui_shortcut_ids removeObjectForKey:@(binding->id)];
      free(binding);
    }
    [g_moui_shortcut_bindings removeObjectForKey:shortcut_id];
  }
}

static OSStatus moui_shortcut_handler(EventHandlerCallRef call_ref,
                                       EventRef event, void *user_data) {
  (void)call_ref;
  (void)user_data;
  EventHotKeyID hot_key_id;
  OSStatus status = GetEventParameter(
      event, kEventParamDirectObject, typeEventHotKeyID, NULL,
      sizeof(hot_key_id), NULL, &hot_key_id);
  if (status == noErr && hot_key_id.signature == kMouiGlobalShortcutSignature) {
    NSString *shortcut_id =
        [g_moui_shortcut_ids objectForKey:@(hot_key_id.id)];
    if (shortcut_id != nil) {
      moui_shortcut_emit(shortcut_id);
    }
  }
  return noErr;
}

static OSStatus moui_shortcut_ensure_handler(void) {
  if (g_moui_shortcut_handler != NULL) {
    return noErr;
  }
  EventTypeSpec types[] = {
      {kEventClassKeyboard, kEventHotKeyPressed},
  };
  EventHandlerUPP handler = NewEventHandlerUPP(moui_shortcut_handler);
  if (handler == NULL) {
    return memFullErr;
  }
  OSStatus status = InstallApplicationEventHandler(
      handler, 1, types, NULL, &g_moui_shortcut_handler);
  if (status != noErr) {
    DisposeEventHandlerUPP(handler);
  }
  return status;
}

static UInt32 moui_shortcut_next_id_locked(void) {
  UInt32 candidate = g_moui_next_shortcut_id++;
  if (candidate == 0) {
    candidate = g_moui_next_shortcut_id++;
  }
  while ([g_moui_shortcut_ids objectForKey:@(candidate)] != nil) {
    candidate = g_moui_next_shortcut_id++;
  }
  return candidate;
}

static UInt32 moui_shortcut_carbon_modifiers(int32_t modifier_mask) {
  UInt32 modifiers = 0;
  if ((modifier_mask & 1) != 0) {
    modifiers |= shiftKey;
  }
  if ((modifier_mask & 2) != 0) {
    modifiers |= controlKey;
  }
  if ((modifier_mask & 4) != 0) {
    modifiers |= optionKey;
  }
  if ((modifier_mask & 8) != 0) {
    modifiers |= cmdKey;
  }
  return modifiers;
}

static int32_t moui_shortcut_register_on_main(NSString *shortcut_id,
                                               int32_t key_code,
                                               int32_t modifier_mask) {
  if (NSApp == nil) {
    return MOUI_MACOS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (shortcut_id.length == 0 || key_code < 0 || key_code > 0xFFFF ||
      modifier_mask == 0) {
    return MOUI_MACOS_GLOBAL_SHORTCUT_INVALID;
  }
  if (moui_shortcut_ensure_handler() != noErr) {
    return MOUI_MACOS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (g_moui_shortcut_bindings == nil) {
    g_moui_shortcut_bindings = [[NSMutableDictionary alloc] init];
  }
  if (g_moui_shortcut_ids == nil) {
    g_moui_shortcut_ids = [[NSMutableDictionary alloc] init];
  }

  // Re-registration replaces the active binding for this id. The old binding
  // is released before the new attempt, so a failed update cannot leave two
  // active bindings or silently restore a stale key.
  moui_shortcut_remove_binding_locked(shortcut_id);

  MouiMacosGlobalShortcutBinding *binding =
      (MouiMacosGlobalShortcutBinding *)calloc(1, sizeof(*binding));
  if (binding == NULL) {
    return MOUI_MACOS_GLOBAL_SHORTCUT_FAILED;
  }
  EventHotKeyID hot_key_id = {
      .signature = kMouiGlobalShortcutSignature,
      .id = moui_shortcut_next_id_locked(),
  };
  OSStatus status = RegisterEventHotKey(
      (UInt32)key_code, moui_shortcut_carbon_modifiers(modifier_mask),
      hot_key_id, GetApplicationEventTarget(), kEventHotKeyExclusive,
      &binding->ref);
  if (status != noErr) {
    free(binding);
    if (status == eventHotKeyExistsErr) {
      return MOUI_MACOS_GLOBAL_SHORTCUT_CONFLICT;
    }
    return MOUI_MACOS_GLOBAL_SHORTCUT_FAILED;
  }
  binding->id = hot_key_id.id;
  [g_moui_shortcut_bindings
      setObject:[NSValue valueWithPointer:binding]
         forKey:[shortcut_id copy]];
  [g_moui_shortcut_ids setObject:[shortcut_id copy] forKey:@(hot_key_id.id)];
  return MOUI_MACOS_GLOBAL_SHORTCUT_OK;
}

static int32_t moui_shortcut_unregister_on_main(NSString *shortcut_id) {
  if (shortcut_id.length == 0) {
    return MOUI_MACOS_GLOBAL_SHORTCUT_INVALID;
  }
  if (g_moui_shortcut_bindings != nil) {
    moui_shortcut_remove_binding_locked(shortcut_id);
  }
  return MOUI_MACOS_GLOBAL_SHORTCUT_OK;
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_global_shortcut_register(moonbit_bytes_t shortcut_id,
                                             int32_t key_code,
                                             int32_t modifier_mask) {
  @autoreleasepool {
    NSString *identifier = moui_shortcut_string(shortcut_id);
    if (identifier.length == 0) {
      return MOUI_MACOS_GLOBAL_SHORTCUT_INVALID;
    }
    if ([NSThread isMainThread]) {
      return moui_shortcut_register_on_main(identifier, key_code,
                                             modifier_mask);
    }
    __block int32_t result = MOUI_MACOS_GLOBAL_SHORTCUT_UNAVAILABLE;
    dispatch_sync(dispatch_get_main_queue(), ^{
      result = moui_shortcut_register_on_main(identifier, key_code,
                                              modifier_mask);
    });
    return result;
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_global_shortcut_unregister(moonbit_bytes_t shortcut_id) {
  @autoreleasepool {
    NSString *identifier = moui_shortcut_string(shortcut_id);
    if (identifier.length == 0) {
      return MOUI_MACOS_GLOBAL_SHORTCUT_INVALID;
    }
    if ([NSThread isMainThread]) {
      return moui_shortcut_unregister_on_main(identifier);
    }
    __block int32_t result = MOUI_MACOS_GLOBAL_SHORTCUT_OK;
    dispatch_sync(dispatch_get_main_queue(), ^{
      result = moui_shortcut_unregister_on_main(identifier);
    });
    return result;
  }
}

// Explicit teardown is useful for probes and tests. Carbon also releases
// registrations when the process exits.
MOONBIT_FFI_EXPORT
int32_t moui_macos_global_shortcut_teardown(void) {
  @autoreleasepool {
    if (g_moui_shortcut_bindings != nil) {
      NSArray<NSString *> *keys = [g_moui_shortcut_bindings allKeys];
      for (NSString *key in keys) {
        moui_shortcut_remove_binding_locked(key);
      }
      [g_moui_shortcut_bindings release];
      g_moui_shortcut_bindings = nil;
    }
    if (g_moui_shortcut_ids != nil) {
      [g_moui_shortcut_ids release];
      g_moui_shortcut_ids = nil;
    }
    if (g_moui_shortcut_handler != NULL) {
      RemoveEventHandler(g_moui_shortcut_handler);
      g_moui_shortcut_handler = NULL;
    }
    return MOUI_MACOS_GLOBAL_SHORTCUT_OK;
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_global_shortcut_events_install(
    moui_macos_global_shortcut_event_trampoline_t trampoline, void *closure) {
  if (trampoline == NULL || closure == NULL) {
    return MOUI_MACOS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  if (![NSThread isMainThread]) {
    return MOUI_MACOS_GLOBAL_SHORTCUT_UNAVAILABLE;
  }
  // `app_environment()` installs this bridge before the window host creates
  // NSApplication. Store the callback now; `moui_shortcut_ensure_handler`
  // runs on the first registration, after GetApplicationEventTarget exists.
  if (g_moui_shortcut_event_closure != NULL) {
    moonbit_decref(g_moui_shortcut_event_closure);
  }
  g_moui_shortcut_event_trampoline = trampoline;
  g_moui_shortcut_event_closure = closure;
  moonbit_incref(closure);
  return MOUI_MACOS_GLOBAL_SHORTCUT_OK;
}
