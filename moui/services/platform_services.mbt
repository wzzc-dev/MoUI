///|
/// Permission categories are intentionally platform-neutral. A host may map
/// them to native prompts, browser permissions, or an unavailable result.
#derive(Eq, Hash, Debug, ToJson)
pub(all) enum PermissionKind {
  Notifications
  Camera
  Microphone
  Location
  Photos
  Files
}

///|
pub extend PermissionKind with Debug::{to_repr}

///|
pub extend PermissionKind with Eq::{not_equal, equal}

///|
pub extend PermissionKind with Hash::{hash, hash_combine}

///|
pub extend PermissionKind with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) enum PermissionStatus {
  Granted
  Denied
  Restricted
}

///|
pub extend PermissionStatus with Debug::{to_repr}

///|
pub extend PermissionStatus with Eq::{not_equal, equal}

///|
pub extend PermissionStatus with ToJson::{to_json}

///|
/// Host lifecycle events describe whether the application is visible to the
/// user. Window focus remains a window/input concern and is not represented
/// here.
#derive(Eq, Debug, ToJson)
pub(all) enum AppLifecycleEvent {
  Foreground
  Background
}

///|
pub extend AppLifecycleEvent with Debug::{to_repr}

///|
pub extend AppLifecycleEvent with Eq::{not_equal, equal}

///|
pub extend AppLifecycleEvent with ToJson::{to_json}

///|
priv struct AppLifecycleHandler {
  token : Int32
  handle : (AppLifecycleEvent) -> Unit
}

///|
/// Push source populated by a platform composition root. An absent source on
/// `PlatformServices` means the host does not expose app lifecycle events.
pub struct AppLifecycleSource {
  priv mut next_token : Int32
  priv mut handlers : Array[AppLifecycleHandler]
}

///|
pub fn AppLifecycleSource::new() -> AppLifecycleSource {
  { next_token: 1, handlers: [], }
}

///|
pub fn AppLifecycleSource::publish(
  self : AppLifecycleSource,
  event : AppLifecycleEvent,
) -> Int32 {
  let handlers = self.handlers.copy()
  for handler in handlers {
    (handler.handle)(event)
  }
  handlers.length()
}

///|
pub fn AppLifecycleSource::active_handler_count(
  self : AppLifecycleSource,
) -> Int32 {
  self.handlers.length()
}

///|
pub fn[Msg] AppLifecycleSource::subscription(
  self : AppLifecycleSource,
  map~ : (AppLifecycleEvent) -> Msg,
  key~ : String = "app:lifecycle",
  label~ : String = "App lifecycle",
) -> @core.Subscription[Msg] {
  @core.Subscription::listen(key~, label~, kind="app-lifecycle", start=dispatch => {
    let token = self.next_token
    self.next_token = self.next_token + 1
    self.handlers.push({ token, handle: event => dispatch(map(event)), })
    Some(() => {
      self.handlers = self.handlers.filter(handler => handler.token != token)
    })
  })
}

///|
/// Delivery state for a notification interaction. Platform hosts use the same
/// neutral shape even when only a subset of interactions is implemented.
#derive(Eq, Debug, ToJson)
pub(all) enum NotificationEventKind {
  Opened
  Action
  Dismissed
}

///|
pub extend NotificationEventKind with Debug::{to_repr}

///|
pub extend NotificationEventKind with Eq::{not_equal, equal}

///|
pub extend NotificationEventKind with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct NotificationEvent {
  id : String
  kind : NotificationEventKind
  action_id : String?
}

///|
pub extend NotificationEvent with Debug::{to_repr}

///|
pub extend NotificationEvent with Eq::{not_equal, equal}

///|
pub extend NotificationEvent with ToJson::{to_json}

///|
pub fn NotificationEvent::new(
  id~ : String,
  kind~ : NotificationEventKind,
  action_id~ : String? = None,
) -> NotificationEvent {
  { id, kind, action_id, }
}

///|
/// Reject events that cannot be mapped to a typed app action. Hosts may
/// deliver late or malformed callbacks; publishing those is a no-op.
pub fn NotificationEvent::is_valid(self : NotificationEvent) -> Bool {
  if self.id.trim().to_owned() == "" {
    return false
  }
  match self.kind {
    Action =>
      match self.action_id {
        Some(value) => value.trim().to_owned() != ""
        None => false
      }
    Opened | Dismissed => true
  }
}

///|
priv struct NotificationEventHandler {
  token : Int32
  handle : (NotificationEvent) -> Unit
}

