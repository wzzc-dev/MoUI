///|
/// Checked-in Skia golden baselines, keyed by the host that produced them:
/// the FNV-1a 64 hash of each scene's RGBA bytes (width * 4 bytes per row,
/// row padding skipped). The test fails closed when `MOUI_GOLDEN_HOST` is
/// missing or unknown instead of silently using another renderer.
///
/// A mismatch means the rendered pixels moved. If the move is intentional
/// (a renderer or draw-command change), read the actual hash from the
/// failing test's diff, paste it over the constant here, and record the
/// reason in the commit message. If it is not intentional, the diff is the
/// regression.
///
/// Update procedure:
///
/// 1. `moon test moui_tests/golden --target native` — the failing test
///    prints the actual hash per scene.
/// 2. Verify the new rendering visually (render the same scene through a
///    Showcase entrypoint or a scratch harness before trusting it).
/// 3. Paste the hashes, run the suite again, commit with the reason.

///|
/// Scene `solid_and_rounded_rects`: clear + fill rect + fill/stroke rounded
/// rects.
pub let golden_macos_solid_and_rounded_rects : UInt64 = 10093332250945136903UL

///|
/// Scene `linear_gradient`: diagonal linear gradient inside a rounded rect.
pub let golden_macos_linear_gradient : UInt64 = 6839346102098228059UL

///|
/// Scene `clip_transform_opacity`: clipped, sheared, 60%-opacity rect.
pub let golden_macos_clip_transform_opacity : UInt64 = 921590340549752225UL

///|
/// Scene `path_fill`: filled triangle path.
pub let golden_macos_path_fill : UInt64 = 6313018663960264693UL

///|
pub let golden_linux_solid_and_rounded_rects : UInt64 = 17341385027292048275UL

///|
pub let golden_linux_linear_gradient : UInt64 = 11733660546498993656UL

///|
pub let golden_linux_clip_transform_opacity : UInt64 = 673138524017456146UL

///|
pub let golden_linux_path_fill : UInt64 = 7078289555203758277UL

///|
pub fn golden_baselines(host : String) -> Array[(String, UInt64)] {
  match host {
    "macos" =>
      [
        ("solid_and_rounded_rects", golden_macos_solid_and_rounded_rects),
        ("linear_gradient", golden_macos_linear_gradient),
        ("clip_transform_opacity", golden_macos_clip_transform_opacity),
        ("path_fill", golden_macos_path_fill),
      ]
    "linux" =>
      [
        ("solid_and_rounded_rects", golden_linux_solid_and_rounded_rects),
        ("linear_gradient", golden_linux_linear_gradient),
        ("clip_transform_opacity", golden_linux_clip_transform_opacity),
        ("path_fill", golden_linux_path_fill),
      ]
    _ => []
  }
}
