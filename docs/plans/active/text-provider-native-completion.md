# Plan: Native text provider completion (DirectWrite / fontconfig)

- **Status**: active
- **Last reviewed**: 2026-12-13
- **Goal**: Finish the two scaffolded native text providers so Windows and
  Linux stop leaning on the Cosmic fallback for shaping/measurement, and
  record the matching-host Windows IME evidence the platform declaration
  still lacks.
- **Environment prerequisite**: a Windows host with Visual Studio C++ build
  tools + vcpkg (`zlib:x64-windows`) for DirectWrite builds and IME evidence
  collection, and an Ubuntu 24.04+ Wayland host for fontconfig/HarfBuzz
  validation. Neither is available in a headless agent session; the slices
  below are ordered so pure-MoonBit preparation lands first.

## Starting point (verified 2026-11-07)

- `moui_text_providers/directwrite` is a scaffold: the binding surface exists
  (`docs/text-system.md` "DirectWrite remains a scaffold... until the real
  DirectWrite engine") and no measurement routes through it.
- `moui_text_providers/fontconfig` has a narrow native color-emoji path;
  broader shaping, measurement, and non-emoji raster still fall back to
  Cosmic until the full fontconfig/HarfBuzz path is implemented.
- `TextLayoutInput.direction` exists (RTL step 1, 2026-11-07) and the
  fallback provider mirrors carets for it — the native providers are the
  natural first consumers once they shape for real.

## Slice 1 progress (2026-12-12)

- DirectWrite native measurement is implemented: the provider resolves the
  requested family stack, weight, and style through the system
  `IDWriteFontCollection`, creates the matching `IDWriteFontFace`, and builds
  an `IDWriteTextLayout` at `size_key / 64`.
- `GetClusterMetrics` supplies real shaped cluster advances. Carets are emitted
  per input UTF-32 scalar, with equal positions inside a cluster and advances
  at cluster ends; surrogate pairs do not add a caret. The base reading
  direction is passed through to `DWRITE_READING_DIRECTION`, while caret order
  stays logical.
- Windows `windows-native` CI now runs the DirectWrite package tests and a
  Windows-only conformance fixture matrix (`abc`, `你好`, `🙂`, `a你🙂b`,
  `abc אבג def`, `AV`, plus a pure RTL case) against the Cosmic fallback width
  within tolerance.
- At that point run layout (`layout_run_utf32`), glyph raster, embedded-font
  registration, and IME were still open. Slice 2 below closes run layout and
  alpha raster; embedded-font registration and IME remain open.

## Slice 2 progress (2026-12-13)

- DirectWrite run layout is implemented behind `layout_run_utf32`. It resolves
  the same system font face as measurement, analyzes bidi/script through
  `IDWriteTextAnalyzer`, rejects RTL and unsupported newline cases, and emits
  analyzer-shaped glyph placements with a private versioned glyph payload and
  stable cache keys.
- Alpha glyph raster is implemented behind `raster_glyph`. It resolves the face
  from that payload, rejects color fonts and malformed payloads, and returns a
  single-channel `AlphaMask` from `IDWriteGlyphRunAnalysis` with the analysis
  bearings preserved.
- Windows-only package tests cover a Latin run, nonblank alpha pixels,
  malformed payload rejection, empty text, spaces, missing family, scaling, and
  width clamping. The Windows conformance fixture exercises
  `NativeTextCache` layout plus raster. Non-Windows stubs remain fail-closed.
- Embedded-font installation and native IME evidence remain open. Registration
  payloads are still validated only, and color glyphs or missing coverage
  return empty for the composed Cosmic fallback.

## Slices

1. **DirectWrite measure path** — completed: font enumeration via
   `IDWriteFontCollection`, glyph advances/cluster mapping via
   `IDWriteTextLayout` for `measure_text`, behind the existing `native_text`
   protocol seam, with the L1 fixture matrix in Windows CI.
2. **DirectWrite run layout + alpha raster** — completed in this stacked slice:
   analyzer-shaped glyph placements, private versioned glyph payloads, stable
   cache keys, and `IDWriteGlyphRunAnalysis` alpha masks behind the existing
   provider hooks.
3. **DirectWrite embedded-font installation** — open: validate the existing
   registration payload, then install private font data into a scoped
   `IDWriteFontCollection`. This slice deliberately leaves registration
   validate-only.
4. **DirectWrite IME request plumbing** — open: wire the `Ime` request surface
   through the Windows backend the way macOS routes `NSTextInputClient`
   (`appkit-setMarkedText` / `appkit-insertText` markers).
5. **fontconfig/HarfBuzz measure path** — open: `FcFontMatch` + `hb_shape` for
   measurement and caret clusters, replacing the Cosmic fallback for non-emoji
   runs; keep the emoji fallback.
6. **Windows matching-host evidence** — open: run the Showcase native
   entrypoint with `MOUI_WINDOWS_NATIVE_IME_EVIDENCE=1` on a real Windows host;
   fold candidate-anchor / surrounding-text / composition / commit-delete /
   cursor observations with `record-native-ime-evidence.mjs`, then promote the
   Windows platform entry per `docs/platform-readiness-declaration.md`.

## Acceptance

- [x] `moui_text_providers/directwrite` measures the fixture matrix without the
      Cosmic fallback; L1 tolerance tests are wired into Windows CI.
- [x] DirectWrite run layout emits real positioned glyph placements and alpha
      raster returns nonblank `AlphaMask` data; Windows-only package and
      conformance tests cover the supported single-line LTR path.
- [ ] DirectWrite embedded-font registration installs private font collections
      instead of validating payloads only.
- [ ] Windows native IME evidence recorded with matching-host provenance and
      the Windows platform entry promoted.
- [ ] `moui_text_providers/fontconfig` shapes non-emoji runs through
      HarfBuzz; `docs/text-system.md` drops the Cosmic-fallback caveat.
- [ ] Both providers consume `TextLayoutInput.direction` (RTL step 3
      crossover — coordinate with `rtl-step3-native-base-direction.md`).

## Validation

```sh
moon test moui_text_providers/directwrite --target native
moon test moui_text_providers --target native
sh scripts/check.sh --profile platform
scripts/record-native-ime-evidence.mjs --platform windows ...
```

The Linux/macOS host cannot link the Windows-only conformance binary; the
Windows-native CI job is authoritative for the DirectWrite package and filtered
text-conformance executions.