///|
/// Push source populated by a platform composition root. An absent source on
/// `PlatformServices` means the host does not expose notification events.
pub struct NotificationEventSource {
  priv mut next_token : Int32
  priv mut handlers : Array[NotificationEventHandler]
}

///|
pub fn NotificationEventSource::new() -> NotificationEventSource {
  { next_token: 1, handlers: [], }
}

///|
pub fn NotificationEventSource::publish(
  self : NotificationEventSource,
  event : NotificationEvent,
) -> Int32 {
  if !event.is_valid() {
    return 0
  }
  let handlers = self.handlers.copy()
  for handler in handlers {
    (handler.handle)(event)
  }
  handlers.length()
}

///|
pub fn NotificationEventSource::active_handler_count(
  self : NotificationEventSource,
) -> Int32 {
  self.handlers.length()
}

///|
pub fn[Msg] NotificationEventSource::subscription(
  self : NotificationEventSource,
  map~ : (NotificationEvent) -> Msg,
  key~ : String = "app:notification-events",
  label~ : String = "Notification events",
) -> @core.Subscription[Msg] {
  @core.Subscription::listen(key~, label~, kind="notification-event", start=dispatch => {
    let token = self.next_token
    self.next_token = self.next_token + 1
    self.handlers.push({ token, handle: event => dispatch(map(event)), })
    Some(() => {
      self.handlers = self.handlers.filter(handler => handler.token != token)
    })
  })
}

///|
/// Unified tray interaction event. `Activated` is the primary click/left
/// button/SNI Activate path; `SecondaryActivated` is the middle button/SNI
/// SecondaryActivate path and must not be synthesized on platforms that do not
/// provide it. `Action` always carries the original menu action id.
#derive(Eq, Debug, ToJson)
pub(all) enum TrayEventKind {
  Activated
  SecondaryActivated
  MenuOpened
  Action
}

///|
pub extend TrayEventKind with Debug::{to_repr}

///|
pub extend TrayEventKind with Eq::{not_equal, equal}

///|
pub extend TrayEventKind with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct TrayEvent {
  id : String
  kind : TrayEventKind
  action_id : String?
}

///|
pub extend TrayEvent with Debug::{to_repr}

///|
pub extend TrayEvent with Eq::{not_equal, equal}

///|
pub extend TrayEvent with ToJson::{to_json}

///|
pub fn TrayEvent::new(
  id~ : String,
  kind~ : TrayEventKind,
  action_id~ : String? = None,
) -> TrayEvent {
  { id, kind, action_id, }
}

///|
pub fn TrayEvent::is_valid(self : TrayEvent) -> Bool {
  if self.id.trim().to_owned() == "" {
    return false
  }
  match self.kind {
    Action =>
      match self.action_id {
        Some(value) => value.trim().to_owned() != ""
        None => false
      }
    Activated | SecondaryActivated | MenuOpened => self.action_id is None
  }
}

///|
priv struct TrayEventHandler {
  token : Int32
  handle : (TrayEvent) -> Unit
}

///|
/// Push source populated by a platform composition root. An absent source on
/// `PlatformServices` means the host does not expose tray events.
pub struct TrayEventSource {
  priv mut next_token : Int32
  priv mut handlers : Array[TrayEventHandler]
}

///|
pub fn TrayEventSource::new() -> TrayEventSource {
  { next_token: 1, handlers: [], }
}

///|
pub fn TrayEventSource::publish(
  self : TrayEventSource,
  event : TrayEvent,
) -> Int32 {
  if !event.is_valid() {
    return 0
  }
  let handlers = self.handlers.copy()
  for handler in handlers {
    (handler.handle)(event)
  }
  handlers.length()
}

///|
pub fn TrayEventSource::active_handler_count(self : TrayEventSource) -> Int32 {
  self.handlers.length()
}

///|
pub fn[Msg] TrayEventSource::subscription(
  self : TrayEventSource,
  map~ : (TrayEvent) -> Msg,
  key~ : String = "app:tray-events",
  label~ : String = "Tray events",
) -> @core.Subscription[Msg] {
  @core.Subscription::listen(key~, label~, kind="tray-event", start=dispatch => {
    let token = self.next_token
    self.next_token = self.next_token + 1
    self.handlers.push({ token, handle: event => dispatch(map(event)), })
    Some(() => {
      self.handlers = self.handlers.filter(handler => handler.token != token)
    })
  })
}

