#import <AppKit/AppKit.h>
#import <moonbit.h>

#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

enum {
  MOUI_MACOS_SINGLE_UNAVAILABLE = 0,
  MOUI_MACOS_SINGLE_PRIMARY = 1,
  MOUI_MACOS_SINGLE_SECONDARY_FORWARDED = 2,
  MOUI_MACOS_SINGLE_INVALID_KEY = -1,
  MOUI_MACOS_SINGLE_SECONDARY_FORWARD_FAILED = -2,
};

enum {
  MOUI_MACOS_NATIVE_BATCH = 0,
  MOUI_MACOS_NATIVE_OPEN_URL = 1,
  MOUI_MACOS_NATIVE_OPEN_FILE = 2,
  MOUI_MACOS_NATIVE_REOPEN = 3,
};

static const int32_t kMouiSingleMaxPayload = 8192;

typedef void (*MouiMacosSingleInstanceTrampoline)(void *closure, int32_t kind,
                                                   moonbit_bytes_t payload);

typedef struct {
  int32_t kind;
  uint8_t *data;
  int32_t length;
} MouiMacosPendingRoute;

typedef struct {
  int lock_fd;
  int listen_fd;
  int thread_started;
  volatile int active;
  volatile int stopping;
  pthread_t thread;
  char socket_path[108];
  MouiMacosSingleInstanceTrampoline trampoline;
  void *closure;
} MouiMacosSingleInstance;

static MouiMacosSingleInstance g_moui_single_instance = {
    -1, -1, 0, 0, 0, 0, {0}, NULL, NULL,
};

static char g_moui_single_secondary_socket[108] = {0};
static int moui_single_write_exact(int fd, const uint8_t *buffer,
                                   size_t length);

static NSString *moui_single_string(moonbit_bytes_t bytes) {
  int32_t length = (int32_t)Moonbit_array_length(bytes);
  if (length <= 0) {
    return @"";
  }
  NSString *value = [[NSString alloc] initWithBytes:(const void *)bytes
                                              length:(NSUInteger)length
                                            encoding:NSUTF8StringEncoding];
  return value != nil ? [value autorelease] : nil;
}

static void moui_single_focus_primary(void) {
  [NSApp activateIgnoringOtherApps:YES];
  for (NSWindow *window in [NSApp windows]) {
    if (window.isVisible) {
      [window makeKeyAndOrderFront:nil];
      break;
    }
  }
}

static void moui_single_dispatch_event(void *raw) {
  MouiMacosPendingRoute *event = (MouiMacosPendingRoute *)raw;
  if (event == NULL) {
    return;
  }
  if (g_moui_single_instance.active && !g_moui_single_instance.stopping &&
      g_moui_single_instance.trampoline != NULL &&
      g_moui_single_instance.closure != NULL) {
    moui_single_focus_primary();
    moonbit_bytes_t payload = moonbit_make_bytes(event->length, 0);
    if (payload != NULL) {
      if (event->length > 0 && event->data != NULL) {
        memcpy(payload, event->data, (size_t)event->length);
      }
      g_moui_single_instance.trampoline(
          g_moui_single_instance.closure, event->kind, payload);
      moonbit_decref(payload);
    }
  }
  free(event->data);
  free(event);
}

static void moui_single_enqueue(int32_t kind, const uint8_t *data,
                                int32_t length) {
  if (length < 0 || (data == NULL && length > 0) ||
      !g_moui_single_instance.active || g_moui_single_instance.stopping) {
    return;
  }
  MouiMacosPendingRoute *event =
      (MouiMacosPendingRoute *)malloc(sizeof(MouiMacosPendingRoute));
  if (event == NULL) {
    return;
  }
  event->data = NULL;
  if (length > 0) {
    event->data = (uint8_t *)malloc((size_t)length);
    if (event->data == NULL) {
      free(event);
      return;
    }
    memcpy(event->data, data, (size_t)length);
  }
  event->kind = kind;
  event->length = length;
  dispatch_async_f(dispatch_get_main_queue(), event,
                   moui_single_dispatch_event);
}

