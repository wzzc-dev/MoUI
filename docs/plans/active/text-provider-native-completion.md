# Plan: Native text provider completion (DirectWrite / fontconfig)

- **Status**: active
- **Last reviewed**: 2026-12-13
- **Goal**: Finish native text providers. Linux fontconfig/HarfBuzz
  measurement and run layout are complete. DirectWrite measure, run layout,
  and alpha raster are implemented; embedded-font registration and native IME
  evidence remain open.
- **Environment**: fontconfig/HarfBuzz was validated on Ubuntu 24.04.3 with
  fontconfig 2.15.0 and HarfBuzz 8.3.0; shaping needs no display. Windows
  evidence requires VS C++ tools and vcpkg (`zlib:x64-windows`).

## Progress

`moui_text_providers/directwrite` measures through the system
`IDWriteFontCollection`: it resolves family/weight/style, builds an
`IDWriteTextLayout` at `size_key / 64`, and emits cluster advances with one
caret per UTF-32 scalar (equal inside a cluster, advances at ends; surrogate
pairs add none). Reading direction is passed through while caret order stays
logical. Windows CI runs package tests and a fixture matrix (`abc`, `你好`,
`🙂`, `a你🙂b`, `abc אבג def`, `AV`, pure RTL) against Cosmic within tolerance.

Run layout behind `layout_run_utf32` resolves the same face, uses
`IDWriteTextAnalyzer` for bidi/script, rejects RTL and unsupported newlines,
and emits analyzer-shaped placements with a private versioned payload and
stable cache keys. `raster_glyph` resolves from that payload, rejects color or
malformed input, and returns a single-channel `AlphaMask` from
`IDWriteGlyphRunAnalysis` with bearings preserved. Windows tests cover Latin,
nonblank alpha, malformed payload, empty text, spaces, missing family, scaling,
and width clamping; non-Windows stubs fail closed.

`moui_text_providers/fontconfig` uses one `hb_blob`/`hb_face`/`hb_ot_font`
path over resolved bytes and face index for shaping and measure. No production
path calls `hb_ft_font_create`; FreeType owns metrics/rasterization and shaped
glyph IDs load through the same face. Cosmic remains the shaping/coverage
fallback, including unavailable color emoji. Shaped measure matches layout
(163.71875), AV kern is 62.625 vs 65.6875, and Latin glyph IDs rasterize.

Open work: install validated embedded font data into a scoped private
`IDWriteFontCollection`; wire the Windows IME request surface like macOS
`NSTextInputClient`; record matching-host Windows Showcase IME evidence with
`MOUI_WINDOWS_NATIVE_IME_EVIDENCE=1` and
`scripts/record-native-ime-evidence.mjs`, then promote the platform entry.
Both providers must eventually consume `TextLayoutInput.direction` (RTL step 3,
coordinated with `rtl-step3-native-base-direction.md`).

## Acceptance

- [x] DirectWrite measure covers the fixture matrix without Cosmic fallback;
      L1 tolerance tests run in Windows CI.
- [x] Run layout emits positioned glyphs and alpha raster returns nonblank
      data; Windows package/conformance tests cover single-line LTR.
- [x] fontconfig shapes/measures non-emoji runs through HarfBuzz without
      `hb_ft_font_create`; docs describe shaping/coverage-only fallback.
- [ ] DirectWrite embedded fonts install private collections.
- [ ] Matching-host Windows IME evidence is recorded and the platform entry
      promoted.
- [ ] Both providers consume `TextLayoutInput.direction`.

## Validation

`moon test moui_text_providers/directwrite`,
`moui_text_providers/fontconfig`, `moui_tests/text_conformance/native`, and
`moui_text_providers`; `sh scripts/check.sh --profile platform`; Windows IME
recording. The Linux/macOS host cannot link the Windows-only conformance
binary, so the Windows-native CI job is authoritative for DirectWrite and
filtered conformance.
