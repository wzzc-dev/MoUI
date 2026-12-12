#ifdef __linux__

#include <gio/gio.h>
#include <glib.h>
#include <X11/Xlib.h>
#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct MouiAtspiNode MouiAtspiNode;
struct MouiAtspiNode {
  GArray *registrations;
  guint64 window_id;
  guint64 id;
  guint64 generation;
  guint role;
  gchar *semantic_id;
  gchar *role_name;
  gchar *name;
  gchar *value;
  gchar *description;
  guint state;
  gboolean focused;
  gboolean selected;
  gboolean checked;
  gboolean mixed;
  gboolean disabled;
  gboolean editable;
  gboolean readonly;
  gboolean multiline;
  gboolean password;
  gboolean pressed;
  gboolean expanded;
  gboolean invalid;
  gboolean required;
  gboolean busy;
  gboolean modal;
  gdouble current;
  gdouble minimum;
  gdouble maximum;
  gdouble increment;
  gint selection_start;
  gint selection_end;
  gint caret;
  gint row_index;
  gint row_count;
  gint row_span;
  gint column_index;
  gint column_count;
  gint column_span;
  gint set_size;
  gint set_position;
  guint actions;
  gint live;
  gboolean live_atomic;
  gdouble frame_x;
  gdouble frame_y;
  gdouble frame_width;
  gdouble frame_height;
  gchar *parent_path;
  GPtrArray *children;
  GPtrArray *labelled_by;
  GPtrArray *described_by;
  GPtrArray *controls;
  GPtrArray *error_message;
  GPtrArray *active_descendant;
};

typedef struct {
  guint64 id;
  guint64 generation;
  guint64 root;
  guint64 focused;
  guint64 semantic_focused;
  guint64 previous_focused;
  gboolean active;
  gboolean previous_active;
  gboolean active_changed;
  gboolean minimized;
  gboolean maximized;
  gboolean structure_changed;
  gboolean full_commit;
  guint64 removed_count;
  guint64 announcement_count;
  guint64 commit_nodes;
  guint64 last_commit_nodes;
  GQueue *actions;
} MouiAtspiWindow;

static GDBusConnection *g_session_connection = NULL;
static GDBusConnection *g_connection = NULL;
static GHashTable *g_nodes = NULL;
static GHashTable *g_windows = NULL;
static GPtrArray *g_root_windows = NULL;
static GMainContext *g_context = NULL;
static gboolean g_ready = FALSE;
static gboolean g_embedded = FALSE;
static gboolean g_embed_pending = FALSE;
static gboolean g_evidence = FALSE;
static gint g_app_id = 0;
static gchar *g_accessibility_bus_address = NULL;
static GArray *g_root_registrations = NULL;
static GMutex g_lock;

static const gchar *k_app_root_path = "/org/a11y/atspi/accessible/root";

static void free_node(gpointer data);
static gboolean atspi_keepalive(gpointer user_data);

static const gchar *k_xml =
    "<node>"
    "<interface name='org.a11y.atspi.Accessible'>"
    "<property name='Name' type='s' access='read'/>"
    "<property name='Description' type='s' access='read'/>"
    "<property name='Parent' type='(so)' access='read'/>"
    "<property name='ChildCount' type='i' access='read'/>"
    "<property name='Locale' type='s' access='read'/>"
    "<property name='AccessibleId' type='s' access='read'/>"
    "<property name='HelpText' type='s' access='read'/>"
    "<method name='GetRole'><arg type='u' direction='out'/></method>"
    "<method name='GetRoleName'><arg type='s' direction='out'/></method>"
    "<method name='GetLocalizedRoleName'><arg type='s' direction='out'/></method>"
    "<method name='GetState'><arg type='au' direction='out'/></method>"
    "<method name='GetAttributes'><arg type='a{ss}' direction='out'/></method>"
    "<method name='GetApplication'><arg type='(so)' direction='out'/></method>"
    "<method name='GetParent'><arg type='(so)' direction='out'/></method>"
    "<method name='GetChildAtIndex'><arg type='i' direction='in'/><arg type='(so)' direction='out'/></method>"
    "<method name='GetChildren'><arg type='a(so)' direction='out'/></method>"
    "<method name='GetIndexInParent'><arg type='i' direction='out'/></method>"
    "<method name='GetRelationSet'><arg type='a(ua(so))' direction='out'/></method>"
    "<method name='GetToolkitName'><arg type='s' direction='out'/></method>"
    "<method name='GetToolkitVersion'><arg type='s' direction='out'/></method>"
    "<method name='GetAtspiVersion'><arg type='s' direction='out'/></method>"
    "<method name='GetLocale'><arg type='s' direction='out'/></method>"
    "<method name='GetInterfaces'><arg type='as' direction='out'/></method>"
    "</interface>"
    "<interface name='org.a11y.atspi.Event.Object'>"
    "<signal name='PropertyChange'><arg type='s'/><arg type='v'/></signal>"
    "<signal name='StateChanged'><arg type='s'/><arg type='i'/><arg type='i'/><arg type='v'/><arg type='a{sv}'/></signal>"
    "<signal name='ChildrenChanged'><arg type='s'/><arg type='(so)'/></signal>"
    "<signal name='TextChanged'><arg type='s'/><arg type='i'/></signal>"
    "</interface>"
    "<interface name='org.a11y.atspi.Component'>"
    "<method name='GetExtents'><arg type='u' direction='in'/><arg type='(iiii)' direction='out'/></method>"
    "<method name='GetPosition'><arg type='u' direction='in'/><arg type='i' direction='out'/><arg type='i' direction='out'/></method>"
    "<method name='GetSize'><arg type='i' direction='out'/><arg type='i' direction='out'/></method>"
    "<method name='GetLayer'><arg type='u' direction='out'/></method>"
    "<method name='GetMDIZOrder'><arg type='n' direction='out'/></method>"
    "<method name='GrabFocus'><arg type='b' direction='out'/></method>"
    "<method name='GetAlpha'><arg type='d' direction='out'/></method>"
    "</interface>"
    "<interface name='org.a11y.atspi.Action'>"
    "<property name='NActions' type='i' access='read'/>"
    "<method name='GetActions'><arg type='a(sss)' direction='out'/></method>"
    "<method name='DoAction'><arg type='i' direction='in'/><arg type='b' direction='out'/></method>"
    "<method name='GetDescription'><arg type='i' direction='in'/><arg type='s' direction='out'/></method>"
    "<method name='GetName'><arg type='i' direction='in'/><arg type='s' direction='out'/></method>"
    "<method name='GetLocalizedName'><arg type='i' direction='in'/><arg type='s' direction='out'/></method>"
    "<method name='GetKeyBinding'><arg type='i' direction='in'/><arg type='s' direction='out'/></method>"
    "</interface>"
    "<interface name='org.a11y.atspi.Value'>"
    "<method name='GetCurrentValue'><arg type='d' direction='out'/></method>"
    "<method name='GetMinimumValue'><arg type='d' direction='out'/></method>"
    "<method name='GetMaximumValue'><arg type='d' direction='out'/></method>"
    "<method name='GetMinimumIncrement'><arg type='d' direction='out'/></method>"
    "<method name='SetCurrentValue'><arg type='d' direction='in'/><arg type='b' direction='out'/></method>"
    "</interface>"
    "<interface name='org.a11y.atspi.Text'>"
    "<method name='GetText'><arg type='i' direction='in'/><arg type='i' direction='in'/><arg type='s' direction='out'/></method>"
    "<method name='GetCharacterCount'><arg type='i' direction='out'/></method>"
    "<method name='GetCaretOffset'><arg type='i' direction='out'/></method>"
    "<method name='SetCaretOffset'><arg type='i' direction='in'/><arg type='b' direction='out'/></method>"
    "<method name='SetSelection'><arg type='i' direction='in'/><arg type='i' direction='in'/><arg type='i' direction='in'/><arg type='b' direction='out'/></method>"
    "</interface>"
    "<interface name='org.a11y.atspi.EditableText'>"
    "<method name='SetTextContents'><arg type='s' direction='in'/><arg type='b' direction='out'/></method>"
    "</interface>"
    "<interface name='org.a11y.atspi.Selection'>"
    "<method name='GetNSelections'><arg type='i' direction='out'/></method>"
    "<method name='GetSelection'><arg type='i' direction='in'/><arg type='(ii)' direction='out'/></method>"
    "<method name='ClearSelection'><arg type='b' direction='out'/></method>"
    "</interface>"
    "</node>";

