#import <AppKit/AppKit.h>
#import <moonbit.h>
#import <stdint.h>

// Native result codes shared with `dispatch_macos_platform_channel`.
enum {
  MOUI_MACOS_PRINT_OK = 1,
  MOUI_MACOS_PRINT_FAILED = 0,
  MOUI_MACOS_PRINT_UNAVAILABLE = -2,
};

@class MouiMacosPrintSession;

static NSString *moui_print_string(moonbit_bytes_t bytes) {
  int32_t len = (int32_t)Moonbit_array_length(bytes);
  if (len <= 0) {
    return @"";
  }
  NSString *string = [[NSString alloc] initWithBytes:(const void *)bytes
                                             length:(NSUInteger)len
                                           encoding:NSUTF8StringEncoding];
  return string != nil ? [string autorelease] : @"";
}

static NSMutableSet<MouiMacosPrintSession *> *g_moui_print_sessions = nil;

@interface MouiMacosPrintDelegate : NSObject {
@public
  MouiMacosPrintSession *_session;
}
- (void)printOperationDidRun:(NSPrintOperation *)printOperation
                     success:(BOOL)success
                 contextInfo:(void *)contextInfo;
@end

@interface MouiMacosPrintSession : NSObject {
@public
  NSPrintOperation *_operation;
  NSTextView *_textView;
  MouiMacosPrintDelegate *_delegate;
  BOOL _active;
}
- (instancetype)initWithOperation:(NSPrintOperation *)operation
                         textView:(NSTextView *)textView;
- (void)cleanup;
@end

@implementation MouiMacosPrintDelegate
- (void)printOperationDidRun:(NSPrintOperation *)printOperation
                     success:(BOOL)success
                 contextInfo:(void *)contextInfo {
  (void)printOperation;
  (void)success;
  (void)contextInfo;
  if (_session != nil && _session->_active) {
    _session->_active = NO;
    // Defer cleanup until this delegate callback returns.
    [_session performSelector:@selector(cleanup) withObject:nil afterDelay:0];
  }
}
@end

@implementation MouiMacosPrintSession
- (instancetype)initWithOperation:(NSPrintOperation *)operation
                         textView:(NSTextView *)textView {
  self = [super init];
  if (self != nil) {
    _operation = [operation retain];
    _textView = [textView retain];
    _delegate = [[MouiMacosPrintDelegate alloc] init];
    _delegate->_session = self;
    _active = YES;
  }
  return self;
}

- (void)cleanup {
  [self retain];
  [_operation release];
  _operation = nil;
  [_textView release];
  _textView = nil;
  [_delegate release];
  _delegate = nil;
  [g_moui_print_sessions removeObject:self];
  [self release];
}

- (void)dealloc {
  [_operation release];
  [_textView release];
  [_delegate release];
  [super dealloc];
}
@end

static NSWindow *moui_print_anchor_window(void) {
  NSApplication *application = NSApp;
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
int32_t moui_macos_print_text(moonbit_bytes_t title_bytes,
                              moonbit_bytes_t text_bytes) {
  @autoreleasepool {
    if (![NSThread isMainThread]) {
      return MOUI_MACOS_PRINT_UNAVAILABLE;
    }
    NSWindow *window = moui_print_anchor_window();
    if (window == nil) {
      return MOUI_MACOS_PRINT_UNAVAILABLE;
    }
    NSString *title = moui_print_string(title_bytes);
    NSString *text = moui_print_string(text_bytes);
    if ([text stringByTrimmingCharactersInSet:
                  [NSCharacterSet whitespaceAndNewlineCharacterSet]]
            .length == 0) {
      return MOUI_MACOS_PRINT_FAILED;
    }
    NSPrintInfo *info = [[NSPrintInfo sharedPrintInfo] copy];
    if (info == nil) {
      return MOUI_MACOS_PRINT_FAILED;
    }
    [info setLeftMargin:36.0];
    [info setRightMargin:36.0];
    [info setTopMargin:36.0];
    [info setBottomMargin:36.0];
    NSRect imageable = [info imageablePageBounds];
    CGFloat page_width = imageable.size.width;
    CGFloat page_height = imageable.size.height;
    if (page_width <= 0.0 || page_height <= 0.0) {
      [info release];
      return MOUI_MACOS_PRINT_FAILED;
    }
    NSTextView *text_view =
        [[NSTextView alloc] initWithFrame:NSMakeRect(0.0, 0.0, page_width,
                                                     page_height)];
    if (text_view == nil) {
      [info release];
      return MOUI_MACOS_PRINT_FAILED;
    }
    NSMutableParagraphStyle *paragraph =
        [[NSMutableParagraphStyle alloc] init];
    [paragraph setLineBreakMode:NSLineBreakByWordWrapping];
    [text_view setDefaultParagraphStyle:paragraph];
    [paragraph release];
    [text_view setMinSize:NSMakeSize(page_width, page_height)];
    [text_view setMaxSize:NSMakeSize(page_width, CGFLOAT_MAX)];
    [text_view setVerticallyResizable:YES];
    [text_view setHorizontallyResizable:NO];
    [text_view setAutoresizingMask:NSViewWidthSizable];
    [[text_view textContainer] setContainerSize:
                           NSMakeSize(page_width, CGFLOAT_MAX)];
    [[text_view textContainer] setWidthTracksTextView:YES];
    [text_view setRichText:NO];
    [text_view setEditable:NO];
    [text_view setSelectable:NO];
    [text_view setUsesFindPanel:NO];
    [text_view setUsesRuler:NO];
    [text_view setDrawsBackground:YES];
    [text_view setBackgroundColor:[NSColor whiteColor]];
    [text_view setTextColor:[NSColor blackColor]];
    [text_view setFont:[NSFont systemFontOfSize:12.0]];
    [text_view setString:text];
    NSPrintOperation *operation =
        [NSPrintOperation printOperationWithView:text_view printInfo:info];
    [info release];
    if (operation == nil) {
      [text_view release];
      return MOUI_MACOS_PRINT_FAILED;
    }
    [operation setJobTitle:title.length > 0 ? title : @"MoUI Print"];
    [operation setShowsPrintPanel:YES];
    [operation setShowsProgressPanel:YES];
    MouiMacosPrintSession *session =
        [[MouiMacosPrintSession alloc] initWithOperation:operation
                                                textView:text_view];
    [text_view release];
    if (session == nil) {
      return MOUI_MACOS_PRINT_FAILED;
    }
    if (g_moui_print_sessions == nil) {
      g_moui_print_sessions = [[NSMutableSet alloc] init];
    }
    [g_moui_print_sessions addObject:session];
    @try {
      [operation runOperationModalForWindow:window
                                  delegate:session->_delegate
                            didRunSelector:
                                @selector(printOperationDidRun:
                                          success:contextInfo:)
                               contextInfo:NULL];
    } @catch (NSException *exception) {
      (void)exception;
      session->_active = NO;
      [session performSelector:@selector(cleanup)
                    withObject:nil
                    afterDelay:0];
      [session release];
      return MOUI_MACOS_PRINT_FAILED;
    }
    [session release];
    return MOUI_MACOS_PRINT_OK;
  }
}