static void moui_single_emit_string(int32_t kind, NSString *value) {
  if (value == nil || value.length == 0) {
    return;
  }
  NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
  if (data == nil || data.length > (NSUInteger)kMouiSingleMaxPayload) {
    return;
  }
  if (g_moui_single_secondary_socket[0] != '\0') {
    int fd = -1;
    for (int attempt = 0; attempt < 100; attempt++) {
      fd = socket(AF_UNIX, SOCK_STREAM, 0);
      if (fd < 0) {
        return;
      }
      struct sockaddr_un address;
      memset(&address, 0, sizeof(address));
      address.sun_family = AF_UNIX;
      strncpy(address.sun_path, g_moui_single_secondary_socket,
              sizeof(address.sun_path) - 1);
      if (connect(fd, (struct sockaddr *)&address, sizeof(address)) == 0) {
        break;
      }
      close(fd);
      fd = -1;
      usleep(20000);
    }
    if (fd >= 0) {
      struct timeval timeout = {2, 0};
      setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
      uint32_t frame_length = 1u + (uint32_t)data.length;
      uint8_t header[5];
      header[0] = (uint8_t)((frame_length >> 24) & 0xFF);
      header[1] = (uint8_t)((frame_length >> 16) & 0xFF);
      header[2] = (uint8_t)((frame_length >> 8) & 0xFF);
      header[3] = (uint8_t)(frame_length & 0xFF);
      header[4] = (uint8_t)kind;
      int ok = moui_single_write_exact(fd, header, sizeof(header));
      if (ok) {
        ok = moui_single_write_exact(fd, (const uint8_t *)data.bytes,
                                     (size_t)data.length);
      }
      close(fd);
      (void)ok;
    }
    return;
  }
  moui_single_enqueue(kind, (const uint8_t *)data.bytes,
                      (int32_t)data.length);
}

@interface MouiMacosAppDelegateProxy : NSObject <NSApplicationDelegate> {
  id<NSApplicationDelegate> _original;
}
@property(nonatomic, retain) id<NSApplicationDelegate> original;
@end

@implementation MouiMacosAppDelegateProxy
@synthesize original = _original;

- (void)dealloc {
  [_original release];
  [super dealloc];
}

- (BOOL)respondsToSelector:(SEL)selector {
  return [super respondsToSelector:selector] ||
         [_original respondsToSelector:selector];
}

- (id)forwardingTargetForSelector:(SEL)selector {
  if ([_original respondsToSelector:selector]) {
    return _original;
  }
  return nil;
}

- (void)application:(NSApplication *)application
           openURLs:(NSArray<NSURL *> *)urls {
  for (NSURL *url in urls) {
    if (url.isFileURL) {
      moui_single_emit_string(MOUI_MACOS_NATIVE_OPEN_FILE, url.path);
    } else {
      moui_single_emit_string(MOUI_MACOS_NATIVE_OPEN_URL,
                              url.absoluteString);
    }
  }
  if ([_original respondsToSelector:@selector(application:openURLs:)]) {
    [_original application:application openURLs:urls];
  }
}

- (BOOL)application:(NSApplication *)application
           openFile:(NSString *)filename {
  moui_single_emit_string(MOUI_MACOS_NATIVE_OPEN_FILE, filename);
  if ([_original respondsToSelector:@selector(application:openFile:)]) {
    return [_original application:application openFile:filename];
  }
  return YES;
}

- (void)application:(NSApplication *)application
          openFiles:(NSArray<NSString *> *)filenames {
  for (NSString *filename in filenames) {
    moui_single_emit_string(MOUI_MACOS_NATIVE_OPEN_FILE, filename);
  }
  if ([_original respondsToSelector:@selector(application:openFiles:)]) {
    [_original application:application openFiles:filenames];
  }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)application
                    hasVisibleWindows:(BOOL)hasVisibleWindows {
  moui_single_focus_primary();
  if ([_original
          respondsToSelector:@selector(applicationShouldHandleReopen:
                                                    hasVisibleWindows:)]) {
    return [_original applicationShouldHandleReopen:application
                                  hasVisibleWindows:hasVisibleWindows];
  }
  return YES;
}
@end

static MouiMacosAppDelegateProxy *g_moui_single_delegate_proxy = nil;

static void moui_single_install_delegate_proxy(void) {
  // Activation callbacks can arrive before the window host initializes the
  // shared application. Creating it here is idempotent and makes sure the
  // proxy is installed rather than dropped on a nil NSApp.
  [NSApplication sharedApplication];
  if (g_moui_single_delegate_proxy != nil &&
      NSApp.delegate == g_moui_single_delegate_proxy) {
    return;
  }
  if (g_moui_single_delegate_proxy != nil) {
    [g_moui_single_delegate_proxy release];
    g_moui_single_delegate_proxy = nil;
  }
  MouiMacosAppDelegateProxy *proxy =
      [[MouiMacosAppDelegateProxy alloc] init];
  proxy.original = NSApp.delegate;
  g_moui_single_delegate_proxy = proxy;
  NSApp.delegate = proxy;
}