static const gchar *k_root_xml =
    "<node>"
    "<interface name='org.a11y.atspi.Accessible'>"
    "<property name='Name' type='s' access='read'/>"
    "<property name='Description' type='s' access='read'/>"
    "<property name='Parent' type='(so)' access='read'/>"
    "<property name='ChildCount' type='i' access='read'/>"
    "<property name='Locale' type='s' access='read'/>"
    "<property name='AccessibleId' type='s' access='read'/>"
    "<property name='HelpText' type='s' access='read'/>"
    "<method name='GetRole'><arg type='u' direction='out'/></method>"
    "<method name='GetRoleName'><arg type='s' direction='out'/></method>"
    "<method name='GetLocalizedRoleName'><arg type='s' direction='out'/></method>"
    "<method name='GetState'><arg type='au' direction='out'/></method>"
    "<method name='GetAttributes'><arg type='a{ss}' direction='out'/></method>"
    "<method name='GetApplication'><arg type='(so)' direction='out'/></method>"
    "<method name='GetParent'><arg type='(so)' direction='out'/></method>"
    "<method name='GetChildAtIndex'><arg type='i' direction='in'/><arg type='(so)' direction='out'/></method>"
    "<method name='GetChildren'><arg type='a(so)' direction='out'/></method>"
    "<method name='GetIndexInParent'><arg type='i' direction='out'/></method>"
    "<method name='GetRelationSet'><arg type='a(ua(so))' direction='out'/></method>"
    "<method name='GetInterfaces'><arg type='as' direction='out'/></method>"
    "</interface>"
    "<interface name='org.a11y.atspi.Application'>"
    "<property name='ToolkitName' type='s' access='read'/>"
    "<property name='ToolkitVersion' type='s' access='read'/>"
    "<property name='AtspiVersion' type='s' access='read'/>"
    "<property name='InterfaceVersion' type='i' access='read'/>"
    "<property name='Id' type='i' access='readwrite'/>"
    "</interface>"
    "</node>";

static GDBusNodeInfo *g_node_info = NULL;
static GDBusNodeInfo *g_root_info = NULL;

static gchar *bytes_text(moonbit_bytes_t bytes);

static gchar *path_for(guint64 window_id, guint64 id) {
  return g_strdup_printf("/org/moui/Accessibility/w%llu/n%llu",
                         (unsigned long long)window_id,
                         (unsigned long long)id);
}

static MouiAtspiNode *node_for_path(const gchar *path) {
  return g_nodes ? g_hash_table_lookup(g_nodes, path) : NULL;
}

static void free_window(gpointer data) {
  MouiAtspiWindow *window = data;
  if (!window) return;
  if (window->actions) g_queue_free_full(window->actions, g_free);
  g_free(window);
}

static MouiAtspiWindow *window_for(guint64 window_id, gboolean create) {
  if (!g_windows) return NULL;
  MouiAtspiWindow *window = g_hash_table_lookup(g_windows, &window_id);
  if (window || !create) return window;
  guint64 *key = g_new(guint64, 1);
  *key = window_id;
  window = g_new0(MouiAtspiWindow, 1);
  window->id = window_id;
  window->actions = g_queue_new();
  g_hash_table_insert(g_windows, key, window);
  return window;
}

static const gchar *bus_name(void) {
  const gchar *name = g_connection ? g_dbus_connection_get_unique_name(g_connection) : NULL;
  return name ? name : "";
}

static gboolean evidence_enabled(void) {
  if (!g_evidence) {
    const gchar *flag = g_getenv("MOUI_ACCESSIBILITY_EVIDENCE");
    g_evidence = flag && g_strcmp0(flag, "1") == 0;
  }
  return g_evidence;
}

MOONBIT_FFI_EXPORT int32_t moui_linux_atspi_evidence_enabled(void) {
  return evidence_enabled() ? 1 : 0;
}

static void record_evidence(const gchar *message) {
  if (!evidence_enabled() || !message) return;
  fprintf(stderr, "moui-a11y %s\n", message);
  fflush(stderr);
}

