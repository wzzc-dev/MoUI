#include <moonbit.h>

#ifdef __linux__

#include <gio/gio.h>
#include <glib.h>
#include <stdint.h>
#include <string.h>

enum {
  MOUI_LINUX_SINGLE_UNAVAILABLE = 0,
  MOUI_LINUX_SINGLE_PRIMARY = 1,
  MOUI_LINUX_SINGLE_SECONDARY_FORWARDED = 2,
  MOUI_LINUX_SINGLE_INVALID_KEY = -1,
  MOUI_LINUX_SINGLE_SECONDARY_FORWARD_FAILED = -2,
};

enum {
  MOUI_LINUX_NATIVE_BATCH = 0,
  MOUI_LINUX_NATIVE_OPEN_URL = 1,
  MOUI_LINUX_NATIVE_OPEN_FILE = 2,
  MOUI_LINUX_NATIVE_REOPEN = 3,
};

enum {
  MOUI_DBUS_REQUEST_NAME_PRIMARY_OWNER = 1,
  MOUI_DBUS_REQUEST_NAME_IN_QUEUE = 2,
  MOUI_DBUS_REQUEST_NAME_EXISTS = 3,
  MOUI_DBUS_REQUEST_NAME_ALREADY_OWNER = 4,
};

// D-Bus RequestName flags (dbus-shared.h): do not queue behind an existing
// owner, report EXISTS instead.
static const guint32 kMouiDBusNameFlagDoNotQueue = 0x4;
static const guint32 kMouiLinuxSingleMaxPayload = 8192;

typedef void (*moui_linux_single_trampoline_t)(
    void *closure, int32_t kind, moonbit_bytes_t payload);

struct MouiLinuxSingleState {
  GDBusConnection *connection;
  GDBusNodeInfo *node_info;
  guint registration_id;
  gchar *bus_name;
  gchar *object_path;
  gboolean active;
  moui_linux_single_trampoline_t trampoline;
  void *closure;
};

static struct MouiLinuxSingleState g_moui_linux_single = {
    NULL, NULL, 0, NULL, NULL, FALSE, NULL, NULL,
};

static const gchar kMouiLinuxSingleIntrospectionXml[] =
    "<node>"
    "  <interface name='dev.moui.SingleInstance'>"
    "    <method name='Activate'>"
    "      <arg name='frame' type='ay' direction='in'/>"
    "    </method>"
    "  </interface>"
    "</node>";

static gchar *moui_linux_single_string(const char *bytes, int32_t length) {
  if (bytes == NULL || length <= 0) {
    return g_strdup("");
  }
  gchar *value = g_malloc_n((gsize)length + 1, sizeof(gchar));
  memcpy(value, bytes, (gsize)length);
  value[length] = '\0';
  return value;
}

static gchar *moui_linux_single_hash_hex(const gchar *key) {
  uint64_t hash = 1469598103934665603ull;
  for (const gchar *cursor = key; *cursor != '\0'; cursor++) {
    hash ^= (uint8_t)*cursor;
    hash *= 1099511628211ull;
  }
  return g_strdup_printf("%016" G_GUINT64_FORMAT, (guint64)hash);
}

static gchar *moui_linux_single_default_key(void) {
  const gchar *program = g_get_prgname();
  if (program != NULL && program[0] != '\0') {
    return g_strdup(program);
  }
  const gchar *application = g_get_application_name();
  if (application != NULL && application[0] != '\0') {
    return g_strdup(application);
  }
  gchar *executable = g_file_read_link("/proc/self/exe", NULL);
  if (executable != NULL) {
    gchar *base = g_path_get_basename(executable);
    g_free(executable);
    if (base != NULL && base[0] != '\0') {
      return base;
    }
    g_free(base);
  }
  return g_strdup("moui");
}

static void moui_linux_single_focus_primary(void) {
  // The window backend owns native window focus. Activation still delivers
  // the route; apps that own window history decide whether to raise a window.
}

