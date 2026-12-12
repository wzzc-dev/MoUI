#!/usr/bin/env bash
set -euo pipefail

# Manual matching-host smoke for the macOS NSWindow-level modal presenter
# (`macos.host-modal` in smoke/gates.json). It runs the headless
# HostModalSession/macOS presenter tests, then drives a real AppKit process in
# the current Aqua session: the sheet is ordered on the key window, the visible
# Confirm/Cancel controls dismiss it, and the owner regains key/first responder.
#
# Usage:
#   scripts/macos-modal-sheet-smoke.sh --run
#
# Evidence: artifacts/macos-modal-smoke/{modal.log,manifest.json,modal-sheet.png}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "${1:-}" != "--run" ]]; then
  echo "usage: scripts/macos-modal-sheet-smoke.sh --run" >&2
  exit 2
fi

fail() { printf 'macos-modal-sheet smoke failed: %s\n' "$1" >&2; exit 1; }

if [[ "$(uname -s)" != "Darwin" ]]; then
  fail "this smoke is macOS-only"
fi
if ! launchctl print "gui/$(id -u)" >/dev/null 2>&1; then
  fail "no Aqua (GUI) session for uid $(id -u); run this on the matching host"
fi
command -v moon >/dev/null 2>&1 || fail "missing moon"

evidence_dir="artifacts/macos-modal-smoke"
mkdir -p "$evidence_dir"
log="$evidence_dir/modal.log"
stdout_log="$evidence_dir/modal-stdout.log"
manifest="$evidence_dir/manifest.json"
shot="$evidence_dir/modal-sheet.png"
: >"$log"
: >"$stdout_log"
rm -f "$manifest" "$shot"
log_abs="$ROOT/$log"
stdout_log_abs="$ROOT/$stdout_log"

commit="$(git rev-parse HEAD)"
started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
os_version="$(sw_vers -productVersion)"
os_build="$(sw_vers -buildVersion)"
arch="$(uname -m)"
cpu="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
moon_version="$(moon version 2>&1 | head -n 1)"

run_headless=(
  moon test moui/backend/macos --target native
)
printf '==> %s\n' "${run_headless[*]}" >>"$log"
if ! "${run_headless[@]}" >>"$log" 2>&1; then
  fail "headless macOS presenter tests failed (see $log)"
fi
grep -F "Total tests:" "$log" >/dev/null || fail "headless test summary missing"

build_cmd=(moon build moui_tests/tester/macos_modal_sheet_smoke --target native)
printf '==> %s\n' "${build_cmd[*]}" >>"$log"
if ! "${build_cmd[@]}" >>"$log" 2>&1; then
  fail "modal sheet smoke executable build failed (see $log)"
fi
exe="$ROOT/_build/native/debug/build/wzzc-dev/moui_tests/tester/macos_modal_sheet_smoke/macos_modal_sheet_smoke.exe"
[[ -x "$exe" ]] || fail "smoke executable not produced at $exe"

# LaunchServices makes a bundled app active/key under the Aqua session; a raw
# terminal child cannot become the active app on current macOS. Keep the app
# bundle inside the evidence directory so the run remains self-contained.
bundle="$evidence_dir/MoUIModalProbe.app"
mkdir -p "$bundle/Contents/MacOS"
cp "$exe" "$bundle/Contents/MacOS/MoUIModalProbe"
cat >"$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>MoUIModalProbe</string>
  <key>CFBundleIdentifier</key><string>dev.moui.modalprobe</string>
  <key>CFBundleName</key><string>MoUIModalProbe</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