static void emit_state_changed(const gchar *path, const gchar *state,
                               gboolean value) {
  if (!g_connection || !path || !state) return;
  GVariantBuilder properties;
  g_variant_builder_init(&properties, G_VARIANT_TYPE("a{sv}"));
  GError *error = NULL;
  gboolean sent = g_dbus_connection_emit_signal(
      g_connection, NULL, path, "org.a11y.atspi.Event.Object",
      "StateChanged",
      g_variant_new("(siiva{sv})", state, value ? 1 : 0, 0,
                    g_variant_new_string("0"), &properties),
      &error);
  if (!sent) {
    g_warning("failed to emit AT-SPI state change %s at %s: %s", state, path,
              error ? error->message : "unknown error");
    g_clear_error(&error);
  }
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_record_evidence(
    moonbit_bytes_t message) {
  if (!evidence_enabled()) return;
  gchar *text = bytes_text(message);
  record_evidence(text);
  g_free(text);
}

static gchar *bytes_text(moonbit_bytes_t bytes) {
  return g_strndup((const gchar *)bytes, (gsize)Moonbit_array_length(bytes));
}

static GPtrArray *id_paths(guint64 window_id, const gchar *ids) {
  GPtrArray *paths = g_ptr_array_new_with_free_func(g_free);
  gchar **parts = g_strsplit(ids ? ids : "", ",", -1);
  for (gchar **part = parts; part && *part; ++part) {
    if (**part) {
      g_ptr_array_add(paths,
                      path_for(window_id, g_ascii_strtoull(*part, NULL, 10)));
    }
  }
  g_strfreev(parts);
  return paths;
}

/* method_call owns g_lock while constructing a generation-pinned request. */
static gboolean enqueue_action_locked(MouiAtspiNode *node, const gchar *kind,
                                      const gchar *value) {
  if (!node || !kind) return FALSE;
  MouiAtspiWindow *window = window_for(node->window_id, FALSE);
  if (!window || !window->actions) return FALSE;
  gchar *escaped = g_strescape(value ? value : "", NULL);
  gchar *payload = g_strdup_printf(
      "{\"node_id\":\"%llu\",\"generation\":\"%llu\","
      "\"kind\":\"%s\",\"value\":\"%s\"}",
      (unsigned long long)node->id,
      (unsigned long long)node->generation, kind, escaped ? escaped : "");
  g_free(escaped);
  while (g_queue_get_length(window->actions) >= 256) {
    g_free(g_queue_pop_head(window->actions));
  }
  g_queue_push_tail(window->actions, payload);
  if (kind && evidence_enabled()) {
    gchar *escaped_value = g_strescape(value ? value : "", NULL);
    gchar line[512];
    g_snprintf(line, sizeof(line),
               "action-request id=%s node=%llu generation=%llu kind=%s value=%s",
               node->semantic_id && *node->semantic_id ? node->semantic_id : "",
               (unsigned long long)node->id,
               (unsigned long long)node->generation, kind,
               escaped_value ? escaped_value : "");
    record_evidence(line);
    g_free(escaped_value);
  }
  return TRUE;
}

static GVariant *empty_pair(void) {
  return g_variant_new("((so))", "", "/");
}

static void return_children(GDBusMethodInvocation *invocation,
                            MouiAtspiNode *node) {
  GVariantBuilder builder;
  g_variant_builder_init(&builder, G_VARIANT_TYPE("a(so)"));
  if (node && node->children) {
    for (guint i = 0; i < node->children->len; ++i) {
      const gchar *path = g_ptr_array_index(node->children, i);
      g_variant_builder_add(&builder, "(so)", bus_name(), path);
    }
  }
  g_dbus_method_invocation_return_value(invocation,
                                        g_variant_new("(a(so))", &builder));
}

static guint64 state_mask(MouiAtspiNode *node) {
  guint64 state = 0;
  if (!node) return state;
  MouiAtspiWindow *window = window_for(node->window_id, FALSE);
  /* Bits are the AtspiStateType enumeration values, not MoUI request flags. */
  if (window && window->active && node->id == window->root)
    state |= (guint64)1 << 1; /* ACTIVE */
  if (window && window->minimized && node->id == window->root)
    state |= (guint64)1 << 15; /* ICONIFIED */
  if (!node->disabled) {
    state |= (guint64)1 << 8;  /* ENABLED */
    state |= (guint64)1 << 24; /* SENSITIVE */
  }
  state |= (guint64)1 << 25; /* SHOWING */
  state |= (guint64)1 << 30; /* VISIBLE */
  if (node->focused) state |= (guint64)1 << 12;
  if (node->selected) state |= (guint64)1 << 23;
  if (node->checked) state |= (guint64)1 << 4;
  if (node->mixed) state |= (guint64)1 << 32;
  if (node->readonly) state |= (guint64)1 << 43;
  if (node->editable) state |= (guint64)1 << 7;
  if (node->multiline) state |= (guint64)1 << 17;
  if (node->pressed) state |= (guint64)1 << 20;
  if (node->expanded) state |= (guint64)1 << 10;
  if (node->invalid) state |= (guint64)1 << 36;
  if (node->required) state |= (guint64)1 << 33;
  if (node->busy) state |= (guint64)1 << 3;
  if (node->modal) state |= (guint64)1 << 16;
  if (node->actions & (1u << 1)) state |= (guint64)1 << 11;
  if (node->actions & ((1u << 6) | (1u << 7))) state |= (guint64)1 << 9;
  if (node->role == 7 || node->role == 44)
    state |= (guint64)1 << 41; /* CHECKABLE */
  return state;
}

static const gchar *action_name(guint bit) {
  switch (bit) {
  case 0: return "activate";
  case 1: return "focus";
  case 2: return "set_text";
  case 3: return "submit";
  case 4: return "scroll_forward";
  case 5: return "select";
  case 6: return "expand";
  case 7: return "collapse";
  case 8: return "dismiss";
  case 9: return "increment";
  case 10: return "decrement";
  case 11: return "set_numeric_value";
  case 12: return "set_selection";
  case 13: return "show_menu";
  default: return "";
  }
}

static guint action_count(const MouiAtspiNode *node) {
  if (!node) return 0;
  guint count = 0;
  for (guint bit = 0; bit < 14; ++bit) {
    if (node->actions & (1u << bit)) ++count;
  }
  return count;
}

static guint action_bit_at(const MouiAtspiNode *node, gint requested) {
  if (!node || requested < 0) return G_MAXUINT;
  guint advertised = 0;
  for (guint bit = 0; bit < 14; ++bit) {
    if (!(node->actions & (1u << bit))) continue;
    if ((gint)advertised == requested) return bit;
    ++advertised;
  }
  return G_MAXUINT;
}

/* Values from the AT-SPI relation enum. Keep this table local to the native
 * adapter; the neutral DTO intentionally does not depend on AT-SPI headers. */
enum {
  kRelationLabelledBy = 2,
  kRelationControllerFor = 4,
  kRelationDescribedBy = 16,
  kRelationErrorMessage = 20,
};

static guint role_code(const gchar *role) {
  if (g_strcmp0(role, "alert") == 0) return 2;
  if (g_strcmp0(role, "check box") == 0) return 7;
  if (g_strcmp0(role, "dialog") == 0) return 16;
  if (g_strcmp0(role, "entry") == 0) return 79;
  if (g_strcmp0(role, "image") == 0) return 27;
  if (g_strcmp0(role, "link") == 0) return 88;
  if (g_strcmp0(role, "list") == 0) return 31;
  if (g_strcmp0(role, "list item") == 0) return 32;
  if (g_strcmp0(role, "progress bar") == 0) return 42;
  if (g_strcmp0(role, "push button") == 0) return 43;
  if (g_strcmp0(role, "radio button") == 0) return 44;
  if (g_strcmp0(role, "scroll pane") == 0) return 49;
  if (g_strcmp0(role, "separator") == 0) return 50;
  if (g_strcmp0(role, "slider") == 0) return 51;
  if (g_strcmp0(role, "status bar") == 0 || g_strcmp0(role, "status") == 0)
    return 54;
  if (g_strcmp0(role, "table") == 0) return 55;
  if (g_strcmp0(role, "table cell") == 0) return 56;
  if (g_strcmp0(role, "tree") == 0) return 65;
  if (g_strcmp0(role, "window") == 0) return 69;
  if (g_strcmp0(role, "application") == 0) return 75;
  if (g_strcmp0(role, "heading") == 0) return 83;
  if (g_strcmp0(role, "table row") == 0) return 90;
  if (g_strcmp0(role, "tree item") == 0) return 91;
  return 39;
}

static void add_relation(GVariantBuilder *relations, guint relation_type,
                         GPtrArray *targets) {
  if (!targets || targets->len == 0) return;
  GVariantBuilder target_builder;
  g_variant_builder_init(&target_builder, G_VARIANT_TYPE("a(so)"));
  for (guint i = 0; i < targets->len; ++i) {
    g_variant_builder_add(&target_builder, "(so)", bus_name(),
                          (gchar *)g_ptr_array_index(targets, i));
  }
  g_variant_builder_add(relations, "(u@a(so))", relation_type,
                        g_variant_builder_end(&target_builder));
}

static guint root_window_count(void) {
  return g_root_windows ? g_root_windows->len : 0;
}

static void rebuild_root_windows_locked(void) {
  if (!g_root_windows) g_root_windows = g_ptr_array_new_with_free_func(g_free);
  g_ptr_array_set_size(g_root_windows, 0);
  if (!g_windows) return;
  GHashTableIter iter;
  gpointer key = NULL;
  gpointer value = NULL;
  g_hash_table_iter_init(&iter, g_windows);
  while (g_hash_table_iter_next(&iter, &key, &value)) {
    MouiAtspiWindow *window = value;
    if (!window || window->root == 0) continue;
    g_ptr_array_add(g_root_windows, path_for(window->id, window->root));
  }
}

static guint64 window_node_count(guint64 window_id) {
  if (!g_nodes) return 0;
  GHashTableIter iter;
  gpointer value = NULL;
  guint64 count = 0;
  g_hash_table_iter_init(&iter, g_nodes);
  while (g_hash_table_iter_next(&iter, NULL, &value)) {
    MouiAtspiNode *node = value;
    if (node && node->window_id == window_id) count += 1;
  }
  return count;
}

static void return_root_children(GDBusMethodInvocation *invocation) {
  GVariantBuilder builder;
  g_variant_builder_init(&builder, G_VARIANT_TYPE("a(so)"));
  for (guint i = 0; g_root_windows && i < g_root_windows->len; ++i) {
    g_variant_builder_add(&builder, "(so)", bus_name(),
                          (const gchar *)g_ptr_array_index(g_root_windows, i));
  }
  g_dbus_method_invocation_return_value(invocation,
                                        g_variant_new("(a(so))", &builder));
}

static void root_application_reference(GVariantBuilder *builder) {
  g_variant_builder_add(builder, "(so)", bus_name(), k_app_root_path);
}

static gboolean node_has_value(MouiAtspiNode *node) {
  if (!node) return FALSE;
  return node->role == 51 || node->role == 42;
}

static gboolean node_has_text(MouiAtspiNode *node) {
  if (!node) return FALSE;
  return node->role == 79 || node->editable || node->multiline ||
         (node->value && *node->value);
}

static gboolean node_has_selection(MouiAtspiNode *node) {
  if (!node) return FALSE;
  return node->selection_start >= 0 || (node->actions & (1u << 12));
}

static gboolean node_has_editable_text(MouiAtspiNode *node) {
  return node && node->editable;
}

static void append_node_interfaces(GVariantBuilder *builder,
                                   MouiAtspiNode *node) {
  g_variant_builder_add(builder, "s", "org.a11y.atspi.Accessible");
  g_variant_builder_add(builder, "s", "org.a11y.atspi.Component");
  if (node && node->actions)
    g_variant_builder_add(builder, "s", "org.a11y.atspi.Action");
  if (node_has_value(node))
    g_variant_builder_add(builder, "s", "org.a11y.atspi.Value");
  if (node_has_text(node))
    g_variant_builder_add(builder, "s", "org.a11y.atspi.Text");
  if (node_has_selection(node))
    g_variant_builder_add(builder, "s", "org.a11y.atspi.Selection");
  if (node_has_editable_text(node))
    g_variant_builder_add(builder, "s", "org.a11y.atspi.EditableText");
}

static void method_call(GDBusConnection *connection, const gchar *sender,
                        const gchar *object_path, const gchar *interface_name,
                        const gchar *method_name, GVariant *parameters,
                        GDBusMethodInvocation *invocation, gpointer user_data) {
  (void)connection; (void)sender; (void)user_data;
  if (evidence_enabled()) {
    gchar *line = g_strdup_printf("rpc object=%s interface=%s method=%s",
                                  object_path, interface_name, method_name);
    record_evidence(line);
    g_free(line);
  }
  g_mutex_lock(&g_lock);
  if (g_strcmp0(object_path, k_app_root_path) == 0) {
    if (g_strcmp0(interface_name, "org.a11y.atspi.Accessible") == 0) {
      if (g_strcmp0(method_name, "GetRole") == 0)
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(u)", 75u));
      else if (g_strcmp0(method_name, "GetRoleName") == 0 ||
               g_strcmp0(method_name, "GetLocalizedRoleName") == 0)
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(s)", "application"));
      else if (g_strcmp0(method_name, "GetState") == 0) {
        /* libatspi decodes GetState as a packed 64-bit state bitfield in two
         * uint32 values: low word first, high word second. */
        guint64 mask = ((guint64)1 << 8) | ((guint64)1 << 24) |
                       ((guint64)1 << 25) | ((guint64)1 << 30);
        guint32 words[2] = {(guint32)(mask & 0xffffffffu),
                            (guint32)(mask >> 32)};
        GVariantBuilder states; g_variant_builder_init(&states, G_VARIANT_TYPE("au"));
        g_variant_builder_add(&states, "u", words[0]);
        g_variant_builder_add(&states, "u", words[1]);
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(au)", &states));
      } else if (g_strcmp0(method_name, "GetAttributes") == 0) {
        GVariantBuilder attributes; g_variant_builder_init(&attributes, G_VARIANT_TYPE("a{ss}"));
        g_variant_builder_add(&attributes, "{ss}", "toolkit", "moui");
        g_variant_builder_add(&attributes, "{ss}", "atspi-version", "2.1");
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(a{ss})", &attributes));
      } else if (g_strcmp0(method_name, "GetApplication") == 0)
        g_dbus_method_invocation_return_value(
            invocation, g_variant_new("((so))", bus_name(), k_app_root_path));
      else if (g_strcmp0(method_name, "GetParent") == 0)
        g_dbus_method_invocation_return_value(
            invocation, g_variant_new("((so))", "org.a11y.atspi.Registry", k_app_root_path));
      else if (g_strcmp0(method_name, "GetChildren") == 0)
        return_root_children(invocation);
      else if (g_strcmp0(method_name, "GetChildAtIndex") == 0) {
        gint index = 0; g_variant_get(parameters, "(i)", &index);
        if (!g_root_windows || index < 0 || (guint)index >= g_root_windows->len)
          g_dbus_method_invocation_return_value(invocation, empty_pair());
        else
          g_dbus_method_invocation_return_value(
              invocation, g_variant_new("((so))", bus_name(),
                                        (gchar *)g_ptr_array_index(g_root_windows, index)));
      } else if (g_strcmp0(method_name, "GetIndexInParent") == 0)
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(i)", -1));
      else if (g_strcmp0(method_name, "GetRelationSet") == 0) {
        GVariantBuilder relations; g_variant_builder_init(&relations, G_VARIANT_TYPE("a(ua(so))"));
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(a(ua(so)))", &relations));
      } else if (g_strcmp0(method_name, "GetInterfaces") == 0) {
        GVariantBuilder interfaces; g_variant_builder_init(&interfaces, G_VARIANT_TYPE("as"));
        g_variant_builder_add(&interfaces, "s", "org.a11y.atspi.Accessible");
        g_variant_builder_add(&interfaces, "s", "org.a11y.atspi.Application");
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(as)", &interfaces));
      } else {
        g_dbus_method_invocation_return_dbus_error(
            invocation, "org.a11y.atspi.Error.UnknownMethod", "unknown application method");
      }
    } else if (g_strcmp0(interface_name, "org.a11y.atspi.Application") == 0) {
      g_dbus_method_invocation_return_dbus_error(
          invocation, "org.a11y.atspi.Error.UnknownMethod", "application properties only");
    }
    g_mutex_unlock(&g_lock);
    return;
  }
  MouiAtspiNode *node = node_for_path(object_path);
  if (!node) {
    g_mutex_unlock(&g_lock);
    g_dbus_method_invocation_return_dbus_error(invocation,
                                               "org.a11y.atspi.Error", "object unavailable");
    return;
  }
  if (g_strcmp0(interface_name, "org.a11y.atspi.Accessible") == 0) {
    if (g_strcmp0(method_name, "GetRole") == 0)
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(u)", node->role));
    else if (g_strcmp0(method_name, "GetRoleName") == 0 ||
             g_strcmp0(method_name, "GetLocalizedRoleName") == 0)
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(s)", node->role_name));
    else if (g_strcmp0(method_name, "GetState") == 0) {
      guint64 mask = state_mask(node);
      guint32 words[2] = {(guint32)(mask & 0xffffffffu),
                          (guint32)(mask >> 32)};
      GVariantBuilder states; g_variant_builder_init(&states, G_VARIANT_TYPE("au"));
      g_variant_builder_add(&states, "u", words[0]);
      g_variant_builder_add(&states, "u", words[1]);
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(au)", &states));
    } else if (g_strcmp0(method_name, "GetAttributes") == 0) {
      GVariantBuilder attributes; g_variant_builder_init(&attributes, G_VARIANT_TYPE("a{ss}"));
      gchar number[64];
      g_variant_builder_add(&attributes, "{ss}", "semantic-id",
                            node->semantic_id ? node->semantic_id : "");
      g_variant_builder_add(&attributes, "{ss}", "name",
                            node->name ? node->name : "");
      if (node->description && *node->description)
        g_variant_builder_add(&attributes, "{ss}", "description", node->description);
      g_snprintf(number, sizeof(number), "%d", node->row_count);
      g_variant_builder_add(&attributes, "{ss}", "row-count", number);
      g_snprintf(number, sizeof(number), "%d", node->column_count);
      g_variant_builder_add(&attributes, "{ss}", "column-count", number);
      g_snprintf(number, sizeof(number), "%d", node->set_size);
      g_variant_builder_add(&attributes, "{ss}", "set-size", number);
      g_snprintf(number, sizeof(number), "%d", node->set_position);
      g_variant_builder_add(&attributes, "{ss}", "set-position", number);
      if (node->live == 1)
        g_variant_builder_add(&attributes, "{ss}", "live", "polite");
      else if (node->live == 2)
        g_variant_builder_add(&attributes, "{ss}", "live", "assertive");
      if (node->live_atomic)
        g_variant_builder_add(&attributes, "{ss}", "atomic", "true");
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(a{ss})", &attributes));
    } else if (g_strcmp0(method_name, "GetApplication") == 0) {
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("((so))", bus_name(), k_app_root_path));
    }
    else if (g_strcmp0(method_name, "GetParent") == 0)
      g_dbus_method_invocation_return_value(invocation, node->parent_path ? g_variant_new("((so))", bus_name(), node->parent_path) : g_variant_new("((so))", "", "/"));
    else if (g_strcmp0(method_name, "GetChildAtIndex") == 0) {
      gint index = 0; g_variant_get(parameters, "(i)", &index);
      if (!node->children || index < 0 || (guint)index >= node->children->len)
        g_dbus_method_invocation_return_value(invocation, empty_pair());
      else g_dbus_method_invocation_return_value(invocation, g_variant_new("((so))", bus_name(), (gchar *)g_ptr_array_index(node->children, index)));
    } else if (g_strcmp0(method_name, "GetChildren") == 0) return_children(invocation, node);
    else if (g_strcmp0(method_name, "GetIndexInParent") == 0) {
      gint index = -1;
      if (node->parent_path &&
          g_strcmp0(node->parent_path, k_app_root_path) == 0) {
        MouiAtspiWindow *window = window_for(node->window_id, FALSE);
        gchar *root_path = window ? path_for(window->id, window->root) : NULL;
        if (root_path && g_root_windows) {
          for (guint i = 0; i < g_root_windows->len; ++i) {
            if (g_strcmp0(g_ptr_array_index(g_root_windows, i), root_path) == 0)
              index = (gint)i;
          }
        }
        g_free(root_path);
      } else if (node->parent_path) {
        MouiAtspiNode *parent = node_for_path(node->parent_path);
        if (parent && parent->children) for (guint i = 0; i < parent->children->len; ++i) if (g_strcmp0(g_ptr_array_index(parent->children, i), object_path) == 0) index = (gint)i;
      }
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(i)", index));
    } else if (g_strcmp0(method_name, "GetRelationSet") == 0) {
      GVariantBuilder relations; g_variant_builder_init(&relations, G_VARIANT_TYPE("a(ua(so))"));
      add_relation(&relations, kRelationLabelledBy, node->labelled_by);
      add_relation(&relations, kRelationDescribedBy, node->described_by);
      add_relation(&relations, kRelationControllerFor, node->controls);
      add_relation(&relations, kRelationErrorMessage, node->error_message);
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(a(ua(so)))", &relations));
    } else if (g_strcmp0(method_name, "GetToolkitName") == 0 || g_strcmp0(method_name, "GetToolkitVersion") == 0 || g_strcmp0(method_name, "GetAtspiVersion") == 0 || g_strcmp0(method_name, "GetLocale") == 0)
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(s)", "moui"));
    else if (g_strcmp0(method_name, "GetInterfaces") == 0) {
      GVariantBuilder interfaces; g_variant_builder_init(&interfaces, G_VARIANT_TYPE("as"));
      append_node_interfaces(&interfaces, node);
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(as)", &interfaces));
    }
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.Component") == 0) {
    if (g_strcmp0(method_name, "GetExtents") == 0)
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("((iiii))", (gint)node->frame_x,
                                    (gint)node->frame_y, (gint)node->frame_width,
                                    (gint)node->frame_height));
    else if (g_strcmp0(method_name, "GetPosition") == 0)
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(ii)", (gint)node->frame_x,
                                    (gint)node->frame_y));
    else if (g_strcmp0(method_name, "GetSize") == 0)
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(ii)", (gint)node->frame_width,
                                    (gint)node->frame_height));
    else if (g_strcmp0(method_name, "GetLayer") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(u)", 0u));
    else if (g_strcmp0(method_name, "GetMDIZOrder") == 0)
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(n)", (gint16)0));
    else if (g_strcmp0(method_name, "GrabFocus") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(b)", enqueue_action_locked(node, "focus", "")));
    else if (g_strcmp0(method_name, "GetAlpha") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(d)", 1.0));
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.Action") == 0) {
    if (g_strcmp0(method_name, "GetActions") == 0) {
      GVariantBuilder actions; g_variant_builder_init(&actions, G_VARIANT_TYPE("a(sss)"));
      for (guint i = 0; i < 14; ++i) if (node->actions & (1u << i)) g_variant_builder_add(&actions, "(sss)", action_name(i), action_name(i), "");
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(a(sss))", &actions));
    } else if (g_strcmp0(method_name, "DoAction") == 0) {
      gint requested = -1;
      g_variant_get(parameters, "(i)", &requested);
      guint bit = action_bit_at(node, requested);
      const gchar *kind = bit == G_MAXUINT ? NULL : action_name(bit);
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(b)", enqueue_action_locked(node, kind, "")));
    } else if (g_strcmp0(method_name, "GetDescription") == 0 ||
               g_strcmp0(method_name, "GetName") == 0 ||
               g_strcmp0(method_name, "GetLocalizedName") == 0) {
      gint requested = -1;
      g_variant_get(parameters, "(i)", &requested);
      guint bit = action_bit_at(node, requested);
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(s)", bit == G_MAXUINT ? "" : action_name(bit)));
    } else if (g_strcmp0(method_name, "GetKeyBinding") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(s)", ""));
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.Value") == 0) {
    if (g_strcmp0(method_name, "GetCurrentValue") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(d)", node->current));
    else if (g_strcmp0(method_name, "GetMinimumValue") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(d)", node->minimum));
    else if (g_strcmp0(method_name, "GetMaximumValue") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(d)", node->maximum));
    else if (g_strcmp0(method_name, "GetMinimumIncrement") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(d)", node->increment));
    else if (g_strcmp0(method_name, "SetCurrentValue") == 0) {
      gdouble value = 0.0;
      gchar buffer[G_ASCII_DTOSTR_BUF_SIZE];
      g_variant_get(parameters, "(d)", &value);
      g_ascii_dtostr(buffer, sizeof(buffer), value);
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(b)",
              (node->actions & (1u << 11)) &&
              enqueue_action_locked(node, "set_numeric_value", buffer)));
    }
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.Text") == 0) {
    if (g_strcmp0(method_name, "GetText") == 0) {
      gint start = 0;
      gint end = -1;
      g_variant_get(parameters, "(ii)", &start, &end);
      gint count = (gint)g_utf8_strlen(node->value ? node->value : "", -1);
      if (start < 0) start = 0;
      if (end < 0 || end > count) end = count;
      if (end < start) end = start;
      gchar *text = g_utf8_substring(node->value ? node->value : "", start, end);
      g_dbus_method_invocation_return_value(invocation, g_variant_new("(s)", text));
      g_free(text);
    }
    else if (g_strcmp0(method_name, "GetCharacterCount") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(i)", (gint)g_utf8_strlen(node->value, -1)));
    else if (g_strcmp0(method_name, "GetCaretOffset") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(i)", node->caret));
    else if (g_strcmp0(method_name, "SetCaretOffset") == 0) {
      gint offset = -1;
      gchar buffer[64];
      g_variant_get(parameters, "(i)", &offset);
      g_snprintf(buffer, sizeof(buffer), "%d,%d", offset, offset);
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(b)",
              (node->actions & (1u << 12)) &&
              enqueue_action_locked(node, "set_selection", buffer)));
    } else if (g_strcmp0(method_name, "SetSelection") == 0) {
      gint selection = 0;
      gint start = 0;
      gint end = 0;
      gchar buffer[64];
      g_variant_get(parameters, "(iii)", &selection, &start, &end);
      (void)selection;
      g_snprintf(buffer, sizeof(buffer), "%d,%d", start, end);
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(b)",
              (node->actions & (1u << 12)) &&
              enqueue_action_locked(node, "set_selection", buffer)));
    }
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.EditableText") == 0) {
    if (g_strcmp0(method_name, "SetTextContents") == 0) {
      const gchar *text = "";
      g_variant_get(parameters, "(&s)", &text);
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(b)",
              (node->actions & (1u << 2)) &&
              enqueue_action_locked(node, "set_text", text)));
    }
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.Selection") == 0) {
    if (g_strcmp0(method_name, "GetNSelections") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("(i)", node->selection_start >= 0 ? 1 : 0));
    else if (g_strcmp0(method_name, "GetSelection") == 0) g_dbus_method_invocation_return_value(invocation, g_variant_new("((ii))", node->selection_start, node->selection_end));
    else if (g_strcmp0(method_name, "ClearSelection") == 0)
      g_dbus_method_invocation_return_value(
          invocation, g_variant_new("(b)",
              (node->actions & (1u << 12)) &&
              enqueue_action_locked(node, "set_selection", "0,0")));
  }
  g_mutex_unlock(&g_lock);
}

