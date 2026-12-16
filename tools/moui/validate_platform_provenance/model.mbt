///|
struct RouteContract {
  route_id : String
  presenter_route : String
  surface_route : String?
}

///|
struct PhysicalRouteContract {
  presenter_route : String
  surface_route : String
}

///|
struct EvidenceAgePolicy {
  evidence_level : String
  max_age_days : Int64
}

///|
let max_ci_evidence_age_days : Int64 = 45

///|
let max_device_evidence_age_days : Int64 = 180

///|
fn evidence_age_policy(
  evidence_required : String,
) -> Result[EvidenceAgePolicy, String] {
  match evidence_required {
    "matching-device L3" | "matching-client L3" =>
      Ok({
        evidence_level: evidence_required,
        max_age_days: max_device_evidence_age_days,
      })
    "L3" | "L2+first-frame" | "L0-L2" =>
      Ok({
        evidence_level: evidence_required,
        max_age_days: max_ci_evidence_age_days,
      })
    _ =>
      Err(
        "unsupported evidenceRequired \"" +
        evidence_required +
        "\"; add its evidence age policy explicitly",
      )
  }
}

///|
fn product_platforms() -> Array[String] {
  ["macos", "web", "windows", "linux", "android", "ios", "harmonyos", "wechat"]
}

///|
fn product_route(platform : String) -> RouteContract? {
  match platform {
    "macos" =>
      Some({
        route_id: "macos-skia",
        presenter_route: "skia-hybrid",
        surface_route: Some("metal-gpu"),
      })
    "web" =>
      Some({
        route_id: "web-webgpu",
        presenter_route: "browser-webgpu",
        surface_route: None,
      })
    "windows" =>
      Some({
        route_id: "windows-skia",
        presenter_route: "skia-hybrid",
        surface_route: Some("direct3d-gpu"),
      })
    "linux" =>
      Some({
        route_id: "linux-skia",
        presenter_route: "skia-hybrid",
        surface_route: Some("vulkan-gpu"),
      })
    "android" =>
      Some({
        route_id: "android-skia",
        presenter_route: "cpu-blit-anative-window",
        surface_route: None,
      })
    "ios" =>
      Some({
        route_id: "ios-skia",
        presenter_route: "cpu-blit-calayer",
        surface_route: None,
      })
    "harmonyos" =>
      Some({
        route_id: "harmonyos-skia",
        presenter_route: "egl-direct",
        surface_route: None,
      })
    "wechat" =>
      Some({
        route_id: "wechat-canvas2d",
        presenter_route: "canvas2d-wasm",
        surface_route: None,
      })
    _ => None
  }
}

///|
fn mobile_physical_route(platform : String) -> PhysicalRouteContract? {
  match platform {
    "android" =>
      Some({
        presenter_route: "cpu-blit-anative-window",
        surface_route: "anative-window",
      })
    "ios" =>
      Some({ presenter_route: "cpu-blit-calayer", surface_route: "calayer", })
    _ => None
  }
}

///|
fn experimental_route_hint(route : String) -> String? {
  if route == "metal-direct" {
    Some(
      "retired direct host-GPU route (no product commitment; not part of the Skia product route)",
    )
  } else {
    None
  }
}

///|
fn status_values() -> Array[String] {
  ["passed", "partial", "failed"]
}

///|
fn provenance_kinds() -> Array[String] {
  ["github-actions", "matching-host-artifact", "pending"]
}

///|
fn provenance_statuses() -> Array[String] {
  ["passed", "partial", "failed", "pending", "unverified"]
}

///|
fn attempt_statuses() -> Array[String] {
  ["passed", "failed", "cancelled"]
}

///|
fn physical_device_statuses() -> Array[String] {
  ["passed", "unverified", "blocked"]
}

///|
fn physical_device_kinds() -> Array[String] {
  ["physical", "emulator", "simulator", "unknown"]
}

///|
fn online_device_states() -> Array[String] {
  ["device", "connected", "booted", "online", "available"]
}

///|
fn actionable_placeholder_words() -> Array[String] {
  ["unknown", "none", "n/a", "todo", "tbd"]
}
