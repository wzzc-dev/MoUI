///|
fn browser_identity_fixture(
  family : String,
  engine : String,
  product : String,
  version : String,
  user_agent : String,
  presenter_route : String,
) -> Map[String, Json] {
  Map([
    ("family", Json::string(family)),
    ("engine", Json::string(engine)),
    ("product", Json::string(product)),
    ("version", Json::string(version)),
    ("userAgent", Json::string(user_agent)),
    ("protocolVersion", Json::string("1.3")),
    ("presenterRoute", Json::string(presenter_route)),
  ])
}

///|
test "browser identity accepts a matching Chrome CDP session" {
  let failures : Array[String] = []
  validate_browser_identity(
    browser_identity_fixture(
      "chrome", "chromium", "Chrome", "157.0.8103.38", "Mozilla/5.0 AppleWebKit/537.36 HeadlessChrome/157.0.0.0 Safari/537.36",
      "browser-webgpu",
    ),
    "passed",
    failures,
  )
  assert_true(failures.is_empty())
}

///|
test "browser identity fails closed on family, route, and unknown pass" {
  let mismatched : Array[String] = []
  validate_browser_identity(
    browser_identity_fixture(
      "safari", "webkit", "Safari", "26.3", "Mozilla/5.0 Firefox/151.0", "browser-webgpu",
    ),
    "failed",
    mismatched,
  )
  assert_true(mismatched.any(message => message.contains("does not match")))
  let fallback_pass : Array[String] = []
  validate_browser_identity(
    browser_identity_fixture(
      "firefox", "gecko", "Firefox", "151.0.4", "Mozilla/5.0 Firefox/151.0", "browser-canvas2d",
    ),
    "passed",
    fallback_pass,
  )
  assert_true(
    fallback_pass.contains(
      "overallStatus passed requires browser.presenterRoute=browser-webgpu",
    ),
  )
  let unknown_pass : Array[String] = []
  validate_browser_identity(
    browser_identity_fixture(
      "unknown", "unknown", "unknown", "unknown", "unknown", "browser-webgpu",
    ),
    "passed",
    unknown_pass,
  )
  assert_true(unknown_pass.any(message => message.contains("recognized")))
}