static GVariant *node_get_property(GDBusConnection *connection,
                                   const gchar *sender, const gchar *object_path,
                                   const gchar *interface_name,
                                   const gchar *property_name, GError **error,
                                   gpointer user_data) {
  (void)connection; (void)sender; (void)user_data;
  g_mutex_lock(&g_lock);
  MouiAtspiNode *node = node_for_path(object_path);
  if (!node) {
    g_mutex_unlock(&g_lock);
    g_set_error(error, G_IO_ERROR, G_IO_ERROR_NOT_FOUND, "object unavailable");
    return NULL;
  }
  GVariant *result = NULL;
  if (g_strcmp0(interface_name, "org.a11y.atspi.Accessible") == 0) {
    if (g_strcmp0(property_name, "Name") == 0)
      result = g_variant_new_string(node->name ? node->name : "");
    else if (g_strcmp0(property_name, "Description") == 0)
      result = g_variant_new_string(node->description ? node->description : "");
    else if (g_strcmp0(property_name, "Parent") == 0) {
      if (node->parent_path)
        result = g_variant_new("(so)", bus_name(), node->parent_path);
      else
        result = g_variant_new("(so)", "", "/");
    } else if (g_strcmp0(property_name, "ChildCount") == 0)
      result = g_variant_new_int32(node->children ? (gint)node->children->len : 0);
    else if (g_strcmp0(property_name, "Locale") == 0)
      result = g_variant_new_string("C");
    else if (g_strcmp0(property_name, "AccessibleId") == 0)
      result = g_variant_new_string(
          node->semantic_id && *node->semantic_id ? node->semantic_id : object_path);
    else if (g_strcmp0(property_name, "HelpText") == 0)
      result = g_variant_new_string("");
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.Action") == 0) {
    if (g_strcmp0(property_name, "NActions") == 0)
      result = g_variant_new_int32((gint)action_count(node));
  }
  g_mutex_unlock(&g_lock);
  if (!result)
    g_set_error(error, G_IO_ERROR, G_IO_ERROR_NOT_SUPPORTED,
                "unsupported property %s", property_name);
  return result;
}

