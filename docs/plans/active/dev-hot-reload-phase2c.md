# Plan: Dev hot reload renderer cache reset

- **Status**: active
- **Last reviewed**: 2026-12-13
- **ADR**: [0077](../../decisions/0077-dev-hot-reload-renderer-cache-reset.md)
- **Goal**: After a generation swap, host-renderer caches no longer serve images,
  fonts/shaping or retained layers whose content changed at the same source
  identity.
- **Non-goals**: ABI changes, bridge payload changes, renderer recreation, or
  changing production (non-dev) cache lifetimes.

## Delivery

1. Add optional `reset_caches` to `RendererSession`; clear pending image work
   before the renderer callback so old completions cannot refill caches.
2. Clear image/failed image, layer/picture layer, shaping, paragraph, paint memo
   and font-file typeface caches in `reset_host_caches`; reset the image
   lifecycle generation; reset GPU fallback caches too.
3. Load font files from owned bytes (`from_data`) so rewriting a hot-reload path
   cannot invalidate a live file mapping.
4. Wire `on_session_bound` through the Skia provider factories into
   `install_renderer_cache_reset`; invoke it from `clear_after_reload()` and log
   the generation marker used by the Linux smoke.

## Acceptance

- [x] Same-path image changed in place renders new content after
  `reset_caches`; without it the stale frame is asserted (`moui_skia_renderer`).
- [x] Retained layer at the same key/revision replays new content after reset
  (`moui_skia_renderer`).
- [x] Font-file miss/shape caches are cleared; content replacement is asserted
  where the host font manager loads caller data, elsewhere the eviction path is
  covered (`moui_skia_renderer`).
- [x] Session pending/queued image state and the devhost cleanup hook are
  covered by unit tests (`moui/render`, `moui_devhost/host`).
- [x] `scripts/linux-hot-reload-smoke.sh --run` passes and observes
  `renderer caches reset after generation 2/3/4` after the matching frame.
- [x] `scripts/macos-hot-reload-smoke.sh --run` passes in a real Aqua session
  and observes `renderer caches reset after generation 2/3/4` after the
  matching plugin generation, with the host pid and `Count: 1` retained.

## Log

| Date | Decision / progress |
|------|---------------------|
| 2026-11-25 | Reset-on-swap chosen over mtime keys and renderer recreation; reset invoked after successful bridge swaps. |
| 2026-11-25 | Cache reset, font-byte loading, generated-host wiring and Linux smoke marker landed. |
| 2026-12-13 | macOS Aqua evidence recorded: host smoke passes and the same-path image, retained-layer and font content-replacement tests pass with real pixel/checksum assertions. The macOS smoke now waits for the generation 2/3/4 reset markers and requires either clip pair (the probe card emits the rounded pair), matching the Windows rule. |

## macOS evidence (2026-12-13)

- Host: Apple M4 (arm64), macOS 26.3 (build 25D125), `launchctl managername`
  `Aqua`, no SSH; GUI host, not headless or simulator.
- Toolchain: `moon 0.1.20261126 (ccd306a)`; `moonc v1.0.0-rc1+3c0520448`,
  matching `.moonbit-toolchain`.
- Commit: `3f4ccdd4a93f6c16657713e5d0a72beb23b0f69e` (latest `origin/main`),
  branch `wzzc-dev/moui-hot-reload-evidence`.
- Commands (all exit 0):
  - `scripts/macos-hot-reload-smoke.sh --run`
  - `moon test moui_skia_renderer --target native` (175/175)
  - `moon test moui_skia_renderer --target native -f 'skia reset_host_caches*' -v`
    (3/3)
- Host log (local `artifacts/macos-hot-reload/smoke.log`): generation 2, 3 and
  4 each log `hot plugin ready (generation N`, then `moui-devhost: reloaded
  .../gen-N/plugin.dylib`, then `renderer caches reset after generation N`.
  The host pid stayed fixed and frames kept `Count: 1` across all swaps; the
  build error kept generation 3 live, and generation 4 recovered.
- Content replacement, not just the marker (`moui_skia_renderer` white-box
  tests, real Skia on macOS):
  - Same path image: first frame red pixels, rewrite blue at the same path,
    stale frame stays red, `session.reset_caches()`, fresh frame is blue and
    no longer red.
  - Same key/revision retained layer: stale replay reports `cache_hit_count >
    0` with red pixels; after reset the frame reports `cache_update_count > 0`
    with blue pixels.
  - Same path font file: missing-file fallback checksum, then font A checksum,
    then font B at the same path; after reset the shaping/typeface caches are
    empty and the measured width and frame checksum change. The macOS probe
    (`file_fonts_supported=true`) confirms the content half of the font test
    ran rather than the incapable-manager early return.
- Fix required for the evidence run: the macOS smoke had copied the Linux
  rect-clip-only vocabulary assertion, but the probe card paints with the
  rounded clip pair. `assert_kinds` now requires every other kind plus either
  clip pair, matching `scripts/windows-hot-reload-smoke.ps1`; it also waits
  for and orders the generation 2/3/4 reset markers. Linux and Windows smokes
  are untouched.
