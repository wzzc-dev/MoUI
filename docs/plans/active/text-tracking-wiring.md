# Text Tracking and Leading End-to-End

- Status: active
- **Last reviewed**: 2026-12-10 — created this session from the UI visual audit
  (`letter_spacing` declared but unconsumed on Skia/Web).
- Goal: make `FontSpec.letter_spacing` and `FontSpec.line_height` reach the
  screen with the same result on Skia, Sun and Web, so a theme can set tracking
  without the renderers disagreeing.
- Scope: `moui_skia_renderer`, `moui_skia/native`, `moui_web_renderer`
  (+ its two host JS implementations). No `moui/core` protocol change: the
  fields already exist on `FontSpec`.
- Out of scope: the WeChat Canvas2D path (`moui_web_renderer/canvas2d`, a
  20-character FFI used by `platform/wechat`), the WeChat host runtime that
  lives in the `window` submodule (`window/modules/window/wechat/template/utils/moui-runtime.js`
  is a third implementation of these imports and silently ignores the new
  trailing argument), and picking tracking token values for the Desktop tier.

## Findings that shaped the slice

1. `line_height` is already wired end to end through the views layer:
   `text_apply_line_height` (`moui/views/text/text.mbt:202`) re-flows the
   paragraph's line boxes onto the requested height, so every painted
   `TextRun.frame.height` equals it. Skia centres the glyph box inside that
   frame (`skia_text_placement_for_layout`,
   `moui_skia_renderer/renderer_text_layout.mbt:90`) and Web derives its
   baseline from `frame.height` (`runtime.js` `pushTextRun`). Adding Skia
   `TextStyle::setHeight` would double the leading; it must not be added.
   `docs/design-metrics.md` currently claims Skia/Web ignore line height —
   that claim is wrong and gets corrected here.
2. `letter_spacing` is consumed by nobody. Sun is the only renderer that maps
   it: `MoUI-Sun:moui_sun_renderer/renderer_text_draw.mbt:357`
   `letter_spacing=font.letter_spacing.unwrap_or(0.0)` → `LayoutConfig`, then
   `MoUI-Sun:moui_sun/text/layout.mbt:563` widens a line by
   `letter_spacing * (glyph_count - 1)`. That is the convention to adopt:
   **spacing goes between glyphs, not after the last one.**
3. Skia measures and paints from one `SkiaGlyphRun`
   (`renderer_text_glyphs.mbt:23`): measurement derives width and carets from
   glyph positions (`renderer_text_caret.mbt:2`), painting draws those same
   positions (`renderer_text_draw.mbt:2` `draw_glyphs_checked`). Applying
   tracking to the run's positions and width fixes measure and paint together,
   including mixed-script segments if the gap between segments is added once.
4. Skia's paragraph path (`layout_paragraph`, used by wrapped text,
   `text_field`, `text_area`) builds a real SkParagraph `TextStyle` in
   `moui_skia/native/skia_stub_paragraph.cpp:121`, which sets only font size,
   colour, style and families. Tracking has to be passed through
   `paragraph_native.mbt` / `paragraph_unavailable.mbt` / the stub.
5. Web has one MoonBit FFI surface and two JS implementations:
   `runtime.js` (WebGPU) and `canvas2d_runtime.js` (browser fallback, dynamic
   import). Both ignore tracking: `measureTextWidth` measures the whole string,
   `pushTextRun` accumulates per-cluster advances, and the selectable span
   hard-codes `letterSpacing: "0"` with `lineHeight` taken from `frame.height`.

## Work

1. Skia glyph run — **landed**. `skia_glyph_run_with_letter_spacing`
   (`moui_skia_renderer/renderer_text_glyphs.mbt`) shifts each position by
   `spacing * index` and widens the run by `spacing * (count - 1)`;
   `skia_resolved_text_segments` adds one spacing between segments and subtracts
   the trailing one from the total. Evidence lives in
   `skia_renderer_text_tracking_wbtest.mbt` (split out of
   `skia_renderer_text_wbtest.mbt` to stay under its line budget): a three-glyph
   run 12 → 16 with positions 0/6/13, the same run tightening to 8 with
   positions 0/2/5 under `-2.0`, a single glyph left untouched under a negative
   spacing, and a shaped text-system width compared against the plain one.