static gboolean node_set_property(GDBusConnection *connection,
                                  const gchar *sender, const gchar *object_path,
                                  const gchar *interface_name,
                                  const gchar *property_name, GVariant *value,
                                  GError **error, gpointer user_data) {
  (void)connection; (void)sender; (void)object_path; (void)interface_name;
  (void)value; (void)user_data;
  g_set_error(error, G_IO_ERROR, G_IO_ERROR_PERMISSION_DENIED,
              "%s is read-only", property_name);
  return FALSE;
}

static GVariant *root_get_property(GDBusConnection *connection,
                                   const gchar *sender, const gchar *object_path,
                                   const gchar *interface_name,
                                   const gchar *property_name, GError **error,
                                   gpointer user_data) {
  (void)connection; (void)sender; (void)object_path; (void)user_data;
  g_mutex_lock(&g_lock);
  GVariant *result = NULL;
  if (g_strcmp0(interface_name, "org.a11y.atspi.Accessible") == 0) {
    if (g_strcmp0(property_name, "Name") == 0)
      result = g_variant_new_string("MoUI Showcase");
    else if (g_strcmp0(property_name, "Description") == 0)
      result = g_variant_new_string("MoUI AT-SPI accessibility application");
    else if (g_strcmp0(property_name, "Parent") == 0)
      result = g_variant_new("(so)", "org.a11y.atspi.Registry", k_app_root_path);
    else if (g_strcmp0(property_name, "ChildCount") == 0)
      result = g_variant_new_int32((gint)root_window_count());
    else if (g_strcmp0(property_name, "Locale") == 0)
      result = g_variant_new_string("C");
    else if (g_strcmp0(property_name, "AccessibleId") == 0)
      result = g_variant_new_string("moui.application");
    else if (g_strcmp0(property_name, "HelpText") == 0)
      result = g_variant_new_string("");
  } else if (g_strcmp0(interface_name, "org.a11y.atspi.Application") == 0) {
    if (g_strcmp0(property_name, "ToolkitName") == 0)
      result = g_variant_new_string("MoUI");
    else if (g_strcmp0(property_name, "ToolkitVersion") == 0)
      result = g_variant_new_string("0.1");
    else if (g_strcmp0(property_name, "AtspiVersion") == 0)
      result = g_variant_new_string("2.1");
    else if (g_strcmp0(property_name, "InterfaceVersion") == 0)
      result = g_variant_new_int32(1);
    else if (g_strcmp0(property_name, "Id") == 0)
      result = g_variant_new_int32(g_app_id);
  }
  g_mutex_unlock(&g_lock);
  if (!result)
    g_set_error(error, G_IO_ERROR, G_IO_ERROR_NOT_SUPPORTED,
                "unsupported application property %s", property_name);
  return result;
}

