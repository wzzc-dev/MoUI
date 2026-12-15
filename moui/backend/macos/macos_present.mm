#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOSurface/IOSurface.h>
#import <QuartzCore/QuartzCore.h>
#import <dispatch/dispatch.h>
#import <moonbit.h>
#import <objc/runtime.h>
#import <stdint.h>

@interface NSView (MOUIOverlayStateKey)
- (BOOL)mouiOverlayActive;
- (NSValue *)mouiOverlayRect;
@end

@interface NSView (MOUIDragRegionKey)
- (NSValue *)mouiDragRegion;
@end

static BOOL moui_host_presenter_overlay_contains(NSView *view, NSPoint point) {
  NSView *parent = view.superview;
  NSNumber *active = objc_getAssociatedObject(view, @selector(mouiOverlayActive));
  NSValue *value = objc_getAssociatedObject(parent, @selector(mouiOverlayRect));
  if (!active.boolValue || value == nil || parent == nil) {
    return NO;
  }
  // `hitTest:` supplies presenter-local coordinates, while the runtime stores
  // overlay bounds in the parent content-view coordinate space.
  NSPoint parent_point = [view convertPoint:point toView:parent];
  return NSPointInRect(parent_point, value.rectValue);
}

// The window-drag region is stored on the presenter's parent (the window
// content view) as a rect in that parent's top-left ("MoUI logical") space,
// exactly like `mouiOverlayRect`.  `local_point` is supplied in the presenter's
// own bottom-left AppKit coordinate system, which is what both `mouseDown:`
// (`convertPoint:fromView:nil`) and `hitTest:` (`convertPoint:fromView:`) hand
// us once normalized through the parent.  Routing through the parent keeps the
// two callers on one code path: AppKit documents `hitTest:` points as living in
// the *superview's* space, while mouse events arrive in *window* space, and the
// parent content view converts either into its own space.  An unset, empty, or
// non-positive region reports NO so the presenter behaves exactly as before.
static BOOL moui_host_presenter_drag_region_contains(NSView *view,
                                                     NSPoint local_point) {
  NSView *parent = view.superview;
  if (parent == nil) {
    return NO;
  }
  NSValue *value = objc_getAssociatedObject(parent, @selector(mouiDragRegion));
  if (value == nil) {
    return NO;
  }
  NSRect region = value.rectValue;
  if (region.size.width <= 0.0 || region.size.height <= 0.0) {
    return NO;
  }
  // Presenter-local (bottom-left) -> parent content-view space.
  NSPoint parent_point = [view convertPoint:local_point toView:parent];
  // MoUI logical coordinates are top-left; AppKit's default content view is
  // bottom-left.  `MBWContentView` is flipped (top-left), so only flip when the
  // parent is not, keeping this correct for either host content view.
  if (!parent.isFlipped) {
    parent_point.y = NSHeight(parent.bounds) - parent_point.y;
  }
  return NSPointInRect(parent_point, region);
}

// Presenters decline every hit unless a drag region claims the point, so a
// click inside the region must be routed back to the presenter for
// `mouseDown:` to fire at all.
static NSView *moui_host_presenter_hit_test(NSView *view, NSPoint point) {
  NSPoint local_point = [view convertPoint:point fromView:view.superview];
  if (moui_host_presenter_drag_region_contains(view, local_point)) {
    return view;
  }
  return moui_host_presenter_overlay_contains(view, point) ? view.superview : nil;
}

// The CPU presenter used to be an NSImageView whose `image` property was
// replaced for every frame.  AppKit invalidates the old image layer before it
// has displayed the new one; a sidebar/editor scroll can therefore expose the
// clear window background for one or more compositing transactions.  Keep this
// as a plain layer-backed view and replace the layer contents atomically.
//
// Frames are handed to Core Animation as `IOSurface`s, double buffered on the
// view: assigning a fresh `CGImage` per frame makes CA convert and upload a
// multi-megabyte texture on the AppKit thread (measured at ~10 ms for a
// 1600x1000 raster frame at 2x), while an IOSurface is sampled from shared
// memory with no copy.  The pair lives on the view rather than in a static so
// two windows can never scribble over each other's presented frame.
@interface MOUIHostPixelImageView : NSView {
  id _presentedContents;
  IOSurfaceRef _presentSurfaces[2];
  int32_t _presentSurfaceWidth;
  int32_t _presentSurfaceHeight;
  int _presentSurfaceSlot;
  IOSurfaceRef _residentSurface;
  int32_t _residentSurfaceWidth;
  int32_t _residentSurfaceHeight;
  BOOL _residentHasFullFrame;
  BOOL _residentPurged;
  CFTimeInterval _lastPresentTime;
  dispatch_source_t _idleTimer;
}
- (id)presentedContents;
- (void)setPresentedContents:(id)contents;
- (IOSurfaceRef)presentSurfaceForWidth:(int32_t)width
                                height:(int32_t)height;
- (IOSurfaceRef)residentSurfaceForWidth:(int32_t)width
                                height:(int32_t)height;
- (BOOL)seedResidentFromLastFullFrameWidth:(int32_t)width
                                   height:(int32_t)height;
- (IOSurfaceRef)readyResidentSurfaceForWidth:(int32_t)width
                                      height:(int32_t)height;
- (void)noteFullFramePresented;
- (void)notePartialFramePresented;
- (void)purgeResidentIfIdle;
@end

@implementation MOUIHostPixelImageView

- (instancetype)initWithFrame:(NSRect)frameRect {
  self = [super initWithFrame:frameRect];
  if (self == nil) {
    return nil;
  }
  _idleTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                      dispatch_get_main_queue());
  if (_idleTimer != NULL) {
    __unsafe_unretained MOUIHostPixelImageView *view = self;
    dispatch_source_set_event_handler(_idleTimer, ^{
      [view purgeResidentIfIdle];
    });
    dispatch_source_set_timer(
        _idleTimer, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC),
        100 * NSEC_PER_MSEC, 25 * NSEC_PER_MSEC);
    dispatch_resume(_idleTimer);
  }
  return self;
}

- (id)presentedContents {
  return _presentedContents;
}

- (void)setPresentedContents:(id)contents {
  // Keep an explicit CF retain; this view can outlive the present call while
  // Core Animation performs its next display transaction.
  if (_presentedContents == contents) {
    return;
  }
  if (_presentedContents != NULL) {
    CFRelease((CFTypeRef)_presentedContents);
  }
  _presentedContents =
      contents == NULL ? NULL : (id)CFRetain((CFTypeRef)contents);
}

