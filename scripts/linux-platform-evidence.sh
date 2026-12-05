#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/linux-platform-evidence.sh [options]

Collects Linux platform runtime evidence by:
1. Checking the GPU/Wayland host prerequisites (fails before any build)
2. Resolving the release Skia provider
3. Building the Showcase and first-frame smoke test; the moui_skia/build.mbtx
   prebuild compiles the Skia C++ stub and emits the final link config, so no
   package files are patched
4. Starting a headless Weston Wayland compositor when none is running
5. Running raster, GPU, and automatic-fallback first-frame smokes
6. Verifying the live Linux renderer route marker from the GPU first frame
7. Collecting evidence logs under artifacts/platform-evidence/linux/

Options:
  --log-dir PATH          Output directory for evidence logs.
                          Default: artifacts/platform-evidence/linux.
  --skia-provider release|source|existing
                          Skia acquisition mode. Default: release.
  --link-mode static|dynamic|auto
                          Skia link mode. Default: static.
  --enable-skparagraph    Enable SkParagraph linking. Default: on for Skia.
  --require-skparagraph   Require SkParagraph and fail if missing.
  --dry-run-config        Print resolved paths and exit without building.
  --host-check-only       Run only the GPU/Wayland host prerequisite check and
                          exit with its status. No compositor is started.
  -h, --help              Show this help.

Environment defaults:
  MOUI_SKIA_SKIA_PROVIDER, MOUI_SKIA_LINK_MODE are used when the matching
  command-line option is omitted.

The evidence run fails closed: without /dev/dri/renderD*, a live Wayland
compositor socket, and vulkaninfo reporting a non-CPU physical device, the
script stops before fetching Skia or building anything and records
gpu_first_frame_status=blocked with route_status=unverified.
EOF
}

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
log_dir="$REPO_ROOT/artifacts/platform-evidence/linux"
skia_provider="${MOUI_SKIA_SKIA_PROVIDER:-release}"
skia_link_mode="${MOUI_SKIA_LINK_MODE:-static}"
enable_skparagraph=1
require_skparagraph=0
dry_run_config=0
host_check_only=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --log-dir) log_dir="${2:-}"; shift 2 ;;
    --skia-provider) skia_provider="${2:-}"; shift 2 ;;
    --link-mode) skia_link_mode="${2:-}"; shift 2 ;;
    --enable-skparagraph) enable_skparagraph=1; shift ;;
    --require-skparagraph) require_skparagraph=1; shift ;;
    --dry-run-config) dry_run_config=1; shift ;;
    --host-check-only) host_check_only=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

