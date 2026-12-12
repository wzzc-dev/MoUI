# FontSpec OpenType Feature Wiring

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Make `FontSpec.features` affect the normal Skia glyph-run path and
  both browser text hosts, while keeping shaping caches keyed by the canonical
  `(tag, value)` list.
- **Scope**: `moui/core` data-model audit, `moui_skia/native` shaping ABI,
  `moui_skia_renderer` shaping cache/glyph layout, and
  `moui_web_renderer` MoonBit adapter plus `runtime.js` / `canvas2d_runtime.js`.
- **Out of scope**: paragraph FFI (`Paragraph::layout_utf8`), republishing the
  prebuilt Skia stub archive, Sun/`MoUI-Sun`, and adding another text stack.

## Starting point

`FontSpec.features` already normalized feature tags and `with_feature` replaced
duplicates by tag, but the declaration key was the only consumer. Skia's normal
glyph run called a four-argument native shaping symbol, and both browser hosts
hard-coded `"kern" 0, "liga" 0, "clig" 0, "calt" 0` for painted text.

## Work

1. **Canonical cache identity** — `SkiaShapingFontKey` now carries
   `SkiaShapingFeatureKey { tag, value }` entries copied from the normalized
   `FontSpec.features` order. `liga=0` and `liga=1` are distinct; call-order
   variants and `with_feature` replacement collapse to one cache slot.
2. **Native shaping consumption** — `Font::shape_text_utf8` takes a trailing
   packed feature payload (four ASCII tag bytes plus little-endian `Int32`
   value per record). The source-built C++ stub decodes it into
   `SkShaper::Feature` ranges and calls the feature-bearing `SkShaper::shape`
   overload only when a HarfBuzz shaper is active. A status byte reports that
   support so tests can distinguish the real path from the stale prebuilt
   archive.
3. **Unsupported/fallback behavior** — the prebuilt stub from the provider lock
   predates the trailing ABI parameters and ignores them; features have no
   effect there until the stub is republished. The legacy non-HarfBuzz shaper
   and `EmptyTypeface` path also cannot apply features. The native probe test
   asserts the real glyph-count difference when support is reported, and
   asserts identical output plus zero status on the unsupported path.
4. **Web hosts** — the MoonBit adapter sends a canonical `tag=value,tag=value`
   payload on `measure_text_width` and `draw_text`. `runtime.js` (WebGPU) and
   `canvas2d_runtime.js` (Canvas2D fallback) turn it into CSS
   `fontFeatureSettings` and apply it to measurement, painted text, selectable
   spans, and glyph-atlas keys. The old hard-coded disabled-feature override is
   removed. Letter-spacing, variation, weight/style, and family fallback stay on
   their existing paths.

## Consumer matrix

| Path | Features consumed? | Notes |
|---|---|---|
| Skia normal glyph run, source-built stub with SkShaper/HarfBuzz | yes | `SkiaShapingFontKey` includes canonical tag+value; `SkShaper::Feature` reaches the shaper before positions exist. |
| Skia normal glyph run, pinned prebuilt stub | no | Extra ABI arguments are ignored; documented and tested as an unsupported/no-effect fallback. Republish is a follow-up. |
| Skia legacy non-HarfBuzz shaper / `EmptyTypeface` | no | No feature-bearing shaper call is claimed. |
| Skia paragraph (`Paragraph::layout_utf8`) | no | Paragraph FFI is intentionally unchanged in this slice. |
| Web WebGPU `runtime.js` measure/draw/selectable | yes | CSS settings apply to `measureText`, cluster glyph rasterization, and the selection span. Cross-cluster ligature substitution is bounded by the per-cluster atlas design. |
| Web Canvas2D `canvas2d_runtime.js` measure/draw/selectable | yes | CSS settings apply to `measureText`, `fillText`, and the selection span. |

## Evidence

- `moui_skia_renderer/renderer_text_shaping_cache_wbtest.mbt` pins five
  distinct keys for plain / `liga=0` / `liga=1` / `tnum=1` / `tnum=0`, a hit for
  reordered `[liga,tnum]` versus `[tnum,liga]`, a hit for duplicate replacement,
  and no reshape for a fresh structurally equal feature-bearing `FontSpec`.
- `moui_skia/native/text_font_feature_wbtest.mbt` shapes `fi` with the bundled
  `.mooncakes/Milky2018/moon_swash/docs/assets/NotoSans-Latin-wght.ttf`:
  default is one ligature glyph; `liga=0` is two glyphs on the source-built
  HarfBuzz path.
- `moui_skia_renderer/renderer_text_feature_wbtest.mbt` proves the normal
  glyph-run helper forwards the packed features: the source-built run reported
  `shaper_features_supported=true`, `plain_glyphs=1`, `liga_off_glyphs=2`; the
  pinned prebuilt run reported `false`, `1`, `1` and asserted no-effect
  equality. `Font::shaper_features_supported()` is the intentional diagnostic
  probe used by both tests.
- `scripts/test-webgpu-runtime-radial.mjs` exercises `tnum=1` measurement and
  `liga=0` draw/selectable spans on the WebGPU host, including the glyph raster
  context, and rejects the old hard-coded override.
- `scripts/test-web-canvas2d-lazy-fallback.mjs` exercises the same measure,
  `fillText`, and feature-reset behavior through the Canvas2D fallback.
- `moui_web_renderer/adapter_wbtest.mbt` pins canonical payload order and empty
  output.

## Follow-ups

- `Paragraph::layout_utf8` still does not accept features; wrapped/paragraph
  text needs a separate paragraph-FFI slice.
- Republish the Skia stub release with the extended shaping symbol before
  claiming feature support for users of the prebuilt archive.
- WebGPU glyphs are rasterized per cluster, so features that substitute across
  cluster boundaries may need a shaped-text atlas follow-up if real ligature
  fidelity is required.

## Validation

```sh
moon test moui/core --target native
moon test moui_skia --target native
MOUI_SKIA_STUB_MODE=build LIBRARY_PATH=/tmp/moui-vulkan moon test moui_skia/native --target native
MOUI_SKIA_STUB_MODE=build LIBRARY_PATH=/tmp/moui-vulkan moon test moui_skia_renderer --target native
moon test moui_web_renderer --target wasm-gc
node scripts/test-webgpu-runtime-radial.mjs
node scripts/test-web-canvas2d-lazy-fallback.mjs
node scripts/test-webgpu-runtime-path-mesh.mjs
```

All commands above passed locally. The native link required a local
`libvulkan.so` shim because this host only ships `libvulkan.so.1`; no Skia or
MoonBit compile failure was involved.
