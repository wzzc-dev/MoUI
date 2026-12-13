# Plan: Native text provider completion (DirectWrite / fontconfig)

- **Status**: active
- **Last reviewed**: 2026-12-12
- **Goal**: Finish the remaining scaffolded native text provider work: Windows
  DirectWrite shaping/IME and matching-host Windows evidence. Linux
  fontconfig/HarfBuzz measurement and run layout are complete. Native DirectWrite measurement is implemented; run layout, raster, embedded-font registration, and IME remain open.
- **Environment note**: fontconfig/HarfBuzz shaping validation completed on
  Ubuntu 24.04.3 with fontconfig 2.15.0 and HarfBuzz 8.3.0; shaping needs no
  display, and the Skia-linked layout regression runs on that host. Windows
  DirectWrite builds and IME evidence still require a Windows host with Visual
  Studio C++ build tools and vcpkg (`zlib:x64-windows`).

## Starting point (verified 2026-12-12)

- `moui_text_providers/directwrite` is a scaffold: the binding surface exists
  (`docs/text-system.md` "DirectWrite remains a scaffold... until the real
  DirectWrite engine") and no measurement routes through it.
- `moui_text_providers/fontconfig` shapes and measures through one HarfBuzz
  path built from `hb_blob`/`hb_face`/`hb_ot_font` over the resolved font bytes
  and face index. No production path calls `hb_ft_font_create`; FreeType owns
  metrics and rasterization, and shaped glyph IDs load through the same face.
  Cosmic fallback remains for shaping/coverage failure and unavailable color
  emoji fonts.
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
- Run layout (`layout_run_utf32`), glyph raster, embedded-font registration,
  and IME remain open. Registered-font payloads are validated but not installed,
  so the composed Cosmic fallback still covers those paths.

## Slices

1. **DirectWrite measure path**: font enumeration via `IDWriteFontCollection`,
   glyph advances/cluster mapping via `IDWriteTextLayout` (or
   `IDWriteTextAnalyzer`) for `measure_text`, behind the existing
   `native_text` protocol seam. L1 unit tests compare advances against the
   Cosmic fallback within tolerance on a fixture matrix (Latin, CJK, emoji,
   RTL run).
2. **DirectWrite IME request plumbing**: wire `Ime` request surface through
   the Windows backend the way macOS routes `NSTextInputClient`
   (`appkit-setMarkedText` / `appkit-insertText` markers).
3. **fontconfig/HarfBuzz measure path (done 2026-12-12)**: fontconfig
   resolution plus shared `hb_blob`/`hb_face`/`hb_ot_font` shaping for
   measurement and run layout, with shaped-width agreement, AV kerning, Latin
   glyph rasterization, and Skia-linked layout regression tests. The emoji
   availability fallback remains explicit.
4. **Windows matching-host evidence**: run the Showcase native entrypoint
   with `MOUI_WINDOWS_NATIVE_IME_EVIDENCE=1` on a real Windows host; fold
   candidate-anchor / surrounding-text / composition / commit-delete /
   cursor observations with `record-native-ime-evidence.mjs`, then promote
   the Windows platform entry per `docs/platform-readiness-declaration.md`.

## Acceptance

- [ ] `moui_text_providers/directwrite` shapes the fixture matrix without
      the Cosmic fallback; L1 tolerance tests green on Windows.
      Native DirectWrite measurement is implemented and the fixture matrix is wired into
      Windows CI; run layout, raster, and IME remain open.
- [x] `moui_text_providers/fontconfig` shapes and measures non-emoji runs
      through HarfBuzz without `hb_ft_font_create`; `docs/text-system.md`
      describes fallback as shaping/coverage failure only.
- [ ] Windows native IME evidence recorded with matching-host provenance and
      the Windows platform entry promoted.
- [ ] Both providers consume `TextLayoutInput.direction` (RTL step 3
      crossover — coordinate with `rtl-step3-native-base-direction.md`).

## Validation

```sh
moon test moui_text_providers/fontconfig --target native
moon test moui_tests/text_conformance/native --target native
moon test moui_text_providers --target native
sh scripts/check.sh --profile platform
scripts/record-native-ime-evidence.mjs --platform windows ...
```