// Returns the next surface to draw into, allocating or replacing the pair when
// the pixel size changes.  Alternating surfaces gives Core Animation a new
// contents object every frame and keeps the frame it is still displaying from
// being overwritten.
- (IOSurfaceRef)presentSurfaceForWidth:(int32_t)width
                                height:(int32_t)height {
  if (_presentSurfaceWidth != width || _presentSurfaceHeight != height) {
    for (int index = 0; index < 2; index++) {
      if (_presentSurfaces[index] != NULL) {
        CFRelease((CFTypeRef)_presentSurfaces[index]);
        _presentSurfaces[index] = NULL;
      }
    }
    _presentSurfaceSlot = 0;
    _presentSurfaceWidth = width;
    _presentSurfaceHeight = height;
    if (_residentSurface != NULL) {
      uint32_t old_state = 0;
      IOSurfaceSetPurgeable(_residentSurface, kIOSurfacePurgeableNonVolatile,
                            &old_state);
      CFRelease((CFTypeRef)_residentSurface);
      _residentSurface = NULL;
    }
    _residentSurfaceWidth = 0;
    _residentSurfaceHeight = 0;
    _residentHasFullFrame = NO;
    _residentPurged = NO;
  }
  for (int index = 0; index < 2; index++) {
    if (_presentSurfaces[index] == NULL) {
      NSDictionary *properties = @{
        (id)kIOSurfaceWidth: [NSNumber numberWithInt:width],
        (id)kIOSurfaceHeight: [NSNumber numberWithInt:height],
        (id)kIOSurfaceBytesPerElement: [NSNumber numberWithInt:4],
        (id)kIOSurfaceBytesPerRow: [NSNumber numberWithInt:width * 4],
        (id)kIOSurfaceAllocSize: [NSNumber
            numberWithLongLong:(long long)width * (long long)height * 4],
        // 'BGRA' in memory order; the raster surface stores R,G,B,A, so the
        // copy swizzles the red and blue bytes.
        (id)kIOSurfacePixelFormat: [NSNumber numberWithUnsignedInt:0x42475241u],
      };
      _presentSurfaces[index] =
          IOSurfaceCreate((__bridge CFDictionaryRef)properties);
    }
  }
  if (_presentSurfaces[0] == NULL || _presentSurfaces[1] == NULL) {
    return NULL;
  }
  int slot = _presentSurfaceSlot;
  _presentSurfaceSlot = slot ^ 1;
  return _presentSurfaces[slot];
}

- (IOSurfaceRef)residentSurfaceForWidth:(int32_t)width
                                height:(int32_t)height {
  if (_residentSurface != NULL && _residentSurfaceWidth == width &&
      _residentSurfaceHeight == height) {
    return _residentSurface;
  }
  if (_residentSurface != NULL) {
    uint32_t old_state = 0;
    IOSurfaceSetPurgeable(_residentSurface, kIOSurfacePurgeableNonVolatile,
                          &old_state);
    CFRelease((CFTypeRef)_residentSurface);
    _residentSurface = NULL;
  }
  _residentSurfaceWidth = width;
  _residentSurfaceHeight = height;
  _residentHasFullFrame = NO;
  _residentPurged = NO;
  NSDictionary *properties = @{
    (id)kIOSurfaceWidth: [NSNumber numberWithInt:width],
    (id)kIOSurfaceHeight: [NSNumber numberWithInt:height],
    (id)kIOSurfaceBytesPerElement: [NSNumber numberWithInt:4],
    (id)kIOSurfaceBytesPerRow: [NSNumber numberWithInt:width * 4],
    (id)kIOSurfaceAllocSize: [NSNumber
        numberWithLongLong:(long long)width * (long long)height * 4],
    (id)kIOSurfacePixelFormat: [NSNumber numberWithUnsignedInt:0x42475241u],
  };
  _residentSurface =
      IOSurfaceCreate((__bridge CFDictionaryRef)properties);
  return _residentSurface;
}

- (BOOL)seedResidentFromLastFullFrameWidth:(int32_t)width
                                   height:(int32_t)height {
  if (_residentSurface == NULL || _presentedContents == nil) {
    return NO;
  }
  if (CFGetTypeID((CFTypeRef)_presentedContents) != IOSurfaceGetTypeID()) {
    return NO;
  }
  IOSurfaceRef source = (IOSurfaceRef)_presentedContents;
  if (source == _residentSurface ||
      IOSurfaceGetWidth(source) != (size_t)width ||
      IOSurfaceGetHeight(source) != (size_t)height) {
    return NO;
  }
  IOSurfaceLock(source, kIOSurfaceLockReadOnly, NULL);
  IOSurfaceLock(_residentSurface, 0, NULL);
  uint8_t *source_base = (uint8_t *)IOSurfaceGetBaseAddress(source);
  uint8_t *resident_base = (uint8_t *)IOSurfaceGetBaseAddress(_residentSurface);
  size_t source_stride = IOSurfaceGetBytesPerRow(source);
  size_t resident_stride = IOSurfaceGetBytesPerRow(_residentSurface);
  size_t row_bytes = (size_t)width * 4;
  BOOL copied = source_base != NULL && resident_base != NULL &&
                source_stride >= row_bytes && resident_stride >= row_bytes;
  if (copied) {
    for (int32_t row = 0; row < height; row++) {
      memcpy(resident_base + (size_t)row * resident_stride,
             source_base + (size_t)row * source_stride, row_bytes);
    }
  }
  IOSurfaceUnlock(_residentSurface, 0, NULL);
  IOSurfaceUnlock(source, kIOSurfaceLockReadOnly, NULL);
  return copied;
}

- (IOSurfaceRef)readyResidentSurfaceForWidth:(int32_t)width
                                      height:(int32_t)height {
  IOSurfaceRef resident = [self residentSurfaceForWidth:width height:height];
  if (resident == NULL) {
    return NULL;
  }
  uint32_t old_state = 0;
  if (IOSurfaceSetPurgeable(resident, kIOSurfacePurgeableNonVolatile,
                            &old_state) != 0) {
    return NULL;
  }
  BOOL lost = _residentPurged ||
              old_state != kIOSurfacePurgeableNonVolatile;
  _residentPurged = NO;
  if (lost) {
    // A purgeable surface may have discarded its pixels.  The caller must
    // present a full frame before partial writes resume.
    _residentHasFullFrame = NO;
    return NULL;
  }
  if (!_residentHasFullFrame) {
    if (![self seedResidentFromLastFullFrameWidth:width height:height]) {
      return NULL;
    }
    _residentHasFullFrame = YES;
  }
  return resident;
}

- (void)noteFullFramePresented {
  _lastPresentTime = CACurrentMediaTime();
  // The resident surface no longer equals the newly presented frame.  The
  // next partial present seeds it from this complete frame before patching.
  _residentHasFullFrame = NO;
  _residentPurged = NO;
  if (_residentSurface != NULL) {
    // A previous idle/occlusion purge may have marked the resident surface
    // volatile.  The complete frame just presented is enough to reseed it, so
    // make it non-volatile again before the next partial update.
    uint32_t old_state = 0;
    IOSurfaceSetPurgeable(_residentSurface, kIOSurfacePurgeableNonVolatile,
                          &old_state);
  }
}

- (void)notePartialFramePresented {
  _lastPresentTime = CACurrentMediaTime();
  _residentHasFullFrame = YES;
  _residentPurged = NO;
}

- (void)purgeResidentIfIdle {
  if (_residentSurface == NULL || _residentPurged) {
    return;
  }
  BOOL should_purge = NO;
  if (_lastPresentTime > 0.0 &&
      CACurrentMediaTime() - _lastPresentTime >= 0.2) {
    should_purge = YES;
  }
  NSWindow *window = self.window;
  if (window != nil) {
    if (window.isMiniaturized ||
        (window.occlusionState & NSWindowOcclusionStateVisible) == 0) {
      should_purge = YES;
    }
  }
  if (!should_purge) {
    return;
  }
  uint32_t old_state = 0;
  if (IOSurfaceSetPurgeable(_residentSurface, kIOSurfacePurgeableVolatile,
                            &old_state) == 0) {
    _residentPurged = YES;
    _residentHasFullFrame = NO;
  }
}

- (void)dealloc {
  if (_presentedContents != NULL) {
    CFRelease((CFTypeRef)_presentedContents);
  }
  for (int index = 0; index < 2; index++) {
    if (_presentSurfaces[index] != NULL) {
      CFRelease((CFTypeRef)_presentSurfaces[index]);
    }
  }
  if (_residentSurface != NULL) {
    uint32_t old_state = 0;
    IOSurfaceSetPurgeable(_residentSurface, kIOSurfacePurgeableNonVolatile,
                          &old_state);
    CFRelease((CFTypeRef)_residentSurface);
  }
  if (_idleTimer != NULL) {
    dispatch_source_cancel(_idleTimer);
    dispatch_release(_idleTimer);
  }
  [super dealloc];
}