///|
/// A global shortcut binding. The id is the stable application-owned token
/// delivered back through `GlobalShortcutEvent`; the shortcut uses the same
/// neutral keyboard shape as in-window keyboard shortcuts.
#derive(Eq, Debug, ToJson)
pub(all) struct GlobalShortcut {
  id : String
  shortcut : @core.KeyboardShortcut
}

///|
pub fn GlobalShortcut::new(
  id~ : String,
  shortcut~ : @core.KeyboardShortcut,
) -> GlobalShortcut {
  { id, shortcut, }
}

///|
/// Reject bindings that cannot be represented by every native backend and
/// reserve modifier-free shortcuts for the focused application only.
pub fn GlobalShortcut::is_valid(self : GlobalShortcut) -> Bool {
  let modifiers = self.shortcut.modifiers
  self.id.trim().to_owned() != "" &&
  self.shortcut.key.trim().to_owned() != "" &&
  (modifiers.shift || modifiers.control || modifiers.alt || modifiers.meta)
}

///|
/// Result of one global-shortcut registration. `Conflict` means another
/// application or binding already owns the requested chord.
#derive(Eq, Debug, ToJson)
pub(all) enum GlobalShortcutRegistrationOutcome {
  Registered
  Conflict
  Rejected(String)
}

///|
pub struct GlobalShortcutServices {
  register_fn : (GlobalShortcut) -> ServiceTask[
    GlobalShortcutRegistrationOutcome,
  ]
  unregister_fn : (String) -> ServiceTask[Unit]
}

///|
pub fn GlobalShortcutServices::new(
  register~ : (GlobalShortcut) -> ServiceTask[GlobalShortcutRegistrationOutcome] = _shortcut => {
    unavailable_task("global-shortcut:register", "global shortcuts")
  },
  unregister~ : (String) -> ServiceTask[Unit] = _id => {
    unavailable_task("global-shortcut:unregister", "global shortcuts")
  },
) -> GlobalShortcutServices {
  { register_fn: register, unregister_fn: unregister, }
}

///|
pub fn GlobalShortcutServices::register(
  self : GlobalShortcutServices,
  shortcut : GlobalShortcut,
) -> ServiceTask[GlobalShortcutRegistrationOutcome] {
  (self.register_fn)(shortcut)
}