static gboolean root_set_property(GDBusConnection *connection,
                                  const gchar *sender, const gchar *object_path,
                                  const gchar *interface_name,
                                  const gchar *property_name, GVariant *value,
                                  GError **error, gpointer user_data) {
  (void)connection; (void)sender; (void)object_path; (void)user_data;
  if (g_strcmp0(interface_name, "org.a11y.atspi.Application") == 0 &&
      g_strcmp0(property_name, "Id") == 0 &&
      g_variant_is_of_type(value, G_VARIANT_TYPE_INT32)) {
    g_mutex_lock(&g_lock);
    g_app_id = g_variant_get_int32(value);
    g_mutex_unlock(&g_lock);
    return TRUE;
  }
  g_set_error(error, G_IO_ERROR, G_IO_ERROR_PERMISSION_DENIED,
              "%s is read-only", property_name);
  return FALSE;
}

static const GDBusInterfaceVTable k_vtable = {
    .method_call = method_call,
    .get_property = node_get_property,
    .set_property = node_set_property,
};

static const GDBusInterfaceVTable k_root_vtable = {
    .method_call = method_call,
    .get_property = root_get_property,
    .set_property = root_set_property,
};

static gboolean ensure_bus(void) {
  if (g_ready) return TRUE;
  GError *error = NULL;
  g_context = g_main_context_default();
  g_session_connection = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
  if (!g_session_connection) {
    g_clear_error(&error);
    return FALSE;
  }
  const gchar *override = g_getenv("MOUI_ATSPI_BUS_ADDRESS");
  if (override && *override) {
    g_accessibility_bus_address = g_strdup(override);
  } else {
    GVariant *address_reply = g_dbus_connection_call_sync(
        g_session_connection, "org.a11y.Bus", "/org/a11y/bus",
        "org.a11y.Bus", "GetAddress", NULL, G_VARIANT_TYPE("(s)"),
        G_DBUS_CALL_FLAGS_NONE, -1, NULL, &error);
    if (!address_reply) {
      g_clear_error(&error);
      return FALSE;
    }
    const gchar *address = NULL;
    g_variant_get(address_reply, "(&s)", &address);
    g_accessibility_bus_address = g_strdup(address ? address : "");
    g_variant_unref(address_reply);
  }
  if (!g_accessibility_bus_address || !*g_accessibility_bus_address) {
    return FALSE;
  }
  g_connection = g_dbus_connection_new_for_address_sync(
      g_accessibility_bus_address,
      G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT |
          G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION,
      NULL, NULL, &error);
  if (!g_connection) {
    g_clear_error(&error);
    return FALSE;
  }
  g_dbus_connection_set_exit_on_close(g_connection, FALSE);
  g_nodes = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, free_node);
  g_windows = g_hash_table_new_full(g_int64_hash, g_int64_equal, g_free,
                                    free_window);
  g_root_windows = g_ptr_array_new_with_free_func(g_free);
  g_root_registrations = g_array_new(FALSE, FALSE, sizeof(guint));
  g_node_info = g_dbus_node_info_new_for_xml(k_xml, &error);
  if (!g_node_info) {
    g_clear_error(&error);
    return FALSE;
  }
  g_root_info = g_dbus_node_info_new_for_xml(k_root_xml, &error);
  if (!g_root_info) {
    g_clear_error(&error);
    return FALSE;
  }
  for (guint i = 0; g_root_info->interfaces[i]; ++i) {
    guint registration = g_dbus_connection_register_object(
        g_connection, k_app_root_path, g_root_info->interfaces[i],
        &k_root_vtable, NULL, NULL, &error);
    if (!registration) {
      g_clear_error(&error);
      return FALSE;
    }
    g_array_append_val(g_root_registrations, registration);
  }
  // The Wayland host loop otherwise blocks in poll(2) forever once the app is
  // idle. This coarse source gives `moui_linux_timer_pump` a deadline so the
  // loop wakes often enough to dispatch AT-SPI D-Bus requests.
  g_timeout_add(8, atspi_keepalive, NULL);
  g_ready = TRUE;
  if (evidence_enabled()) {
    gchar *line = g_strdup_printf("bus status=attached name=%s", bus_name());
    record_evidence(line);
    g_free(line);
  }
  return TRUE;
}

static void embed_finished(GObject *source, GAsyncResult *result,
                           gpointer user_data) {
  (void)user_data;
  GError *error = NULL;
  GVariant *reply = g_dbus_connection_call_finish(
      G_DBUS_CONNECTION(source), result, &error);
  g_mutex_lock(&g_lock);
  g_embed_pending = FALSE;
  if (reply) {
    g_embedded = TRUE;
    g_variant_unref(reply);
    record_evidence("embed status=embedded");
  } else {
    record_evidence(error && error->message
                        ? error->message
                        : "embed status=failed");
    g_clear_error(&error);
  }
  g_mutex_unlock(&g_lock);
}

static gboolean atspi_keepalive(gpointer user_data) {
  (void)user_data;
  return TRUE;
}

static gboolean ensure_embedded(void) {
  if (g_embedded) return TRUE;
  if (!g_ready || !g_connection || root_window_count() == 0) return FALSE;
  g_mutex_lock(&g_lock);
  if (g_embed_pending) {
    g_mutex_unlock(&g_lock);
    return FALSE;
  }
  g_embed_pending = TRUE;
  g_mutex_unlock(&g_lock);
  g_dbus_connection_call(
      g_connection, "org.a11y.atspi.Registry", k_app_root_path,
      "org.a11y.atspi.Socket", "Embed",
      g_variant_new("((so))", bus_name(), k_app_root_path),
      G_VARIANT_TYPE("((so))"), G_DBUS_CALL_FLAGS_NONE, 5000, NULL,
      embed_finished, NULL);
  return FALSE;
}

static void unembed_application(void) {
  if (!g_embedded || !g_connection) return;
  GError *error = NULL;
  g_dbus_connection_call_sync(
      g_connection, "org.a11y.atspi.Registry", k_app_root_path,
      "org.a11y.atspi.Socket", "Unembed",
      g_variant_new("((so))", bus_name(), k_app_root_path),
      G_VARIANT_TYPE("()"), G_DBUS_CALL_FLAGS_NONE, 2000, NULL, &error);
  g_clear_error(&error);
  g_embedded = FALSE;
}

static void free_node(gpointer data) {
  MouiAtspiNode *node = data;
  if (!node) return;
  if (node->registrations && g_connection) {
    for (guint i = 0; i < node->registrations->len; ++i) {
      guint registration = g_array_index(node->registrations, guint, i);
      if (registration) g_dbus_connection_unregister_object(g_connection, registration);
    }
    g_array_free(node->registrations, TRUE);
  }
  g_free(node->semantic_id); g_free(node->role_name); g_free(node->name); g_free(node->value); g_free(node->description); g_free(node->parent_path);
  if (node->children) g_ptr_array_free(node->children, TRUE);
  if (node->labelled_by) g_ptr_array_free(node->labelled_by, TRUE);
  if (node->described_by) g_ptr_array_free(node->described_by, TRUE);
  if (node->controls) g_ptr_array_free(node->controls, TRUE);
  if (node->error_message) g_ptr_array_free(node->error_message, TRUE);
  if (node->active_descendant) g_ptr_array_free(node->active_descendant, TRUE);
  g_free(node);
}

static void install_node(MouiAtspiNode *node) {
  gchar *path = path_for(node->window_id, node->id);
  GError *error = NULL;
  node->registrations = g_array_new(FALSE, FALSE, sizeof(guint));
  for (guint i = 0; g_node_info && g_node_info->interfaces[i]; ++i) {
    guint registration = g_dbus_connection_register_object(g_connection, path, g_node_info->interfaces[i], &k_vtable, NULL, NULL, &error);
    if (registration) g_array_append_val(node->registrations, registration);
    g_clear_error(&error);
  }
  g_hash_table_replace(g_nodes, path, node);
}

static void remove_window_nodes(guint64 window_id) {
  if (!g_nodes) return;
  GHashTableIter iter;
  gpointer key = NULL;
  gpointer value = NULL;
  g_hash_table_iter_init(&iter, g_nodes);
  while (g_hash_table_iter_next(&iter, &key, &value)) {
    MouiAtspiNode *node = value;
    if (node && node->window_id == window_id) g_hash_table_iter_remove(&iter);
  }
}

static void rebuild_parents(guint64 window_id) {
  GHashTableIter iter;
  gpointer key = NULL;
  gpointer value = NULL;
  g_hash_table_iter_init(&iter, g_nodes);
  while (g_hash_table_iter_next(&iter, &key, &value)) {
    MouiAtspiNode *node = value;
    if (!node || node->window_id != window_id) continue;
    g_clear_pointer(&node->parent_path, g_free);
  }
  g_hash_table_iter_init(&iter, g_nodes);
  while (g_hash_table_iter_next(&iter, &key, &value)) {
    MouiAtspiNode *parent = value;
    if (!parent || parent->window_id != window_id || !parent->children) continue;
    gchar *parent_path = path_for(window_id, parent->id);
    for (guint index = 0; index < parent->children->len; ++index) {
      MouiAtspiNode *child = node_for_path(g_ptr_array_index(parent->children, index));
      if (child && !child->parent_path) child->parent_path = g_strdup(parent_path);
    }
    g_free(parent_path);
  }
}

