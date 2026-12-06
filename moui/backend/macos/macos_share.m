#import <AppKit/AppKit.h>
#import <moonbit.h>
#import <stdint.h>

// Native result codes shared with `dispatch_macos_platform_channel`.
enum {
  MOUI_MACOS_SHARE_OK = 1,
  MOUI_MACOS_SHARE_FAILED = 0,
  MOUI_MACOS_SHARE_UNAVAILABLE = -2,
  MOUI_MACOS_SHARE_INVALID_URL = -3,
  MOUI_MACOS_SHARE_NO_ITEMS = -4,
};

@class MouiMacosShareSession;

static NSString *moui_share_string(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return @"";
  }
  NSString *string = [[NSString alloc] initWithBytes:(const void *)bytes
                                             length:(NSUInteger)len
                                           encoding:NSUTF8StringEncoding];
  return string != nil ? [string autorelease] : @"";
}

static NSMutableSet<MouiMacosShareSession *> *g_moui_share_sessions = nil;

@interface MouiMacosShareDelegate : NSObject <NSSharingServicePickerDelegate> {
@public
  MouiMacosShareSession *_session;
}
@end

@interface MouiMacosShareSession : NSObject {
@public
  NSSharingServicePicker *_picker;
  MouiMacosShareDelegate *_delegate;
  BOOL _active;
}
- (instancetype)initWithPicker:(NSSharingServicePicker *)picker;
- (void)cleanup;
@end

@implementation MouiMacosShareDelegate
- (void)sharingServicePicker:(NSSharingServicePicker *)picker
      didChooseSharingService:(NSSharingService *)service {
  (void)service;
  // The delegate is weak on NSSharingServicePicker. Detach it before the
  // deferred session cleanup releases this object.
  picker.delegate = nil;
  if (_session != nil && _session->_active) {
    _session->_active = NO;
    [_session performSelector:@selector(cleanup) withObject:nil afterDelay:0];
  }
}
@end

@implementation MouiMacosShareSession
- (instancetype)initWithPicker:(NSSharingServicePicker *)picker {
  self = [super init];
  if (self != nil) {
    _picker = [picker retain];
    _delegate = [[MouiMacosShareDelegate alloc] init];
    _delegate->_session = self;
    _active = YES;
  }
  return self;
}

- (void)cleanup {
  [self retain];
  if (_picker != nil) {
    _picker.delegate = nil;
    [_picker release];
    _picker = nil;
  }
  [_delegate release];
  _delegate = nil;
  [g_moui_share_sessions removeObject:self];
  [self release];
}

- (void)dealloc {
  if (_picker != nil) {
    _picker.delegate = nil;
    [_picker release];
    _picker = nil;
  }
  [_delegate release];
  _delegate = nil;
  [super dealloc];
}
@end

static NSWindow *moui_share_anchor_window(void) {
  NSApplication *application = [NSApplication sharedApplication];
  if (application == nil) {
    return nil;
  }
  NSWindow *window = application.keyWindow;
  if (window == nil) {
    window = application.mainWindow;
  }
  if (window == nil || !window.isVisible || window.contentView == nil) {
    return nil;
  }
  return window;
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_share_open(moonbit_bytes_t title,
                              moonbit_bytes_t text,
                              moonbit_bytes_t url) {
  @autoreleasepool {
    if (![NSThread isMainThread]) {
      return MOUI_MACOS_SHARE_UNAVAILABLE;
    }
    NSWindow *window = moui_share_anchor_window();
    if (window == nil) {
      return MOUI_MACOS_SHARE_UNAVAILABLE;
    }
    NSString *title_string = moui_share_string(title);
    NSString *text_string = moui_share_string(text);
    NSString *url_string = moui_share_string(url);
    NSMutableArray *items = [NSMutableArray array];
    NSCharacterSet *whitespace =
        [NSCharacterSet whitespaceAndNewlineCharacterSet];
    if ([title_string stringByTrimmingCharactersInSet:whitespace].length > 0) {
      [items addObject:title_string];
    }
    if ([text_string stringByTrimmingCharactersInSet:whitespace].length > 0) {
      [items addObject:text_string];
    }
    if (url_string.length > 0) {
      NSURL *ns_url = [NSURL URLWithString:url_string];
      if (ns_url == nil || ns_url.scheme.length == 0) {
        return MOUI_MACOS_SHARE_INVALID_URL;
      }
      [items addObject:ns_url];
    }
    if (items.count == 0) {
      return MOUI_MACOS_SHARE_NO_ITEMS;
    }
    NSSharingServicePicker *picker =
        [[NSSharingServicePicker alloc] initWithItems:items];
    if (picker == nil) {
      return MOUI_MACOS_SHARE_FAILED;
    }
    MouiMacosShareSession *session =
        [[MouiMacosShareSession alloc] initWithPicker:picker];
    [picker release];
    picker.delegate = session->_delegate;
    if (g_moui_share_sessions == nil) {
      g_moui_share_sessions = [[NSMutableSet alloc] init];
    }
    [g_moui_share_sessions addObject:session];
    NSView *anchor = window.contentView;
    NSRect bounds = anchor.bounds;
    NSRect anchor_rect =
        NSMakeRect(NSMidX(bounds), NSMidY(bounds), 1.0, 1.0);
    [picker showRelativeToRect:anchor_rect
                       ofView:anchor
                preferredEdge:NSMaxYEdge];
    [session release];
    return MOUI_MACOS_SHARE_OK;
  }
}
