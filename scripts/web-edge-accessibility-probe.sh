#!/usr/bin/env sh
set -eu

root_dir="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$root_dir"

web_port="${MOUI_A11Y_EDGE_WEB_PORT:-18082}"
cdp_port="${MOUI_A11Y_EDGE_CDP_PORT:-9226}"
base_url="${MOUI_A11Y_EDGE_WEB_BASE_URL:-http://127.0.0.1:${web_port}}"
cdp_url="${MOUI_A11Y_EDGE_CDP_URL:-http://127.0.0.1:${cdp_port}}"
manifest="${MOUI_A11Y_EDGE_MANIFEST:-artifacts/accessibility/web/edge-manifest.json}"
ax_artifact="${MOUI_A11Y_EDGE_AX_ARTIFACT:-artifacts/accessibility/web/edge-ax.json}"
edge_log="artifacts/accessibility/web/edge.log"
server_log="artifacts/accessibility/web/edge-http-server.log"
server_pid=""
edge_pid=""
user_data_dir=""

cleanup() {
  [ -z "$edge_pid" ] || kill "$edge_pid" >/dev/null 2>&1 || true
  [ -z "$server_pid" ] || kill "$server_pid" >/dev/null 2>&1 || true
  [ -z "$edge_pid" ] || wait "$edge_pid" >/dev/null 2>&1 || true
  [ -z "$server_pid" ] || wait "$server_pid" >/dev/null 2>&1 || true
  [ -z "$user_data_dir" ] || rm -rf "$user_data_dir" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

find_edge() {
  if [ -n "${WEB_RUNTIME_EDGE_BIN:-}" ]; then
    printf '%s\n' "$WEB_RUNTIME_EDGE_BIN"
    return 0
  fi
  for candidate in \
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge" \
    "/Applications/Microsoft Edge Beta.app/Contents/MacOS/Microsoft Edge Beta"; do
    [ -x "$candidate" ] && printf '%s\n' "$candidate" && return 0
  done
  for candidate in microsoft-edge microsoft-edge-stable msedge; do
    command -v "$candidate" >/dev/null 2>&1 && command -v "$candidate" && return 0
  done
  return 1
}

wait_for_url() {
  url="$1"
  label="$2"
  timeout_seconds="$3"
  deadline=$(( $(date +%s) + timeout_seconds ))
  while :; do
    if curl -fsS "$url" >/dev/null 2>&1; then
      printf '%s ready: %s\n' "$label" "$url"
      return 0
    fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
      printf '%s did not become ready: %s\n' "$label" "$url" >&2
      return 1
    fi
    sleep 1
  done
}

run() {
  printf '\n==> %s\n' "$*"
  "$@"
}

mkdir -p artifacts/accessibility/web
run moon build examples/showcase/web_wasm --target wasm-gc
python3 -m http.server "$web_port" --bind 127.0.0.1 > "$server_log" 2>&1 &
server_pid="$!"
wait_for_url "$base_url/examples/showcase/web_wasm/index.html" "Edge static server" 30

edge_bin="$(find_edge)"
user_data_dir="$(mktemp -d "${TMPDIR:-/tmp}/moui-edge-a11y.XXXXXX")"
"$edge_bin" \
  --headless=new \
  --remote-debugging-address=127.0.0.1 \
  --remote-debugging-port="$cdp_port" \
  --enable-unsafe-webgpu \
  --enable-features=Vulkan,UnsafeWebGPU \
  --use-angle=swiftshader \
  --use-gl=angle \
  --use-vulkan=swiftshader \
  --no-sandbox \
  --disable-dev-shm-usage \
  --force-renderer-accessibility \
  --user-data-dir="$user_data_dir" \
  about:blank \
  > "$edge_log" 2>&1 &
edge_pid="$!"
wait_for_url "$cdp_url/json/version" "Edge CDP" 60

run node scripts/record-web-accessibility-evidence.mjs \
  --browser edge \
  --base-url "$base_url" \
  --cdp-url "$cdp_url" \
  --manifest "$manifest" \
  --ax-artifact "$ax_artifact" \
  --reproduce-command "sh scripts/web-edge-accessibility-probe.sh" \
  --update-matrix \
  --require-passed