MOONBIT_FFI_EXPORT int32_t moui_linux_atspi_attach(void) {
  return ensure_bus() ? 1 : 0;
}

MOONBIT_FFI_EXPORT int32_t moui_linux_atspi_set_active(uint64_t window_id,
                                                       int32_t active) {
  if (!g_ready) return 0;
  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, TRUE);
  int32_t changed = 0;
  if (window) {
    gboolean next = active != 0;
    if (window->active != next) {
      window->previous_active = window->active;
      window->active = next;
      window->active_changed = TRUE;
      changed = 1;
    }
  }
  g_mutex_unlock(&g_lock);
  return changed;
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_set_window_state(
    uint64_t window_id, int32_t minimized, int32_t maximized) {
  if (!g_ready) return;
  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, TRUE);
  if (window) {
    window->minimized = minimized != 0;
    window->maximized = maximized != 0;
  }
  g_mutex_unlock(&g_lock);
}

MOONBIT_FFI_EXPORT int32_t moui_linux_x11_window_active(
    uint64_t raw_display, uint64_t raw_window) {
  if (!raw_display || !raw_window) return 0;
  Display *display = (Display *)(uintptr_t)raw_display;
  Window target = (Window)raw_window;
  Window focused = None;
  int revert_to = RevertToNone;
  XGetInputFocus(display, &focused, &revert_to);
  if (focused == None || focused == PointerRoot) return 0;
  Window root = DefaultRootWindow(display);
  /* Accept the target window itself, focus on a child, or focus on the
     window-manager frame that owns this client window. Mutter can focus the
     frame or the client window depending on the activation path. */
  Window current = focused;
  for (int depth = 0; depth < 32 && current != root; ++depth) {
    if (current == target) return 1;
    Window root_return = None;
    Window parent = None;
    Window *children = NULL;
    unsigned int child_count = 0;
    if (!XQueryTree(display, current, &root_return, &parent, &children,
                    &child_count)) {
      if (children) XFree(children);
      return 0;
    }
    if (children) XFree(children);
    if (parent == None) return 0;
    if (parent == target) return 1;
    current = parent;
  }
  return 0;
}

MOONBIT_FFI_EXPORT int32_t moui_linux_atspi_begin(
    uint64_t window_id, int32_t full, uint64_t generation, uint64_t root,
    uint64_t focused, uint64_t semantic_focused) {
  if (!ensure_bus()) return 0;
  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, TRUE);
  if (full) remove_window_nodes(window_id);
  window->generation = generation;
  window->root = root;
  window->previous_focused = window->focused;
  window->focused = focused;
  window->semantic_focused = semantic_focused;
  window->full_commit = full != 0;
  window->removed_count = 0;
  window->announcement_count = 0;
  window->commit_nodes = 0;
  g_mutex_unlock(&g_lock);
  return 1;
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_upsert(
    uint64_t window_id, uint64_t node_id, uint64_t generation,
    moonbit_bytes_t semantic_id, moonbit_bytes_t role, moonbit_bytes_t name,
    moonbit_bytes_t value, moonbit_bytes_t description, uint32_t state,
    int32_t checked, int32_t numeric_flags, double current, double minimum,
    double maximum, double increment, int32_t selection_start,
    int32_t selection_end, int32_t caret, int32_t row_index,
    int32_t row_count, int32_t row_span, int32_t column_index,
    int32_t column_count, int32_t column_span, int32_t set_size,
    int32_t set_position, uint32_t actions, int32_t live,
    int32_t live_atomic, double frame_x, double frame_y, double frame_width,
    double frame_height, moonbit_bytes_t children, moonbit_bytes_t labelled_by,
    moonbit_bytes_t described_by, moonbit_bytes_t controls,
    moonbit_bytes_t error_message, moonbit_bytes_t active_descendant) {
  if (!ensure_bus()) return;
  gchar *path = path_for(window_id, node_id);
  gchar *semantic_id_text = bytes_text(semantic_id);
  gchar *role_text = bytes_text(role);
  gchar *name_text = bytes_text(name);
  gchar *value_text = bytes_text(value);
  gchar *description_text = bytes_text(description);
  gchar *children_text = bytes_text(children);
  gchar *labelled_by_text = bytes_text(labelled_by);
  gchar *described_by_text = bytes_text(described_by);
  gchar *controls_text = bytes_text(controls);
  gchar *error_message_text = bytes_text(error_message);
  gchar *active_descendant_text = bytes_text(active_descendant);

  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, TRUE);
  MouiAtspiNode *node = node_for_path(path);
  gboolean inserted = node == NULL;
  if (!node) {
    node = g_new0(MouiAtspiNode, 1);
    node->window_id = window_id;
    node->id = node_id;
    install_node(node);
  }
  g_free(node->semantic_id);
  g_free(node->role_name);
  g_free(node->name);
  g_free(node->value);
  g_free(node->description);
  node->generation = generation;
  node->semantic_id = semantic_id_text;
  node->role_name = role_text;
  node->role = role_code(role_text);
  node->name = name_text;
  node->value = value_text;
  node->description = description_text;
  node->state = state;
  node->disabled = (state & 1u) != 0;
  node->focused = (state & 2u) != 0;
  node->selected = (state & 4u) != 0;
  node->pressed = (state & 8u) != 0;
  node->expanded = (state & 16u) != 0;
  node->readonly = (state & 32u) != 0;
  node->editable = (state & 64u) != 0;
  node->multiline = (state & 128u) != 0;
  node->password = (state & 256u) != 0;
  node->invalid = (state & 512u) != 0;
  node->required = (state & 1024u) != 0;
  node->busy = (state & 2048u) != 0;
  node->modal = (state & 4096u) != 0;
  node->checked = checked == 1;
  node->mixed = checked == 2;
  if (numeric_flags & 1) node->current = current;
  if (numeric_flags & 2) node->minimum = minimum;
  if (numeric_flags & 4) node->maximum = maximum;
  if (numeric_flags & 8) node->increment = increment;
  node->selection_start = selection_start;
  node->selection_end = selection_end;
  node->caret = caret;
  node->row_index = row_index;
  node->row_count = row_count;
  node->row_span = row_span;
  node->column_index = column_index;
  node->column_count = column_count;
  node->column_span = column_span;
  node->set_size = set_size;
  node->set_position = set_position;
  node->actions = actions;
  node->live = live;
  node->live_atomic = live_atomic != 0;
  node->frame_x = frame_x;
  node->frame_y = frame_y;
  node->frame_width = frame_width;
  node->frame_height = frame_height;
  if (node->children) g_ptr_array_free(node->children, TRUE);
  if (node->labelled_by) g_ptr_array_free(node->labelled_by, TRUE);
  if (node->described_by) g_ptr_array_free(node->described_by, TRUE);
  if (node->controls) g_ptr_array_free(node->controls, TRUE);
  if (node->error_message) g_ptr_array_free(node->error_message, TRUE);
  if (node->active_descendant) g_ptr_array_free(node->active_descendant, TRUE);
  node->children = id_paths(window_id, children_text);
  node->labelled_by = id_paths(window_id, labelled_by_text);
  node->described_by = id_paths(window_id, described_by_text);
  node->controls = id_paths(window_id, controls_text);
  node->error_message = id_paths(window_id, error_message_text);
  node->active_descendant = id_paths(window_id, active_descendant_text);
  if (window) window->commit_nodes += 1;
  if (inserted && window) window->structure_changed = TRUE;
  if (evidence_enabled() && semantic_id_text && *semantic_id_text) {
    gchar *line = g_strdup_printf(
        "node id=%s node_id=%llu generation=%llu role=%s actions=0x%x "
        "state=0x%x children=%d focused=%d",
        semantic_id_text, (unsigned long long)node_id,
        (unsigned long long)generation, role_text ? role_text : "",
        actions, state,
        node->children ? (gint)node->children->len : 0,
        node->focused ? 1 : 0);
    record_evidence(line);
    g_free(line);
  }
  g_mutex_unlock(&g_lock);

  g_free(children_text);
  g_free(labelled_by_text);
  g_free(described_by_text);
  g_free(controls_text);
  g_free(error_message_text);
  g_free(active_descendant_text);
  g_free(path);
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_remove(uint64_t window_id,
                                                uint64_t node_id) {
  if (!g_ready) return;
  gchar *path = path_for(window_id, node_id);
  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, FALSE);
  if (g_hash_table_remove(g_nodes, path) && window) {
    window->structure_changed = TRUE;
    window->removed_count += 1;
  }
  g_mutex_unlock(&g_lock);
  g_free(path);
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_link_child(
    uint64_t window_id, uint64_t parent_id, uint64_t child_id, int32_t linked) {
  if (!g_ready) return;
  gchar *parent_path = path_for(window_id, parent_id);
  gchar *child_path = path_for(window_id, child_id);
  g_mutex_lock(&g_lock);
  MouiAtspiNode *parent = node_for_path(parent_path);
  MouiAtspiNode *child = node_for_path(child_path);
  MouiAtspiWindow *window = window_for(window_id, FALSE);
  if (parent) {
    if (!parent->children)
      parent->children = g_ptr_array_new_with_free_func(g_free);
    gboolean present = FALSE;
    for (guint i = 0; i < parent->children->len; ++i) {
      if (g_strcmp0(g_ptr_array_index(parent->children, i), child_path) == 0) {
        present = TRUE;
        break;
      }
    }
    if (linked && !present) {
      g_ptr_array_add(parent->children, g_strdup(child_path));
      if (window) window->structure_changed = TRUE;
    } else if (!linked && present) {
      for (gint i = (gint)parent->children->len - 1; i >= 0; --i) {
        if (g_strcmp0(g_ptr_array_index(parent->children, i), child_path) ==
            0) {
          g_ptr_array_remove_index(parent->children, (guint)i);
        }
      }
      if (window) window->structure_changed = TRUE;
    }
    if (linked && child) {
      g_free(child->parent_path);
      child->parent_path = g_strdup(parent_path);
    }
  }
  g_mutex_unlock(&g_lock);
  g_free(parent_path);
  g_free(child_path);
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_end(uint64_t window_id) {
  if (!g_ready) return;
  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, FALSE);
  if (window) {
    rebuild_parents(window_id);
    rebuild_root_windows_locked();
    if (window->root) {
      gchar *root_path = path_for(window_id, window->root);
      MouiAtspiNode *root = node_for_path(root_path);
      if (root) {
        g_free(root->parent_path);
        root->parent_path = g_strdup(k_app_root_path);
      }
      g_free(root_path);
    }
    if (window->active_changed && window->root) {
      gchar *root_path = path_for(window_id, window->root);
      emit_state_changed(root_path, "active", window->active);
      if (evidence_enabled()) {
        gchar line[256];
        g_snprintf(line, sizeof(line),
                   "state-change name=active previous=%d current=%d root=%llu",
                   window->previous_active ? 1 : 0, window->active ? 1 : 0,
                   (unsigned long long)window->root);
        record_evidence(line);
      }
      g_free(root_path);
      window->active_changed = FALSE;
    }
    if (window->focused != window->previous_focused) {
      if (window->previous_focused) {
        gchar *old_path = path_for(window_id, window->previous_focused);
        emit_state_changed(old_path, "focused", FALSE);
        g_free(old_path);
      }
      if (window->focused) {
        gchar *new_path = path_for(window_id, window->focused);
        emit_state_changed(new_path, "focused", TRUE);
        g_free(new_path);
      }
      gchar line[256];
      g_snprintf(line, sizeof(line),
                 "focus generation=%llu previous=%llu current=%llu semantic=%llu",
                 (unsigned long long)window->generation,
                 (unsigned long long)window->previous_focused,
                 (unsigned long long)window->focused,
                 (unsigned long long)window->semantic_focused);
      record_evidence(line);
    }
    window->last_commit_nodes = window_node_count(window_id);
    if (evidence_enabled()) {
      gchar line[256];
      g_snprintf(line, sizeof(line),
                 "commit kind=%s generation=%llu nodes=%llu removed=%llu announcements=%llu",
                 window->full_commit ? "full" : "delta",
                 (unsigned long long)window->generation,
                 (unsigned long long)window->last_commit_nodes,
                 (unsigned long long)window->removed_count,
                 (unsigned long long)window->announcement_count);
      record_evidence(line);
    }
    window->structure_changed = FALSE;
  }
  g_mutex_unlock(&g_lock);
  ensure_embedded();
  if (g_context) {
    while (g_main_context_pending(g_context))
      g_main_context_iteration(g_context, FALSE);
  }
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_announce(
    uint64_t window_id, uint64_t node_id, int32_t live, int32_t atomic,
    moonbit_bytes_t text) {
  if (!g_ready) return;
  gchar *path = path_for(window_id, node_id);
  gchar *text_value = bytes_text(text);
  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, FALSE);
  if (window) window->announcement_count += 1;
  g_mutex_unlock(&g_lock);
  g_dbus_connection_emit_signal(
      g_connection, NULL, path, "org.a11y.atspi.Event.Object", "TextChanged",
      g_variant_new("(si)", live == 2 ? "assertive" : "polite",
                    (gint)g_utf8_strlen(text_value, -1)),
      NULL);
  (void)atomic;
  if (evidence_enabled()) {
    gchar *escaped = g_strescape(text_value, NULL);
    gchar line[512];
    g_snprintf(line, sizeof(line),
               "announcement node=%llu live=%s atomic=%s text=%s",
               (unsigned long long)node_id,
               live == 2 ? "assertive" : "polite",
               atomic ? "true" : "false", escaped ? escaped : "");
    record_evidence(line);
    g_free(escaped);
  }
  g_free(text_value);
  g_free(path);
}