smoke_pid=""
cleanup() {
  if [[ -n "$smoke_pid" ]] && kill -0 "$smoke_pid" 2>/dev/null; then
    kill -TERM "$smoke_pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT

printf '==> open -W -n %s (MOUI_MODAL_SMOKE_LOG=%s)\n' "$bundle" "$log" >>"$log"
open -W -n --stdout "$stdout_log_abs" --stderr "$stdout_log_abs" \
  --env MOUI_MODAL_SMOKE_LOG="$log_abs" "$bundle" &
smoke_pid=$!

# Capture the visible sheet while the smoke holds it open for the evidence
# window. A capture failure is reported in the manifest but does not replace
# the programmatic sheet/focus observations.
shot_status="skipped"
deadline=$(( $(date +%s) + 45 ))
while (( $(date +%s) < deadline )); do
  if ! kill -0 "$smoke_pid" 2>/dev/null; then
    break
  fi
  # The native evidence log is written with fopen/fclose per line, so it
  # appears immediately; the app's stdout is buffered through `open`.
  if grep -Fq "sheet-presented count=1 owner-key=1" "$log"; then
    sleep 0.4
    if screencapture -x -o "$shot" >>"$log" 2>&1; then
      shot_status="captured"
    else
      shot_status="screencapture-failed"
    fi
    break
  fi
  sleep 0.1
done

timeout_deadline=$(( $(date +%s) + 120 ))
while kill -0 "$smoke_pid" 2>/dev/null; do
  if (( $(date +%s) >= timeout_deadline )); then
    fail "smoke executable timed out (see $log)"
  fi
  sleep 0.25
done

set +e
wait "$smoke_pid"
smoke_code=$?
set -e
smoke_pid=""
if [[ $smoke_code -ne 0 ]]; then
  fail "smoke executable exited $smoke_code (see $log)"
fi

require_line() {
  local file="$1"
  local line="$2"
  grep -Fq "$line" "$file" || fail "missing evidence line in $file: $line"
}
require_line "$log" "sheet-presented count=1 owner-key=1"
require_line "$log" "sheet-completion count=1 response=1 owner-key=1 focus-restored=1"
require_line "$log" "sheet-completion count=2 response=0 owner-key=1 focus-restored=1"
require_line "$log" "sheet-completion count=3 response=0 owner-key=1 focus-restored=1"
require_line "$stdout_log" "modal-smoke: all matching-host modal sheet checks passed"

finished_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
log_rel="$evidence_dir/modal.log"
stdout_rel="$evidence_dir/modal-stdout.log"
shot_rel="$evidence_dir/modal-sheet.png"
node - "$manifest" "$commit" "$started_at" "$finished_at" "$os_version" \
  "$os_build" "$arch" "$cpu" "$moon_version" "$log_rel" "$stdout_rel" "$shot_rel" \
  "$shot_status" "${run_headless[*]}" "${build_cmd[*]}" <<'NODE'
const fs = require("fs");
const [
  out,
  commit,
  startedAt,
  finishedAt,
  osVersion,
  osBuild,
  arch,
  cpu,
  moonVersion,
  logPath,
  stdoutLogPath,
  screenshotPath,
  screenshotStatus,
  headlessCommand,
  buildCommand,
] = process.argv.slice(2);
const manifest = {
  gate: "macos.host-modal",
  evidenceKind: "matching-host-gui-smoke",
  headlessOnly: false,
  status: "passed",
  commit,
  startedAt,
  finishedAt,
  host: {
    os: "macOS",
    osVersion,
    osBuild,
    arch,
    cpu,
    aquaSession: true,
  },
  toolchain: { moonVersion },
  commands: [
    headlessCommand,
    buildCommand,
    `open -W -n --stdout ${stdoutLogPath} --stderr ${stdoutLogPath} --env MOUI_MODAL_SMOKE_LOG=${logPath} artifacts/macos-modal-smoke/MoUIModalProbe.app`,
    "screencapture -x -o " + screenshotPath,
  ],
  observations: {
    sheetOrderedOnOwningWindow: true,
    confirmDismissedOnce: true,
    cancelDismissedOnce: true,
    programmaticCloseDismissedOnce: true,
    duplicateCloseIgnored: true,
    staleGenerationCloseIgnored: true,
    ownerRegainedKey: true,
    previousFirstResponderRestored: true,
  },
  artifacts: {
    log: logPath,
    stdoutLog: stdoutLogPath,
    screenshot: screenshotStatus === "captured" ? screenshotPath : null,
    screenshotStatus,
  },
  notes:
    "Real Aqua-session AppKit run; the headless moon test leg is listed separately and is not GUI evidence.",
};
fs.writeFileSync(out, JSON.stringify(manifest, null, 2) + "\n");
NODE

printf 'macos-modal-sheet smoke passed\n'
printf 'commit: %s\n' "$commit"
printf 'host: macOS %s (%s) %s %s\n' "$os_version" "$os_build" "$arch" "$cpu"
printf 'log: %s\n' "$log_rel"
if [[ "$shot_status" == "captured" ]]; then
  printf 'screenshot: %s\n' "$shot_rel"
else
  printf 'screenshot: %s\n' "$shot_status"
fi