///|
pub fn GlobalShortcutServices::unregister(
  self : GlobalShortcutServices,
  id : String,
) -> ServiceTask[Unit] {
  (self.unregister_fn)(id)
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct GlobalShortcutEvent {
  id : String
}

///|
pub fn GlobalShortcutEvent::new(id~ : String) -> GlobalShortcutEvent {
  { id, }
}

///|
pub fn GlobalShortcutEvent::is_valid(self : GlobalShortcutEvent) -> Bool {
  self.id.trim().to_owned() != ""
}

///|
priv struct GlobalShortcutEventHandler {
  token : Int32
  handle : (GlobalShortcutEvent) -> Unit
}

///|
/// Push source populated by a platform composition root after a native global
/// shortcut fires. An absent source on `PlatformServices` means the host does
/// not expose global-shortcut events.
pub struct GlobalShortcutEventSource {
  priv mut next_token : Int32
  priv mut handlers : Array[GlobalShortcutEventHandler]
}

///|
pub fn GlobalShortcutEventSource::new() -> GlobalShortcutEventSource {
  { next_token: 1, handlers: [], }
}

///|
pub fn GlobalShortcutEventSource::publish(
  self : GlobalShortcutEventSource,
  event : GlobalShortcutEvent,
) -> Int32 {
  if !event.is_valid() {
    return 0
  }
  let handlers = self.handlers.copy()
  for handler in handlers {
    (handler.handle)(event)
  }
  handlers.length()
}

///|
pub fn GlobalShortcutEventSource::active_handler_count(
  self : GlobalShortcutEventSource,
) -> Int32 {
  self.handlers.length()
}

///|
pub fn[Msg] GlobalShortcutEventSource::subscription(
  self : GlobalShortcutEventSource,
  map~ : (GlobalShortcutEvent) -> Msg,
  key~ : String = "app:global-shortcut-events",
  label~ : String = "Global shortcut events",
) -> @core.Subscription[Msg] {
  @core.Subscription::listen(key~, label~, kind="global-shortcut-event", start=dispatch => {
    let token = self.next_token
    self.next_token = self.next_token + 1
    self.handlers.push({ token, handle: event => dispatch(map(event)), })
    Some(() => {
      self.handlers = self.handlers.filter(handler => handler.token != token)
    })
  })
}

///|
/// Login-startup registration state. `RequiresApproval` means the platform
/// accepted the registration but the user must still approve it before the app
/// actually launches at login.
#derive(Eq, Debug, ToJson)
pub(all) enum AutostartStatus {
  Enabled
  Disabled
  RequiresApproval
}

///|
pub fn AutostartStatus::key(self : AutostartStatus) -> String {
  match self {
    Enabled => "enabled"
    Disabled => "disabled"
    RequiresApproval => "requires-approval"
  }
}

///|
pub struct AutostartServices {
  status_fn : () -> ServiceTask[AutostartStatus]
  set_fn : (Bool) -> ServiceTask[AutostartStatus]
}

///|
pub fn AutostartServices::new(
  status~ : () -> ServiceTask[AutostartStatus] = () => {
    unavailable_task("autostart:status", "login autostart")
  },
  set~ : (Bool) -> ServiceTask[AutostartStatus] = _enabled => {
    unavailable_task("autostart:set", "login autostart")
  },
) -> AutostartServices {
  { status_fn: status, set_fn: set, }
}

///|
pub fn AutostartServices::status(
  self : AutostartServices,
) -> ServiceTask[AutostartStatus] {
  (self.status_fn)()
}

///|
pub fn AutostartServices::set(
  self : AutostartServices,
  enabled : Bool,
) -> ServiceTask[AutostartStatus] {
  (self.set_fn)(enabled)
}

///|
pub fn NotificationAction::new(
  id~ : String,
  label~ : String,
) -> NotificationAction {
  { id, label, }
}

///|
pub fn TrayAction::new(id~ : String, label~ : String) -> TrayAction {
  { id, label, }
}

///|
pub fn TrayAction::is_valid(self : TrayAction) -> Bool {
  self.id.trim().to_owned() != "" && self.label.trim().to_owned() != ""
}

///|
pub fn NotificationRequest::new(
  id~ : String,
  title~ : String,
  body~ : String,
  actions~ : Array[NotificationAction] = [],
) -> NotificationRequest {
  { id, title, body, actions, }
}

///|
pub fn TrayItem::new(
  id~ : String,
  label~ : String,
  tooltip~ : String = "",
  actions~ : Array[TrayAction] = [],
  icon~ : String? = None,
) -> TrayItem {
  { id, label, tooltip, actions, icon, }
}

///|
pub fn TrayItem::is_valid(self : TrayItem) -> Bool {
  if self.id.trim().to_owned() == "" || self.label.trim().to_owned() == "" {
    return false
  }
  match self.icon {
    Some(value) => if value.trim().to_owned() == "" { return false }
    None => ()
  }
  let seen : Map[String, Unit] = Map([])
  for action in self.actions {
    if !action.is_valid() || seen.contains(action.id) {
      return false
    }
    seen[action.id] = ()
  }
  true
}

///|
pub fn ShareRequest::new(
  title~ : String,
  text~ : String,
  url~ : String? = None,
) -> ShareRequest {
  { title, text, url, }
}

///|
pub fn PrintRequest::new(
  title~ : String,
  text~ : String,
  mime_type~ : String = "text/plain",
) -> PrintRequest {
  { title, text, mime_type, }
}

///|
pub fn ProtocolRegistration::new(
  scheme~ : String,
  handler~ : String,
) -> ProtocolRegistration {
  { scheme, handler, }
}

///|
pub fn FileAssociation::new(
  extension~ : String,
  mime_type~ : String,
  handler~ : String,
) -> FileAssociation {
  { extension, mime_type, handler, }
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct NotificationRequest {
  id : String
  title : String
  body : String
  actions : Array[NotificationAction]
}

///|
pub extend NotificationRequest with Debug::{to_repr}

///|
pub extend NotificationRequest with Eq::{not_equal, equal}

///|
pub extend NotificationRequest with ToJson::{to_json}

///|
/// One notification action button. Platforms without action UI may ignore the
/// actions while still reporting delivery and default-click events honestly.
#derive(Eq, Debug, ToJson)
pub(all) struct NotificationAction {
  id : String
  label : String
}

///|
pub extend NotificationAction with Debug::{to_repr}

///|
pub extend NotificationAction with Eq::{not_equal, equal}

///|
pub extend NotificationAction with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct TrayAction {
  id : String
  label : String
}

///|
pub extend TrayAction with Debug::{to_repr}

///|
pub extend TrayAction with Eq::{not_equal, equal}

///|
pub extend TrayAction with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct TrayItem {
  id : String
  label : String
  tooltip : String
  actions : Array[TrayAction]
  icon : String?
}

///|
pub extend TrayItem with Debug::{to_repr}

///|
pub extend TrayItem with Eq::{not_equal, equal}

///|
pub extend TrayItem with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct ShareRequest {
  title : String
  text : String
  url : String?
}

///|
pub extend ShareRequest with Debug::{to_repr}

///|
pub extend ShareRequest with Eq::{not_equal, equal}

///|
pub extend ShareRequest with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct PrintRequest {
  title : String
  text : String
  mime_type : String
}

///|
pub extend PrintRequest with Debug::{to_repr}

///|
pub extend PrintRequest with Eq::{not_equal, equal}

///|
pub extend PrintRequest with ToJson::{to_json}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct ProtocolRegistration {
  scheme : String
  handler : String
}

///|
pub extend ProtocolRegistration with Debug::{to_repr}

///|
pub extend ProtocolRegistration with Eq::{not_equal, equal}

///|
pub extend ProtocolRegistration with ToJson::{to_json}

///|
fn association_ascii_lower(value : Char) -> Bool {
  let code = value.to_int()
  code >= 97 && code <= 122
}

///|
fn association_scheme_valid(scheme : String) -> Bool {
  if scheme.length() == 0 || scheme.length() > 64 {
    return false
  }
  let chars = scheme.to_array()
  if !association_ascii_lower(chars[0]) {
    return false
  }
  for index in 1..<chars.length() {
    let code = chars[index].to_int()
    let valid = (code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) ||
      code == 43 ||
      code == 45 ||
      code == 46
    if !valid {
      return false
    }
  }
  true
}

///|
fn association_extension_valid(extension : String) -> Bool {
  if extension.length() == 0 || extension.length() > 32 {
    return false
  }
  if extension.has_prefix(".") {
    return false
  }
  for ch in extension.to_array() {
    let code = ch.to_int()
    let valid = (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      (code >= 48 && code <= 57) ||
      code == 95 ||
      code == 43 ||
      code == 45
    if !valid {
      return false
    }
  }
  true
}

///|
fn association_mime_type_valid(mime_type : String) -> Bool {
  if mime_type == "" || mime_type.trim().to_owned() != mime_type {
    return false
  }
  let chars = mime_type.to_array()
  let mut slash_count = 0
  for index in 0..<chars.length() {
    let ch = chars[index]
    let code = ch.to_int()
    if code < 33 || code > 126 {
      return false
    }
    if ch == '/' {
      slash_count = slash_count + 1
      if index == 0 || index == chars.length() - 1 {
        return false
      }
    }
  }
  slash_count == 1
}

///|
/// Validate a URL-scheme registration before it reaches a host backend.
/// Scheme names are limited to the RFC 3986 opaque-scheme shape used by the
/// platform channels; handlers are stable application ids and must be present.
pub fn ProtocolRegistration::is_valid(self : ProtocolRegistration) -> Bool {
  association_scheme_valid(self.scheme) && self.handler.trim().to_owned() != ""
}

///|
#derive(Eq, Debug, ToJson)
pub(all) struct FileAssociation {
  extension : String
  mime_type : String
  handler : String
}

///|
pub extend FileAssociation with Debug::{to_repr}

///|
pub extend FileAssociation with Eq::{not_equal, equal}

///|
pub extend FileAssociation with ToJson::{to_json}

///|
/// Validate a document-type registration before it reaches a host backend.
/// Extensions are stored without a leading dot; MIME types use the
/// `type/subtype` form; handlers are stable application ids.
pub fn FileAssociation::is_valid(self : FileAssociation) -> Bool {
  association_extension_valid(self.extension) &&
  association_mime_type_valid(self.mime_type) &&
  self.handler.trim().to_owned() != ""
}

///|
pub struct NotificationServices {
  notify_fn : (NotificationRequest) -> ServiceTask[Unit]
  cancel_fn : (String) -> ServiceTask[Unit]
}

///|
pub fn NotificationServices::new(
  notify~ : (NotificationRequest) -> ServiceTask[Unit] = _request => {
    unavailable_task("notification:send", "notifications")
  },
  cancel~ : (String) -> ServiceTask[Unit] = _id => {
    unavailable_task("notification:cancel", "notifications")
  },
) -> NotificationServices {
  { notify_fn: notify, cancel_fn: cancel, }
}

///|
pub fn NotificationServices::notify(
  self : NotificationServices,
  request : NotificationRequest,
) -> ServiceTask[Unit] {
  (self.notify_fn)(request)
}

///|
pub fn NotificationServices::cancel(
  self : NotificationServices,
  id : String,
) -> ServiceTask[Unit] {
  (self.cancel_fn)(id)
}

///|
pub struct TrayServices {
  set_fn : (TrayItem) -> ServiceTask[Unit]
  remove_fn : (String) -> ServiceTask[Unit]
}

///|
pub fn TrayServices::new(
  set~ : (TrayItem) -> ServiceTask[Unit] = _item => {
    unavailable_task("tray:set", "system tray")
  },
  remove~ : (String) -> ServiceTask[Unit] = _id => {
    unavailable_task("tray:remove", "system tray")
  },
) -> TrayServices {
  { set_fn: set, remove_fn: remove, }
}

///|
pub fn TrayServices::set(
  self : TrayServices,
  item : TrayItem,
) -> ServiceTask[Unit] {
  (self.set_fn)(item)
}

///|
pub fn TrayServices::remove(
  self : TrayServices,
  id : String,
) -> ServiceTask[Unit] {
  (self.remove_fn)(id)
}

///|
pub struct PermissionServices {
  request_fn : (PermissionKind) -> ServiceTask[PermissionStatus]
}

///|
pub fn PermissionServices::new(
  request~ : (PermissionKind) -> ServiceTask[PermissionStatus] = _kind => {
    unavailable_task("permission:request", "permission prompts")
  },
) -> PermissionServices {
  { request_fn: request, }
}

///|
pub fn PermissionServices::request(
  self : PermissionServices,
  kind : PermissionKind,
) -> ServiceTask[PermissionStatus] {
  (self.request_fn)(kind)
}

///|
pub struct ShareServices {
  share_fn : (ShareRequest) -> ServiceTask[Unit]
}

///|
pub fn ShareServices::new(
  share~ : (ShareRequest) -> ServiceTask[Unit] = _request => {
    unavailable_task("share:open", "share sheet")
  },
) -> ShareServices {
  { share_fn: share, }
}

///|
pub fn ShareServices::share(
  self : ShareServices,
  request : ShareRequest,
) -> ServiceTask[Unit] {
  (self.share_fn)(request)
}

///|
pub struct PrintServices {
  print_fn : (PrintRequest) -> ServiceTask[Unit]
}

///|
pub fn PrintServices::new(
  print~ : (PrintRequest) -> ServiceTask[Unit] = _request => {
    unavailable_task("print:document", "printing")
  },
) -> PrintServices {
  { print_fn: print, }
}

///|
pub fn PrintServices::print(
  self : PrintServices,
  request : PrintRequest,
) -> ServiceTask[Unit] {
  (self.print_fn)(request)
}

///|
pub struct AssociationServices {
  register_protocol_fn : (ProtocolRegistration) -> ServiceTask[Unit]
  register_file_fn : (FileAssociation) -> ServiceTask[Unit]
  unregister_fn : (String) -> ServiceTask[Unit]
  unregister_protocol_fn : (String) -> ServiceTask[Unit]
  unregister_file_fn : (String) -> ServiceTask[Unit]
}

///|
pub fn AssociationServices::new(
  register_protocol~ : (ProtocolRegistration) -> ServiceTask[Unit] = _registration => {
    unavailable_task("association:protocol", "protocol associations")
  },
  register_file~ : (FileAssociation) -> ServiceTask[Unit] = _association => {
    unavailable_task("association:file", "file associations")
  },
  unregister~ : (String) -> ServiceTask[Unit] = _value => {
    unavailable_task("association:remove", "file/protocol associations")
  },
  unregister_protocol~ : (String) -> ServiceTask[Unit] = _scheme => {
    unavailable_task("association:protocol:unregister", "protocol associations")
  },
  unregister_file~ : (String) -> ServiceTask[Unit] = _extension => {
    unavailable_task("association:file:unregister", "file associations")
  },
) -> AssociationServices {
  {
    register_protocol_fn: register_protocol,
    register_file_fn: register_file,
    unregister_fn: unregister,
    unregister_protocol_fn: unregister_protocol,
    unregister_file_fn: unregister_file,
  }
}

///|
pub fn AssociationServices::register_protocol(
  self : AssociationServices,
  registration : ProtocolRegistration,
) -> ServiceTask[Unit] {
  if !registration.is_valid() {
    return ServiceTask::fail(
      key="association:protocol",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid protocol registration",
      ),
      label="protocol associations",
    )
  }
  (self.register_protocol_fn)(registration)
}

///|
pub fn AssociationServices::register_file(
  self : AssociationServices,
  association : FileAssociation,
) -> ServiceTask[Unit] {
  if !association.is_valid() {
    return ServiceTask::fail(
      key="association:file",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid file association",
      ),
      label="file associations",
    )
  }
  (self.register_file_fn)(association)
}

///|
pub fn AssociationServices::unregister(
  self : AssociationServices,
  value : String,
) -> ServiceTask[Unit] {
  if !value.has_prefix("file:") && !value.has_prefix("scheme:") {
    return ServiceTask::fail(
      key="association:remove",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: remove requires file: or scheme: prefix",
      ),
      label="file/protocol associations",
    )
  }
  (self.unregister_fn)(value)
}

