// macOS async-loop bridge: the AppKit event loop as the MoonBit async
// runtime's external loop (see `macos_async_loop.mbt`).
//
// Two foreign threads reach this file and must never touch MoonBit state:
//  - the async runtime's waiter thread, through `moui_macos_wake_main_loop`
//  - a CVDisplayLink thread, through the frame-clock callback
//
// While a handler is attached, a wake posts an application-defined event so
// the AppKit run loop returns from its wait — the same mechanism the window
// module uses for redraw wakes. Before the window task attaches its app (or
// after the loop exited) there is no run loop to wake, so wakes park on a
// condition variable with a pending flag; a bare signal would be lost if it
// arrived between the runtime's event check and the wait.

#import <AppKit/AppKit.h>
#import <CoreVideo/CoreVideo.h>
#import <dispatch/dispatch.h>
#import <moonbit.h>
#import <pthread.h>
#import <stdatomic.h>
#import <stdint.h>
#import <time.h>

static _Atomic(int32_t) g_attached = 0;

static pthread_mutex_t g_wait_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_wait_cond = PTHREAD_COND_INITIALIZER;
static int g_wake_pending = 0;

// The runtime marks a frame owed from its redraw scheduler; the display link
// turns that mark into at most one wake per refresh, so an idle window never
// wakes on ticks.
static _Atomic(int32_t) g_frame_owed = 0;
static _Atomic(int32_t) g_frame_tick = 0;
static _Atomic(int32_t) g_clock_running = 0;
static CVDisplayLinkRef g_tick_link = NULL;
static uint32_t g_tick_display_id = 0;

// Without a display link (headless host) one refresh is approximated with a
// main-queue timer, which wakes the run loop the same way.
#define MOUI_FRAME_FALLBACK_INTERVAL_MS 8

MOONBIT_FFI_EXPORT
void moui_macos_frame_clock_stop(void);

static void moui_post_wake_event(void) {
  @autoreleasepool {
    NSEvent *event =
        [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                           location:NSMakePoint(0.0, 0.0)
                      modifierFlags:0
                          timestamp:0.0
                       windowNumber:0
                            context:nil
                            subtype:NSEventSubtypeApplicationActivated
                              data1:0
                              data2:0];
    if (event != nil) {
      [NSApp postEvent:event atStart:NO];
    }
  }
}

MOONBIT_FFI_EXPORT
void moui_macos_wake_main_loop(void) {
  if (atomic_load_explicit(&g_attached, memory_order_acquire) != 0) {
    moui_post_wake_event();
    return;
  }
  pthread_mutex_lock(&g_wait_mutex);
  g_wake_pending = 1;
  pthread_cond_signal(&g_wait_cond);
  pthread_mutex_unlock(&g_wait_mutex);
}

MOONBIT_FFI_EXPORT
void moui_macos_loop_set_attached(int32_t attached) {
  atomic_store_explicit(&g_attached, attached != 0, memory_order_release);
}

static void moui_wait_add_ms(struct timespec *deadline, int32_t timeout_ms) {
  clock_gettime(CLOCK_REALTIME, deadline);
  deadline->tv_sec += timeout_ms / 1000;
  deadline->tv_nsec += (long)(timeout_ms % 1000) * 1000000L;
  if (deadline->tv_nsec >= 1000000000L) {
    deadline->tv_sec += 1;
    deadline->tv_nsec -= 1000000000L;
  }
}

// Same three timeout modes as `ExternalEventLoop::poll`: 0 never waits, a
// positive value waits at most that many milliseconds, negative waits until a
// wake. Returns 1 when a wake was consumed and 0 on timeout.
MOONBIT_FFI_EXPORT
int32_t moui_macos_loop_wait(int32_t timeout_ms) {
  int32_t woken = 1;
  pthread_mutex_lock(&g_wait_mutex);
  if (!g_wake_pending) {
    if (timeout_ms == 0) {
      woken = 0;
    } else if (timeout_ms < 0) {
      while (!g_wake_pending) {
        pthread_cond_wait(&g_wait_cond, &g_wait_mutex);
      }
    } else {
      struct timespec deadline;
      moui_wait_add_ms(&deadline, timeout_ms);
      int rc = 0;
      while (!g_wake_pending && rc != ETIMEDOUT) {
        rc = pthread_cond_timedwait(&g_wait_cond, &g_wait_mutex, &deadline);
      }
      woken = g_wake_pending ? 1 : 0;
    }
  }
  g_wake_pending = 0;
  pthread_mutex_unlock(&g_wait_mutex);
  return woken;
}

MOONBIT_FFI_EXPORT
void moui_macos_frame_tick_publish(void);

