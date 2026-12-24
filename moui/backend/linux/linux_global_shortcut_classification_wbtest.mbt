///|
extern "C" fn linux_global_shortcut_test_supported() -> Int32 = "moui_linux_global_shortcut_test_supported"

///|
#borrow(message)
extern "C" fn linux_global_shortcut_test_classify_error(
  domain_kind : Int32,
  error_code : Int32,
  message : Bytes,
) -> Int32 = "moui_linux_global_shortcut_test_classify_error"

///|
let dbus_domain : Int32 = 0

///|
let io_domain : Int32 = 1

///|
let dbus_error_failed : Int32 = 0

///|
let dbus_error_service_unknown : Int32 = 2

///|
let dbus_error_name_has_no_owner : Int32 = 3

///|
let dbus_error_no_reply : Int32 = 4

///|
let dbus_error_access_denied : Int32 = 9

///|
let dbus_error_timeout : Int32 = 12

///|
let dbus_error_invalid_args : Int32 = 16

///|
let dbus_error_unknown_method : Int32 = 19

///|
let dbus_error_timed_out : Int32 = 20

///|
let dbus_error_spawn_service_not_found : Int32 = 31

///|
let io_error_timed_out : Int32 = 24

///|
fn shortcut_test_classify(
  domain_kind : Int32,
  error_code : Int32,
  message : String,
) -> Int32 {
  linux_global_shortcut_test_classify_error(
    domain_kind,
    error_code,
    @utf8.encode(message[:], bom=false),
  )
}

///|
fn shortcut_test_registration_response(
  status : Int32,
) -> @host.PlatformChannelResponse {
  linux_global_shortcut_registration_response(status)
}

///|
fn shortcut_test_unavailable_message(
  status : Int32,
  label : String,
) -> String raise {
  match shortcut_test_registration_response(status) {
    Unavailable(message) => message
    _ => fail("expected unavailable Linux shortcut response for " + label)
  }
}

///|
fn shortcut_test_error_message(status : Int32, label : String) -> String raise {
  match shortcut_test_registration_response(status) {
    Error(message) => message
    _ => fail("expected error Linux shortcut response for " + label)
  }
}

///|
test "Linux global shortcut classifier maps activation and IO timeouts to unavailable" {
  if linux_global_shortcut_test_supported() == 0 {
    return
  }
  let activation_timeout = shortcut_test_classify(
    dbus_domain, dbus_error_timed_out, "Failed to activate service 'org.freedesktop.portal.Desktop': timed out (service_start_timeout=120000ms)",
  )
  assert_eq(activation_timeout, -3)
  assert_eq(
    shortcut_test_classify(dbus_domain, dbus_error_timeout, "timeout"),
    -3,
  )
  assert_eq(
    shortcut_test_classify(dbus_domain, dbus_error_no_reply, "no reply"),
    -3,
  )
  assert_eq(
    shortcut_test_classify(io_domain, io_error_timed_out, "Timeout was reached"),
    -3,
  )
  assert_eq(
    shortcut_test_classify(
      dbus_domain, dbus_error_failed, "Failed to activate service 'org.freedesktop.portal.Desktop': timed out",
    ),
    -3,
  )
  for status in [activation_timeout, -3] {
    let message = shortcut_test_unavailable_message(
      status, "activation timeout",
    )
    assert_true(message.contains("portal activation timeout"))
    assert_true(message.contains("xdg-desktop-portal"))
  }
}

///|
test "Linux global shortcut classifier maps no-owner and activation failures to unavailable" {
  if linux_global_shortcut_test_supported() == 0 {
    return
  }
  let no_owner = shortcut_test_classify(
    dbus_domain, dbus_error_name_has_no_owner, "Could not get owner of name 'org.freedesktop.portal.Desktop': no such name",
  )
  assert_eq(no_owner, -4)
  assert_eq(
    shortcut_test_classify(
      dbus_domain, dbus_error_failed, "org.freedesktop.DBus.Error.NameHasNoOwner: no owner",
    ),
    -4,
  )
  let no_owner_message = shortcut_test_unavailable_message(
    no_owner, "name no owner",
  )
  assert_true(no_owner_message.contains("name has no owner"))
  assert_true(no_owner_message.contains("org.freedesktop.portal.Desktop"))
  let activation_failure = shortcut_test_classify(
    dbus_domain, dbus_error_spawn_service_not_found, "Failed to activate service 'org.freedesktop.portal.Desktop'",
  )
  assert_eq(activation_failure, -5)
  assert_true(
    shortcut_test_unavailable_message(activation_failure, "activation failure").contains(
      "activation failed",
    ),
  )
  assert_eq(
    shortcut_test_classify(
      dbus_domain, dbus_error_service_unknown, "The name org.freedesktop.portal.Desktop is not activatable",
    ),
    -1,
  )
  assert_eq(
    shortcut_test_classify(
      dbus_domain, dbus_error_unknown_method, "Unknown method CreateSession",
    ),
    -1,
  )
  assert_eq(
    shortcut_test_classify(
      dbus_domain, dbus_error_access_denied, "Access denied",
    ),
    -1,
  )
  assert_true(
    shortcut_test_unavailable_message(-1, "generic portal unavailable").contains(
      "GlobalShortcuts portal",
    ),
  )
}

///|
test "Linux global shortcut classifier keeps binding rejection and conflict distinct" {
  if linux_global_shortcut_test_supported() == 0 {
    return
  }
  let rejected = shortcut_test_classify(
    dbus_domain, dbus_error_invalid_args, "portal rejected binding: invalid shortcut",
  )
  assert_eq(rejected, 0)
  assert_eq(
    shortcut_test_classify(
      dbus_domain, dbus_error_failed, "portal rejected binding because the shortcut is invalid",
    ),
    0,
  )
  assert_eq(
    shortcut_test_classify(
      io_domain, 0, "portal rejected binding because the shortcut is unsupported",
    ),
    0,
  )
  assert_true(
    shortcut_test_error_message(rejected, "binding rejection").contains(
      "registration failed",
    ),
  )
  assert_true(
    shortcut_test_error_message(-2, "explicit rejection").contains("rejected"),
  )
  assert_true(
    shortcut_test_unavailable_message(-6, "response timeout").contains(
      "portal request response timeout",
    ),
  )
  match shortcut_test_registration_response(2) {
    Ok(message) => assert_eq(message, "conflict")
    _ => fail("expected duplicate chord to remain conflict")
  }
  match shortcut_test_registration_response(1) {
    Ok(message) => assert_eq(message, "registered")
    _ => fail("expected successful registration response")
  }
}