///|
/// Explicitly remove the default protocol handler for `scheme`. Backends
/// treat an absent binding as success.
pub fn AssociationServices::unregister_protocol(
  self : AssociationServices,
  scheme : String,
) -> ServiceTask[Unit] {
  if !association_scheme_valid(scheme) {
    return ServiceTask::fail(
      key="association:protocol:unregister",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid scheme",
      ),
      label="protocol associations",
    )
  }
  (self.unregister_protocol_fn)(scheme)
}

///|
/// Explicitly remove the default file handler for `extension`. Backends treat
/// an absent binding as success.
pub fn AssociationServices::unregister_file(
  self : AssociationServices,
  extension : String,
) -> ServiceTask[Unit] {
  if !association_extension_valid(extension) {
    return ServiceTask::fail(
      key="association:file:unregister",
      error=ServiceError::new(
        code="association-request-rejected",
        message="association request rejected: invalid extension",
      ),
      label="file associations",
    )
  }
  (self.unregister_file_fn)(extension)
}

///|
pub struct WindowStateServices {
  read_fn : (String) -> ServiceTask[String?]
  write_fn : (String, String) -> ServiceTask[Unit]
  remove_fn : (String) -> ServiceTask[Unit]
}

///|
pub fn WindowStateServices::new(
  read~ : (String) -> ServiceTask[String?] = _window_id => {
    unavailable_task("window-state:read", "window state persistence")
  },
  write~ : (String, String) -> ServiceTask[Unit] = (_window_id, _snapshot) => {
    unavailable_task("window-state:write", "window state persistence")
  },
  remove~ : (String) -> ServiceTask[Unit] = _window_id => {
    unavailable_task("window-state:remove", "window state persistence")
  },
) -> WindowStateServices {
  { read_fn: read, write_fn: write, remove_fn: remove, }
}