static gboolean moui_linux_single_invoke(int32_t kind, const guint8 *data,
                                         gsize payload_length) {
  if (!g_moui_linux_single.active ||
      g_moui_linux_single.trampoline == NULL ||
      g_moui_linux_single.closure == NULL) {
    return FALSE;
  }
  moonbit_bytes_t payload = moonbit_make_bytes((int32_t)payload_length, 0);
  if (payload == NULL) {
    return FALSE;
  }
  if (payload_length > 0) {
    memcpy(payload, data, payload_length);
  }
  moui_linux_single_focus_primary();
  g_moui_linux_single.trampoline(g_moui_linux_single.closure, kind, payload);
  moonbit_decref(payload);
  return TRUE;
}

static void moui_linux_single_method_call(
    GDBusConnection *connection, const gchar *sender, const gchar *object_path,
    const gchar *interface_name, const gchar *method_name,
    GVariant *parameters, GDBusMethodInvocation *invocation,
    gpointer user_data) {
  (void)connection;
  (void)sender;
  (void)object_path;
  (void)interface_name;
  (void)user_data;
  if (g_strcmp0(method_name, "Activate") != 0 || parameters == NULL ||
      !g_variant_is_of_type(parameters, G_VARIANT_TYPE("(ay)"))) {
    g_dbus_method_invocation_return_dbus_error(
        invocation, "dev.moui.SingleInstance.InvalidPayload",
        "invalid activation request");
    return;
  }
  GVariant *frame = g_variant_get_child_value(parameters, 0);
  gsize frame_length = 0;
  const guint8 *data = g_variant_get_fixed_array(frame, &frame_length, 1);
  gboolean valid = data != NULL && frame_length >= 1 &&
                   frame_length <= (gsize)kMouiLinuxSingleMaxPayload + 1;
  int32_t kind = 0;
  gsize payload_length = 0;
  if (valid) {
    kind = (int32_t)data[0];
    payload_length = frame_length - 1;
    valid = kind >= MOUI_LINUX_NATIVE_BATCH &&
            kind <= MOUI_LINUX_NATIVE_REOPEN;
    if (valid && kind == MOUI_LINUX_NATIVE_BATCH) {
      valid = payload_length > 0;
    }
    if (valid && (kind == MOUI_LINUX_NATIVE_OPEN_URL ||
                  kind == MOUI_LINUX_NATIVE_OPEN_FILE)) {
      valid = payload_length > 0;
    }
    if (valid && kind == MOUI_LINUX_NATIVE_REOPEN) {
      valid = payload_length == 0;
    }
  }
  gboolean invoked =
      valid && moui_linux_single_invoke(kind, data + 1, payload_length);
  g_variant_unref(frame);
  if (!invoked) {
    g_dbus_method_invocation_return_dbus_error(
        invocation, "dev.moui.SingleInstance.InvalidPayload",
        "invalid or late activation payload");
    return;
  }
  g_dbus_method_invocation_return_value(invocation, NULL);
}

static const GDBusInterfaceVTable kMouiLinuxSingleVtable = {
    moui_linux_single_method_call,
    NULL,
    NULL,
    {0},
};

static gboolean moui_linux_single_register_object(GDBusConnection *connection) {
  GError *error = NULL;
  g_moui_linux_single.node_info =
      g_dbus_node_info_new_for_xml(kMouiLinuxSingleIntrospectionXml, &error);
  if (g_moui_linux_single.node_info == NULL) {
    g_clear_error(&error);
    return FALSE;
  }
  g_moui_linux_single.registration_id = g_dbus_connection_register_object(
      connection, g_moui_linux_single.object_path,
      g_moui_linux_single.node_info->interfaces[0], &kMouiLinuxSingleVtable,
      NULL, NULL, &error);
  if (g_moui_linux_single.registration_id == 0) {
    g_clear_error(&error);
    g_dbus_node_info_unref(g_moui_linux_single.node_info);
    g_moui_linux_single.node_info = NULL;
    return FALSE;
  }
  return TRUE;
}