static CVReturn moui_frame_tick_callback(CVDisplayLinkRef link,
                                         const CVTimeStamp *now,
                                         const CVTimeStamp *output_time,
                                         CVOptionFlags flags_in,
                                         CVOptionFlags *flags_out,
                                         void *context) {
  (void)link;
  (void)now;
  (void)output_time;
  (void)flags_in;
  (void)flags_out;
  (void)context;
  moui_macos_frame_tick_publish();
  return kCVReturnSuccess;
}

MOONBIT_FFI_EXPORT
void moui_macos_frame_owed_mark(void) {
  atomic_store(&g_frame_owed, 1);
  if (atomic_load(&g_clock_running) == 0) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)MOUI_FRAME_FALLBACK_INTERVAL_MS *
                                     NSEC_PER_MSEC),
                   dispatch_get_main_queue(), ^{
                     moui_macos_frame_tick_publish();
                   });
  }
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_frame_tick_take(void) {
  return atomic_exchange(&g_frame_tick, 0);
}

// One refresh boundary. Exactly one tick is published per owed frame, so a
// display link that keeps running never wakes an idle window.
MOONBIT_FFI_EXPORT
void moui_macos_frame_tick_publish(void) {
  if (atomic_exchange(&g_frame_owed, 0) != 0) {
    atomic_store(&g_frame_tick, 1);
    moui_macos_wake_main_loop();
  }
}

static uint32_t moui_tick_display_for_view(uint64_t ns_view) {
  uint32_t display_id = 0;
  if (ns_view != 0) {
    NSView *view = (__bridge NSView *)(void *)(uintptr_t)ns_view;
    NSWindow *window = [view window];
    NSScreen *screen = [window screen];
    if (screen == nil) {
      screen = [NSScreen mainScreen];
    }
    if (screen != nil) {
      NSDictionary *description = [screen deviceDescription];
      NSNumber *number = [description objectForKey:@"NSScreenNumber"];
      if (number != nil) {
        display_id = [number unsignedIntValue];
      }
    }
  }
  if (display_id == 0) {
    display_id = CGMainDisplayID();
  }
  return display_id;
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_frame_clock_start(uint64_t ns_view) {
  uint32_t display_id = moui_tick_display_for_view(ns_view);
  if (display_id == 0) {
    return 0;
  }
  if (g_tick_link != NULL) {
    if (g_tick_display_id == display_id) {
      return 1;
    }
    moui_macos_frame_clock_stop();
  }
  atomic_store(&g_frame_owed, 0);
  atomic_store(&g_frame_tick, 0);

  CVDisplayLinkRef link = NULL;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  CVReturn created =
      CVDisplayLinkCreateWithCGDisplay((CGDirectDisplayID)display_id, &link);
  if (created != kCVReturnSuccess || link == NULL) {
    return 0;
  }
  CVReturn configured =
      CVDisplayLinkSetOutputCallback(link, moui_frame_tick_callback, NULL);
  CVReturn started = configured == kCVReturnSuccess ? CVDisplayLinkStart(link)
                                                    : configured;
#pragma clang diagnostic pop
  if (started != kCVReturnSuccess) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CVDisplayLinkRelease(link);
#pragma clang diagnostic pop
    return 0;
  }
  g_tick_link = link;
  g_tick_display_id = display_id;
  atomic_store(&g_clock_running, 1);
  return 1;
}

MOONBIT_FFI_EXPORT
void moui_macos_frame_clock_stop(void) {
  if (g_tick_link != NULL) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CVDisplayLinkStop(g_tick_link);
    CVDisplayLinkRelease(g_tick_link);
#pragma clang diagnostic pop
    g_tick_link = NULL;
  }
  g_tick_display_id = 0;
  atomic_store(&g_clock_running, 0);
  atomic_store(&g_frame_owed, 0);
  atomic_store(&g_frame_tick, 0);
}

MOONBIT_FFI_EXPORT
uint32_t moui_macos_frame_clock_display_id(void) {
  return g_tick_display_id;
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_frame_clock_refresh_millihz(void) {
  if (g_tick_link == NULL) {
    return 0;
  }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  CVTime time = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(g_tick_link);
#pragma clang diagnostic pop
  if ((time.flags & kCVTimeIsIndefinite) != 0 || time.timeScale <= 0 ||
      time.timeValue <= 0) {
    return 0;
  }
  int64_t numerator = (int64_t)time.timeScale * 1000;
  int64_t millihertz = numerator / time.timeValue;
  int64_t remainder = numerator % time.timeValue;
  int64_t rounding_threshold = time.timeValue / 2 + time.timeValue % 2;
  if (remainder >= rounding_threshold) {
    millihertz += 1;
  }
  if (millihertz <= 0) {
    return 0;
  }
  if (millihertz > INT32_MAX) {
    return INT32_MAX;
  }
  return (int32_t)millihertz;
}