///|
pub fn WindowStateServices::read(
  self : WindowStateServices,
  window_id : String,
) -> ServiceTask[String?] {
  (self.read_fn)(window_id)
}

///|
pub fn WindowStateServices::write(
  self : WindowStateServices,
  window_id : String,
  snapshot : String,
) -> ServiceTask[Unit] {
  (self.write_fn)(window_id, snapshot)
}

///|
pub fn WindowStateServices::remove(
  self : WindowStateServices,
  window_id : String,
) -> ServiceTask[Unit] {
  (self.remove_fn)(window_id)
}

///|
pub struct PlatformServices {
  notifications_value : NotificationServices
  tray_value : TrayServices
  global_shortcuts_value : GlobalShortcutServices
  autostart_value : AutostartServices
  permissions_value : PermissionServices
  sharing_value : ShareServices
  printing_value : PrintServices
  associations_value : AssociationServices
  window_state_value : WindowStateServices
  lifecycle_value : AppLifecycleSource?
  notification_events_value : NotificationEventSource?
  tray_events_value : TrayEventSource?
  global_shortcut_events_value : GlobalShortcutEventSource?
  /// Non-optional so app code stays unconditional: hosts without native
  /// window dragging keep the unwired default, whose declarations are simply
  /// never applied.
  window_drag_value : WindowDragRegionSource
  /// Non-optional for the same reason as `window_drag_value`: app chrome can
  /// call window-control intents unconditionally, and an unhosted source simply
  /// reports no capabilities.
  window_controls_value : WindowControlSource
  /// Non-optional for the same reason: app code can always query capability
  /// status, and the default matrix reports every desktop service explicitly.
  desktop_capabilities_value : DesktopCapabilityMatrix
  /// Present only when the composition root can supply a stable packaged
  /// identity. P1/P2 services should read this from the platform edge.
  identity_value : AppIdentity?
}