static gboolean moui_linux_single_forward(
    GDBusConnection *connection, const gchar *bus_name,
    const gchar *object_path, moonbit_bytes_t initial_payload) {
  int32_t initial_length = (int32_t)Moonbit_array_length(initial_payload);
  if (initial_length < 0 ||
      (guint32)initial_length > kMouiLinuxSingleMaxPayload) {
    return FALSE;
  }
  gsize frame_length = 1 + (gsize)initial_length;
  guint8 *frame = g_malloc(frame_length);
  if (frame == NULL) {
    return FALSE;
  }
  frame[0] = (guint8)(initial_length > 0 ? MOUI_LINUX_NATIVE_BATCH
                                         : MOUI_LINUX_NATIVE_REOPEN);
  if (initial_length > 0) {
    memcpy(frame + 1, initial_payload, (gsize)initial_length);
  }
  GVariant *child =
      g_variant_new_fixed_array(G_VARIANT_TYPE_BYTE, frame, frame_length, 1);
  GVariant *parameters = g_variant_new_tuple(&child, 1);
  GError *error = NULL;
  GVariant *result = g_dbus_connection_call_sync(
      connection, bus_name, object_path, "dev.moui.SingleInstance", "Activate",
      parameters, NULL, G_DBUS_CALL_FLAGS_NONE, 2000, NULL, &error);
  g_free(frame);
  if (result == NULL) {
    g_clear_error(&error);
    return FALSE;
  }
  g_variant_unref(result);
  return TRUE;
}

static gint moui_linux_single_request_name(GDBusConnection *connection,
                                           const gchar *bus_name) {
  GError *error = NULL;
  GVariant *result = g_dbus_connection_call_sync(
      connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "RequestName",
      g_variant_new("(su)", bus_name, kMouiDBusNameFlagDoNotQueue),
      G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 3000, NULL, &error);
  if (result == NULL) {
    g_clear_error(&error);
    return -1;
  }
  guint32 reply = 0;
  g_variant_get(result, "(u)", &reply);
  g_variant_unref(result);
  return (gint)reply;
}

MOONBIT_FFI_EXPORT
int32_t moui_linux_single_instance_start(
    moonbit_bytes_t key_bytes, moonbit_bytes_t initial_payload,
    moui_linux_single_trampoline_t trampoline, void *closure) {
  if (g_moui_linux_single.active) {
    return MOUI_LINUX_SINGLE_UNAVAILABLE;
  }
  gchar *key = moui_linux_single_string((const char *)key_bytes,
                                        (int32_t)Moonbit_array_length(key_bytes));
  if (key == NULL || key[0] == '\0') {
    g_free(key);
    key = moui_linux_single_default_key();
  }
  if (key == NULL || key[0] == '\0') {
    g_free(key);
    return MOUI_LINUX_SINGLE_INVALID_KEY;
  }
  gchar *hash = moui_linux_single_hash_hex(key);
  g_free(key);
  if (hash == NULL) {
    return MOUI_LINUX_SINGLE_UNAVAILABLE;
  }
  g_moui_linux_single.bus_name =
      g_strdup_printf("dev.moui.SingleInstance.h%s", hash);
  g_moui_linux_single.object_path =
      g_strdup_printf("/dev/moui/SingleInstance/%s", hash);
  g_free(hash);
  GError *error = NULL;
  GDBusConnection *connection =
      g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
  if (connection == NULL) {
    g_clear_error(&error);
    g_free(g_moui_linux_single.bus_name);
    g_free(g_moui_linux_single.object_path);
    g_moui_linux_single.bus_name = NULL;
    g_moui_linux_single.object_path = NULL;
    return MOUI_LINUX_SINGLE_UNAVAILABLE;
  }
  g_moui_linux_single.connection = connection;
  if (!moui_linux_single_register_object(connection)) {
    g_object_unref(connection);
    g_moui_linux_single.connection = NULL;
    g_free(g_moui_linux_single.bus_name);
    g_free(g_moui_linux_single.object_path);
    g_moui_linux_single.bus_name = NULL;
    g_moui_linux_single.object_path = NULL;
    return MOUI_LINUX_SINGLE_UNAVAILABLE;
  }
  gint reply = moui_linux_single_request_name(
      connection, g_moui_linux_single.bus_name);
  if (reply == MOUI_DBUS_REQUEST_NAME_PRIMARY_OWNER ||
      reply == MOUI_DBUS_REQUEST_NAME_ALREADY_OWNER) {
    g_moui_linux_single.trampoline = trampoline;
    g_moui_linux_single.closure = closure;
    moonbit_incref(closure);
    g_moui_linux_single.active = TRUE;
    return MOUI_LINUX_SINGLE_PRIMARY;
  }
  gboolean secondary = reply == MOUI_DBUS_REQUEST_NAME_EXISTS ||
                       reply == MOUI_DBUS_REQUEST_NAME_IN_QUEUE;
  gboolean forwarded =
      secondary && moui_linux_single_forward(connection,
                                             g_moui_linux_single.bus_name,
                                             g_moui_linux_single.object_path,
                                             initial_payload);
  g_dbus_connection_unregister_object(connection,
                                      g_moui_linux_single.registration_id);
  g_moui_linux_single.registration_id = 0;
  g_dbus_node_info_unref(g_moui_linux_single.node_info);
  g_moui_linux_single.node_info = NULL;
  g_object_unref(connection);
  g_moui_linux_single.connection = NULL;
  g_free(g_moui_linux_single.bus_name);
  g_free(g_moui_linux_single.object_path);
  g_moui_linux_single.bus_name = NULL;
  g_moui_linux_single.object_path = NULL;
  if (secondary) {
    return forwarded ? MOUI_LINUX_SINGLE_SECONDARY_FORWARDED
                     : MOUI_LINUX_SINGLE_SECONDARY_FORWARD_FAILED;
  }
  return MOUI_LINUX_SINGLE_UNAVAILABLE;
}