skia_repo="$REPO_ROOT/moui_skia"
case "$log_dir" in
  /*) resolved_log_dir="$log_dir" ;;
  *) resolved_log_dir="$REPO_ROOT/$log_dir" ;;
esac

first_frame_log="$resolved_log_dir/linux-skia-first-frame.log"
first_frame_raster_log="$resolved_log_dir/linux-skia-raster-first-frame.log"
first_frame_gpu_log="$resolved_log_dir/linux-skia-gpu-first-frame.log"
preflight_log="$resolved_log_dir/linux-platform-evidence-preflight.log"
summary_log="$resolved_log_dir/linux-platform-evidence-summary.log"
weston_log="$resolved_log_dir/weston-headless.log"
host_check_log="$resolved_log_dir/linux-host-prerequisites.log"

mkdir -p "$resolved_log_dir"

echo "Linux platform evidence run:
  log_dir=$resolved_log_dir
  skia_provider=$skia_provider
  skia_link_mode=$skia_link_mode
  enable_skparagraph=$enable_skparagraph
  require_skparagraph=$require_skparagraph
  host_check_only=$host_check_only
" | tee "$preflight_log"

if [[ $dry_run_config -eq 1 ]]; then
  echo "Dry run; no operations performed." | tee -a "$preflight_log"
  exit 0
fi

wayland_socket_path() {
  local display="${WAYLAND_DISPLAY:-}"
  if [[ -z "$display" ]]; then
    return 1
  fi
  if [[ "$display" == /* ]]; then
    printf '%s' "$display"
  else
    printf '%s/%s' "${XDG_RUNTIME_DIR:-}" "$display"
  fi
}

weston_pid=""

start_weston_if_needed() {
  local socket_path
  socket_path="$(wayland_socket_path)" || true
  if [[ -n "$socket_path" && -S "$socket_path" ]]; then
    echo "  Using existing Wayland compositor socket $socket_path" | tee -a "$preflight_log"
    return 0
  fi
  if ! command -v weston >/dev/null 2>&1; then
    echo "  Weston not found; the host prerequisite check reports the missing Wayland socket." | tee -a "$preflight_log"
    return 0
  fi
  if [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
  fi
  local weston_socket="moui-linux-evidence"
  weston --backend=headless-backend.so --socket="$weston_socket" \
    --idle-time=0 \
    > "$weston_log" 2>&1 &
  weston_pid=$!
  echo "  Started Weston (PID $weston_pid) on socket $weston_socket" | tee -a "$preflight_log"

  export WAYLAND_DISPLAY="$weston_socket"
  local socket_path="$XDG_RUNTIME_DIR/$weston_socket"
  for i in $(seq 1 30); do
    if [[ -S "$socket_path" ]]; then
      echo "  Weston ready after ${i}s" | tee -a "$preflight_log"
      return 0
    fi
    sleep 1
  done
  echo "  Weston socket $socket_path did not appear after 30s; the host prerequisite check reports it." | tee -a "$preflight_log"
}

cleanup_weston() {
  if [[ -n "${weston_pid:-}" ]]; then
    kill "$weston_pid" 2>/dev/null || true
    wait "$weston_pid" 2>/dev/null || true
  fi
}
trap cleanup_weston EXIT

write_host_stop_summary() {
  {
    echo "Linux platform evidence summary:"
    echo "  host_check_status=failed"
    echo "  gpu_first_frame_status=blocked"
    echo "  route_status=unverified"
    echo "  host_check_log=$host_check_log"
    echo "  preflight_log=$preflight_log"
    echo "  summary_log=$summary_log"
  } | tee "$summary_log"
}

run_host_check() {
  if ! command -v node >/dev/null 2>&1; then
    echo "node is required for the Linux GPU/Wayland host prerequisite check" >&2
    return 2
  fi
  node "$REPO_ROOT/scripts/check-linux-gpu-host.mjs" --log "$host_check_log"
}

if [[ $host_check_only -eq 1 ]]; then
  if run_host_check; then
    {
      echo "Linux platform evidence summary:"
      echo "  host_check_status=passed"
      echo "  gpu_first_frame_status=not-run (host check only)"
      echo "  route_status=unverified"
      echo "  host_check_log=$host_check_log"
      echo "  preflight_log=$preflight_log"
      echo "  summary_log=$summary_log"
    } | tee "$summary_log"
    exit 0
  fi
  write_host_stop_summary
  exit 1
fi

start_weston_if_needed

if ! run_host_check; then
  echo "" | tee -a "$preflight_log"
  echo "Host prerequisite gate failed. No Skia fetch, build, or first-frame claim was recorded." | tee -a "$preflight_log"
  write_host_stop_summary
  exit 1
fi
echo "  Host prerequisites passed." | tee -a "$preflight_log"

#
# Step 1: Fetch the release Skia provider
#
echo "=== Step 1: Fetch release Skia provider ===" | tee -a "$preflight_log"
fetch_args=(
  --platform linux
  --arch auto
  --config Release
  --link-mode "$skia_link_mode"
  --print-env
)
fetch_output="$(bash "$skia_repo/scripts/fetch-release-skia.sh" "${fetch_args[@]}")"

extract_env() {
  printf '%s\n' "$fetch_output" | sed -n "s/^${1}=//p" | tail -n 1
}

skia_include="$(extract_env MOUI_SKIA_SKIA_INCLUDE)"
skia_lib_dir="$(extract_env MOUI_SKIA_SKIA_LIB_DIR)"
skia_lib="$(extract_env MOUI_SKIA_SKIA_LIB)"
skia_commit="$(extract_env MOUI_SKIA_SKIA_COMMIT)"

echo "  skia_include=$skia_include
  skia_lib_dir=$skia_lib_dir
  skia_lib=$skia_lib
  skia_commit=$skia_commit" | tee -a "$preflight_log"

if [[ -z "$skia_include" || -z "$skia_lib_dir" || -z "$skia_lib" ]]; then
  echo "Skia provider did not resolve complete paths" >&2
  exit 1
fi

#
# Step 2: Export the Skia provider environment
#
echo "=== Step 2: Export Skia provider environment ===" | tee -a "$preflight_log"
# moui_skia/build.mbtx reads the provider paths from the environment, compiles
# native/*.cpp itself (no mbt stub-cc-flags), and emits the final link config,
# so example packages need no hand-written Skia flags.
export MOUI_SKIA_PLATFORM=linux
export MOUI_SKIA_SKIA_INCLUDE="$skia_include"
export MOUI_SKIA_SKIA_LIB_DIR="$skia_lib_dir"
export MOUI_SKIA_LINK_MODE="$skia_link_mode"
export MOUI_SKIA_STUB_MODE=build
export MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM=1
if [[ $enable_skparagraph -eq 1 ]]; then
  export MOUI_SKIA_ENABLE_SKPARAGRAPH=1
fi
if [[ $require_skparagraph -eq 1 ]]; then
  export MOUI_SKIA_REQUIRE_SKPARAGRAPH=1
fi
unset MOUI_SKIA_DISABLE_PREBUILD_SKIA
unset MOUI_SKIA_STUB_LIB
{
  echo "  MOUI_SKIA_PLATFORM=$MOUI_SKIA_PLATFORM"
  echo "  MOUI_SKIA_SKIA_INCLUDE=$MOUI_SKIA_SKIA_INCLUDE"
  echo "  MOUI_SKIA_SKIA_LIB_DIR=$MOUI_SKIA_SKIA_LIB_DIR"
  echo "  MOUI_SKIA_LINK_MODE=$MOUI_SKIA_LINK_MODE"
  echo "  MOUI_SKIA_STUB_MODE=$MOUI_SKIA_STUB_MODE"
  echo "  MOUI_SKIA_ENABLE_SKPARAGRAPH=${MOUI_SKIA_ENABLE_SKPARAGRAPH:-0}"
  echo "  MOUI_SKIA_REQUIRE_SKPARAGRAPH=${MOUI_SKIA_REQUIRE_SKPARAGRAPH:-0}"
} | tee -a "$preflight_log"

#
# Step 3: Build showcase and first-frame smoke test
#
echo "=== Step 3: Build targets ===" | tee -a "$preflight_log"

cd "$REPO_ROOT"
moon build examples/showcase/linux_skia --target native 2>&1 | tee -a "$preflight_log"
echo "  Built examples/showcase/linux_skia" | tee -a "$preflight_log"

moon build moui_tests/tester/linux_skia_first_frame_smoke --target native 2>&1 | tee -a "$preflight_log"
echo "  Built moui_tests/tester/linux_skia_first_frame_smoke" | tee -a "$preflight_log"

#
# Step 4: Wayland compositor
#
# The compositor was started before the host prerequisite check so the gate
# evaluates a live Wayland socket. A compositor already running on the host is
# reused and left untouched.
#
echo "=== Step 4: Wayland compositor ===" | tee -a "$preflight_log"
echo "  WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-<unset>}" | tee -a "$preflight_log"

FIRST_FRAME_MARKER="Linux renderer presented first frame; exiting by request; title=MoUI Text Input Smoke"
FIRST_FRAME_TIMEOUT_SECONDS="${MOUI_LINUX_FIRST_FRAME_TIMEOUT_SECONDS:-60}"
raster_first_frame_status="failed"
gpu_first_frame_status="failed"
auto_first_frame_status="failed"
route_status="unverified"
route_marker=""

#
# Step 5: Run raster, GPU, and automatic-fallback first-frame smoke tests
#
echo "=== Step 5: Run renderer-mode first-frame smoke tests ===" | tee -a "$preflight_log"
cd "$REPO_ROOT"

run_first_frame_mode() {
  local mode="$1"
  local output="$2"
  local rc=0
  local timed_out=0
  echo "  Running MOUI_SKIA_RENDERER=$mode" | tee -a "$preflight_log"
  if command -v timeout >/dev/null 2>&1; then
    MOUI_FIRST_FRAME_EXIT=1 \
      MOUI_SKIA_RENDERER="$mode" \
      MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM=1 \
      timeout --signal=TERM --kill-after=10s "${FIRST_FRAME_TIMEOUT_SECONDS}s" \
        moon run moui_tests/tester/linux_skia_first_frame_smoke --target native \
          > "$output" 2>&1 || rc=$?
    if [[ $rc -eq 124 ]]; then
      timed_out=1
    fi
  else
    MOUI_FIRST_FRAME_EXIT=1 \
      MOUI_SKIA_RENDERER="$mode" \
      MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM=1 \
      moon run moui_tests/tester/linux_skia_first_frame_smoke --target native \
        > "$output" 2>&1 || rc=$?
  fi
  if ! grep -Fq "$FIRST_FRAME_MARKER" "$output"; then
    if [[ $timed_out -eq 1 ]]; then
      echo "$mode first-frame smoke timed out after ${FIRST_FRAME_TIMEOUT_SECONDS}s" >&2
    else
      echo "Missing first-frame marker for MOUI_SKIA_RENDERER=$mode" >&2
    fi
    return 1
  fi
  echo "  Verified $mode first-frame marker." | tee -a "$preflight_log"
}

if run_first_frame_mode "skia-raster" "$first_frame_raster_log"; then
  raster_first_frame_status="passed"
fi

if run_first_frame_mode "skia-gpu" "$first_frame_gpu_log"; then
  gpu_first_frame_status="passed"
fi

if run_first_frame_mode "auto" "$first_frame_log"; then
  auto_first_frame_status="passed"
fi

if [[ "$gpu_first_frame_status" == "passed" ]]; then
  route_output=""
  if route_output="$(node "$REPO_ROOT/scripts/verify-linux-route-markers.mjs" \
    --log "$first_frame_gpu_log" 2>&1)"; then
    route_status="passed"
    route_marker="$(sed -n 's/^Linux renderer route: //p' "$first_frame_gpu_log" | head -n 1)"
    printf '%s\n' "$route_output" | tee -a "$preflight_log"
  else
    route_status="failed"
    printf '%s\n' "$route_output" | tee -a "$preflight_log"
  fi
else
  echo "  GPU first frame failed; route marker left unverified." | tee -a "$preflight_log"
fi

#
# Step 6: Generate summary
#
echo "=== Step 6: Generate evidence summary ===" | tee -a "$preflight_log"
overall_status="passed"
for status in "$raster_first_frame_status" "$gpu_first_frame_status" "$auto_first_frame_status" "$route_status"; do
  if [[ "$status" != "passed" ]]; then
    overall_status="failed"
  fi
done
{
  echo "Linux platform evidence summary:"
  echo "  overall_status=$overall_status"
  echo "  host_check_status=passed"
  echo "  skia_commit=$skia_commit"
  echo "  raster_first_frame_status=$raster_first_frame_status"
  echo "  gpu_first_frame_status=$gpu_first_frame_status"
  echo "  auto_first_frame_status=$auto_first_frame_status"
  echo "  route_status=$route_status"
  echo "  route_marker=$route_marker"
  echo "  host_check_log=$host_check_log"
  echo "  preflight_log=$preflight_log"
  echo "  raster_first_frame_log=$first_frame_raster_log"
  echo "  gpu_first_frame_log=$first_frame_gpu_log"
  echo "  first_frame_log=$first_frame_log"
  echo "  weston_log=$weston_log"
  echo "  summary_log=$summary_log"
} | tee "$summary_log"

if [[ "$overall_status" != "passed" ]]; then
  echo "Linux platform evidence failed closed; no product route claim was recorded." >&2
  exit 1
fi

echo ""
echo "Linux platform evidence collected. Logs:"
echo "  Raster:        $first_frame_raster_log"
echo "  GPU:           $first_frame_gpu_log"
echo "  Auto fallback: $first_frame_log"
echo "  Weston:        $weston_log"
echo "  Summary:       $summary_log"
echo "  Preflight:     $preflight_log"