///|
pub fn PlatformServices::new(
  notifications~ : NotificationServices = NotificationServices::new(),
  tray~ : TrayServices = TrayServices::new(),
  global_shortcuts~ : GlobalShortcutServices = GlobalShortcutServices::new(),
  autostart~ : AutostartServices = AutostartServices::new(),
  permissions~ : PermissionServices = PermissionServices::new(),
  sharing~ : ShareServices = ShareServices::new(),
  printing~ : PrintServices = PrintServices::new(),
  associations~ : AssociationServices = AssociationServices::new(),
  window_state~ : WindowStateServices = WindowStateServices::new(),
  lifecycle~ : AppLifecycleSource? = None,
  notification_events~ : NotificationEventSource? = None,
  tray_events~ : TrayEventSource? = None,
  global_shortcut_events~ : GlobalShortcutEventSource? = None,
  window_drag~ : WindowDragRegionSource = WindowDragRegionSource::new(),
  window_controls~ : WindowControlSource = WindowControlSource::unavailable(),
  desktop_capabilities~ : DesktopCapabilityMatrix = DesktopCapabilityMatrix::unavailable(),
  identity~ : AppIdentity? = None,
) -> PlatformServices {
  {
    notifications_value: notifications,
    tray_value: tray,
    global_shortcuts_value: global_shortcuts,
    autostart_value: autostart,
    permissions_value: permissions,
    sharing_value: sharing,
    printing_value: printing,
    associations_value: associations,
    window_state_value: window_state,
    lifecycle_value: lifecycle,
    notification_events_value: notification_events,
    tray_events_value: tray_events,
    global_shortcut_events_value: global_shortcut_events,
    window_drag_value: window_drag,
    window_controls_value: window_controls,
    desktop_capabilities_value: desktop_capabilities,
    identity_value: identity,
  }
}