MOONBIT_FFI_EXPORT
void moui_linux_single_instance_stop(void) {
  if (!g_moui_linux_single.active) {
    return;
  }
  g_moui_linux_single.active = FALSE;
  g_moui_linux_single.trampoline = NULL;
  if (g_moui_linux_single.connection != NULL &&
      g_moui_linux_single.registration_id != 0) {
    g_dbus_connection_unregister_object(g_moui_linux_single.connection,
                                        g_moui_linux_single.registration_id);
    g_moui_linux_single.registration_id = 0;
  }
  if (g_moui_linux_single.connection != NULL &&
      g_moui_linux_single.bus_name != NULL) {
    GError *error = NULL;
    GVariant *result = g_dbus_connection_call_sync(
        g_moui_linux_single.connection, "org.freedesktop.DBus",
        "/org/freedesktop/DBus", "org.freedesktop.DBus", "ReleaseName",
        g_variant_new("(s)", g_moui_linux_single.bus_name),
        G_VARIANT_TYPE("(u)"), G_DBUS_CALL_FLAGS_NONE, 500, NULL, &error);
    if (result != NULL) {
      g_variant_unref(result);
    } else {
      g_clear_error(&error);
    }
  }
  if (g_moui_linux_single.node_info != NULL) {
    g_dbus_node_info_unref(g_moui_linux_single.node_info);
    g_moui_linux_single.node_info = NULL;
  }
  if (g_moui_linux_single.connection != NULL) {
    g_object_unref(g_moui_linux_single.connection);
    g_moui_linux_single.connection = NULL;
  }
  g_free(g_moui_linux_single.bus_name);
  g_free(g_moui_linux_single.object_path);
  g_moui_linux_single.bus_name = NULL;
  g_moui_linux_single.object_path = NULL;
  if (g_moui_linux_single.closure != NULL) {
    moonbit_decref(g_moui_linux_single.closure);
    g_moui_linux_single.closure = NULL;
  }
}

#else

#include <stdint.h>

typedef void (*moui_linux_single_trampoline_t)(
    void *closure, int32_t kind, moonbit_bytes_t payload);

MOONBIT_FFI_EXPORT
int32_t moui_linux_single_instance_start(
    moonbit_bytes_t key_bytes, moonbit_bytes_t initial_payload,
    moui_linux_single_trampoline_t trampoline, void *closure) {
  (void)key_bytes;
  (void)initial_payload;
  (void)trampoline;
  (void)closure;
  return 0;
}

MOONBIT_FFI_EXPORT
void moui_linux_single_instance_stop(void) {}

#endif
