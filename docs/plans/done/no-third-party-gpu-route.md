# Plan (done): no-third-party GPU renderer, Apple-first

- **Last reviewed**: 2026-12-13
- **Status**: done — moved to the Sun repository on 2026-12-14. The public
  `moui_metal_renderer` module was removed from MoUI and its source became the
  internal `sun_metal` backend behind `sun-raster` in
  [`moui-mbt/moui_sun`](https://github.com/moui-mbt/moui_sun). This file is
  retained as historical design evidence. Originally authorized by the
  owner on 2026-10-27, recorded by ADR
  [0044](../../decisions/0044-no-third-party-graphics-library-gpu-route.md), which
  supersedes ADR 0043's conclusion and keeps its measurements. L0 executed and its
  performance branch fired: the shipped Skia-Metal route already consumes the
  renderer-attributable slice, so a hand-written backend has no frame-cost prize.
  The surviving motives are size versus Skia and long-term autonomous evolution.
- **Delivered**: L0.1 provider-parametric harness; L0.2/L0.5 native-text
  extraction into `moui/render/native_text` and
  `wzzc-dev/moui_text_providers`; L1 zero-Skia/zero-wgpu frame proof; L2 command
  honesty; L3 text residency and colour-glyph evidence; L4 capability and
  recovery honesty. The route remains `experimental`, is not selectable through
  `auto`, and does not change invariant R1 (Skia mainline, WGPU diagnostic).
- **Fixed boundary (owner, 2026-10-27)**: OS frameworks are allowed — Metal,
  QuartzCore, CoreText, CoreGraphics, AppKit. External graphics libraries are
  not — Skia and `wgpu-native` / `Milky2018/wgpu_mbt`. This is the gpui shape,
  not a from-scratch graphics stack.
- **Standing limits**: a Metal frame beating Skia would be a new measurement
  requiring its own decision, not a reason to reopen this one. Every L1 number
  must come from a real window; the headless harness cannot bind a GPU provider
  (`moui_wgpu_renderer/binding_factory.mbt:25-27` is the precedent).
- **Coverage**: Apple-only. D3D12 could satisfy the same boundary on Windows,
  but Linux and embedded targets have no OS-owned GPU API; a second GPU API is a
  separate ADR. Nothing here promotes WGPU or adds a cross-platform GPU
  abstraction.

> Historical-path note (Phase 2): measurements below name paths as they existed
> when this plan was executed. Native WGPU and `wgpu_mbt` now live in
> [`moui-mbt/moui_wgpu`](https://github.com/moui-mbt/moui_wgpu), not this checkout.

## Measured baseline

Same app (`examples/showcase`), same release flags (`--release --target native`,
with `-Wl,-dead_strip -Wl,-x` added temporarily to the measured entrypoints),
measured with `size -m`:

| Route | Artifact | `__text` | `__const` (TEXT) | GPU | External graphics lib | Hand-written `extern "C" fn` |
|---|---|---|---|---|---|---|
| `macos_skia` (mainline) | 20.35 MB (21,340,336 B) | 9.09 MB (9,092,412) | 11.39 MB (11,390,176) | yes, via Skia | Skia | 292 (`moui_skia/native`) |
| `macos_wgpu` (diagnostic) | 11.05 MB (11,591,088 B) | 8.50 MB (8,498,112) | 1.33 MB (1,328,452) | yes, `otool -L` shows `Metal.framework` | `wgpu-native` + `Milky2018/wgpu_mbt` | 14 |
| `macos_sun` (experimental) | 4.06 MB (4,260,688 B) | 3.70 MB (3,699,004) | 0.34 MB (338,848) | no, CPU raster | none | 0 |
| `macos_metal` (this plan) | 3.91 MB (4,101,856 B) | 3.36 MB (3,527,568) | 0.32 MB (339,584) | yes, direct — `otool -L` shows `Metal.framework` | none | 8 (`moui_metal_renderer/metal_device.mbt`) |

The skia/wgpu/sun rows are 2026-10-26 numbers. `sun` was re-measured byte-identical
on 2026-10-28, so Metal and Sun are a same-toolchain pair. The earlier prediction
that a GPU route could not go below Sun's CPU-raster floor was false: Metal is
158,832 B smaller in total and 171,436 B smaller in `__text`, while `__const` is
736 B larger. A GPU route at one fifth of Skia and below Sun is the measured size
case.

This is not a packaging-gate number: `moui package macos` builds debug artifacts,
and `checks/performance-budgets.json`'s `packageBytes` limits are 70/80/100 MB
placeholders that no route approaches. Boundary proof on the release binary
`_build/native/release/build/examples/showcase/macos_metal/macos_metal.exe`:
`otool -L` lists only Apple frameworks and `libSystem`/`libz`/`libobjc`; `nm -a`
finds 0 matches for `skia|Skia|wgpu|hal::|vulkan|Vulkan`, and `strings -a` finds
none either.

## What ADR 0043 killed, and what the new boundary changes

| 0043 kill reason | Status under the fixed boundary |
|---|---|
| 1. "Smaller binary" — `sun` already owns the floor | **False.** The floor was CPU-raster-shaped; Metal measured 158,832 B below the quoted Sun artifact. |
| 2. "GPU without Skia already exists" (`moui_wgpu_renderer`) | **Void.** That route links `wgpu-native`, which is excluded. |
| 3. "Metal + CoreText atlas is already wired" | **Void as rejection, true as fact.** The wiring exists; L0.2 moved its neutral types to `moui/render/native_text`. |
| 4. "Performance premise is unmeasurable in both directions" | **Stands, and became L0.** |

"We want to write it ourselves" remains excluded as a justification. Long-term
autonomy is a strategy choice the owner may make; this plan prices it rather than
litigates it.

## Verified plumbing (source read, 2026-10-27)

- The macOS host already creates/adopts a `CAMetalLayer` and exports the raw
  handle through `moui_macos_surface_layer_from_view`, so presentation needs no
  host change (`moui/backend/macos/macos_present.mm:308,334-342`).
- Skia's shipped Metal path already demonstrates the small ObjC trampoline
  pattern: `MTLCreateSystemDefaultDevice()` plus `objc_msgSend`
  `nextDrawable`/texture access (`moui_skia/native/skia_stub_surface_image_data.cpp:65,99,1824-1836`).
- CoreText shaping is external-library-free: its package links Apple frameworks
  only, and the provider exposes four externs (`measure_utf32`,
  `layout_glyphs_utf32`, `raster_glyph`, `register_font_data`).
- L0.2 (2026-10-27) moved `NativeTextEngine`, platform-provider/glyph/layout
  types, validation and caches to `moui/render/native_text`, which imports only
  `wzzc-dev/moui/core`. All five providers import it instead of the renderer
  root. L0.5 then moved the five packages out of `moui_wgpu_renderer` entirely.
- Path tessellation is repo-owned in `moui/render/common` and shared with WGPU
  and Web, so the non-trivial geometry half is not new work.

Estimated FFI under this boundary: about 7–10 externs (device, queue, drawable,
pass descriptor, pipeline, atlas upload, frame/proof), not Skia's 292.

## The open fork

Apple-only Metal does not satisfy target-platform coverage. Linux/embedded have
no OS-owned GPU API; `libvulkan.so` is driver-supplied, and a Vulkan backend owns
swapchain, synchronization, memory binding and render passes. This plan proceeds
Apple-first and keeps shared halves neutral; another GPU API needs its own ADR.

## What the repo's own frame numbers said

`artifacts/performance/result.json` (2026-09-06, `native-skia-raster`, p50 over
non-zero samples):

| Scenario | `frameMs` | `presentMs` | `paintMs` | `layoutMs` | `buildMs` |
|---|---|---|---|---|---|
| showcase-runtime-scroll | 3.107 | 2.947 | 1.086 | 0.239 (9/60 samples) | 0 |
| excel-grid-navigation | 19.597 | 1.651 | 17.339 | 0 | 0 |
| virtual-list-100k | 0.722 | 0.376 | 0.255 | 0.078 | 0 |
| multi-window-4 | 0.826 | 0.362 | 0.358 | 0.108 | 0.001 |
| deep-tree-env-toggle | 7.661 | 0.826 | 2.896 | 1.266 | 2.244 |
| markdown-editor-text-input | 0.336 | 0.333 | 0 | 0 | 0 |

These could not answer the route question: the presenter was a no-op
(`benchmarks/performance_budget/native/main.mbt:262` ignored the frame); every run
forced CPU raster even though Apple defaults to `MetalGpuSurfaceRoute`;
`buildMs`/`layoutMs` were zero in several scenarios because they were only timed
when dirty; and columns did not nest because each was a median over a different
sample subset. L0.4 built the missing instrument rather than inferring a backend
result from these rows.

## L0.4: the shipped route, measured 2026-10-27

`MOUI_PERFORMANCE_SURFACE_ROUTE` selects four present paths, each with its own
runner label, so GPU numbers cannot be written under the raster identity:

| Mode | Runner label | What `presentMs` contains |
|---|---|---|
| `raster` | `native-skia-raster` | CPU raster surface + `read_frame` copy (gated) |
| `metal-gpu` | `native-skia-metal-gpu-cpu-frame` | Skia-on-Metal + GPU→CPU `read_pixels` |
| `metal-gpu-host` | `native-skia-metal-gpu-host-surface` | Skia-on-Metal, stable stand-in drawable |
| `metal-gpu-host-rotating` | `...-host-surface-rotating` | above + fresh surface each frame |

`perf_renderer` fails on mismatched `surface_is_gpu()`/`target_kind()`, and
`drawMs`/`totalMs` are emitted and gated, making the framework slice separable.
Three interleaved rounds × 40 frames, one machine, pooled p50
(`artifacts/performance/l04/`, git-ignored):

| Scenario | raster `present` | metal-gpu `present` | rotating-host `present` | rotating-host `frame` | framework share |
|---|---|---|---|---|---|
| showcase-runtime-scroll | 2.697 | 1.867 | 0.762 | 0.796 | 4% |
| excel-grid-navigation | 1.060 | 1.511 | 0.636 | 12.506 | 95% |
| virtual-list-100k | 0.170 | 0.388 | 0.100 | 0.345 | 71% |
| multi-window-4 | 0.230 | 1.113 | 0.221 | 0.643 | 66% |
| deep-tree-env-toggle | 0.527 | 1.060 | 0.409 | 4.789 | 92% |

Findings:

- The renderer-attributable slice is at most 0.76 ms p50 on the route closest to
  Apple's product path; the costly scenarios are 92–95% framework. A free backend
  would take excel from 12.51 to 11.87 ms and deep-tree from 4.79 to 4.38 ms.
- The committed raster number overstated the product: scroll `presentMs` was
  2.697 versus 0.762 on the rotating host route, about 3.5× the shipped path.
- `metal-gpu` is a copy-cost trap: presenting through a CPU pixel frame is
  1.7–5.9× raster `presentMs`, so it does not compare GPU engines.
- The budget gate cannot decide the route: across 4 routes × 5 scenarios × 7
  metrics, the tightest ratio is 0.80 and none exceeds 1.0. Ceilings are crash
  detectors; attribution decided.

Residual: the harness is headless, so `present_gpu` never touches
`CAMetalLayer`, `nextDrawable` or a vsync-blocked `present:`. Rotating mode buys
per-frame surface acquisition, but display handoff and vsync remain unmeasured
and are backend-independent. The live-window instrument is
`scripts/macos-skia-renderer-smoke.sh`.

## L0.1: the neutral pump, measured 2026-10-27

`MOUI_PERFORMANCE_PROVIDER` selects the frame pump and runner identity:

| Provider | Runner label | Frame path | Budget-validated |
|---|---|---|---|
| `skia` | `native-skia-raster` (+ metal-gpu labels) | concrete `SkiaRasterRenderer` | yes |
| `skia-neutral` | `native-skia-raster-via-provider` | `@skia_renderer.raster()` via `RendererSession` | control only |
| `sun` | `native-sun-raster` | `@render_sun.raster()` via the same contract | control only |

One 60-frame + 12-warmup run per provider, sequential, p50 over non-zero samples
(`artifacts/performance/result*.json`, git-ignored):

| Scenario | `skia` `frameMs` | `skia-neutral` | delta |
|---|---|---|---|
| showcase-runtime-scroll | 2.480 | 2.541 | +2.5% |
| excel-grid-navigation | 11.602 | 11.301 | −2.6% |
| virtual-list-100k | 0.363 | 0.357 | −1.7% |
| multi-window-4 | 0.563 | 0.552 | −2.0% |
| deep-tree-env-toggle | 4.539 | 4.723 | +4.1% |

`cacheHitRate` matched to four decimals in all five scenarios, proving both paths
fed the same frames. They are not bit-identical by construction: the provider
factory sets `async_image_loading=true` while the direct constructor defaults
false, so the delta also bounds that flag. A formatting-only repeat of the gated
runner moved 1.8–11.0%, placing the whole ±4% A/B inside self-drift; it certifies
"no visible overhead", not an equivalence, and it forbids pricing the flag.
Sequential runs also explain Sun's +20% `buildMs`; read anything under ~10% as
drift.

Sun's frame numbers against committed p50 ceilings:

| Scenario | `skia` | `sun` | ratio | `sun` / budget |
|---|---|---|---|---|
| showcase-runtime-scroll | 2.480 | 561.477 | 226× | **22.5** |
| excel-grid-navigation | 11.602 | 2191.800 | 189× | **60.9** |
| virtual-list-100k | 0.363 | 84.514 | 233× | **3.5** |
| multi-window-4 | 0.563 | 8.669 | 15.4× | 0.12 |
| deep-tree-env-toggle | 4.539 | 655.446 | 144× | **20.5** |

Four of five blow the ceiling; the fifth passes only because its ceiling is
about 30× looser than the shipped route. Sun's `presentMs` is 96–99.7% of its
frame, so the rasterizer is the gap. Its framework stages are slightly slower but
drift-shaped and immaterial beside 655 ms. `peakRss` is 270–315 MB versus Skia's
82–105 MB while holding fewer allocation blocks, and `startupMs` is 16.6 / 27.1 /
1.35 / 0.42 / 8.1 s versus 0.114 / 0.657 / 0.008 / 0.008 / 0.054 s; startup is a
restatement of the frame ratio plus a renderer-neutral constant, not independent
evidence.

The first kill-gate branch is therefore evaluated and does not fire: the available
boundary-compliant CPU provider is 15–233× the shipped renderer, not faster.
Caveats kept in the record:

- This prices Sun, not "a non-Skia renderer"; a purpose-written Metal backend
  would not inherit Sun's raster loop. It kills only the shortcut "adopt the
  existing CPU provider".
- The neutral session cannot certify command completeness. It has no unsupported
  command counter, though both renderers keep one privately. Missing commands
  remove work, so 15–233× is a floor.
- All three control artifacts report `packageBytes = 23,262,232` because the
  benchmark binary links Skia and the concrete pump; it is not a Sun-only size.
- WGPU cannot produce a headless number: its bind closure rejects a surface
  without `native_surface()`. A WGPU frame needs a real window.

## The language floor, measured

A one-line native hello-world is a 266,600 B Mach-O (`__text` 151,508,
`__const` 20,769) linking only `libSystem`. `macos_sun` at 4,260,688 B links no
graphics library, so about 4.0 MB is MoUI's always-linked framework plus used
stdlib. The old derivation said a GPU route could not subtract from that body;
the L4 measurement refuted it: Metal is 4,101,856 B, 158,832 B below Sun, because
command encoding costs less than the software rasterizer it replaces.

## Stage record

### L0 — instrument and de-risk

- **L0.1 done (2026-10-27)**: benchmark scenarios accept a `RendererProvider`
  instead of a concrete Skia renderer. `PerfFramePump` dispatches on
  `MOUI_PERFORMANCE_PROVIDER`; `skia` stays concrete so committed labels and
  budgets are untouched; `skia-neutral` and `sun` use the neutral contract.
  `benchmarks/app_cached_layer` stays concrete because its numbers do not feed a
  route decision.
- **L0.2 done (2026-10-27)**: the native text model, validation and caches moved
  to `moui/render/native_text`. `moui_wgpu_renderer` re-exports moved names with
  `pub using`, preserving consumers; its interface budget shrank 154/77/3 →
  116/55/2, and the new package is registered at 94/46/1. The dispatch API became
  cache-centric, and fallback layouts are memoized under the same deterministic
  key as primary results.
- **L0.3 done (2026-10-27)**: `THIRD_PARTY.md` records the macOS link line and
  delivered notices. Seven texts are BSD/MIT/Zlib/libpng/FTL; HarfBuzz is the only
  overlap; Skia root and ICU terms remain NOT CONFIRMED LOCALLY. The license
  motive is struck: exposure is notice completeness, not IP blocking. Linux-only
  FreeType FTL/GPL terms are not a macOS obligation, and the smoke provider was
  verified to ship the same archive/license set as the locked product provider.
- **L0.4 done (2026-10-27)**: the same scenarios ran through Skia's shipped
  Metal route with a real presenter. `buildMs`/`layoutMs` were already honest;
  the missing instruments were `drawMs`/`totalMs`, now gated. Results above.
- **L0.5 done (2026-10-27)**: all five provider packages moved by `git mv` to
  the new published module `wzzc-dev/moui_text_providers` (`role: "binding"`,
  `releaseStage: "base-bindings"`, version `0.2.2`). The prebuild hook and
  Cosmic/Swash pins moved with them. No compatibility shims were added for
  external submodules resolving the published `moui_wgpu_renderer@0.2.2`.
  `P14` forced this split: a renderer module cannot depend on another renderer.
  Registration covered `moon.work`, release modules, source-file policy,
  maintenance scan roots, runtime/render ownership, provider manifests,
  backend-common ownership, external-consumer closures, and architecture docs.
  Deliberately not registered as a renderer; the live leak detector is
  `validate-release-module-closures`.
- **Kill gate fired on the second branch (2026-10-27)**: L0.4 showed the shipped
  route already holds present cost at 0.10–0.76 ms p50 while costly scenarios are
  framework-bound. The first branch also does not fire: Sun breaks four of five
  ceilings by 3.5–61×. No timing ratio reaches even 0.80 of budget, so attribution,
  not pass/fail, decided. The route continues only on size versus Skia plus
  autonomy, re-priced by L4.
- **Gate coverage found while landing L0.5**: no check profile had run the wgpu
  renderer or the new native-text package. Added `native text model tests` to the
  `pr` profile. The four native providers stay out of `pr` because their host
  stubs make that gate host-dependent. A pre-existing `daily` prebuild assertion
  (`Skia binding prebuild must leave link ownership to moon.pkg`, failing since
  `af9bafa6c`) was recorded as an independent owner call, not silently changed.

### L1 — proof of a compliant frame

`wzzc-dev/moui_metal_renderer` draws clear colour, filled rects, a solid path and
one real CoreText run through the existing host `CAMetalLayer`. Acceptance was
symbol/link proof, not appearance:

- `otool -L`, `nm -a` and `strings -a` report zero Skia/wgpu matches. The precise
  symbol set is `skia`, `wgpu`, `GrDirectContext|SkSurface|SkCanvas|GrBackend`;
  broad `Gr[A-Z][a-z]` also matches Apple's `CGRect*`/`CTFont*` symbols and was a
  false-positive trap.
- Externs are 7 at L1 and 8 after async-image split, not the estimated 10–40,
  because presentation reuses the host layer handle and geometry comes from
  `moui/render/common`.
- Public API is 34 lines / 9 declarations; renderer, geometry, atlas and frame
  types stay package-private.
- Evidence: 16 module tests with offscreen pixel assertions for clear, rect,
  path and clip; the macOS smoke renders a glyph run at ink ratio 0.245 with a
  noop engine at 0.
- Refusals are counted instead of approximated: unsupported fills, strokes,
  shadows, images, gradients, filters and retained layers; `recover` refuses
  before L4; atlas overflow drops and counts; colour glyphs lacked evidence
  until L3b/L3c.
- Protocol identity cannot be called `Metal`: `moui/render` forbids platform
  tokens. The public cases are `NativeDirectGpu`/`DirectGpu`, while the module and
  prose say "no Skia, no wgpu" to distinguish this route from Skia-on-Metal.
- Framework flags belong in `moui_text_providers/build.mbtx` `link_configs`:
  package `cc-link-flags` never reach an is-main link. The same latent gap in
  CoreText was fixed and pinned by `scripts/test-moui-prebuild.mjs`.

### L2 — `DrawCommand` honesty

All 26 `DrawCommand`/`PlanOp` variants draw or count; no catch-all remains, so a
new variant is a compile error. The shape pipeline uses two Metal pipelines over
one 76-byte vertex and shares the WGPU formulation for SDF, stroke subtraction,
shadow spread and gradient interpolation.

- **L2b images**: `DrawImage` uses the host async lifecycle and shared
  `ImageResourceLifecycle`; ImageIO decodes premultiplied RGBA. Completion carries
  decoded bytes, not encoded data; `has_decoded_rgba_payload()` requires row
  bytes ≥ width×4 and enough pixels. The proof asserts frame 1 has no item and one
  pending image, then red/blue halves on frame 2. Extern count is 8.
- **L2c scopes**: one flat item stream with owner tags; eager post-order layer
  slots let the host composite children before parents without recursion.
  Pipelines are keyed `role-format[-blend]`. Six blend modes are exact only over
  opaque destinations, so non-source-over composites are counted as
  approximated; blur is counted; backdrop blit was rejected. Retained layers
  initially rebuilt and shader effects used fallback; both were superseded by L4.
- A gradient on an offset rect was mis-painted because box SDFs use rect-local
  space while path meshes use absolute space. The fix shifts only linear
  endpoints into box space and leaves radial radius alone. The regression pins an
  offset radial gradient and records the lesson: origin-only tests prove
  arithmetic, not coordinate space.
- The exhaustive walk retired `dropped_ops`; the public report grew from 48 to 53
  lines. Capability rows moved gap → partial for layer compositing, blend,
  filter, shader effect and async image, with 43 tests and 8 externs.
- Source-size policy split `metal_geometry.mbt` into op walk, wire layout and
  scopes, and moved the embedded MSL to `metal_shaders.h`; no ratchet, public API
  or test assertion changed.

### L3 — text fidelity

**L3a atlas residency (2026-10-28).** A full 512² atlas kept dropping every new
glyph for the session because placements were never reclaimed. Metal now copies
WGPU's policy: distinguish `Full` from `Missing`, clear and rebuild once per
frame, and keep the second drop count honest. A/B with retry disabled fails the
new test; the fixture fills two shelves, then proves a fifth glyph paints with
one reset and one current placement. `resets` stays private; hosts already see
drops.

**L3b colour glyphs (2026-10-28).** The first real emoji run refuted
`EmojiText`: 698 inked pixels were all the run colour. Two paired pixel tests now
distinguish `ColorRgba` green under a red run from `AlphaMask` take-the-run-colour.
The shared CoreText provider was keying `AppleColorEmoji` by name, while the
system resolves `.AppleColorEmojiUI`; it now uses
`kCTFontColorGlyphsTrait` and keeps ordinary text coverage-masked. Real-provider
evidence reports 698/686/698 and 1011/993/1011 channel counts. The Chinese matrix
also corrected Sun's emoji cell from supported to partial. The compiler now
requires all 17 feature arms; the 85-cell validator runs on every host while the
module compiles only on darwin.

**L3c capacity (2026-10-28).** The four scoping differences were inert; the
omitted side difference was correctness-bearing. A 512 atlas held only ~200
distinct 14pt/2.0 hanzi, while a Retina page needs about a thousand. The atlas is
now 1024 (WGPU's budget), measured at ~818 at 14pt/2.0, ~347 at 24pt/2.0, ~1389
at 24pt/1.0, and no drops for 1600 distinct 14pt glyphs at scale 1.0. This costs
4 MB CPU pixels plus a 4 MB RGBA8 texture, re-uploaded per glyph-introducing
frame; clearing is in-place. Later paged growth retired the within-frame ceiling.
The bridge compares buffer length exactly, so a size mismatch refuses rather
than samples garbage.

**L3 paragraph contract (2026-10-28).** Metal injects the shared text system
without a `paragraph_layout` hook, so line breaks, carets, selections and hit
tests use core fallback over provider metrics. Extracted
`assert_diagnostic_native_paragraph_contract` covers wrapping, one caret per
cluster, line height/baseline, two-line selection, and hit-testing past the
right edge; added cosmic and CoreText cases, so the path is held on Linux,
Windows and macOS. A stale session test was renamed and now reads the injected
system's metrics. Added a darwin `CoreText provider tests` platform step.

### L4 — capability truth

All 17 `RendererFeature` states come from device probes or pixel tests, and
`recover` must not use a vacuous success default. Product class remains
`experimental`.

- **Recovery**: `RendererSession::new`'s `recover~` default returned success
  without a rebuild; it now refuses. The macOS promotion harness no longer writes
  injected losses as completed recoveries: completion requires the renderer's
  recovery counter to advance, and artifacts expose
  `context_loss_injected=` plus before/after counts. No Metal rebuild was built:
  `recover` has no production caller and `isRemoved` is unpolled; ADR 0045 holds
  the reopen condition.
- **Transform/opacity probes**: 11 device probes found two real mis-draws. Boxes
  were culled by untransformed rects, so a translated box inside a masked layer
  drew nothing; clipping also used caller space instead of transform space.
  `metal_transformed_bounds` fixes both. Layer masks stay untransformed on both
  GPU routes because a mask names a surface frame. Statuses stay partial for
  per-vertex composition, no per-object matrix and bounding rounded clips.
- **Capability-row walk**: 16 rows are probed for minimum ink per status; async
  image is exempt by name because its first frame paints nothing, and the
  exemption premise is re-asserted each run. A supported row must refuse nothing
  in its own probe. The walk was strengthened to require a measured consequence
  per row, not merely ink. A/B flips fail as expected and restores are
  checksum-verified.
- **Windowed presentation**: `scripts/macos-metal-presentation-smoke.sh` opens a
  real `CAMetalLayer`, names the route with `renderer=direct-gpu family=direct-gpu
  provider=metal-direct`, and copies the drawable before present. It counts
  1,817,023 of 2,992,000 pixels (60.6%) inked and rejects 0% or 100%, so a blank
  surface no longer passes. Readback lives in `metal_present_smoke.mm` to keep the
  host file under the 1200-line new-file limit. This is coverage, not pixel
  fidelity; per-pixel claims stay offscreen.
- **Retained layers, shader effects, atlas pages**: retained boundaries persist
  across frames on the host's pool; the four builtin shader names draw per
  fragment and only app-defined names fall back; the atlas grows lazy pages past
  1024, with both sides carrying matching page caps. These closed the remaining
  disclosed halves for layer compositing, shader effect and text.
- **Blur/shadow corrections**: measurement found blur reach capped independently
  of sigma and a shadow slab rather than a bell. Both are now measured bells with
  no extra passes; the fixes also exposed one pre-existing defect.
- **Disclosure fixes**: `render_frame` ignores damage and repaints the whole
  surface because the present pass clears on load; partial repaint needs a
  retained backbuffer or previous-frame copy. The decision is documented to stop
  the tempting scissor-only blank-frame fix. `Shadow`'s invented path/texture
  limitation was removed because `ShadowSpec` cannot express it; the real limit
  is distance-field falloff rather than exact 2-D convolution.
- **Image residency**: decoded-image textures now obey a 64 MB LRU budget through
  `moui_metal_image_release` (extern 9). Eviction is byte-pressure eviction, not
  disposal notification; `ImageResourceLifecycle::evict_disposed` still has no
  caller. The test asserts evicted sources are re-requested or re-resolved on
  the next frame rather than disappearing.
- **Verification**: 91+ module tests, both darwin platform smokes and six static
  validators pass. The `pr` profile passes; one recorded `daily` failure is
  independent: injected Skia-disable env makes the real-Skia variable-font
  assertion run against fallback stubs at HEAD.

## Cross-route finding: WGPU's `Clip` row claims what Metal discloses

`docs/renderer-capability-report.md` says native WGPU `Clip` is supported while
Metal is partial. WGPU tracks `clip_radius` but no code reads it: its scissor uses
the plain rect, and only `LayerMask::RoundedMask` feeds a radius channel. A rounded
layer mask rounds; a rounded clip does not. Not fixed here because it changes
another module's published claim and exact rounded clips want one shared
mechanism (stencil write/compare, since a vertex carries one clip slot). Recorded
as an open item; L4's own definition is met.

## Permanent cost surfaces

A new renderer permanently owns: `moon.work` and release-module registration;
profile steps; an English and Chinese capability column; provider capability
tests; a Showcase entrypoint; provider-surface gates; and engine-quality work
Skia currently absorbs — antialiasing, gradients, filters, clip/damage
correctness, atlas eviction and device recovery. Damage is deliberately not
honoured until a retained backbuffer or previous-frame copy exists; the scissor
shortcut is explicitly rejected.

## Naming trap

`docs/platform-notes-macos.md:97` calls the shipped Skia-on-Metal surface "the
direct Metal GPU provider". "Direct Metal" therefore does not distinguish this
route; **"no Skia, no wgpu"** does. A second machine-readable instance remains:
provider IDs still carry `native-wgpu-*` after relocation. Those IDs are
published behavior of `moui_text_providers@0.2.2`; renaming runtime-visible
strings is an owner call.

## Decision log

| Date | Decision |
|---|---|
| 2026-10-26 | ADR 0043 rejected the route; three re-open conditions recorded. |
| 2026-10-27 | Owner fixed the boundary to OS frameworks only; ADR 0044 reopened under the new constraint. Apple-first selected; coverage excluded. |
| 2026-10-27 | L0 performance branch fired; license motive struck; size versus Skia plus autonomy became the live case. |
| 2026-10-27 | L0.1 kept the gated runner concrete and added separately labelled control identities, avoiding a re-priced baseline. |
| 2026-10-27 | L0.2 landed in `moui/render/native_text`; L0.5 chose a new `binding` module rather than making `moui_wgpu_renderer` the P14 violator. |
| 2026-10-28 | Size recorded from measurement, not the earlier floor derivation; ADR 0044 amended and ADR 0043's wording left as history. |
| 2026-10-28 | Recovery work was contract honesty, not engine code; the rebuild reopen condition lives in ADR 0045. |
| 2026-10-28 | A clip rect transforms on push; a layer mask does not. |

## Acceptance

- [x] **L0.1** five scenarios accept a `RendererProvider` and emit `skia`/`sun`
  under one identity rule. `wgpu` could not run headlessly without a native
  surface; that clause needs a different instrument. The neutral session can
  certify presentation, not command completeness.
- [x] **L0.2** all five native providers and their conformance consumer no longer
  import the wgpu renderer root. Type-level extraction complete; module location
  closed by L0.5.
- [x] **L0.3** license facts are recorded or the motive is struck. Motive struck;
  missing Skia-root/ICU notices are marked NOT CONFIRMED LOCALLY.
- [x] **L0.4** shipped Skia-Metal measured with a real presenter and gated
  `drawMs`/`totalMs`. The criterion's premise was partly wrong: `buildMs` and
  `layoutMs` were already dirty-gated.
- [x] **L0.5** providers live outside every renderer module; P14 is green with
  `role: "binding"`. This removed the structural blocker, then L1 proved a frame.
- [x] **L1** release-facing symbols show zero Skia/wgpu matches and externs stay
  within budget. Debug artifact: 0/0/0 matches, then 8 externs. Release sizing
  was later supplied by L4.
- [ ] **L2–L4** command honesty and real capability probes are met; "one text
  copy repo-wide" is met for this route's path but not repo-wide because Skia,
  Sun and the emoji smoke retain their own suites.

The route is not blocked on implementation evidence. It is parked because the
performance motive is dead and the surviving size/autonomy case has not been
owner-approved into a product route.
