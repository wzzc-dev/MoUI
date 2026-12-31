# MoUI Cross-Platform Verifiability Declaration

> Version: 2026-12-04
> Every claim below can be independently verified through its referenced CI workflow, run record, artifact name, or test file.

---

<!-- BEGIN GENERATED PLATFORM TIER MATRIX -->
| Tier | Canonical routes | Gate |
|---|---|---|
| Tier 1 | `macOS Skia`, `Web wasm-gc WebGPU (Canvas2D fallback)` | Blocking: PR build/test, daily presentation, and release evidence |
| Tier 2 | `Windows Skia`, `Linux Skia` | Blocking: L0-L2 and first frame; complete L3 may remain partial |
| Tier 3 | `Android window-hosted Skia`, `iOS window-hosted Skia`, `HarmonyOS window-hosted Skia`, `WeChat Skyline Canvas2D` | Non-blocking: scheduled/manual build, run, and evidence |

Tier, L0-L3 evidence, and `product_class`/`ready` are independent. Source: `checks/platform-matrix.json`; actual observations remain in `checks/platforms/*.json`.
<!-- END GENERATED PLATFORM TIER MATRIX -->

## Visual Material / Host Vibrancy

| Layer | Status | Evidence |
|---|---|---|
| Cross-platform material | **ready** | `@views.material` emits the `backdrop-blur` shader effect plus a tint. Skia raster copies the already-painted raster backdrop, blurs it through an image filter inside a rounded clip, then tones it (`renderer_local` pixel test "skia renderer blurs the backdrop inside a material frame"). The external Sun opt-in lab separately records its backdrop behavior; Sun is not a current product route and does not affect this readiness row. The Sun CPU raster lab blurs through a rounded mask with a rounded tint fill, keeping the rectangular path at `corner_radius <= 0` ([moui_sun#128](https://github.com/moui-mbt/moui_sun/pull/128)); Sun Metal still has no native backdrop read, so it gates exact-name `backdrop-blur` frames before Metal submission and hands them once to a pre-bound CPU companion with a full-surface repaint, staying on CPU afterward while builtin shader effects stay GPU and unknown names keep the fallback-brush behavior ([moui_sun#130](https://github.com/moui-mbt/moui_sun/pull/130)). Web/WGPU/TUI render the tint fallback and report the unknown effect through their normal fallback diagnostics. PR #130 still lacks macOS hardware proof of the hybrid bind, CPU-presenter/Metal-layer coexistence in a real window, and an actual CPU-companion `backdrop-blur` frame, so no Sun readiness claim follows from it. |
| Scroll edge fade | **ready** | `@views.scroll_edge` composes the content with top/bottom gradient overlays over `stage`/`place`; renderer-neutral and covered by `moui/views/scroll_edge_test.mbt` plus the gradient pixel tests. |
| macOS `NSVisualEffectView` vibrancy | **declared, not implemented** | The native material is the preferred host presentation on macOS (system vibrancy sampling the window, including under web views). It needs an AppKit host service in the `window` submodule and a host-capability event; until that ships, `ready=false` for the host capability and `material` uses the Skia backdrop blur. This row must not be raised without matching-device evidence. |

## Route Portfolio And Ownership

<!-- BEGIN GENERATED ROUTE READINESS STATUS -->
| Route / variant | Intent | Product class | Ready | Owner | Reviewed | Evidence |
|---|---|---|---|---|---|---|
| `macos-skia` | product | `committed` | yes | `platform/macos` | 2026-11-05 | `checks/platforms/macos.json` |
| `web-webgpu` | product | `committed` | yes | `platform/web` | 2026-11-05 | `checks/platforms/web.json` |
| `windows-skia` | product | `committed` | yes | `platform/windows` | 2026-11-05 | `checks/platforms/windows.json` |
| `linux-skia` | product | `committed` | yes | `platform/linux` | 2026-11-05 | `checks/platforms/linux.json` |
| `android-skia` | product | `committed` | yes | `platform/android` | 2026-11-08 | `checks/platforms/android.json` |
| `ios-skia` | product | `committed` | yes | `platform/ios` | 2026-11-08 | `checks/platforms/ios.json` |
| `harmonyos-skia` | product | `committed` | yes | `platform/harmonyos` | 2026-11-05 | `checks/platforms/harmonyos.json` |
| `wechat-canvas2d` | lab | `experimental` | no | `platform/wechat` | 2026-11-05 | `checks/platforms/wechat.json` |
| `linux-skia-riscv64` (architecture variant) | lab | `experimental` | no | `platform/linux-riscv64` | 2026-11-05 | `checks/architecture-evidence/linux-skia-riscv64.json` |

Intent, owner, and review dates come from `checks/portfolio-governance.json`; product class, readiness, and evidence paths stay owned by `checks/platform-matrix.json`.
<!-- END GENERATED ROUTE READINESS STATUS -->

## Product Commitment Matrix (`product_class`)

ADR 0084 keeps these claims as current-release evidence: Skia is
supported/default/mainline, Sun is external opt-in, and native WGPU is an
external diagnostic, not a current product route. Future provider composition
does not upgrade classes or replace matching evidence.

This table is the single public source of truth for whether a platform can serve
as a product mainline. It differs from the mainline/diagnostic **engineering
gates** in `docs/maintenance.md`: those define the routine `check.sh` scope, not
OS product completeness.

| Platform | `product_class` | Semantics of `ready` (host API) | Evidence summary | Not yet committed |
|------|---------------|-------------------------|----------|----------|
| **macOS** | **committed** | Usable as a product mainline | L0–L2 PR/real Skia; [47358736941](https://github.com/wzzc-dev/MoUI/actions/runs/47358736941) (2026-12-04) recorded the Showcase first-frame marker and all 8 native IME markers from the real text-input fixture, and a local matching-host run at implementation head `b7fc07a62` (2026-12-05) recorded the live `skia-hybrid` / `metal-gpu` / `host-gpu-surface` route marker with `surface_gpu=true` and `gpu_context=available`. `checks/platforms/macos.json` records `rendererL2=passed`, `runtimeL3=passed`, and verified actual presenter/surface routes; the route gate fails closed on missing, fallback, fixture, app-entrypoint, or mismatched evidence. Native AX L2 is passed separately, and an owner-authorized assisted matching-host VoiceOver 10 session at implementation head `352b2c2cb` now passes the full 11-navigable-control Accessibility Probe L3 transcript plus `a11y.separator` structural evidence, with hash-checked provenance; `runtimeL3=passed` does not absorb that screen-reader evidence. | VoiceOver L3 covers the 11 recorded navigable Probe controls and the structural separator; exhaustive control/state, menu/dialog parity, and future-OS coverage remain unverified |
| **Web** | **committed** | Usable as a product mainline | Daily wasm-gc + browser WebGPU; run [46611563011](https://github.com/wzzc-dev/MoUI/actions/runs/46611563011) (2026-12-01) artifact `web-runtime-presentation-smoke` has `overallStatus=passed` in a named Chrome/158.0.8127.37 session. CI observes Chrome only; `checks/web-browser-support.json` records matching-host Edge/Safari runtime-presentation evidence and keeps Firefox blocked on its missing WebGPU adapter. Its `accessibilityTree` section records L2 AX trees for Chrome 157.0.8103.38 (CDP), Edge 158.0.4370.61 (Edge-specific CDP), and Safari 26.3 (macOS `AXWebArea`), including dialog evidence only after real button activation and exact-generation runtime receipts; the separate `screenReaderL3` section records Chrome VoiceOver 10 (993) L3 on this host, while Safari/Edge L3 are unclaimed and Firefox stays blocked on `No WebGPU adapter available.` | Non-Chrome CI legs and full Safari pointer/IME/pixel-marker parity remain unverified; Safari/Edge L3 and complete Web accessibility maturity remain open. |
| **Windows** | **committed** | Usable as a product mainline | L0–L2 PR/real Skia; run [47370389850](https://github.com/wzzc-dev/MoUI/actions/runs/47370389850) (2026-12-04) passed the fixed Skia zip extraction regression and recorded `showcase_exit_status=0`, `showcase_first_frame_status=passed`, and `showcase_route_status=passed`. The live route marker proves `actualPresenterRoute=skia-hybrid`, `actualSurfaceRoute=direct3d-gpu`, and `present_kind=host-gpu-surface`; `checks/platforms/windows.json` records `rendererL2=passed` and `runtimeL3=passed`. | — |
| **Linux** | **committed** | Usable as a product mainline | L0–L2 PR/real Skia; the platform-evidence gate now fails closed. Run [47457275298](https://github.com/wzzc-dev/MoUI/actions/runs/47457275298) (2026-12-05) failed the GPU/Wayland host prerequisite check before any build because the `ubuntu-24.04` runner has no `/dev/dri/renderD*` render node and its `vulkaninfo --summary` reported only `PHYSICAL_DEVICE_TYPE_CPU`; the workflow-started Weston socket passed. `checks/platforms/linux.json` records `runtimeL3=failed` and keeps `actualPresenterRoute` / `actualSurfaceRoute` `unverified`. Earlier run [46466951730](https://github.com/wzzc-dev/MoUI/actions/runs/46466951730) proved raster/auto first frame only with `gpu_first_frame_status=skipped`; it is historical and not a Vulkan product-route claim. Separately, `checks/platforms/linux.json` `screenReaderAccessibility` records a passed owner-authorized assisted Orca 46.1 L3 session at commit `0931366ad9ced42a21785333a68e58dcc6e587c5` on `ubunutu2404` (Ubuntu 24.04.5 LTS, x86_64, GNOME X11, interactive/headless=false/ssh=false), with 11/11 navigable controls, actual Orca speech-log utterances, and structural `a11y.separator`; L2 remains a separate, non-promoted record. P4a (2026-12-07) attempted the matching-host desktop-service route on `ubunutu2404` (Ubuntu 24.04.3 LTS, kernel 6.8.0-147-generic, x86_64) but the session was an SSH tty with no `WAYLAND_DISPLAY`, no GNOME/compositor, no notification daemon, and no StatusNotifierWatcher, so no L3 was claimed and all Linux desktop-service rows stay degraded/unsupported. Packaging passed on the same host: `moui package linux examples/showcase` emitted a native bundle with binary, `run.sh`, `.desktop`, and schema-1 `moui-package.json`, and `scripts/validate-package-manifest.mjs` accepted the manifest; the packaged binary could not present a first frame because no display server was available (`moui windowing backend: no display server available (tried wayland and x11)`, exit 134). | Matching Linux GPU/Wayland host required for `runtimeL3=passed` and the `skia-hybrid` / `vulkan-gpu` route; Orca L3 covers the 11 navigable Probe controls but physical desktop, exhaustive control/state parity, and future desktop versions remain unverified |
| **Android** | **committed** | Usable as a product mainline on the window-hosted route | L0–L2 PR/real Skia; matching-emulator (Pixel 6 AVD, API 34) runtime evidence with pointer, keyboard/IME text + named keys, resize, app-visible viewport, clipboard write + read (embedder JNI ClipboardManager bridge), AccessibilityNodeProvider semantics publishing (uiautomator text nodes), surface detach/recreate and async image (`checks/platforms/android.json` `runtimeL3=passed`, 2026-11-08, ADR 0066) | GPU seven-gate claim (the route presents through the ANativeWindow CPU blit presenter; vulkan-direct is a separate renderer item); physical-device evidence is blocked (`physicalDevice.status=blocked`, `adb devices -l` had no serial at 2026-12-06) and the emulator record is not substituted |
| **iOS** | **committed** | Usable as a product mainline on the window-hosted route | L0–L2 PR/real Skia; matching-simulator (iPhone 17, iOS 26.3) runtime evidence with pointer, keyboard/IME text + named keys (Return submits, backspace deletes), clipboard write + read (UIPasteboard bridge, simctl pbpaste cross-check), UIAccessibilityElement semantics publishing (19 semantic nodes), surface detach/recreate and async image (`checks/platforms/ios.json` `runtimeL3=passed`, 2026-11-08, ADR 0067); device rotation recorded as an evidence limitation, not an R6 gap | GPU seven-gate claim (the route presents through the CALayer CPU blit presenter; a direct-GPU/Metal-surface route is a separate renderer item); physical-device evidence is blocked (`physicalDevice.status=blocked`, `zc的iPhone` unavailable with no DDI tunnel or signing identity at 2026-12-06) and the simulator record is not substituted |
| **HarmonyOS** | **committed** | Usable as a product mainline | L0–L2 PR/real Skia; signed matching-device HAP with `egl-direct` presenter evidence, pointer, keyboard/IME text, resize, app-visible viewport, clipboard read + write, ArkUI accessibility provider, surface detach/recreate and async image (`checks/platforms/harmonyos.json` `runtimeL3=passed`, 2026-10-30, ADR 0046) | GPU seven-gate claim |
| **WeChat Mini Program** | **experimental** | `ready=false`: the window-hosted Canvas 2D session compiles, but no development/demonstration usability or product commitment is made; `status=experimental` | Canvas 2D renderer and wasm-gc build pipeline compile; Skyline project template is staged | Real Mini Program pixel smoke; touch event verification; wx API service integrations; usability commitment |

### Linux RISC-V64 Architecture Variant

Linux RISC-V64 is recorded as `linux-skia-riscv64` under
`checks/platform-matrix.json`, not as a new canonical platform route. The
variant targets `riscv64-linux-gnu`, is Tier 3 and `experimental`, and keeps
`ready=false` while the matching-device Wayland path is unverified.

| Evidence | Initial contract | Promotion boundary |
|---|---|---|
| L0 | Cross-built `examples/showcase/linux_skia` ELF64 RISC-V | Locked sysroot, Zig wrapper, and ELF report |
| L1 | Cross-build package/link checks | Target GLib/Wayland/fontconfig pkg-config and native link success |
| L2 | QEMU offscreen Skia Raster renderer and text/emoji smokes | Real pixel markers, async second frame, and SkParagraph output |
| L3 | `pending` | Matching RISC-V64 Wayland device first frame, input, IME, clipboard, and services |

The independent evidence file is
`checks/architecture-evidence/linux-skia-riscv64.json`. QEMU L2 evidence does
not promote `checks/platforms/linux.json` or the Linux Wayland runtime claim.

### Terminal Output Route (non-windowed, external `experimental`)

The ANSI cell path's output stack
(`moui_tui_renderer` + `moui_tui_host` + acceptance apps + PTY gate) is
maintained in
[`moui-mbt/moui_tui`](https://github.com/moui-mbt/moui_tui) under ADR 0081.
MoUI keeps the renderer-independent `moui_terminal` domain, the featured
`examples/terminal` Skia emulator, and the public
`RendererBackendKind::TerminalAnsiNative` / `terminal-ansi-native` / `tui`
compatibility surface.

The route is deliberately **not** added as a fifteenth canonical route in
`checks/platform-matrix.json`. Every column of that matrix describes a host
window: a Showcase package, a per-platform evidence file, an entrypoint line
budget, and L3 evidence from a matching device. The terminal output has no
window, no pixel surface and no Showcase entry, so a row there would be
structured evidence about a thing that does not exist. Forcing the route into
the matrix would also require relaxing the "canonical 14 routes" contract
asserted by `tools/moui/validate_platform_matrix` — a governance change, not a
documentation one.

| Claim | Status |
|---|---|
| `product_class` | external `experimental`, `ready=false` — no development/demonstration usability or product commitment |
| Proven externally | Focus traversal, bordered-list selection, tree folding, keypress-without-submit, click/wheel, resize reflow without ghosting, inside a real POSIX PTY in `MoUI-TUI` CI on Linux and macOS |
| Not claimed | Pixel fidelity, per-control terminal coverage beyond the proven examples, Windows console evidence, physical-device L3 |
| Selection | Never part of product `auto`; registered only by a composition root that names `tui-ansi` explicitly |

### Two Prohibited Misstatements

1. **Do not** state “all six platforms are product-ready / all L3 checks are green.”
2. **Do not** state “the three embedded runtime backends are entirely nonfunctional / lifecycle glue is unwired / only a Counter app exists.” The embedded runtime backends and IME/clipboard/a11y channels exist; the gap is in the **evidence loop and promotion**, not an absent host path.

### Do Not Conflate the Three Status Sets

| Dimension | Meaning |
|------|------|
| Host availability (`ready`) | `true` only when development/demonstration can rely on the window-hosted template + MoUI session (Linux-aligned: implementation complete and usable); `false` for `experimental` platforms until matching-device evidence lands |
| Runtime evidence (`status` / smoke) | Matching-host observation: `passed` / `partial` / packaging-only; mobile product_class `experimental` is deliberately below `runtime_partial` |
| Product-completeness commitment | All L3 checks green + `actualPresenterRoute` verified + GPU seven-gate claimed |

Mobile product_class `experimental` means: code paths compile and host-sim
tests pass, but **no** development/demonstration usability or product
commitment is made until matching-device presenter/service evidence is
recorded. It is a *downgrade* from the previous `runtime_partial` claim
(see ADR 0021); it does **not** claim the backends are nonfunctional.

The structured status source is
`checks/platforms/{macos,windows,linux,web,android,ios,harmonyos}.json`.
**Do not raise** `runtimeL3` / `actualPresenterRoute` **without new evidence**.

The GPU product default (`NativeGpuPlatform::gpu_promoted=true`) and the
a seven-gate **quality claim** are tracked separately; see ADR 0006.

---

## Repository and Usage

### Clone the Repository

```bash
# 方式一：GitLink（国内推荐，速度快）
git clone git@code.gitlink.org.cn:wzzc/MoUI.git
cd MoUI
git submodule update --init --recursive

# 方式二：GitHub
git clone https://github.com/wzzc-dev/MoUI.git
cd MoUI
git submodule update --init --recursive
```

### Environment Requirements

- MoonBit toolchain (see `.moonbit-toolchain` for the version)
- Local development: macOS 14+ (recommended), Linux (Wayland), or Windows (MSVC 2022)
- Install dependencies before the first run:

```bash
moon update
```

### Routine Validation

```bash
# 快速检查
moon fmt --check
moon check --target all

# 完整开发验证套件
sh scripts/check.sh --profile daily

# 公共接口漂移检测
moon info
git diff --exit-code -- '**/pkg.generated.mbti'

# 运行示例（macOS）
moon run examples/mo_workbench/macos_skia --target native
moon run examples/showcase/macos_skia --target native
```

---

## I. Declaration Entity

| Item | Value |
|------|-----|
| Project name | MoUI — cross-platform MoonBit UI framework |
| Repository | `https://github.com/wzzc-dev/MoUI` |
| Main branch | `main` |
| Declaration scope | Framework core + rendering pipeline + platform backends + text system + example applications |
| Rendering backends | Skia Raster Native (current mainline/default), WebGPU wasm-gc (Web), external Sun (opt-in, no current product claim; `moui-mbt/moui_sun`), external native WGPU (diagnostic, possible future independent provider but not a current product route; `moui-mbt/moui_wgpu`) |

## II. Target Platforms and Evidence Levels

| Level | Definition | CI trigger | Host requirement |
|------|------|---------|----------|
| **L0 — Compile/API** | Successful compilation, stable public API, formatting compliance | Every PR (`ci.yml`) | None (fallback-safe build) |
| **L1 — Algorithm/Protocol** | Package tests pass without a real renderer | Every PR (`ci.yml`) | None |
| **L2 — Runtime Behavior** | Pixel-level rendering verification with real Skia/WebGPU | Every PR (`moui-renderer-real-skia-ci.yml`) | Matching host |
| **L3 — Full-Platform Evidence** | Full-platform runtime behavior, including first-frame presentation, IME, clipboard, and window services | Scheduled + manual trigger | Matching host (Wayland/MSVC/AppKit) |

### Evidence Criteria

- L2 renderer proof and L3 platform-runtime proof are recorded separately. A
  successful real-Skia render does not mean platform windows, IME, clipboard,
  accessibility, and other services have all passed.
- First-frame/Wayland evidence in L3 proves only that the corresponding platform
  route can present its first frame on a matching host. Describe a platform
  runtime as fully passed only when observations for IME, window services, input,
  clipboard, and similar capabilities also have matching-host logs.
- The “current” status on this page is based on the most recent verifiable
  successful workflow run. Historical failed or partially successful runs may
  provide diagnostic context, but must not override newer successful evidence.

## III. Platform Evidence Matrix

### 3.1 macOS / Darwin

| Evidence type | Status | Verification method | Most recent passing record |
|----------|------|----------|-------------|
| L0: `moon check` | ✅ Passed | `ci.yml → pr-profile` → `sh scripts/check.sh --profile pr`, including `moon check` | Every PR |
| L0: `moon fmt --check` | ✅ Passed | `ci.yml → pr-profile` → `moon fmt --check` | Every PR |
| L0: `moon info` | ✅ No drift | `ci.yml → api-surface` → `moon info -p <pkg>` + `git diff --exit-code` | Every PR |
| L1: `moon test` package tests | ✅ Passed | `ci.yml → pr-profile` → `moon test moui/{core,views,render,backend,...}` | Every PR |
| L1: text-consistency tests | ✅ Passed | Covered locally/before release by `sh scripts/check.sh --profile full`; real Skia text proof is covered by the renderer-proof workflow | Before release / renderer proof |
| L2: real Skia renderer | ✅ All 17 features passed | `moui-renderer-real-skia-ci.yml → macos-real-skia` | Every PR |
| L2: text/emoji (SkParagraph) | ✅ Passed | `moui-renderer-real-skia-ci.yml → macos-real-skia --run-text-emoji-smoke` | Every PR |
| L2: async images | ✅ Passed | `moui-renderer-real-skia-ci.yml → macos-real-skia --run-renderer-smoke` | Every PR |
| L3: macOS platform-runtime evidence | ✅ Passed | `MoUI macOS Platform Evidence` → GitHub Actions Run [47358736941](https://github.com/wzzc-dev/MoUI/actions/runs/47358736941), artifact `moui-macos-platform-evidence`; local matching-host route run at implementation head `b7fc07a62` accepted the live post-present marker | 2026-12-05 |
| L3: native macOS first frame | ✅ Passed | Run 47358736941 recorded the first-frame marker; local run `b7fc07a62` re-recorded it together with the live product route marker | 2026-12-05 |
| L3: macOS IME runtime | ✅ Passed | Same run; the real text-input fixture printed 8/8 matching-host markers and `scripts/verify-macos-ime-markers.mjs` accepted `app=text-input-fixture` | run 47358736941 |
| L3: macOS VoiceOver screen-reader evidence | ✅ Passed (matching host, full navigable Probe set) | Owner-authorized assisted operator `zc` ran VoiceOver 10 build `993` on `zcdeMac-mini.local` (macOS 26.3 build `25D125`, arm64), PID `75332`, at implementation head `352b2c2cb`. The session recorded all 11 navigable Probe controls with matching VoiceOver caption OCR from `2026-12-05T14:40:03Z` to `14:40:20Z`, plus `a11y.separator` as native `AXSplitter` structural evidence; `validate-accessibility-foundation.mjs --require-screen-reader` passed. The manifest, session transcript, 11 caption screenshots, status snapshots, and L2 reference are under gitignored `artifacts/accessibility/macos/voiceover-full/`. | 2026-12-05 local matching host; `scripts/macos-voiceover-evidence.md` |

**Current status**: run 47358736941 (2026-12-04) remains the matching-host macOS L3 pass for the Showcase first frame plus the 8/8 IME runtime markers. A separate local matching-host run on 2026-12-05 at implementation head `b7fc07a62` observed the live product route marker `presenter_route=skia-hybrid; surface_route=metal-gpu; surface_gpu=true; gpu_context=available; present_kind=host-gpu-surface; dimensions=2200x1360`, emitted only after a successful present and accepted by the strict verifier. `checks/platforms/macos.json` therefore records `rendererL2=passed` with verified actual routes, while the IME fixture's `@render_skia.raster` composition is not used as product-route evidence. Separately, an owner-authorized assisted VoiceOver 10 session at head `352b2c2cb` produced a passed L3 transcript covering all 11 navigable Probe controls plus the structural separator, with hash-checked local artifacts; it is scoped to those observations and is not merged into the product-route claim. The earlier 2026-06-17 pass (run 27217345886) remains historical.

### 3.2 Windows / MSVC

| Evidence type | Status | Verification method | Most recent passing record |
|----------|------|----------|-------------|
| L0: `moon check` | ✅ Passed | `ci.yml → windows-native` → `moon check` (cross-platform; not separately run in Windows CI, but protected by `check.sh --profile daily`) | Every PR |
| L0: `moon info` | ✅ No drift | `ci.yml → api-surface` | Every PR |
| L1: Windows backend tests | ✅ Passed | `ci.yml → windows-native` → `moon test moui/backend/windows --target native` + `moon test moui_skia_renderer --target native` | Every PR, Run [28964136358](https://github.com/wzzc-dev/MoUI/actions/runs/28964136358) |
| L1: Windows Skia factory/binding tests | ✅ Passed | `moon test moui_skia_renderer --target native` in the same job | Every PR |
| L1: Windows MSVC build | ✅ Passed | `ci.yml → windows-native` → MSVC Skia entrypoint builds successfully; artifact uploaded | Every PR |
| L2: real Skia renderer (Windows) | ✅ Passed | `moui-renderer-real-skia-ci.yml → windows-real-skia` | Every PR |
| L2: Windows text/emoji | ✅ Passed | `moui-renderer-real-skia-ci.yml → windows-real-skia --run-text-emoji-smoke` | Every PR |
| L2: Windows async images | ✅ Passed | `moui-renderer-real-skia-ci.yml → windows-real-skia --run-renderer-smoke` | Every PR |
| L2: Windows UIA accessibility | ✅ Passed (L2 only) | Matching-host `System.Windows.Automation` client over the canonical Showcase Probe: 12/12 identifiers, eight actions, modal dialog open/close, focus, live events, and generation-checked receipts. This L2 block is not promoted to L3. | 2026-12-05 (LAPTOP-9MQ4MLTN, Windows 10.0.26300.0) |
| L3: Windows NVDA screen-reader evidence | ✅ Passed (matching host, 11 navigable + separator) | Real NVDA 2026.3 (`nvda_noUIAccess.exe`, session 1, PID 7284) announced all 11 navigable canonical Probe controls with actual `Speaking` log lines at head `cbb0d1ca594`; `a11y.separator` remains native structural evidence. Narrator has a partial L3 (10/11 navigable speech at `9681eb134`; `a11y.grid` blocked); exhaustive states and future builds remain unverified; see `scripts/windows-narrator-evidence.md`. | 2026-12-06 local matching host |
| L3: Windows platform-runtime evidence | ℹ️ Historical local | Matching-host capture (2026-08-29): `window/scripts/capture_moui_runtime_evidence.sh windows` full chain — `check_ci.sh` + runtime smoke + `check_moui_runtime_log.sh windows` transcript verification | Local matching-host run, MSVC 2022 (ADR 0031); not refreshed by the scheduled workflow |
| L3: Windows first-frame presentation | ✅ Passed | Run [47370389850](https://github.com/wzzc-dev/MoUI/actions/runs/47370389850) (2026-12-04) passed the Skia zip extraction regression and recorded `showcase_exit_status=0`, `showcase_first_frame_status=passed`, and `showcase_route_status=passed`; the artifact asserts `presenter_route=skia-hybrid`, `surface_route=direct3d-gpu`, and `present_kind=host-gpu-surface`. | 2026-12-04 |
| L3: Windows IME runtime | ℹ️ Historical local | Runtime transcript IME probe line `enabled=true hint=true surrounding=true cursor=true updated=true updated_hint=true updated_cursor=true disabled=true`, plus IME text delivery (`ime text=a`) before `ready`. This transcript was not refreshed by the 2026-11-10 workflow. | 2026-08-29 (local matching host) |

#### Windows L3 Evidence Record

The Windows runtime transcript was captured on 2026-08-29 on a Windows matching host (MSVC 2022, Windows 10+ deployment floor). It remains a historical local record. The latest platform-evidence artifact `moui-windows-platform-evidence` (run 47370389850, 2026-12-04, workflow dispatch) proves the Showcase first frame and product route; it does not run the runtime transcript. The full historical chain:

```
# 1. window repository: matching-host CI branch + runtime smoke transcript
bash window/scripts/capture_moui_runtime_evidence.sh windows \
  --log <moui>/artifacts/platform-evidence/windows/moui-windows-runtime.log

# 2. MoUI Showcase first-frame presentation
bash scripts/windows-platform-evidence.sh
```

Current platform-evidence boundary: `checks/platforms/windows.json` records `rendererL2=passed` and `runtimeL3=passed` for run 47370389850. The run records `showcase_exit_status=0`, `showcase_first_frame_status=passed`, `showcase_route_status=passed`, and the live marker `presenter_route=skia-hybrid; surface_route=direct3d-gpu; present_kind=host-gpu-surface`; it does not run the runtime transcript. The 2026-08-29 transcript remains historical and may not be cited as a current workflow result.

The runtime transcript satisfies the `check_moui_runtime_log.sh windows`
contract: surface probe, nonzero HWND/HINSTANCE with raw display/window
identity preserved, monitor/current-monitor probes with native ids, cursor
`Icon(Text)`, the IME probe line `enabled=true hint=true surrounding=true
cursor=true updated=true updated_hint=true updated_cursor=true disabled=true`,
resize delivery with `pre_present_notify` redraw, pointer and
keyboard `key=a` / IME `text=a` delivery before `ready`, and the
`ready → destroy requested → destroyed → finished` teardown sequence. Raw
transcripts and the preflight/summary logs are kept under
`artifacts/platform-evidence/windows/` (generated evidence stays out of git).

**Prerequisites**: Windows MSVC 2022 toolchain + vcpkg zlib + a real Skia
provider (release cache is resolved automatically from
`moui_skia/skia-provider-lock.json`).

#### Windows Evidence References

| Reference | Details |
|----------|------|
| CI workflow | `moui-windows-platform-evidence.yml` — scheduled/manual Showcase first-frame and product-route evidence |
| First-frame driver | `scripts/windows-platform-evidence.sh` — resolve Skia, build, run, verify marker |
| Runtime transcript driver | `window/scripts/capture_moui_runtime_evidence.sh windows` + `check_moui_windows_smoke.sh --run` + `check_moui_runtime_log.sh windows` |
| Evidence recorder | `window/scripts/record_moui_evidence.sh windows` — standard evidence entry |
| MSVC toolchain support | `moui-skia-provider-windows-real-skia-manual.yml` — MSVC and MinGW toolchains, artifact `windows-real-skia-smoke-log` |
| Build artifact | `moui-showcase-windows-msvc-portable` — CI run 28509416649 |

### 3.3 Linux / Wayland

| Evidence type | Status | Verification method | Most recent passing record |
|----------|------|----------|-------------|
| L0: `moon check` | ✅ Passed | `ci.yml → pr-profile` → `sh scripts/check.sh --profile pr`, including `moon check` | Every PR |
| L0: `moon info` | ✅ No drift | `ci.yml → api-surface` | Every PR |
| L1: Linux backend tests | ✅ Passed | `ci.yml → linux-platform` → `sh scripts/check.sh --profile platform` | Every PR |
| L1: Linux package tests | ✅ Passed | `ci.yml → linux-platform` — native tests for core/views/render/backend | Every PR |
| L2: real Skia renderer (Linux) | ✅ Passed | `moui-renderer-real-skia-ci.yml → Linux renderer real Skia` | Run [28964136550](https://github.com/wzzc-dev/MoUI/actions/runs/28964136550), 2026-07-08 |
| L2: Linux text/emoji/async images | ✅ Passed | The same workflow reports successful text/emoji smoke and renderer smoke | Run 28964136550 |
| L2: historical partial Linux renderer record | ℹ️ Historical diagnostic | Run [27217209784](https://github.com/wzzc-dev/MoUI/actions/runs/27217209784) once had a failed Linux text check; superseded by newer run 28964136550 | 2026-06-17 |
| L2: Linux AT-SPI client accessibility | ✅ Passed (L2 only) | `dbus-run-session -- node scripts/record-linux-accessibility-evidence.mjs --require-passed --skip-build` on matching host `ubunutu2404` (Ubuntu 24.04.5 LTS, kernel 6.8.0-147-generic, x86_64; Weston 13.0.0 headless, libatspi 2.52.0) at commit `0931366ad9ced42a21785333a68e58dcc6e587c5` observed 12/12 canonical Probe IDs, 14/14 AT-SPI actions, dialog open/dismiss, focus and polite/assertive live signals, generation-tracked runtime receipts, and clean lifecycle disposal. `node scripts/validate-linux-accessibility-evidence.mjs` passed; manifest sha256 `dac6a40c2e41acf14f0b095ec51dc7b905d313036a12932af30831132fd5f228`. | 2026-12-07 |
| L3: Linux Orca screen-reader navigation and spoken output | ✅ **Passed (matching host, 11 navigable + separator)** | Owner-authorized assisted `wzzc-dev` session on `ubunutu2404` (Ubuntu 24.04.5 LTS, kernel 6.8.0-147-generic, x86_64, interactive GNOME X11, VNC operator display, `ssh=false`, `headless=false`) at commit `0931366ad9ced42a21785333a68e58dcc6e587c5`. System `/usr/bin/orca` 46.1 (`46.1-1ubuntu1`, PID 3946833) and speech-dispatcher 0.12.0~rc2 (`0.12.0~rc2-2build3`, PID 3946806) ran over PulseAudio/PipeWire sink `alsa_output.pci-0000_00_03.0.analog-stereo`; the producer ran inside the GNOME session, not SSH. Real navigation observed all 11 navigable canonical Probe controls with actual Orca speech-log lines, while `a11y.separator` remained structural native evidence. L3 manifest sha256 `8f1d7048b3e88f2bc1dc110e66ba8cb1a124e14f51c356c1dc34f78e89761ef4`; speech log sha256 `902bb47309f0ed3974ee00420187c97369ed62ba81aea222b58cb77e9a6babf7`; Showcase binary sha256 `43b36f168a39a6d77cfcc469e98e757acf0c769b3d7866efc9512a5d757096e7`. `node scripts/validate-linux-orca-evidence.mjs --require-passed` passed; the L2 record remains separate and is not promoted. | 2026-12-07 local KVM GNOME VM |
| L3: Linux first-frame / Wayland runtime route | ❌ **Failed closed (host prerequisite)** | `MoUI Linux Platform Evidence` → `Linux platform runtime evidence` job, run [47457275298](https://github.com/wzzc-dev/MoUI/actions/runs/47457275298) (2026-12-05): the GPU/Wayland host prerequisite check found no `/dev/dri/renderD*` and no non-CPU Vulkan device (`vulkaninfo --summary` reported only `PHYSICAL_DEVICE_TYPE_CPU`); the workflow-started Weston socket passed the Wayland leg. The gate stopped before fetch/build with `host_check_status=failed`, `gpu_first_frame_status=blocked`, and `route_status=unverified`. Earlier run [46466951730](https://github.com/wzzc-dev/MoUI/actions/runs/46466951730) proved raster/auto first frame only with `gpu_first_frame_status=skipped`; it does not prove the Vulkan route. | 2026-12-05 |
| L3: complete Linux platform-service / IME evidence | ⏳ **Partially passed** | First-frame presentation was proven for raster/auto by run 46466951730; services complete at code level (clipboard, file dialog, directory listing, IME, AT-SPI, and so on); all 8 WSL2 IME probe fields passed (`enabled/hint/surrounding/cursor/updated/updated_hint/updated_cursor/disabled=true`), but interactive input (pointer/keyboard) and the complete destroy sequence still require strict input-log evidence from a matching Wayland desktop host. Run 47457275298 currently fails the GPU/Wayland host prerequisite gate, so the Vulkan product surface and actual routes remain unverified. | 2026-07-11 |

#### Linux L3 Evidence Details

The `moui-linux-platform-evidence.yml` CI workflow runs every Monday at 05:17 UTC:

```
workflow: MoUI Linux Platform Evidence
environment: ubuntu-24.04 + Weston headless + Wayland
证据制品: moui-linux-platform-evidence
  ├── linux-platform-evidence-preflight.log
  ├── linux-host-prerequisites.log
  ├── linux-platform-evidence-summary.log
  └── weston-headless.log
```

Most recent run: GitHub Actions Run [47457275298](https://github.com/wzzc-dev/MoUI/actions/runs/47457275298), commit `3872efafb520bd32eb6cbbcc7754709fd2ab1f19`, 2026-12-05. It fails closed at the GPU/Wayland host prerequisite check because the `ubuntu-24.04` runner has no `/dev/dri/renderD*` render node and its `vulkaninfo --summary` reported only `PHYSICAL_DEVICE_TYPE_CPU`; the workflow-started Weston socket passed. It records `host_check_status=failed`, `gpu_first_frame_status=blocked`, and `route_status=unverified` before fetching Skia or building. It is not a Linux runtime or Vulkan route claim; historical run [46466951730](https://github.com/wzzc-dev/MoUI/actions/runs/46466951730), commit `85bcb6af81549d268de9a57f3e55c4de8ef3e6ed`, 2026-11-30, proved the raster and auto fallback first frame only, with the GPU leg skipped because the host had no `/dev/dri/renderD*` render node.

The evidence script uses the dedicated `moui_tests/tester/linux_skia_first_frame_smoke` test program (similar to macOS `moui_tests/tester/macos_skia_first_frame_smoke`), hard-coded with `first_frame_smoke_auto_exit=true`; it exits automatically and prints a marker after presenting the first frame. On a matching GPU/Wayland host the script also requires the live `Linux renderer route:` line from the GPU log, with `presenter_route=skia-hybrid`, `surface_route=vulkan-gpu`, `surface_gpu=true`, `gpu_context=available`, and `present_kind=host-gpu-surface`, before it records `runtimeL3=passed`.

Code-level service completeness: the Linux backend is now fully wired—clipboard
(text + image dynamic buffer + GTK fallback), file dialog (portal + zenity),
directory listing (`@fs.read_dir`), text/binary file I/O, open URL (portal +
xdg-open), system theme, native menus (zenity + kdialog), IME, drag-drop, AT-SPI
accessibility, GLib timer, client-side decorations, multi-window, platform-view
plugins, and async image loading (pthread + Skia decode). `readiness()` is marked
`ready: true` with `blocked_by: []`.

#### WSL2 Validation Results (2026-07-11)

End-to-end runtime-evidence capture for the Linux backend was performed in a
WSL2 + WSLg (Debian 13 on Windows) environment:

```
bash window/scripts/capture_moui_runtime_evidence.sh linux \
  --log artifacts/platform-evidence/linux/moui-linux-runtime.log
```

**Passed checks:**
- ✅ Wayland surface/handle/probe: all operate normally (`wl_display`,
  `wl_surface`, `xdg_surface`, and `xdg_toplevel` are all nonzero)
- ✅ Present: `present result=0`
- ✅ Cursor: `Icon(Text)`
- ✅ Resize + repaint: requested 400×240 → actual 320×180, with
  `pre_present_notify` confirmation
- ✅ **IME probes: all 8 fields passed!** `enabled=true hint=true surrounding=true cursor=true updated=true updated_hint=true updated_cursor=true disabled=true`
- ✅ Clipboard data device: `clipboard=true clipboard_roundtrip=true drag_drop=true`
- ✅ `check_ci.sh` CI check passed

**Checks not passed (due to non-interactive WSL2 environment constraints):**
- ❌ `pointer=false` — no mouse events are injected automatically
- ❌ `keyboard=false` — no keyboard events are injected automatically
- ❌ `current=false` (monitor) — the window did not receive focus
- ❌ Destroy sequence incomplete — the process exited after timeout

**Conclusion:** The IME protocol is functionally complete in WSL2/WSLg; all IME
probe fields passed. A complete L3 platform-runtime pass still requires running
with `WINDOW_MOUI_LINUX_REQUIRE_INPUT=1` on a **real Wayland desktop** (Ubuntu
24.04+), where an operator provides actual keyboard input (for example, pressing
`a`) and a mouse click while the smoke-test window has focus to obtain pointer/
keyboard evidence.

Complete IME runtime evidence still requires a matching-host Wayland execution
of `capture_moui_runtime_evidence.sh linux`.

#### Linux Evidence References

| Reference | Details |
|----------|------|
| CI workflow | `moui-linux-platform-evidence.yml` — Weston headless compositor + 60-minute timeout |
| Evidence script | `scripts/linux-platform-evidence.sh` — host-gated; exits before build via `scripts/check-linux-gpu-host.mjs`; `scripts/verify-linux-route-markers.mjs` requires the GPU route marker |
| Linux Skia dependency script | `moui_skia/scripts/install-linux-smoke-deps.sh` |
| Renderer-proof artifact | Logs uploaded by `moui-renderer-real-skia-ci.yml` run 28964136550: `linux-renderer-real-skia-ci` |
| Evidence-recording script | `window/scripts/record_moui_evidence.sh` — supports the Linux backend |
| Runtime-capture script | `window/scripts/capture_moui_runtime_evidence.sh` — end-to-end Linux runtime-evidence capture |
| WSL2 validation run | Local capture log `artifacts/platform-evidence/linux/moui-linux-runtime.log` — 2026-07-11, WSL2 + WSLg; all 8 IME fields passed |

### 3.4 Web / Wasm-gc

| Evidence type | Status | Verification method | Most recent passing record |
|----------|------|----------|-------------|
| L0: build | ✅ Passed | `ci.yml → pr-profile` → Showcase Web wasm-gc build | Every PR |
| L1: Web backend tests | ✅ Passed | `ci.yml → pr-profile` → `moon test moui/backend/web --target wasm-gc` | Every PR |
| L1: WebGPU adapter tests | ✅ Passed | `ci.yml → pr-profile` → `moon test moui_web_renderer --target wasm-gc` | Every PR |
| L2: Web browser presentation and accessibility tree | ✅ Passed (Chrome CI; AX: Chrome + Edge + Safari) | `checks/platforms/web.json` `rendererL2=passed` (`browser-webgpu`); run [46611563011](https://github.com/wzzc-dev/MoUI/actions/runs/46611563011) artifact `web-runtime-presentation-smoke`. Matching-host Edge 158.0.4370.45 passed the full CDP marker set; Safari 26.3 passed first-frame markers only; Firefox 151.0.4 is blocked on `No WebGPU adapter available.` Separately, `checks/web-browser-support.json` `accessibilityTree` records all initial canonical Probe IDs plus dialog evidence only after real activation: Chrome 157.0.8103.38 via CDP `Accessibility.getFullAXTree`, Edge 158.0.4370.61 via Edge CDP `Accessibility.getFullAXTree`, and Safari 26.3 via macOS `AXWebArea`; all have exact-generation runtime receipts. The separate `screenReaderL3` record passes Chrome VoiceOver 10 (993) L3; Safari/Edge L3 remain unverified, and Firefox's Canvas2D fallback is not a WebGPU pass. | 2026-12-01 Chrome/158.0.8127.37 CI; 2026-12-06 matching macOS 26.3 (25D125), arm64 host with AX artifacts `artifacts/accessibility/web/chrome-ax.json`, `artifacts/accessibility/web/edge-ax.json`, and `artifacts/accessibility/web/safari-ax.json` |
| L3: Web runtime-presentation manifest | ✅ Passed (Chrome CI) | `checks/platforms/web.json` `runtimeL3=passed`; `scripts/ci-web-runtime-presentation.sh` / `record-web-runtime-presentation.mjs` produced `overallStatus=passed`. The Safari WebDriver leg does not prove pointer/IME or the full Showcase pixel-marker set, and Firefox's Canvas2D fallback is not a WebGPU pass. | 2026-12-01, artifact `web-runtime-presentation-smoke`; CI observes Chrome only, no family inherits Chrome evidence, and no cross-browser claim is made |

## IV. Per-Feature Renderer Evidence Chain

The following 17 renderer features have a corresponding L2 CI job on each of
the three native platforms.

| Feature | macOS L2 | Windows L2 | Linux L2 |
|------|----------|------------|----------|
| Rect | ✅ macos-real-skia | ✅ windows-real-skia | ✅ linux-real-skia |
| RoundedRect | ✅ | ✅ | ✅ |
| Gradient | ✅ | ✅ | ✅ |
| Shadow | ✅ | ✅ | ✅ |
| Text | ✅ | ✅ | ✅ |
| Image | ✅ | ✅ | ✅ |
| Clip | ✅ | ✅ | ✅ |
| Transform | ✅ | ✅ | ✅ |
| Opacity | ✅ | ✅ | ✅ |
| LayerCompositing | ✅ | ✅ | ✅ |
| BlendMode | ✅ | ✅ | ✅ |
| FilterEffect | ✅ | ✅ | ✅ |
| PathVector | ✅ | ✅ | ✅ |
| ShaderEffect | ✅ | ✅ | ✅ |
| TextShaping | ✅ | ✅ | ✅ |
| EmojiText | ✅ | ✅ | ✅ |
| AsyncImage | ✅ | ✅ | ✅ |

**Verification entrypoint**: `moui-renderer-real-skia-ci.yml` runs on every PR.
The most recently verified successful run across all three platforms is
[28964136550](https://github.com/wzzc-dev/MoUI/actions/runs/28964136550), head
SHA `91f596e80d5a5f80d30fa94a8510e5ce4653189e`.

## V. Verifiable CI Run Records

### Current Platform Evidence Refresh

| Workflow | Run | Artifact | Observed | Boundary |
|--------|---------|----------------|----------------|----------------|
| MoUI macOS Platform Evidence | [47358736941](https://github.com/wzzc-dev/MoUI/actions/runs/47358736941), plus local matching-host run at implementation head `b7fc07a62` (not a GitHub Actions run) | `moui-macos-platform-evidence`; `artifacts/platform-evidence/macos/` | Run 47358736941 passed first frame and 8/8 IME markers; local Showcase exited 0 and passed first-frame plus live post-present route marker `presenter_route=skia-hybrid; surface_route=metal-gpu; surface_gpu=true; gpu_context=available; present_kind=host-gpu-surface; dimensions=2200x1360` | `rendererL2=passed`; `runtimeL3=passed`; actual presenter/surface routes verified from the local marker; run 47358736941 predates the route gate and is not used as the product-route claim |
| MoUI Windows Platform Evidence | [47370389850](https://github.com/wzzc-dev/MoUI/actions/runs/47370389850) | `moui-windows-platform-evidence` | Skia zip extraction regression passed; first-frame marker passed; live route marker passed | `rendererL2=passed`; `runtimeL3=passed`; observed `skia-hybrid` / `direct3d-gpu` / `host-gpu-surface` |
| MoUI Linux Platform Evidence | [47457275298](https://github.com/wzzc-dev/MoUI/actions/runs/47457275298) | `moui-linux-platform-evidence` | Host gate failed before build: no `/dev/dri/renderD*` render node and `vulkaninfo --summary` reported only `PHYSICAL_DEVICE_TYPE_CPU`; the workflow-started Weston socket passed; `host_check_status=failed`; `gpu_first_frame_status=blocked`; `route_status=unverified` | `runtimeL3=failed`; actual presenter/surface routes unverified; earlier run 46466951730 is historical raster/auto evidence only |
| MoUI Runtime Gates | [47192824676](https://github.com/wzzc-dev/MoUI/actions/runs/47192824676) | `web-runtime-presentation-smoke` | Latest refresh cancelled the portable jobs without allocating a runner; last green is 46611563011 | Catalog/Web/TUI now run on `ubuntu-24.04`; host-sim and real Skia stay on macOS; browser evidence remains a named-session reference, not a current green claim |

### Historical Run Records

| Workflow | Run ID | Key passing jobs | Uploaded artifacts | SHA |
|--------|---------|----------------|----------|-----|
| MoUI CI | [28964136358](https://github.com/wzzc-dev/MoUI/actions/runs/28964136358) | Windows MSVC native smoke, Linux platform contracts, Public API surface, PR profile gate, macOS packaging smoke, Benchmark scaffold | moui-showcase-windows-msvc-portable, moui-webview-demo-windows-msvc-portable, moui-showcase-macos-app ... | `91f596e` |
| MoUI Renderer Real Skia CI | [28964136550](https://github.com/wzzc-dev/MoUI/actions/runs/28964136550) | macOS renderer real Skia, Linux renderer real Skia, Windows renderer real Skia | macOS/Linux/Windows renderer real Skia logs | `91f596e` |
| MoUI macOS Platform Evidence | [27217345886](https://github.com/wzzc-dev/MoUI/actions/runs/27217345886) | macOS platform runtime evidence → status=passed; Native Skia renderer proof (macos) → status=passed | moui-macos-platform-runtime-evidence, moui-renderer-proof-skia-native-macos | `5bb2d810` |
| MoUI Linux Platform Evidence | [28889055278](https://github.com/wzzc-dev/MoUI/actions/runs/28889055278) | Linux platform runtime evidence → first-frame Wayland route success | moui-linux-platform-evidence | `8a054c` |
| Deploy Website | [28964136340](https://github.com/wzzc-dev/MoUI/actions/runs/28964136340) | Build website, Deploy website | github-pages | `91f596e` |

## VI. Missing Evidence and Completion Plan

### 6.1 Windows L3 — Historical Platform Runtime (2026-08-29, ADR 0031)

| Item | Status | Evidence |
|--------|---------|----------|
| Showcase Windows first-frame log | ✅ Completed | `scripts/windows-platform-evidence.sh` → `MOUI_FIRST_FRAME_EXIT=1 moon run examples/showcase/windows_skia --target native`; first-frame and live route markers verified in run 47370389850 (2026-12-04). The route marker records `presenter_route=skia-hybrid`, `surface_route=direct3d-gpu`, and `present_kind=host-gpu-surface`. |
| Windows IME / platform-service runtime observations | ✅ Completed | `window/scripts/capture_moui_runtime_evidence.sh windows` transcript accepted by `check_moui_runtime_log.sh windows` (IME 8-field probe, pointer/keyboard/IME text delivery, teardown sequence) |
| Windows status-manifest update | ✅ Current | `checks/platforms/windows.json` records `rendererL2=passed` and `runtimeL3=passed` from run 47370389850 (2026-12-04), with `actualPresenterRoute=skia-hybrid` and `actualSurfaceRoute=direct3d-gpu`; `checks/platform-matrix.json` records `productClass=committed` (ADR 0031). |

Note: the earlier "Markdown Editor Windows first-frame log" completion item is
obsolete — the Markdown Editor example has no Windows entrypoint; the Showcase
route is the canonical Windows presentation evidence. The retired
`platform-runtime-evidence.json` manifest (removed in `7b48bd5e`) has been
replaced by the structured `checks/platforms/*.json` records.

Current boundary: the latest platform-evidence run (47370389850, 2026-12-04) proves the Showcase first frame and live product route but does not rerun the 2026-08-29 runtime transcript; treat that transcript as historical local evidence, not as a current workflow result.

### 6.2 Linux L3 — Complete Platform Runtime

| Missing item | Completion action | Prerequisites | Estimated effort |
|--------|---------|----------|---------|
| Linux first-frame / Wayland route log | `bash scripts/linux-platform-evidence.sh` on a matching GPU/Wayland host; `--host-check-only` to check a candidate host first | ❌ Failed closed (CI Run 47457275298, 2026-12-05: no `/dev/dri/renderD*` or non-CPU Vulkan device on `ubuntu-24.04`; historical run 46466951730 proved raster/auto only) | Matching GPU/Wayland host required; Vulkan product surface and actual routes unverified |
| Linux IME runtime observations (interactive input) | Run `window/scripts/capture_moui_runtime_evidence.sh linux --require-input`, or run `WINDOW_MOUI_LINUX_REQUIRE_INPUT=1 bash window/scripts/check_moui_linux_smoke.sh --run` on a real Wayland desktop and ensure an operator provides input while the window has focus | Wayland desktop host + interactive input | One local run |
| Linux IME protocol functionality | WSL2 validation passed: all 8 IME probe fields (`enabled/hint/surrounding/cursor/updated/updated_hint/updated_cursor/disabled`) are true | Validated with `capture_moui_runtime_evidence.sh` on WSL2 + WSLg | ✅ Completed (WSL2 2026-07-11) |
| Complete Linux platform-service observations | Clipboard images, directory listing, font fallback | Directory listing and clipboard images implemented and tested; raster/auto first-frame rendering was verified by historical run 46466951730 | ✅ Completed (code level); GPU surface and actual routes unverified |
| Linux full evidence-manifest update | Write the complete service/IME results to the Linux entry in `checks/platforms/linux.json` | Complete interactive-input IME runtime observation | One PR |

### 6.3 Android / iOS / HarmonyOS — Window-hosted Mainline

The embedded runtime route is `wzzc-dev/window` `HostCmd` → `EventLoop` →
`ApplicationHandler` → MoUI `*EmbeddedRuntimeBackend`. Host-sim coverage verifies the
template callback path, backend adapters, and Counter entrypoints without an
emulator:

```sh
sh scripts/window-hosted-hostsim-smoke.sh
```

| Platform | Current evidence | Remaining work |
|------|--------|------|
| Android | host-sim and package checks; matching-emulator L3 complete (`checks/platforms/android.json` `runtimeL3=passed`, 2026-11-08, ADR 0066) | GPU seven-gate claim (vulkan-direct presenter); physical-device boundary blocked (`physicalDevice.status=blocked`, no attached `adb` device at 2026-12-06) |
| iOS | host-sim and package checks; matching-simulator L3 complete (`checks/platforms/ios.json` `runtimeL3=passed`, 2026-11-08, ADR 0067) | GPU seven-gate claim; device rotation recorded as an evidence limitation, not an R6 gap; physical-device boundary blocked (`physicalDevice.status=blocked`, unavailable CoreDevice tunnel and no signing identity at 2026-12-06) |
| HarmonyOS | host-sim and package checks; matching-device L3 complete (ADR 0046) | GPU seven-gate claim |

Use `scripts/window-hosted-vm-smoke.sh` with one of
`WINDOW_HOSTED_ANDROID_AVD=1`, `WINDOW_HOSTED_IOS_SIM=1`, or
`WINDOW_HOSTED_HARMONYOS_HVD=1` when the corresponding target is available.

The GPU seven-gate (`gpuPromotionEvidence.claimed=true`) remains an independent
L3 quality declaration and is not claimed in this round.

## VII. Verification Instructions

The following commands independently verify the declarations locally or in CI:

```bash
# L0 — 公共 API 核验
moon info
git diff --exit-code -- '**/pkg.generated.mbti'

# L0 — 格式化核验
moon fmt --check

# L1 — 全包测试核验
sh scripts/check.sh --profile daily

# L2 — 真实 Skia 渲染核验（需真实 Skia binding 链接）
moon run moui_skia/scripts/native_smoke --target native

# L2 — 文本/表情符号核验（需真实 Skia）
moon run moui_tests/skia_text_emoji_smoke/native --target native

# L3 — macOS 平台运行时证据（macOS 主机）
MOUI_FIRST_FRAME_EXIT=1 moon run examples/showcase/macos_skia --target native

# L3 — Linux 首帧 / Wayland route 证据（Wayland 主机）
moon run moui_tests/tester/linux_skia_first_frame_smoke --target native

# L3 — Windows 平台运行时证据（MSVC 主机）（需要安装、配置 MSVC 工具链）
set MOUI_FIRST_FRAME_EXIT=1
moon run examples/showcase/windows_skia --target native

# Web 运行时呈现记录
node scripts/record-web-runtime-presentation.mjs --base-url http://127.0.0.1:18080 --cdp-url http://127.0.0.1:9223
```