static void moui_single_remove_delegate_proxy(void) {
  if (g_moui_single_delegate_proxy == nil) {
    return;
  }
  if (NSApp.delegate == g_moui_single_delegate_proxy) {
    NSApp.delegate = g_moui_single_delegate_proxy.original;
  }
  [g_moui_single_delegate_proxy release];
  g_moui_single_delegate_proxy = nil;
}

static void moui_single_pump_secondary_events(void) {
  // A LaunchServices secondary activation delivers its URL/file target through
  // AppKit, not argv. Pump only the bounded launch phase so the target can be
  // forwarded without creating a window or entering the normal app loop.
  [NSApplication sharedApplication];
  moui_single_install_delegate_proxy();
  [NSApp finishLaunching];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:0.5];
  while ([deadline timeIntervalSinceNow] > 0) {
    NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny
                                          untilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]
                                             inMode:NSDefaultRunLoopMode
                                            dequeue:YES];
    if (event != nil) {
      [NSApp sendEvent:event];
    }
  }
  moui_single_remove_delegate_proxy();
}

static void moui_single_hash_key(NSString *key, char *hex, size_t hex_size) {
  NSData *data = [key dataUsingEncoding:NSUTF8StringEncoding];
  uint32_t hash = 2166136261u;
  const uint8_t *bytes = (const uint8_t *)data.bytes;
  for (NSUInteger index = 0; index < data.length; index++) {
    hash ^= bytes[index];
    hash *= 16777619u;
  }
  snprintf(hex, hex_size, "%08x", hash);
}

static int moui_single_build_paths(NSString *key, char *lock_path,
                                   size_t lock_size, char *socket_path,
                                   size_t socket_size) {
  char hash[16] = {0};
  moui_single_hash_key(key, hash, sizeof(hash));
  NSString *directory = NSTemporaryDirectory();
  if (directory.length == 0) {
    directory = @"/tmp";
  }
  NSString *lock = [directory
      stringByAppendingPathComponent:[NSString stringWithFormat:@"moui-si-%s.lock",
                                                                hash]];
  NSString *socket = [directory
      stringByAppendingPathComponent:[NSString stringWithFormat:@"moui-si-%s.sock",
                                                                hash]];
  if (lock.length == 0 || socket.length == 0) {
    return 0;
  }
  strncpy(lock_path, lock.fileSystemRepresentation, lock_size - 1);
  lock_path[lock_size - 1] = '\0';
  strncpy(socket_path, socket.fileSystemRepresentation, socket_size - 1);
  socket_path[socket_size - 1] = '\0';
  return 1;
}

static int moui_single_read_exact(int fd, uint8_t *buffer, size_t length) {
  size_t offset = 0;
  while (offset < length) {
    ssize_t count = recv(fd, buffer + offset, length - offset, 0);
    if (count > 0) {
      offset += (size_t)count;
    } else if (count == 0) {
      return 0;
    } else if (errno != EINTR) {
      return 0;
    }
  }
  return 1;
}

static int moui_single_write_exact(int fd, const uint8_t *buffer,
                                   size_t length) {
  size_t offset = 0;
  while (offset < length) {
    ssize_t count = send(fd, buffer + offset, length - offset, 0);
    if (count > 0) {
      offset += (size_t)count;
    } else if (count < 0 && errno == EINTR) {
      continue;
    } else {
      return 0;
    }
  }
  return 1;
}

static void moui_single_handle_connection(int fd) {
  struct timeval timeout = {1, 0};
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
  uint8_t length_bytes[4] = {0};
  if (!moui_single_read_exact(fd, length_bytes, sizeof(length_bytes))) {
    close(fd);
    return;
  }
  uint32_t frame_length = ((uint32_t)length_bytes[0] << 24) |
                          ((uint32_t)length_bytes[1] << 16) |
                          ((uint32_t)length_bytes[2] << 8) |
                          (uint32_t)length_bytes[3];
  if (frame_length < 1 ||
      frame_length > (uint32_t)kMouiSingleMaxPayload + 1) {
    close(fd);
    return;
  }
  uint8_t *frame = (uint8_t *)malloc(frame_length);
  if (frame == NULL ||
      !moui_single_read_exact(fd, frame, frame_length)) {
    free(frame);
    close(fd);
    return;
  }
  close(fd);
  int32_t kind = (int32_t)frame[0];
  int32_t payload_length = (int32_t)frame_length - 1;
  if (kind == MOUI_MACOS_NATIVE_BATCH && payload_length <= 0) {
    free(frame);
    return;
  }
  moui_single_enqueue(kind, frame + 1, payload_length);
  free(frame);
}