///|
pub fn PlatformServices::unavailable() -> PlatformServices {
  PlatformServices::new()
}

///|
pub fn PlatformServices::notifications(
  self : PlatformServices,
) -> NotificationServices {
  self.notifications_value
}

///|
pub fn PlatformServices::tray(self : PlatformServices) -> TrayServices {
  self.tray_value
}

///|
pub fn PlatformServices::global_shortcuts(
  self : PlatformServices,
) -> GlobalShortcutServices {
  self.global_shortcuts_value
}

///|
pub fn PlatformServices::autostart(
  self : PlatformServices,
) -> AutostartServices {
  self.autostart_value
}

///|
pub fn PlatformServices::permissions(
  self : PlatformServices,
) -> PermissionServices {
  self.permissions_value
}

///|
pub fn PlatformServices::sharing(self : PlatformServices) -> ShareServices {
  self.sharing_value
}

///|
pub fn PlatformServices::printing(self : PlatformServices) -> PrintServices {
  self.printing_value
}

///|
pub fn PlatformServices::associations(
  self : PlatformServices,
) -> AssociationServices {
  self.associations_value
}

///|
pub fn PlatformServices::window_state(
  self : PlatformServices,
) -> WindowStateServices {
  self.window_state_value
}

///|
/// Typed desktop service readiness. This is additive diagnostics alongside
/// `@backend.HostCapabilitySummary`; it does not replace the frozen host DTO.
pub fn PlatformServices::desktop_capabilities(
  self : PlatformServices,
) -> DesktopCapabilityMatrix {
  self.desktop_capabilities_value
}

///|
/// Stable application identity supplied by the composition root. P0 only
/// plumbs it through; platform entrypoints migrate in P1/P2.
pub fn PlatformServices::identity(self : PlatformServices) -> AppIdentity? {
  self.identity_value
}

///|
pub fn PlatformServices::lifecycle(
  self : PlatformServices,
) -> AppLifecycleSource? {
  self.lifecycle_value
}

///|
pub fn PlatformServices::notification_events(
  self : PlatformServices,
) -> NotificationEventSource? {
  self.notification_events_value
}

///|
pub fn PlatformServices::tray_events(
  self : PlatformServices,
) -> TrayEventSource? {
  self.tray_events_value
}

///|
pub fn PlatformServices::global_shortcut_events(
  self : PlatformServices,
) -> GlobalShortcutEventSource? {
  self.global_shortcut_events_value
}

///|
/// Window controls (minimize/maximize/fullscreen/decorations) plus the
/// capabilities the current host reports. Unhosted sources expose no
/// capabilities so chrome can degrade honestly.
pub fn PlatformServices::window_controls(
  self : PlatformServices,
) -> WindowControlSource {
  self.window_controls_value
}

///|
/// Declare a native window-drag band for self-drawn window chrome. Hosts
/// without native dragging ignore declarations.
pub fn PlatformServices::window_drag(
  self : PlatformServices,
) -> WindowDragRegionSource {
  self.window_drag_value
}