- (BOOL)wantsUpdateLayer {
  return YES;
}

- (void)updateLayer {
  // AppKit may call this after a neighboring view invalidates the window.
  // Re-assert the last frame instead of letting the backing-store display
  // path clear the layer before the next renderer present.
  if (self.presentedContents != nil) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.contents = self.presentedContents;
    [CATransaction commit];
  }
}

- (NSView *)hitTest:(NSPoint)point {
  return moui_host_presenter_hit_test(self, point);
}

// Only a click inside the declared drag region reaches this override (the
// `hitTest:` above returns `self` solely for those points); every other click
// is routed elsewhere by hit testing and normal interaction is unaffected.
// `performWindowDragWithEvent:` needs the live AppKit event, which is exactly
// why this decode lives here and not behind a `WindowRequest` variant.
- (void)mouseDown:(NSEvent *)event {
  NSPoint local_point = [self convertPoint:event.locationInWindow fromView:nil];
  if (moui_host_presenter_drag_region_contains(self, local_point) &&
      self.window != nil) {
    [self.window performWindowDragWithEvent:event];
    return;
  }
  [super mouseDown:event];
}
@end

@interface MOUIHostGpuSurfaceView : NSView
@end

@implementation MOUIHostGpuSurfaceView
- (NSView *)hitTest:(NSPoint)point {
  return moui_host_presenter_hit_test(self, point);
}

- (void)mouseDown:(NSEvent *)event {
  NSPoint local_point = [self convertPoint:event.locationInWindow fromView:nil];
  if (moui_host_presenter_drag_region_contains(self, local_point) &&
      self.window != nil) {
    [self.window performWindowDragWithEvent:event];
    return;
  }
  [super mouseDown:event];
}
@end

static NSString *const kMouiHostPixelImageViewIdentifier =
    @"moui_host_pixel_image_view";
static NSString *const kMouiHostGpuSurfaceViewIdentifier =
    @"moui_host_gpu_surface_view";

static MOUIHostPixelImageView *moui_host_pixel_image_view(NSView *view,
                                                          BOOL create) {
  for (NSView *subview in view.subviews) {
    if ([subview.identifier isEqualToString:kMouiHostPixelImageViewIdentifier] &&
        [subview isKindOfClass:[MOUIHostPixelImageView class]]) {
      return (MOUIHostPixelImageView *)subview;
    }
  }
  if (!create) {
    return nil;
  }
  MOUIHostPixelImageView *image_view =
      [[MOUIHostPixelImageView alloc] initWithFrame:view.bounds];
  image_view.identifier = kMouiHostPixelImageViewIdentifier;
  image_view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  image_view.wantsLayer = YES;
  image_view.layer.opaque = NO;
  image_view.layer.backgroundColor = NSColor.clearColor.CGColor;
  image_view.layer.contentsGravity = kCAGravityResize;
  image_view.layer.needsDisplayOnBoundsChange = NO;
  [view addSubview:image_view positioned:NSWindowAbove relativeTo:nil];
  [image_view release];
  return image_view;
}

// CGImage fallback buffers, double buffered and reused across frames. Only the
// IOSurface-allocation-failure path uses them; a fresh 6.4 MB NSMutableData per
// frame would otherwise cost a page-faulted zero-fill on every present.
static NSMutableData *g_moui_present_buffers[2] = {nil, nil};
static int g_moui_present_buffer_slot = 0;

@interface MOUITestFlippedView : NSView
@end

@implementation MOUITestFlippedView
- (BOOL)isFlipped {
  return YES;
}
@end

// Native NSWindow sheet presenter for the neutral `HostModalSession`
// lifecycle.  The MoonBit `MacosModalPresenter` owns exactly-once/generation
// gating; this controller owns AppKit ordering only: it begins a real sheet
// on the owning window, dismisses through the sheet's own Confirm/Cancel
// controls, and restores the previous key window and first responder in the
// `beginSheet:completionHandler:` completion.
@interface MOUIModalSheetController : NSObject {
  NSWindow *_owner;  // assign, the window retains itself
  NSWindow *_sheet;  // retained until the completion runs
  NSResponder *_previousFirstResponder;  // retained
  NSButton *_confirmButton;  // assign, subview of the sheet
  NSButton *_cancelButton;   // assign, subview of the sheet
  BOOL _ownerWasKey;
  BOOL _completionEmitted;
  BOOL _closeRequested;
  BOOL _suppressCompletion;
}
- (instancetype)initWithOwner:(NSWindow *)owner sheet:(NSWindow *)sheet;
- (NSWindow *)owner;
- (NSWindow *)sheet;
- (BOOL)closeRequested;
- (void)setConfirmButton:(NSButton *)button;
- (void)setCancelButton:(NSButton *)button;
- (NSButton *)confirmButton;
- (NSButton *)cancelButton;
- (void)confirm:(id)sender;
- (void)cancel:(id)sender;
- (void)finishWithCode:(NSInteger)code;
- (void)sheetDidEnd:(NSInteger)response;
- (void)restoreFocusAndLog;
- (void)suppressCompletion;
@end

static MOUIModalSheetController *g_moui_modal_sheet_controller = nil;
static int32_t g_moui_modal_present_count = 0;
static int32_t g_moui_modal_completion_count = 0;
static int32_t g_moui_modal_close_request_count = 0;
static NSInteger g_moui_modal_last_response = 0;
static BOOL g_moui_modal_last_owner_key = NO;
static BOOL g_moui_modal_last_focus_restored = NO;
static BOOL g_moui_modal_last_sheet_visible = NO;

static void moui_modal_evidence_log(NSString *line) {
  NSString *path = [[[NSProcessInfo processInfo] environment]
      objectForKey:@"MOUI_MODAL_SMOKE_LOG"];
  if (path.length == 0) {
    return;
  }
  FILE *file = fopen(path.fileSystemRepresentation, "a");
  if (file == NULL) {
    return;
  }
  fprintf(file, "%s\n", line.UTF8String);
  fclose(file);
}

@implementation MOUIModalSheetController

- (instancetype)initWithOwner:(NSWindow *)owner sheet:(NSWindow *)sheet {
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _owner = owner;
  _sheet = [sheet retain];
  _previousFirstResponder = [owner firstResponder];
  [_previousFirstResponder retain];
  _ownerWasKey = [owner isKeyWindow];
  _completionEmitted = NO;
  _closeRequested = NO;
  return self;
}

- (void)dealloc {
  [_sheet release];
  [_previousFirstResponder release];
  [super dealloc];
}

- (NSWindow *)owner {
  return _owner;
}

- (NSWindow *)sheet {
  return _sheet;
}

- (BOOL)closeRequested {
  return _closeRequested;
}

- (void)suppressCompletion {
  _suppressCompletion = YES;
}

- (void)setConfirmButton:(NSButton *)button {
  _confirmButton = button;
}

- (void)setCancelButton:(NSButton *)button {
  _cancelButton = button;
}

- (NSButton *)confirmButton {
  return _confirmButton;
}

- (NSButton *)cancelButton {
  return _cancelButton;
}

- (void)confirm:(id)sender {
  (void)sender;
  [self finishWithCode:NSModalResponseOK];
}

- (void)cancel:(id)sender {
  (void)sender;
  [self finishWithCode:NSModalResponseCancel];
}

- (void)finishWithCode:(NSInteger)code {
  if (_completionEmitted || _closeRequested) {
    return;
  }
  _closeRequested = YES;
  g_moui_modal_close_request_count++;
  [self.owner endSheet:self.sheet returnCode:code];
}

