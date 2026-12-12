# Plan: Productization correctness — package, verify, mobile evidence

- **Status**: active
- **Last reviewed**: 2026-12-07
- **Goal**: Make `moui package` produce honest release artifacts, make
  `moui verify` provenance-aware, and record physical-device evidence for the
  committed mobile routes.
- **Non-goals**: full notarization/installer/auto-update depth (Phase 2),
  cross-compiling unsupported host/target pairs, claiming device evidence that
  was not recorded.

## Packaging

1. `moui package` defaults to a release build; `--debug` keeps the old
   behavior. The release flag flows through `desktop_build_once` and
   `desktop_artifact_path`.
2. macOS bundle reads `moui.project.json` `bundleId` (override with `--bundle-id`), copies resources/icons, writes `PkgInfo`; `--signing-identity` checks `security find-identity`, runs `codesign --options runtime --timestamp`, verifies `--deep --strict` plus display signature, and `--notarize --notary-profile NAME` waits for `notarytool Accepted`, then staples/validates; any missing identity/profile/tool/rejection/verification failure removes the `.app`, while optional manifest states stay schema-1 compatible.
3. Windows portable folder copies `icudtl.dat` and configured WGPU native
   libraries; records WebView2 as an external runtime dependency; output path
   matches the documented `dist/windows`.
4. Linux gains a real `native-bundle` packager: binary, `run.sh`, `.desktop`,
   icon, `moui-package.json`, optional `.tar.gz`. `--linux-format=deb` adds an
   opt-in Debian archive written deterministically in MoonBit (`ar` + `tar` +
   gzip) with control metadata, install paths, and a schema-1 sidecar manifest;
   AppImage remains open.
5. Web packaging writes `moui-package.json` metadata and works in a generated
   project without a repo-local `scripts/` checkout.
6. `moui package` fails fast on a host/target mismatch unless `--allow-cross`
   is explicit.
7. Add `moui_cli/package_build_wbtest.mbt` and a CI `package-smoke` job that
   runs the real CLI on each host.

## Verify

- Android launch uses `android.applicationId`, not the mobile-config `id`.
- `fallbackSkia` comes from build metadata; unknown provenance fails closed.
- Probe timeouts are honored; `moui run --verify` also writes a manifest.
- Usage text and artifact lookup agree on the same path.

## Mobile release and evidence

- `--release` reaches Android (`assembleRelease`, optional AAB), iOS (`-O2`),
  and HarmonyOS (existing signing injection).
- Signing configuration comes from `moui.mobile.json`/environment, never from
  committed secrets.
- Record one physical Android and one physical iOS `build + verify` run in
  `checks/platforms/*.json`; without it, keep the existing limitation text.
- Add `docs/mobile-device-evidence.md` and a `--prepare-only` CI check for all
  three mobile targets.

## Acceptance

- [ ] `moui package` produces a release artifact on macOS, Windows, Linux, and
      Web; manifests validate.
- [ ] Linux packaging is no longer rejected.
- [ ] macOS/Windows bundles include the project identity and runtime
      dependencies.
- [ ] `moui verify` uses the Android application id, reports real provenance,
      and honors timeouts.
- [ ] Physical-device evidence is recorded or the limitation is explicit.
- [ ] `sh scripts/check.sh --profile pr` and packaging smoke pass.

## Decision log

| Date | Decision |
|---|---|
| 2026-11-10 | Packaging defaults to release; `--debug` is the explicit opt-out |
| 2026-11-10 | Linux Phase 1 ships a native bundle, not AppImage/deb |
| 2026-12-13 | Linux Phase 2 adds an opt-in deterministic Debian archive; the default remains the native bundle |
| 2026-11-10 | No mobile claim changes without matching-device evidence |

## Progress

| Date | Note |
|---|---|
| 2026-11-10 | Plan created; implementation starts with the release flag and bundle id. |
| 2026-11-10 | `moui package` now defaults to release (`--debug` opt-out), reads the project bundle id, packs a Linux native bundle, and guards host/target mismatches. `moui verify` records build provenance from `build-manifest.json` and uses `android.applicationId`. CLI tests pass (198). |
| 2026-11-10 | Packaging depth: macOS copies `--icon` + writes `PkgInfo`/`CFBundleIconFile`; Windows copies `icudtl.dat` from the Skia release cache; Web writes `moui-package.json`. Whitebox packaging tests cover macOS/Linux/Windows and the CLI suite is at 206 tests. |
| 2026-11-10 | Mobile release plumbing: `--release` now selects Android `assembleRelease` (with unsigned fallback) and iOS `-O2`; HarmonyOS keeps the project build-profile variant. Signing/store packaging remains host-required. |
| 2026-11-10 | Verify hardening: probes wait a bounded window before dumping logs, `moui run --verify` writes the same provenance-aware manifest, and the usage text matches the `<app>.<ext>` artifact layout. |
| 2026-11-10 | Web standalone packaging: when the repo-local `package-web-app.mjs` is absent, the CLI builds release wasm and writes its own flat bundle (index/runtime/wasm/module-path rewrite + `moui-package.json`). A whitebox test covers generated-project layout. |
| 2026-11-10 | Android release signing: the staged Gradle file receives an env-driven `signingConfigs.release` block (`MOUI_ANDROID_KEYSTORE*`); without a keystore the unsigned fallback remains. iOS codesign/store packaging and physical-device evidence stay host-gated. |
| 2026-11-10 | iOS signing plumbing: `--signing-identity`, `--provisioning-profile`, and `--entitlements` embed the profile and run `codesign`; `docs/mobile-device-evidence.md` records the Android/iOS install + evidence runbook. Later physical-device boundary work makes `moui verify ios` dispatch `simctl`/`devicectl` by observed inventory and fail closed on offline devices; no online physical device or signing identity exists on the current host, so Android/iOS remain `physicalDevice.status=blocked`. |
| 2026-12-07 | P4c macOS packaging hardening: `moui package macos` now gates `--signing-identity` on `security find-identity`, signs with `codesign --options runtime --timestamp`, verifies `--deep --strict` plus the display signature, and gates `--notarize` on `--notary-profile` before `notarytool submit --wait` only accepts `Accepted` and `stapler staple`/`validate` succeed. Missing credentials/tools, queued submissions, or any failure removes the `.app`; the current host has `0 valid identities found`, so this is fail-closed evidence only. |
| 2026-12-13 | Linux Debian packaging landed behind `--linux-format=deb`: deterministic `dist/linux/<name>_<version>_<arch>.deb`, sanitized package names and arch mapping, complete control metadata, executable `/usr/bin/<name>`, desktop entry, package manifest, no runtime dependency on `dpkg-deb`/`tar`/`gzip`, parser/unit/integration tests, and unchanged default bundle output. AppImage remains open. |