static void *moui_single_listener_main(void *unused) {
  (void)unused;
  while (!g_moui_single_instance.stopping) {
    int listen_fd = g_moui_single_instance.listen_fd;
    if (listen_fd < 0) {
      break;
    }
    fd_set read_fds;
    FD_ZERO(&read_fds);
    FD_SET(listen_fd, &read_fds);
    struct timeval timeout = {0, 200000};
    int ready = select(listen_fd + 1, &read_fds, NULL, NULL, &timeout);
    if (ready <= 0) {
      continue;
    }
    if (!FD_ISSET(listen_fd, &read_fds)) {
      continue;
    }
    int client_fd = accept(listen_fd, NULL, NULL);
    if (client_fd < 0) {
      continue;
    }
    // The listening socket is non-blocking so `select` can time out. BSD
    // sockets inherit that flag on accept, which would make the first read
    // return EAGAIN before the peer has written its frame. Restore blocking
    // reads; `SO_RCVTIMEO` in the handler still bounds a stalled peer.
    int client_flags = fcntl(client_fd, F_GETFL, 0);
    if (client_flags >= 0) {
      fcntl(client_fd, F_SETFL, client_flags & ~O_NONBLOCK);
    }
    moui_single_handle_connection(client_fd);
  }
  return NULL;
}

static int moui_single_install_primary(const char *socket_path) {
  unlink(socket_path);
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  if (fd < 0) {
    return 0;
  }
  struct sockaddr_un address;
  memset(&address, 0, sizeof(address));
  address.sun_family = AF_UNIX;
  strncpy(address.sun_path, socket_path, sizeof(address.sun_path) - 1);
  if (bind(fd, (struct sockaddr *)&address, sizeof(address)) != 0) {
    close(fd);
    return 0;
  }
  if (listen(fd, 16) != 0) {
    close(fd);
    unlink(socket_path);
    return 0;
  }
  fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
  g_moui_single_instance.listen_fd = fd;
  g_moui_single_instance.stopping = 0;
  if (pthread_create(&g_moui_single_instance.thread, NULL,
                     moui_single_listener_main, NULL) != 0) {
    close(fd);
    g_moui_single_instance.listen_fd = -1;
    unlink(socket_path);
    return 0;
  }
  g_moui_single_instance.thread_started = 1;
  return 1;
}

static int moui_single_forward(const char *socket_path,
                               moonbit_bytes_t initial_payload) {
  int32_t initial_length = (int32_t)Moonbit_array_length(initial_payload);
  if (initial_length < 0 || initial_length > kMouiSingleMaxPayload) {
    return 0;
  }
  int fd = -1;
  for (int attempt = 0; attempt < 100; attempt++) {
    fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
      return 0;
    }
    struct sockaddr_un address;
    memset(&address, 0, sizeof(address));
    address.sun_family = AF_UNIX;
    strncpy(address.sun_path, socket_path, sizeof(address.sun_path) - 1);
    if (connect(fd, (struct sockaddr *)&address, sizeof(address)) == 0) {
      break;
    }
    close(fd);
    fd = -1;
    usleep(20000);
  }
  if (fd < 0) {
    return 0;
  }
  struct timeval timeout = {2, 0};
  setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
  uint8_t kind = initial_length > 0 ? MOUI_MACOS_NATIVE_BATCH
                                    : MOUI_MACOS_NATIVE_REOPEN;
  uint32_t frame_length = 1u + (uint32_t)initial_length;
  uint8_t header[5];
  header[0] = (uint8_t)((frame_length >> 24) & 0xFF);
  header[1] = (uint8_t)((frame_length >> 16) & 0xFF);
  header[2] = (uint8_t)((frame_length >> 8) & 0xFF);
  header[3] = (uint8_t)(frame_length & 0xFF);
  header[4] = kind;
  int ok = moui_single_write_exact(fd, header, sizeof(header));
  if (ok && initial_length > 0) {
    ok = moui_single_write_exact(fd, (const uint8_t *)initial_payload,
                                 (size_t)initial_length);
  }
  close(fd);
  return ok;
}

