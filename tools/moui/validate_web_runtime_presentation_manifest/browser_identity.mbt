///|
fn browser_families() -> Array[String] {
  ["chrome", "chromium", "edge", "firefox", "safari", "unknown"]
}

///|
fn infer_browser_family(product : String, user_agent : String) -> String {
  if product.contains("Edg") || user_agent.contains("Edg/") {
    "edge"
  } else if product.contains("Firefox") || user_agent.contains("Firefox/") {
    "firefox"
  } else if product.contains("Chromium") || user_agent.contains("Chromium") {
    "chromium"
  } else if product.contains("Chrome") || user_agent.contains("Chrome/") {
    "chrome"
  } else if product.contains("Safari") || user_agent.contains("Safari/") {
    "safari"
  } else {
    "unknown"
  }
}

///|
fn browser_engine_matches(family : String, engine : String) -> Bool {
  match family {
    "chrome" | "chromium" | "edge" => engine == "chromium"
    "firefox" => engine == "gecko"
    "safari" => engine == "webkit"
    "unknown" => true
    _ => false
  }
}

///|
fn browser_identity_unavailable(value : String) -> Bool {
  value == "unknown" || value == "unavailable"
}

///|
fn validate_browser_identity(
  browser : Map[String, Json],
  overall_status : String,
  failures : Array[String],
) -> Unit {
  let family = require_string(browser, "family", "browser.family", failures)
  let engine = require_string(browser, "engine", "browser.engine", failures)
  let product = require_string(browser, "product", "browser.product", failures)
  let version = require_string(browser, "version", "browser.version", failures)
  let user_agent = require_string(
    browser, "userAgent", "browser.userAgent", failures,
  )
  let presenter_route = require_string(
    browser, "presenterRoute", "browser.presenterRoute", failures,
  )
  ignore(
    require_string(
      browser, "protocolVersion", "browser.protocolVersion", failures,
    ),
  )
  if !string_array_contains(browser_families(), family) {
    failures.push(
      "browser.family must be one of " + @tools.comma_join(browser_families()),
    )
  } else if family != infer_browser_family(product, user_agent) {
    failures.push(
      "browser.family '" +
      family +
      "' does not match the observed product/userAgent",
    )
  }
  if !browser_engine_matches(family, engine) {
    failures.push(
      "browser.engine '" +
      engine +
      "' does not match browser.family '" +
      family +
      "'",
    )
  }
  if presenter_route != "browser-webgpu" &&
    presenter_route != "browser-canvas2d" &&
    presenter_route != "unavailable" {
    failures.push(
      "browser.presenterRoute must be browser-webgpu, browser-canvas2d, or unavailable",
    )
  }
  if overall_status == "passed" {
    if browser_identity_unavailable(family) ||
      browser_identity_unavailable(engine) ||
      browser_identity_unavailable(product) ||
      browser_identity_unavailable(version) ||
      browser_identity_unavailable(user_agent) {
      failures.push(
        "overallStatus passed requires a recognized browser family, product, version, and userAgent",
      )
    }
    if presenter_route != "browser-webgpu" {
      failures.push(
        "overallStatus passed requires browser.presenterRoute=browser-webgpu",
      )
    }
  }
}