MOONBIT_FFI_EXPORT moonbit_bytes_t
moui_linux_atspi_take_action(uint64_t window_id) {
  g_mutex_lock(&g_lock);
  MouiAtspiWindow *window = window_for(window_id, FALSE);
  gchar *action = window && window->actions
                      ? g_queue_pop_head(window->actions)
                      : NULL;
  g_mutex_unlock(&g_lock);
  if (!action) return moonbit_make_bytes(0, 0);
  gsize length = strlen(action);
  moonbit_bytes_t result = moonbit_make_bytes((int32_t)length, 0);
  if (length) memcpy(result, action, length);
  g_free(action);
  return result;
}

MOONBIT_FFI_EXPORT void moui_linux_atspi_dispose(uint64_t window_id) {
  if (!g_ready) return;
  g_mutex_lock(&g_lock);
  guint64 removed = window_node_count(window_id);
  remove_window_nodes(window_id);
  if (g_windows) g_hash_table_remove(g_windows, &window_id);
  g_mutex_unlock(&g_lock);
  if (evidence_enabled()) {
    gchar line[128];
    g_snprintf(line, sizeof(line),
               "lifecycle window=%llu status=disposed nodes_removed=%llu",
               (unsigned long long)window_id, (unsigned long long)removed);
    record_evidence(line);
  }
}

#else
#include <moonbit.h>
#include <stdint.h>
#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wc23-extensions"
#endif
MOONBIT_FFI_EXPORT int32_t moui_linux_atspi_attach(void) { return 0; }
MOONBIT_FFI_EXPORT void moui_linux_atspi_set_active(uint64_t,int32_t) {}
MOONBIT_FFI_EXPORT void moui_linux_atspi_set_window_state(uint64_t,int32_t,int32_t) {}
MOONBIT_FFI_EXPORT int32_t moui_linux_x11_window_active(uint64_t,uint64_t) { return 0; }
MOONBIT_FFI_EXPORT int32_t moui_linux_atspi_begin(uint64_t,int32_t,uint64_t,uint64_t,uint64_t,uint64_t) { return 0; }
MOONBIT_FFI_EXPORT void moui_linux_atspi_upsert(uint64_t,uint64_t,uint64_t,moonbit_bytes_t,moonbit_bytes_t,moonbit_bytes_t,moonbit_bytes_t,moonbit_bytes_t,uint32_t,int32_t,int32_t,double,double,double,double,int32_t,int32_t,int32_t,int32_t,int32_t,int32_t,int32_t,int32_t,int32_t,int32_t,int32_t,uint32_t,int32_t,int32_t,double,double,double,double,moonbit_bytes_t,moonbit_bytes_t,moonbit_bytes_t,moonbit_bytes_t,moonbit_bytes_t,moonbit_bytes_t) {}
MOONBIT_FFI_EXPORT void moui_linux_atspi_remove(uint64_t,uint64_t) {}
MOONBIT_FFI_EXPORT void moui_linux_atspi_link_child(uint64_t,uint64_t,uint64_t,int32_t) {}
MOONBIT_FFI_EXPORT void moui_linux_atspi_end(uint64_t) {}
MOONBIT_FFI_EXPORT void moui_linux_atspi_announce(uint64_t,uint64_t,int32_t,int32_t,moonbit_bytes_t) {}
MOONBIT_FFI_EXPORT moonbit_bytes_t moui_linux_atspi_take_action(uint64_t) { return moonbit_make_bytes(0, 0); }
MOONBIT_FFI_EXPORT void moui_linux_atspi_dispose(uint64_t) {}
MOONBIT_FFI_EXPORT int32_t moui_linux_atspi_evidence_enabled(void) { return 0; }
MOONBIT_FFI_EXPORT void moui_linux_atspi_record_evidence(moonbit_bytes_t) {}
#if defined(__clang__)
#pragma clang diagnostic pop
#endif
#endif
