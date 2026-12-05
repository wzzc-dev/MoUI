#!/usr/bin/env sh
set -eu

root_dir="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$root_dir"

web_port="${MOUI_A11Y_WEB_PORT:-18082}"
driver_port="${MOUI_A11Y_SAFARI_DRIVER_PORT:-4447}"
base_url="${MOUI_A11Y_WEB_BASE_URL:-http://127.0.0.1:${web_port}}"
webdriver_url="${MOUI_A11Y_SAFARI_WEBDRIVER_URL:-http://127.0.0.1:${driver_port}}"
manifest="${MOUI_A11Y_SAFARI_MANIFEST:-artifacts/accessibility/web/safari-manifest.json}"
ax_artifact="${MOUI_A11Y_SAFARI_AX_ARTIFACT:-artifacts/accessibility/web/safari-ax.json}"
driver_log="artifacts/accessibility/web/safari-driver.log"
server_log="artifacts/accessibility/web/safari-http-server.log"
server_pid=""
driver_pid=""

cleanup() {
  [ -z "$driver_pid" ] || kill "$driver_pid" >/dev/null 2>&1 || true
  [ -z "$server_pid" ] || kill "$server_pid" >/dev/null 2>&1 || true
  [ -z "$driver_pid" ] || wait "$driver_pid" >/dev/null 2>&1 || true
  [ -z "$server_pid" ] || wait "$server_pid" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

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

mkdir -p artifacts/accessibility/web
moon build examples/showcase/web_wasm --target wasm-gc
python3 -m http.server "$web_port" --bind 127.0.0.1 > "$server_log" 2>&1 &
server_pid="$!"
safaridriver -p "$driver_port" > "$driver_log" 2>&1 &
driver_pid="$!"
wait_for_url "$webdriver_url/status" "Safari WebDriver" 30

pid_args=""
if [ -n "${MOUI_A11Y_SAFARI_PID:-}" ]; then
  pid_args="--safari-pid ${MOUI_A11Y_SAFARI_PID}"
fi

node scripts/record-web-accessibility-evidence.mjs \
  --browser safari \
  --base-url "$base_url" \
  --webdriver-url "$webdriver_url" \
  --manifest "$manifest" \
  --ax-artifact "$ax_artifact" \
  --reproduce-command "sh scripts/web-safari-accessibility-probe.sh" \
  $pid_args \
  --require-passed