- (void)sheetDidEnd:(NSInteger)response {
  if (_completionEmitted) {
    return;
  }
  if (_suppressCompletion) {
    if (g_moui_modal_sheet_controller == self) {
      g_moui_modal_sheet_controller = nil;
    }
    [self release];
    return;
  }
  _completionEmitted = YES;
  g_moui_modal_completion_count++;
  g_moui_modal_last_response = response;
  if (g_moui_modal_sheet_controller == self) {
    g_moui_modal_sheet_controller = nil;
  }
  // AppKit finishes its own key-window transition after this block returns,
  // so re-assert the owner as key on the next main-queue turn and record the
  // restoration then.  The smoke drains the run loop before reading it.
  MOUIModalSheetController *keep = [self retain];
  dispatch_async(dispatch_get_main_queue(), ^{
    [keep restoreFocusAndLog];
    [keep release];
  });
  // Balances the alloc in `moui_macos_present_modal_sheet`; the beginSheet
  // completion block and the deferred restore each hold a retain.
  [self release];
}

- (void)restoreFocusAndLog {
  // A sheet dismissed by the user (or by `close`) gives the owner its key
  // status back.  Re-assert only when the owner was key before presenting so
  // an app that deliberately moved key elsewhere keeps that choice.
  if (_owner != nil) {
    if (_ownerWasKey) {
      if (![NSApp isActive]) {
        [NSApp activateIgnoringOtherApps:YES];
      }
      [_owner makeKeyAndOrderFront:nil];
      [_owner makeKeyWindow];
      // AppKit's sheet-dismiss animation may still own key for a few
      // run-loop turns; wait for it instead of reporting a false negative.
      for (int i = 0; i < 40 && ![_owner isKeyWindow]; i++) {
        [[NSRunLoop currentRunLoop]
            runMode:NSDefaultRunLoopMode
            beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        [_owner makeKeyWindow];
      }
    }
    if (_previousFirstResponder != nil) {
      [_owner makeFirstResponder:_previousFirstResponder];
    }
    BOOL ownerKey = [_owner isKeyWindow];
    BOOL responderRestored =
        _previousFirstResponder == nil || [_owner firstResponder] ==
                                                _previousFirstResponder;
    g_moui_modal_last_owner_key = ownerKey;
    g_moui_modal_last_focus_restored = ownerKey && responderRestored;
    moui_modal_evidence_log([NSString
        stringWithFormat:@"sheet-completion count=%d response=%ld "
                         @"owner-key=%d focus-restored=%d app-active=%d",
                         g_moui_modal_completion_count,
                         (long)g_moui_modal_last_response,
                         ownerKey ? 1 : 0,
                         g_moui_modal_last_focus_restored ? 1 : 0,
                         [NSApp isActive] ? 1 : 0]);
  }
}

@end

static NSWindow *moui_modal_owner_window(NSApplication *application) {
  NSWindow *owner = [application keyWindow];
  if (owner == nil) {
    owner = [application mainWindow];
  }
  if (owner == nil) {
    for (NSWindow *window in application.windows) {
      if (window.isVisible) {
        owner = window;
        break;
      }
    }
  }
  return owner;
}

static MOUIModalSheetController *moui_modal_make_controller(
    NSWindow *owner, double width, double height, NSWindow **out_sheet) {
  double sheet_width = width > 160.0 ? width : 360.0;
  double sheet_height = height > 120.0 ? height : 220.0;
  NSWindow *sheet = [[[NSWindow alloc]
      initWithContentRect:NSMakeRect(0.0, 0.0, sheet_width, sheet_height)
                styleMask:NSWindowStyleMaskTitled |
                          NSWindowStyleMaskClosable
                  backing:NSBackingStoreBuffered
                    defer:NO] autorelease];
  sheet.title = @"MoUI Modal Sheet";
  sheet.releasedWhenClosed = NO;
  sheet.contentMinSize = NSMakeSize(260.0, 160.0);
  [sheet setHasShadow:YES];

  NSView *content = [[[NSView alloc]
      initWithFrame:NSMakeRect(0.0, 0.0, sheet_width, sheet_height)] autorelease];
  sheet.contentView = content;

  NSTextField *title = [[[NSTextField alloc]
      initWithFrame:NSMakeRect(24.0, sheet_height - 64.0, sheet_width - 48.0,
                               24.0)] autorelease];
  title.stringValue = @"MoUI host modal sheet";
  title.font = [NSFont boldSystemFontOfSize:15.0];
  title.editable = NO;
  title.bordered = NO;
  title.drawsBackground = NO;
  title.selectable = NO;
  [content addSubview:title];

  NSTextField *message = [[[NSTextField alloc]
      initWithFrame:NSMakeRect(24.0, 42.0, sheet_width - 48.0, 64.0)]
      autorelease];
  message.stringValue =
      @"A real AppKit sheet ordered on the owning window. Confirm dismisses "
      @"with OK; Cancel dismisses with Cancel. Both close the sheet exactly once.";
  message.font = [NSFont systemFontOfSize:12.0];
  message.editable = NO;
  message.bordered = NO;
  message.drawsBackground = NO;
  message.selectable = NO;
  message.lineBreakMode = NSLineBreakByWordWrapping;
  [content addSubview:message];

  NSButton *confirm = [[[NSButton alloc]
      initWithFrame:NSMakeRect(sheet_width - 208.0, 16.0, 92.0, 30.0)]
      autorelease];
  confirm.title = @"Confirm";
  confirm.bezelStyle = NSBezelStyleRounded;
  confirm.keyEquivalent = @"\r";
  [content addSubview:confirm];

  NSButton *cancel = [[[NSButton alloc]
      initWithFrame:NSMakeRect(sheet_width - 108.0, 16.0, 92.0, 30.0)]
      autorelease];
  cancel.title = @"Cancel";
  cancel.bezelStyle = NSBezelStyleRounded;
  cancel.keyEquivalent = @"\33";
  [content addSubview:cancel];

  MOUIModalSheetController *controller = [[MOUIModalSheetController alloc]
      initWithOwner:owner
              sheet:sheet];
  if (controller == nil) {
    *out_sheet = nil;
    return nil;
  }
  [controller setConfirmButton:confirm];
  [controller setCancelButton:cancel];
  confirm.target = controller;
  confirm.action = @selector(confirm:);
  cancel.target = controller;
  cancel.action = @selector(cancel:);
  *out_sheet = sheet;
  return controller;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_present_pixels_to_view(uint64_t raw_view,
                                          int32_t width,
                                          int32_t height,
                                          int32_t row_bytes,
                                          const uint8_t *pixels,
                                          int32_t pixels_len) {
  if (raw_view == 0 || width <= 0 || height <= 0 || row_bytes < width * 4 ||
      pixels == NULL || pixels_len < row_bytes * height) {
    return 1;
  }
  NSView *view = (__bridge NSView *)(void *)raw_view;
  if (view == nil) {
    return 1;
  }
  MOUIHostPixelImageView *image_view = moui_host_pixel_image_view(view, YES);
  if (image_view == nil) {
    return 1;
  }
  // Prefer an IOSurface: Core Animation samples it straight out of shared
  // memory, while a CGImage contents object costs a CPU-side conversion plus
  // texture upload on the AppKit thread at every commit.  The fallback path
  // below stays for hosts where IOSurface allocation fails.
  IOSurfaceRef surface = [image_view presentSurfaceForWidth:width
                                                     height:height];
  id contents = nil;
  CGImageRef image = NULL;
  if (surface != NULL) {
    IOSurfaceLock(surface, 0, NULL);
    uint8_t *base = (uint8_t *)IOSurfaceGetBaseAddress(surface);
    size_t stride = IOSurfaceGetBytesPerRow(surface);
    if (base != NULL && stride >= (size_t)width * 4) {
      if (row_bytes == width * 4 && stride == (size_t)width * 4) {
        const uint32_t *src = (const uint32_t *)pixels;
        uint32_t *dst = (uint32_t *)base;
        size_t count = (size_t)width * (size_t)height;
        for (size_t index = 0; index < count; index++) {
          uint32_t value = src[index];
          // RGBA -> BGRA: swap the red and blue bytes of each pixel.
          dst[index] = (value & 0xFF00FF00u) | ((value & 0x000000FFu) << 16) |
                       ((value >> 16) & 0x000000FFu);
        }
      } else {
        for (int32_t y = 0; y < height; y++) {
          const uint8_t *src_row = pixels + (size_t)y * row_bytes;
          uint32_t *dst_row = (uint32_t *)(base + (size_t)y * stride);
          for (int32_t x = 0; x < width; x++) {
            uint32_t value = *(const uint32_t *)(src_row + (size_t)x * 4);
            dst_row[x] = (value & 0xFF00FF00u) |
                         ((value & 0x000000FFu) << 16) |
                         ((value >> 16) & 0x000000FFu);
          }
        }
      }
      contents = (__bridge id)surface;
    }
    IOSurfaceUnlock(surface, 0, NULL);
  }
  if (contents == nil) {
    NSUInteger needed = (NSUInteger)width * (NSUInteger)height * 4;
    int slot = g_moui_present_buffer_slot;
    g_moui_present_buffer_slot = slot ^ 1;
    NSMutableData *data = g_moui_present_buffers[slot];
    if (data == nil || data.length != needed) {
      [data release];
      data = [[NSMutableData alloc] initWithLength:needed];
      if (data == nil) {
        g_moui_present_buffers[slot] = nil;
        return 1;
      }
      g_moui_present_buffers[slot] = data;
    }
    uint8_t *dst = (uint8_t *)data.mutableBytes;
    if (row_bytes == width * 4) {
      memcpy(dst, pixels, (size_t)needed);
    } else {
      for (int32_t y = 0; y < height; y++) {
        memcpy(dst + (size_t)y * width * 4,
               pixels + (size_t)y * row_bytes,
               (size_t)width * 4);
      }
    }
    CGColorSpaceRef color_space = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider =
        CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    // The raster surface stores RGBA8888 premul bytes (see
    // `ImageInfo::n32_premul` = RGBA8888 in the raster renderer binding).
    // Interpret the buffer as R,G,B,A memory order; reading it as BGRA would
    // swap red and blue in every presented frame (images rendered with the
    // wrong hue on the raster route).
    image = CGImageCreate(width, height, 8, 32, width * 4, color_space,
                          kCGBitmapByteOrder32Big |
                              kCGImageAlphaPremultipliedLast,
                          provider, NULL, false, kCGRenderingIntentDefault);
    if (provider != NULL) CGDataProviderRelease(provider);
    if (color_space != NULL) CGColorSpaceRelease(color_space);
    if (image == NULL) return 1;
    contents = (__bridge id)image;
  }
  // The renderer calls this on the AppKit thread. Disable implicit frame and
  // contents animations so Core Animation never presents an intermediate
  // transparent frame while the sidebar/editor is scrolling.
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  if (!NSEqualRects(image_view.frame, view.bounds)) {
    image_view.frame = view.bounds;
  }
  CGFloat scale = view.window.backingScaleFactor > 0.0
      ? view.window.backingScaleFactor
      : 1.0;
  image_view.layer.contentsScale = scale;
  image_view.presentedContents = contents;
  image_view.layer.contents = image_view.presentedContents;
  [CATransaction commit];
  [image_view noteFullFramePresented];
  if (image != NULL) CGImageRelease(image);
  return 0;
}

static int32_t moui_read_i32le(const uint8_t *bytes) {
  return (int32_t)((uint32_t)bytes[0] | ((uint32_t)bytes[1] << 8) |
                   ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24));
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_present_partial_pixels_to_view(
    uint64_t raw_view, int32_t width, int32_t height,
    const uint8_t *packed_pixels, int32_t packed_len,
    const uint8_t *rect_meta, int32_t rect_meta_len, int32_t rect_count) {
  if (raw_view == 0 || width <= 0 || height <= 0 || rect_count < 0) {
    return 1;
  }
  if (rect_count == 0) {
    return 0;
  }
  if (packed_pixels == NULL || packed_len <= 0 || rect_meta == NULL ||
      rect_meta_len <= 0 ||
      (int64_t)rect_count * 16 != (int64_t)rect_meta_len) {
    return 1;
  }
  NSView *view = (__bridge NSView *)(void *)raw_view;
  if (view == nil) {
    return 1;
  }
  MOUIHostPixelImageView *image_view =
      moui_host_pixel_image_view(view, NO);
  if (image_view == nil) {
    return 1;
  }
  IOSurfaceRef resident = [image_view readyResidentSurfaceForWidth:width
                                                            height:height];
  if (resident == NULL) {
    // No complete resident frame yet, or its pixels were purged.  The caller
    // falls back to the whole-frame presenter, which re-establishes the full
    // image before rectangle updates continue.
    return 1;
  }
  int64_t expected_bytes = 0;
  for (int32_t index = 0; index < rect_count; index++) {
    const uint8_t *meta = rect_meta + (size_t)index * 16;
    int32_t x = moui_read_i32le(meta);
    int32_t y = moui_read_i32le(meta + 4);
    int32_t rect_width = moui_read_i32le(meta + 8);
    int32_t rect_height = moui_read_i32le(meta + 12);
    if (x < 0 || y < 0 || rect_width <= 0 || rect_height <= 0 ||
        x > width - rect_width || y > height - rect_height) {
      return 1;
    }
    int64_t rect_bytes = (int64_t)rect_width * (int64_t)rect_height * 4;
    if (rect_bytes <= 0 || expected_bytes > INT32_MAX - rect_bytes) {
      return 1;
    }
    expected_bytes += rect_bytes;
  }
  if (expected_bytes != (int64_t)packed_len) {
    return 1;
  }
  IOSurfaceLock(resident, 0, NULL);
  uint8_t *base = (uint8_t *)IOSurfaceGetBaseAddress(resident);
  size_t stride = IOSurfaceGetBytesPerRow(resident);
  if (base == NULL || stride < (size_t)width * 4) {
    IOSurfaceUnlock(resident, 0, NULL);
    return 1;
  }
  size_t source_offset = 0;
  for (int32_t index = 0; index < rect_count; index++) {
    const uint8_t *meta = rect_meta + (size_t)index * 16;
    int32_t x = moui_read_i32le(meta);
    int32_t y = moui_read_i32le(meta + 4);
    int32_t rect_width = moui_read_i32le(meta + 8);
    int32_t rect_height = moui_read_i32le(meta + 12);
    size_t row_bytes = (size_t)rect_width * 4;
    for (int32_t row = 0; row < rect_height; row++) {
      const uint8_t *source_row =
          packed_pixels + source_offset + (size_t)row * row_bytes;
      uint8_t *dest_row =
          base + (size_t)(y + row) * stride + (size_t)x * 4;
      for (int32_t column = 0; column < rect_width; column++) {
        uint32_t value =
            *(const uint32_t *)(source_row + (size_t)column * 4);
        *(uint32_t *)(dest_row + (size_t)column * 4) =
            (value & 0xFF00FF00u) | ((value & 0x000000FFu) << 16) |
            ((value >> 16) & 0x000000FFu);
      }
    }
    source_offset += row_bytes * (size_t)rect_height;
  }
  IOSurfaceUnlock(resident, 0, NULL);

  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  if (!NSEqualRects(image_view.frame, view.bounds)) {
    image_view.frame = view.bounds;
  }
  CGFloat scale = view.window.backingScaleFactor > 0.0
      ? view.window.backingScaleFactor
      : 1.0;
  image_view.layer.contentsScale = scale;
  id resident_contents = (__bridge id)resident;
  // Keep one resident contents object.  Clearing the layer first forces Core
  // Animation to sample it again even when the identity did not change.
  image_view.layer.contents = nil;
  image_view.presentedContents = resident_contents;
  image_view.layer.contents = image_view.presentedContents;
  [CATransaction commit];
  [image_view notePartialFramePresented];
  return 0;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_cpu_presenter_stable_layer_test(void) {
  @autoreleasepool {
    NSView *parent = [[[NSView alloc]
        initWithFrame:NSMakeRect(0.0, 0.0, 8.0, 8.0)] autorelease];
    uint8_t pixels_a[8 * 8 * 4];
    uint8_t pixels_b[8 * 8 * 4];
    memset(pixels_a, 0xff, sizeof(pixels_a));
    memset(pixels_b, 0x7f, sizeof(pixels_b));
    uint64_t raw_parent =
        (uint64_t)(uintptr_t)(__bridge void *)parent;
    if (moui_macos_present_pixels_to_view(
            raw_parent, 8, 8, 8 * 4, pixels_a, sizeof(pixels_a)) != 0 ||
        moui_macos_present_pixels_to_view(
            raw_parent, 8, 8, 8 * 4, pixels_b, sizeof(pixels_b)) != 0) {
      return 0;
    }
    MOUIHostPixelImageView *presenter = nil;
    for (NSView *subview in parent.subviews) {
      if ([subview.identifier
              isEqualToString:kMouiHostPixelImageViewIdentifier]) {
        presenter = [subview isKindOfClass:[MOUIHostPixelImageView class]]
            ? (MOUIHostPixelImageView *)subview
            : nil;
        break;
      }
    }
    id latest_contents = presenter.layer.contents;
    // A neighboring scroll view can invalidate the presenter while AppKit is
    // in the middle of a display pass.  Exercise that path explicitly: the
    // layer contents must survive an NSView display/updateLayer callback.
    [presenter setNeedsDisplay:YES];
    [presenter displayIfNeeded];
    // The view must retain the latest contents directly; an NSImageView image
    // swap would reintroduce the transient clear that this test guards.
    return presenter != nil && presenter.layer != nil &&
                   presenter.layer.contents != nil &&
                   presenter.presentedContents != nil &&
                   presenter.layer.contents == latest_contents &&
                   ![presenter isKindOfClass:[NSImageView class]]
               ? 1
               : 0;
  }
}

static void moui_write_i32le(uint8_t *bytes, int32_t value) {
  uint32_t bits = (uint32_t)value;
  bytes[0] = (uint8_t)(bits & 0xFFu);
  bytes[1] = (uint8_t)((bits >> 8) & 0xFFu);
  bytes[2] = (uint8_t)((bits >> 16) & 0xFFu);
  bytes[3] = (uint8_t)((bits >> 24) & 0xFFu);
}

static int32_t moui_host_surface_pixel(IOSurfaceRef surface, int32_t x,
                                       int32_t y, uint32_t *out) {
  if (surface == NULL || out == NULL) {
    return 1;
  }
  IOSurfaceLock(surface, kIOSurfaceLockReadOnly, NULL);
  uint8_t *base = (uint8_t *)IOSurfaceGetBaseAddress(surface);
  size_t stride = IOSurfaceGetBytesPerRow(surface);
  if (base == NULL || stride < (size_t)(x + 1) * 4) {
    IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
    return 1;
  }
  memcpy(out, base + (size_t)y * stride + (size_t)x * 4, sizeof(*out));
  IOSurfaceUnlock(surface, kIOSurfaceLockReadOnly, NULL);
  return 0;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_cpu_presenter_partial_present_test(void) {
  @autoreleasepool {
    NSView *parent = [[[NSView alloc]
        initWithFrame:NSMakeRect(0.0, 0.0, 16.0, 16.0)] autorelease];
    uint64_t raw_parent =
        (uint64_t)(uintptr_t)(__bridge void *)parent;
    uint8_t full[8 * 8 * 4];
    for (size_t index = 0; index < sizeof(full); index += 4) {
      full[index] = 0x10;
      full[index + 1] = 0x20;
      full[index + 2] = 0x30;
      full[index + 3] = 0xff;
    }
    if (moui_macos_present_pixels_to_view(
            raw_parent, 8, 8, 8 * 4, full, sizeof(full)) != 0) {
      return 0;
    }
    MOUIHostPixelImageView *presenter =
        moui_host_pixel_image_view(parent, NO);
    if (presenter == nil || presenter.presentedContents == nil ||
        CFGetTypeID((CFTypeRef)presenter.presentedContents) !=
            IOSurfaceGetTypeID()) {
      return 0;
    }
    uint8_t patch[2 * 2 * 4];
    for (size_t index = 0; index < sizeof(patch); index += 4) {
      patch[index] = 0x40;
      patch[index + 1] = 0x50;
      patch[index + 2] = 0x60;
      patch[index + 3] = 0xff;
    }
    uint8_t meta[16];
    moui_write_i32le(meta, 3);
    moui_write_i32le(meta + 4, 4);
    moui_write_i32le(meta + 8, 2);
    moui_write_i32le(meta + 12, 2);
    if (moui_macos_present_partial_pixels_to_view(
            raw_parent, 8, 8, patch, sizeof(patch), meta, sizeof(meta),
            1) != 0) {
      return 0;
    }
    IOSurfaceRef resident = (IOSurfaceRef)presenter.presentedContents;
    if (presenter.layer.contents != presenter.presentedContents) {
      return 0;
    }
    uint32_t untouched = 0;
    uint32_t updated = 0;
    if (moui_host_surface_pixel(resident, 0, 0, &untouched) != 0 ||
        moui_host_surface_pixel(resident, 4, 5, &updated) != 0 ||
        untouched != 0xff102030u || updated != 0xff405060u) {
      return 0;
    }

    uint32_t old_state = 0;
    if (IOSurfaceSetPurgeable(resident, kIOSurfacePurgeableVolatile,
                              &old_state) != 0) {
      return 0;
    }
    if (moui_macos_present_partial_pixels_to_view(
            raw_parent, 8, 8, patch, sizeof(patch), meta, sizeof(meta),
            1) == 0) {
      return 0;
    }
    if (moui_macos_present_pixels_to_view(
            raw_parent, 8, 8, 8 * 4, full, sizeof(full)) != 0 ||
        moui_macos_present_partial_pixels_to_view(
            raw_parent, 8, 8, patch, sizeof(patch), meta, sizeof(meta),
            1) != 0) {
      return 0;
    }
    resident = (IOSurfaceRef)presenter.presentedContents;
    if (moui_host_surface_pixel(resident, 4, 5, &updated) != 0 ||
        updated != 0xff405060u) {
      return 0;
    }

    uint8_t full16[16 * 16 * 4];
    for (size_t index = 0; index < sizeof(full16); index += 4) {
      full16[index] = 0x70;
      full16[index + 1] = 0x80;
      full16[index + 2] = 0x90;
      full16[index + 3] = 0xff;
    }
    uint8_t meta16[16];
    moui_write_i32le(meta16, 10);
    moui_write_i32le(meta16 + 4, 10);
    moui_write_i32le(meta16 + 8, 2);
    moui_write_i32le(meta16 + 12, 2);
    // A size change with no full frame at the new size cannot seed a resident
    // surface and must ask the caller for a full present.
    if (moui_macos_present_partial_pixels_to_view(
            raw_parent, 16, 16, patch, sizeof(patch), meta16, sizeof(meta16),
            1) == 0) {
      return 0;
    }
    if (moui_macos_present_pixels_to_view(
            raw_parent, 16, 16, 16 * 4, full16, sizeof(full16)) != 0 ||
        moui_macos_present_partial_pixels_to_view(
            raw_parent, 16, 16, patch, sizeof(patch), meta16, sizeof(meta16),
            1) != 0) {
      return 0;
    }
    resident = (IOSurfaceRef)presenter.presentedContents;
    uint32_t resized = 0;
    if (moui_host_surface_pixel(resident, 10, 10, &resized) != 0 ||
        resized != 0xff405060u) {
      return 0;
    }
    return 1;
  }
}

extern "C" MOONBIT_FFI_EXPORT
uint64_t moui_macos_surface_layer_from_view(uint64_t raw_view,
                                            int32_t width,
                                            int32_t height,
                                            double scale_factor) {
  if (raw_view == 0) return 0;
  NSView *view = (__bridge NSView *)(void *)raw_view;
  if (view == nil) return 0;

  MOUIHostGpuSurfaceView *surface_view = nil;
  for (NSView *subview in view.subviews) {
    if ([subview.identifier isEqualToString:kMouiHostGpuSurfaceViewIdentifier] &&
        [subview isKindOfClass:[MOUIHostGpuSurfaceView class]]) {
      surface_view = (MOUIHostGpuSurfaceView *)subview;
      break;
    }
  }
  if (surface_view == nil) {
    surface_view = [[MOUIHostGpuSurfaceView alloc] initWithFrame:view.bounds];
    surface_view.identifier = kMouiHostGpuSurfaceViewIdentifier;
    surface_view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    surface_view.wantsLayer = YES;
    [view addSubview:surface_view positioned:NSWindowAbove relativeTo:nil];
    [surface_view release];
  }
  surface_view.frame = view.bounds;
  surface_view.wantsLayer = YES;
  CAMetalLayer *layer = nil;
  if ([surface_view.layer isKindOfClass:[CAMetalLayer class]]) {
    layer = (CAMetalLayer *)surface_view.layer;
  }
  if (layer == nil) {
    layer = [CAMetalLayer layer];
    layer.name = @"moui_host_surface_layer";
    surface_view.layer = layer;
    surface_view.wantsLayer = YES;
  }

  double resolved_scale = scale_factor > 0.0
      ? scale_factor
      : view.window.backingScaleFactor;
  if (resolved_scale <= 0.0) resolved_scale = 1.0;
  CGRect bounds = surface_view.bounds;
  if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) {
    bounds = CGRectMake(0.0, 0.0,
                        width > 0 ? width / resolved_scale : 1.0,
                        height > 0 ? height / resolved_scale : 1.0);
  }
  layer.frame = bounds;
  layer.bounds = CGRectMake(0.0, 0.0, bounds.size.width, bounds.size.height);
  layer.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
  layer.contentsScale = resolved_scale;
  layer.drawableSize = CGSizeMake(
      width > 0 ? width : bounds.size.width * resolved_scale,
      height > 0 ? height : bounds.size.height * resolved_scale);
  // Full-surface platform-view frames keep this presenter transparent, while
  // modal frames add translucent overlay pixels above the native view.
  layer.opaque = NO;
  layer.backgroundColor = NSColor.clearColor.CGColor;
  return (uint64_t)(uintptr_t)(__bridge void *)layer;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_gpu_surface_presenter_test(void) {
  @autoreleasepool {
    NSView *parent = [[[NSView alloc]
        initWithFrame:NSMakeRect(0.0, 0.0, 32.0, 24.0)] autorelease];
    uint64_t raw_parent =
        (uint64_t)(uintptr_t)(__bridge void *)parent;
    uint64_t raw_layer =
        moui_macos_surface_layer_from_view(raw_parent, 64, 48, 2.0);
    NSView *presenter = nil;
    for (NSView *subview in parent.subviews) {
      if ([subview.identifier
              isEqualToString:kMouiHostGpuSurfaceViewIdentifier]) {
        presenter = subview;
        break;
      }
    }
    if (raw_layer == 0 || presenter == nil ||
        ![presenter isKindOfClass:[MOUIHostGpuSurfaceView class]] ||
        ![presenter.layer isKindOfClass:[CAMetalLayer class]] ||
        presenter.layer.opaque ||
        CGColorGetAlpha(presenter.layer.backgroundColor) != 0.0 ||
        [presenter hitTest:NSMakePoint(1.0, 1.0)] != nil) {
      return 0;
    }
    return raw_layer ==
                   (uint64_t)(uintptr_t)(__bridge void *)presenter.layer
               ? 1
               : 0;
  }
}

extern "C" MOONBIT_FFI_EXPORT
void moui_macos_set_drag_region(uint64_t raw_view, double x, double y, double width,
                                double height) {
  @autoreleasepool {
    if (raw_view == 0) return;
    NSView *view = (__bridge NSView *)(void *)raw_view;
    if (view == nil) return;
    // Stored in the content view's top-left logical space, matching the
    // runtime's `Rect`; the presenter helpers convert into it on demand.  An
    // empty or negative rect clears the region so the presenters fall back to
    // their unmodified hit-testing behavior.
    BOOL empty = width <= 0.0 || height <= 0.0;
    objc_setAssociatedObject(
        view, @selector(mouiDragRegion),
        empty ? nil : [NSValue valueWithRect:NSMakeRect(x, y, width, height)],
        OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
}

extern "C" MOONBIT_FFI_EXPORT
void moui_macos_clear_drag_region(uint64_t raw_view) {
  @autoreleasepool {
    if (raw_view == 0) return;
    NSView *view = (__bridge NSView *)(void *)raw_view;
    if (view == nil) return;
    objc_setAssociatedObject(view, @selector(mouiDragRegion), nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_drag_region_test(void) {
  @autoreleasepool {
    // A flipped parent mirrors `MBWContentView`; the presenter spans it fully.
    NSView *parent = [[[MOUITestFlippedView alloc]
        initWithFrame:NSMakeRect(0.0, 0.0, 200.0, 120.0)] autorelease];
    MOUIHostGpuSurfaceView *gpu =
        [[[MOUIHostGpuSurfaceView alloc]
            initWithFrame:NSMakeRect(0.0, 0.0, 200.0, 120.0)] autorelease];
    MOUIHostPixelImageView *cpu =
        [[[MOUIHostPixelImageView alloc]
            initWithFrame:NSMakeRect(0.0, 0.0, 200.0, 120.0)] autorelease];
    [parent addSubview:gpu];
    [parent addSubview:cpu];
    uint64_t raw_parent = (uint64_t)(uintptr_t)(__bridge void *)parent;
    NSRect strip = NSMakeRect(0.0, 0.0, 200.0, 40.0);

    // No region configured: presenters must keep declining every hit.
    if ([gpu hitTest:NSMakePoint(100.0, 100.0)] != nil ||
        [cpu hitTest:NSMakePoint(100.0, 100.0)] != nil) {
      return 0;
    }
    moui_macos_set_drag_region(raw_parent, strip.origin.x, strip.origin.y,
                               strip.size.width, strip.size.height);
    // Inside the top strip: the presenter itself must claim the hit so that
    // `mouseDown:` can run.  Direct `hitTest:` input is in the parent's space.
    if ([gpu hitTest:NSMakePoint(100.0, 10.0)] != gpu ||
        [cpu hitTest:NSMakePoint(100.0, 10.0)] != cpu) {
      return 0;
    }
    // Outside the strip (and below the presenter's own frame): still declined.
    if ([gpu hitTest:NSMakePoint(100.0, 80.0)] != nil ||
        [cpu hitTest:NSMakePoint(100.0, 80.0)] != nil) {
      return 0;
    }
    // A zero-sized region is treated as unset.
    moui_macos_set_drag_region(raw_parent, 0.0, 0.0, 0.0, 0.0);
    if ([gpu hitTest:NSMakePoint(100.0, 10.0)] != nil ||
        [cpu hitTest:NSMakePoint(100.0, 10.0)] != nil) {
      return 0;
    }
    // Clearing restores the original behavior.
    moui_macos_set_drag_region(raw_parent, strip.origin.x, strip.origin.y,
                               strip.size.width, strip.size.height);
    moui_macos_clear_drag_region(raw_parent);
    if ([gpu hitTest:NSMakePoint(100.0, 10.0)] != nil ||
        [cpu hitTest:NSMakePoint(100.0, 10.0)] != nil) {
      return 0;
    }
    // A null handle must be a safe no-op.
    moui_macos_set_drag_region(0, 0.0, 0.0, 10.0, 10.0);
    moui_macos_clear_drag_region(0);
    return 1;
  }
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_gpu_surface_partial_overlay_hit_test(void) {
  @autoreleasepool {
    NSView *parent = [[[MOUITestFlippedView alloc]
        initWithFrame:NSMakeRect(0.0, 0.0, 100.0, 80.0)] autorelease];
    MOUIHostGpuSurfaceView *presenter =
        [[[MOUIHostGpuSurfaceView alloc]
            initWithFrame:NSMakeRect(10.0, 10.0, 80.0, 60.0)] autorelease];
    [parent addSubview:presenter];
    objc_setAssociatedObject(
        presenter, @selector(mouiOverlayActive), @YES,
        OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(
        parent, @selector(mouiOverlayRect),
        [NSValue valueWithRect:NSMakeRect(12.0, 12.0, 20.0, 20.0)],
        OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The presenter intentionally keeps AppKit's default (bottom-left)
    // coordinate system while its flipped parent uses top-left coordinates.
    // A top-left parent point (12,12) therefore arrives at presenter-local
    // y=58, and convertPoint: must map it back before the bounds check.
    BOOL inside = [presenter hitTest:NSMakePoint(2.0, 58.0)] == parent;
    BOOL outside = [presenter hitTest:NSMakePoint(0.0, 60.0)] == nil;
    BOOL parent_inside = [parent hitTest:NSMakePoint(12.0, 12.0)] == parent;
    return inside && outside && parent_inside ? 1 : 0;
  }
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_present_modal_sheet(double x, double y, double width,
                                       double height) {
  @autoreleasepool {
    // A real bordered NSWindow is ordered as a sheet on the owning window.
    // The MoonBit `MacosModalPresenter` only reports `Accepted` after this
    // call returns 1, and the session stays Pending until then. Headless unit
    // runs (and hosts without a window) report rejection so the presentation
    // transparently falls back to the view-level surface.
    (void)x;
    (void)y;
    NSApplication *application = [NSApplication sharedApplication];
    NSWindow *owner = application == nil ? nil
                                         : moui_modal_owner_window(application);
    if (owner == nil || [owner attachedSheet] != nil ||
        g_moui_modal_sheet_controller != nil) {
      return 0;
    }
    // A sheet is ordered on a key window.  Process-launched smokes (and an
    // app whose window was just shown) may not be frontmost yet, so activate
    // and key the owner before presenting rather than reporting success for a
    // sheet AppKit would attach to a non-key window.
    [application activateIgnoringOtherApps:YES];
    [owner makeKeyAndOrderFront:nil];
    [owner makeKeyWindow];
    [[NSRunLoop currentRunLoop]
        runMode:NSDefaultRunLoopMode
        beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.25]];
    [owner makeKeyWindow];
    NSWindow *sheet = nil;
    MOUIModalSheetController *controller =
        moui_modal_make_controller(owner, width, height, &sheet);
    if (controller == nil || sheet == nil) {
      return 0;
    }
    BOOL owner_was_key = [owner isKeyWindow];
    // `beginSheet:completionHandler:` is the ordering primitive: it attaches
    // the sheet before returning, and the completion fires once when AppKit
    // dismisses it.  Keep the controller alive through that completion.
    g_moui_modal_sheet_controller = controller;
    [owner beginSheet:sheet
        completionHandler:^(NSModalResponse response) {
          [controller sheetDidEnd:response];
        }];
    // `beginSheet:` attaches the sheet before returning. Visibility settles on
    // the next run-loop turn; the smoke drains AppKit and then checks it.
    BOOL presented = [owner attachedSheet] == sheet;
    if (!presented) {
      // AppKit refused (headless session or an already-modal window).  Tear
      // the sheet down without emitting a completion event.
      [controller suppressCompletion];
      if ([owner attachedSheet] == sheet) {
        [owner endSheet:sheet returnCode:NSModalResponseCancel];
      }
      g_moui_modal_sheet_controller = nil;
      return 0;
    }
    g_moui_modal_present_count++;
    g_moui_modal_last_sheet_visible = YES;
    moui_modal_evidence_log([NSString
        stringWithFormat:@"sheet-presented count=%d owner-key=%d app-active=%d "
                         @"policy=%ld key-window=%d",
                         g_moui_modal_present_count, owner_was_key ? 1 : 0,
                         application.isActive ? 1 : 0,
                         (long)application.activationPolicy,
                         [owner isKeyWindow] ? 1 : 0]);
    return 1;
  }
}

extern "C" MOONBIT_FFI_EXPORT
void moui_macos_close_modal_sheet(void) {
  @autoreleasepool {
    // Idempotent: the controller guards duplicate endSheet calls, and the
    // global is cleared by the completion so a later close is a no-op.
    MOUIModalSheetController *controller = g_moui_modal_sheet_controller;
    if (controller == nil) {
      return;
    }
    [controller finishWithCode:NSModalResponseCancel];
  }
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_is_open(void) {
  @autoreleasepool {
    MOUIModalSheetController *controller = g_moui_modal_sheet_controller;
    if (controller == nil) {
      return 0;
    }
    NSWindow *owner = [controller owner];
    NSWindow *sheet = [controller sheet];
    return owner != nil && sheet.isVisible && [owner attachedSheet] == sheet
               ? 1
               : 0;
  }
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_owner_is_key(void) {
  @autoreleasepool {
    MOUIModalSheetController *controller = g_moui_modal_sheet_controller;
    return controller != nil && [[controller owner] isKeyWindow] ? 1 : 0;
  }
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_present_count(void) {
  return g_moui_modal_present_count;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_completion_count(void) {
  return g_moui_modal_completion_count;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_close_request_count(void) {
  return g_moui_modal_close_request_count;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_last_response(void) {
  return (int32_t)g_moui_modal_last_response;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_last_owner_key(void) {
  return g_moui_modal_last_owner_key ? 1 : 0;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_last_focus_restored(void) {
  return g_moui_modal_last_focus_restored ? 1 : 0;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_last_sheet_visible(void) {
  return g_moui_modal_last_sheet_visible ? 1 : 0;
}

extern "C" MOONBIT_FFI_EXPORT
int32_t moui_macos_modal_sheet_click(int32_t confirm) {
  @autoreleasepool {
    MOUIModalSheetController *controller = g_moui_modal_sheet_controller;
    if (controller == nil) {
      return 0;
    }
    NSButton *button =
        confirm ? [controller confirmButton] : [controller cancelButton];
    if (button == nil) {
      return 0;
    }
    // Drive the same target/action a user click reaches.
    [button performClick:nil];
    return 1;
  }
}

extern "C" MOONBIT_FFI_EXPORT
void moui_macos_modal_sheet_drain(double seconds) {
  @autoreleasepool {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([deadline timeIntervalSinceNow] > 0.0) {
      @autoreleasepool {
        [[NSRunLoop currentRunLoop]
            runMode:NSDefaultRunLoopMode
            beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
      }
    }
  }
}
