# FontSpec OpenType Feature Wiring

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Make `FontSpec.features` affect the normal Skia glyph-run path and both browser text hosts, with shaping-cache keys on the canonical `(tag, value)` list.
- **Scope**: `moui/core` audit, `moui_skia/native` shaping ABI, `moui_skia_renderer` cache/layout, and `moui_web_renderer` adapter plus `runtime.js` / `canvas2d_runtime.js`.
- **Out of scope**: paragraph FFI, republishing the prebuilt Skia stub, Sun/MoUI-Sun, and new text stacks.

## Work

1. **Cache identity**: `SkiaShapingFontKey` carries normalized `SkiaShapingFeatureKey { tag, value }` entries. `liga=0` and `liga=1` are distinct, while call-order variants and `with_feature` replacement collapse to one slot.
2. **Native shaping**: `Font::shape_text_utf8` takes a trailing packed payload (four ASCII tag bytes plus little-endian `Int32` per record). The source-built C++ stub decodes it into `SkShaper::Feature` ranges and calls the feature-bearing `SkShaper::shape` overload only with an active HarfBuzz shaper. A status byte distinguishes the real path from the stale prebuilt archive.
3. **Fallback**: the pinned prebuilt stub predates the trailing ABI and ignores features; the legacy non-HarfBuzz shaper and `EmptyTypeface` also cannot apply them. Tests assert the glyph-count difference on the real path and identical output plus zero status on the unsupported path.
4. **Web**: the adapter sends canonical `tag=value,tag=value` on `measure_text_width` and `draw_text`. Both JS runtimes turn it into CSS `fontFeatureSettings` for measurement, painted text, selectable spans, and glyph-atlas keys, replacing the old hard-coded disabled override.

## Consumer matrix

| Path | Consumed? | Notes |
|---|---|---|
| Skia source-built SkShaper/HarfBuzz | yes | Features reach the shaper before positions exist. |
| Skia pinned prebuilt stub | no | Extra ABI arguments ignored; tested no-effect fallback. |
| Skia legacy non-HarfBuzz / `EmptyTypeface` | no | No feature-bearing call claimed. |
| Skia paragraph FFI | no | Unchanged in this slice. |
| Web WebGPU measure/draw/selectable | yes | CSS settings apply; per-cluster atlas bounds cross-cluster ligatures. |
| Web Canvas2D measure/draw/selectable | yes | CSS settings apply to `measureText` and `fillText`. |

## Evidence

- `renderer_text_shaping_cache_wbtest.mbt` pins distinct plain / `liga=0` / `liga=1` / `tnum=1` / `tnum=0` keys, reorder and duplicate-replacement hits, and no reshape for an equal feature-bearing `FontSpec`.
- `text_font_feature_wbtest.mbt` shapes `fi` with the bundled Noto Sans: default is one ligature glyph, `liga=0` is two on the source-built HarfBuzz path.
- `renderer_text_feature_wbtest.mbt` reports `shaper_features_supported=true`, `plain_glyphs=1`, `liga_off_glyphs=2`; the prebuilt run reports `false`, `1`, `1` and asserts equality.
- `scripts/test-webgpu-runtime-radial.mjs` exercises `tnum=1` measurement and `liga=0` draw/selectable spans, rejecting the old override. `scripts/test-web-canvas2d-lazy-fallback.mjs` covers the Canvas2D path; `adapter_wbtest.mbt` pins canonical payload order and empty output.

## Follow-ups

`Paragraph::layout_utf8` still needs a separate feature-FFI slice. The Skia stub release must be republished with the extended symbol before claiming prebuilt feature support. WebGPU per-cluster glyphs may need a shaped-text atlas for cross-cluster ligatures.

## Validation

`moon test moui/core`, `moui_skia`, `moui_skia_renderer` (source-built stub), and `moui_web_renderer`; the WebGPU/Canvas2D/path-mesh Node harnesses all passed locally. Native Skia linking used the local `libvulkan.so` shim because this host ships only `libvulkan.so.1`; no compile failure was involved.