2. Skia paragraph — **code landed, semantics measured, asset republish
   pending**. `Paragraph::layout_utf8` gained `letter_spacing~ : Double = 0.0`,
   the unavailable stub ignores it, and `skia_stub_paragraph.cpp` calls
   `text_style.setLetterSpacing`. A probe under `MOUI_SKIA_STUB_MODE=build`
   (the local cache had only the prebuilt archive) answered the open question:
   SkParagraph spaces after **every** glyph, so `"ABC"` at 16 px with 4 px
   tracking reports 32.898438 → 44.898438, a delta of 12 = `3 × 4`, not
   `2 × 4`. Two consequences: the paragraph path reports one extra trailing
   spacing versus the glyph-run convention, and the C change is a no-op until
   `moui-skia-stub-release.yml` republishes the asset (the prebuilt archive
   linked here is from Nov 19, so nothing may assert the effect yet). Do not
   subtract the trailing spacing in `Paragraph::width()` until that asset
   ships: under today's archive it would shorten every unwrapped-width report
   by a spacing.
3. Web — **landed**. `host_measure_text_width` and `host_draw_text` take a
   trailing `letter_spacing`; `adapter_host_calls.mbt` and
   `adapter_text_image_host.mbt` pass `run.font.letter_spacing.unwrap_or(0.0)`.
   `runtime.js` adds `(cluster_count - 1)` gaps to `measureTextWidth`, advances
   the paint cursor and the selectable-segment boxes by one spacing between
   clusters, and puts `letterSpacing` on the DOM span and on
   `selectableRunSignature`. `canvas2d_runtime.js` measures `(cluster_count - 1)`
   gaps and paints through native `ctx.letterSpacing` (scaled by the surface
   scale factor, reset on every draw). Evidence:
   `test-webgpu-runtime-radial.mjs` checks 24 → 32 px for `ABC`, no gap for a
   single cluster, and a span that refreshes from `4px` to `0px`;
   `test-web-canvas2d-lazy-fallback.mjs` checks the fallback measure; a web
   adapter test pins `letter_spacing = 4.0` on the submitted `DrawText` call.
4. Docs and guards — **landed**. The `docs/design-metrics.md` typography note
   and Known gaps #1 are rewritten. Provider capability notes stay unchanged:
   they never claimed tracking coverage, and the one that mentions Sun lives in
   the external lab at `MoUI-Sun:moui_sun_renderer/capabilities.mbt`. `validate-api-surface.mjs` (after
   `moon info moui_skia/native`), the doc/guidance validators and
   `sh scripts/check.sh --profile pr` all pass; the earlier `pr` failures were
   the text-test line budget and two files the formatter wanted to reflow, both
   fixed by splitting the tests and running `moon fmt`.

## Risks

- SkParagraph counts `n` gaps where `SkiaGlyphRun` counts `n - 1`, so wrapped
  text, `text_field` and `text_area` stay one spacing wide (and break one
  spacing late) until the stub asset republishes and the extra gap is
  subtracted where paragraph width is consumed.
- Double leading if Skia `setHeight` is ever added next to the views re-flow.
- Sun's own width math uses `(glyph_count - 1)` while its paint cursor adds a
  spacing after every glyph; the trailing advance is never drawn, so the
  visible convention already matches. Do not "fix" it mid-slice.
- Only one of the two Web JS implementations being updated would make the
  WebGPU and fallback paths disagree; both are in the same slice.
- Web selection overlay: segment boxes use `(n - 1)` gaps while the browser's
  `letter-spacing` may add a trailing gap, so a `center`/`right` overlay can sit
  up to half a spacing off the glyphs. The span's own width and clip stay
  authoritative.
- The Skia measured-prefix caret fallback (`renderer_text_caret.mbt:158`) still
  measures without tracking when no shaped run is available.
- Web caret positions come from the fallback text system and are scaled by the
  measured-width ratio (`moui_web_renderer/adapter_text_image_host.mbt`), so a
  tracked string keeps approximate caret x positions even though its width is
  exact.
- Feature tags (`FontSpec.features`) are handled by the separate
  `font-features-wiring.md` slice; paragraph features and prebuilt-stub
  republish remain follow-ups there.