MOONBIT_FFI_EXPORT
int32_t moui_macos_single_instance_start(
    moonbit_bytes_t key_bytes, moonbit_bytes_t initial_payload,
    MouiMacosSingleInstanceTrampoline trampoline, void *closure) {
  if (g_moui_single_instance.active) {
    return MOUI_MACOS_SINGLE_UNAVAILABLE;
  }
  NSString *key = moui_single_string(key_bytes);
  if (key == nil) {
    return MOUI_MACOS_SINGLE_INVALID_KEY;
  }
  if (key.length == 0) {
    key = [NSBundle mainBundle].bundleIdentifier;
    if (key.length == 0) {
      key = [NSProcessInfo processInfo].processName;
    }
  }
  if (key.length == 0) {
    return MOUI_MACOS_SINGLE_INVALID_KEY;
  }
  char lock_path[256] = {0};
  char socket_path[256] = {0};
  if (!moui_single_build_paths(key, lock_path, sizeof(lock_path), socket_path,
                               sizeof(socket_path))) {
    return MOUI_MACOS_SINGLE_UNAVAILABLE;
  }
  int lock_fd = open(lock_path, O_CREAT | O_RDWR, 0600);
  if (lock_fd < 0) {
    return MOUI_MACOS_SINGLE_UNAVAILABLE;
  }
  if (flock(lock_fd, LOCK_EX | LOCK_NB) != 0) {
    int lock_error = errno;
    close(lock_fd);
    if (lock_error == EWOULDBLOCK || lock_error == EAGAIN) {
      strncpy(g_moui_single_secondary_socket, socket_path,
              sizeof(g_moui_single_secondary_socket) - 1);
      g_moui_single_secondary_socket[
          sizeof(g_moui_single_secondary_socket) - 1] = '\0';
      int forwarded = moui_single_forward(socket_path, initial_payload);
      // Native URL/file activations start with no argv target and arrive as
      // AppKit launch events. Direct argv launches already forwarded their
      // target, so draining would only duplicate the AppKit open-file echo.
      if (forwarded && Moonbit_array_length(initial_payload) == 0) {
        moui_single_pump_secondary_events();
      }
      g_moui_single_secondary_socket[0] = '\0';
      return forwarded ? MOUI_MACOS_SINGLE_SECONDARY_FORWARDED
                       : MOUI_MACOS_SINGLE_SECONDARY_FORWARD_FAILED;
    }
    return MOUI_MACOS_SINGLE_UNAVAILABLE;
  }
  if (trampoline == NULL || closure == NULL ||
      !moui_single_install_primary(socket_path)) {
    close(lock_fd);
    return MOUI_MACOS_SINGLE_UNAVAILABLE;
  }
  g_moui_single_instance.lock_fd = lock_fd;
  g_moui_single_instance.trampoline = trampoline;
  g_moui_single_instance.closure = closure;
  moonbit_incref(closure);
  g_moui_single_instance.active = 1;
  strncpy(g_moui_single_instance.socket_path, socket_path,
          sizeof(g_moui_single_instance.socket_path) - 1);
  moui_single_install_delegate_proxy();
  return MOUI_MACOS_SINGLE_PRIMARY;
}

MOONBIT_FFI_EXPORT
void moui_macos_single_instance_stop(void) {
  if (!g_moui_single_instance.active) {
    return;
  }
  g_moui_single_instance.active = 0;
  g_moui_single_instance.stopping = 1;
  if (g_moui_single_instance.listen_fd >= 0) {
    shutdown(g_moui_single_instance.listen_fd, SHUT_RDWR);
    close(g_moui_single_instance.listen_fd);
    g_moui_single_instance.listen_fd = -1;
  }
  if (g_moui_single_instance.thread_started) {
    pthread_join(g_moui_single_instance.thread, NULL);
    g_moui_single_instance.thread_started = 0;
  }
  unlink(g_moui_single_instance.socket_path);
  g_moui_single_instance.socket_path[0] = '\0';
  moui_single_remove_delegate_proxy();
  if (g_moui_single_instance.closure != NULL) {
    moonbit_decref(g_moui_single_instance.closure);
    g_moui_single_instance.closure = NULL;
  }
  g_moui_single_instance.trampoline = NULL;
  if (g_moui_single_instance.lock_fd >= 0) {
    flock(g_moui_single_instance.lock_fd, LOCK_UN);
    close(g_moui_single_instance.lock_fd);
    g_moui_single_instance.lock_fd = -1;
  }
}
