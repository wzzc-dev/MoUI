#!/usr/bin/env sh
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT_DIR"

export MOUI_SKIA_DISABLE_PREBUILD_SKIA="${MOUI_SKIA_DISABLE_PREBUILD_SKIA:-1}"

BROWSER="${WEB_RUNTIME_BROWSER_LEG:-firefox}"
REQUIRE_PASSED=0
for arg in "$@"; do
  case "$arg" in
    --browser)
      BROWSER="__next__"
      ;;
    --require-passed)
      REQUIRE_PASSED=1
      ;;
    --help|-h)
      printf 'Usage: sh scripts/ci-web-browser-support.sh --browser <edge|firefox|safari> [--require-passed]\n'
      exit 0
      ;;
    *)
      if [ "$BROWSER" = "__next__" ]; then
        BROWSER="$arg"
      else
        printf 'Unknown argument: %s\n' "$arg" >&2
        exit 2
      fi
      ;;
  esac
done
if [ "$BROWSER" = "__next__" ]; then
  printf '%s\n' 'Missing value for --browser' >&2
  exit 2
fi
case "$BROWSER" in
  edge|firefox|safari) ;;
  *)
    printf 'Unsupported browser leg: %s (expected edge, firefox, or safari)\n' "$BROWSER" >&2
    exit 2
    ;;
esac

WEB_BROWSER_HTTP_PORT="${WEB_BROWSER_HTTP_PORT:-18082}"
WEB_BROWSER_DRIVER_PORT="${WEB_BROWSER_DRIVER_PORT:-$([ "$BROWSER" = "firefox" ] && printf 4446 || printf 4447)}"
WEB_BROWSER_CDP_PORT="${WEB_BROWSER_CDP_PORT:-9226}"
WEB_BROWSER_BASE_URL="${WEB_BROWSER_BASE_URL:-http://127.0.0.1:${WEB_BROWSER_HTTP_PORT}}"
WEB_BROWSER_DRIVER_URL="${WEB_BROWSER_DRIVER_URL:-http://127.0.0.1:${WEB_BROWSER_DRIVER_PORT}}"
WEB_BROWSER_CDP_URL="${WEB_BROWSER_CDP_URL:-http://127.0.0.1:${WEB_BROWSER_CDP_PORT}}"
WEB_BROWSER_MANIFEST="${WEB_BROWSER_MANIFEST:-artifacts/smoke/web-browser-support/${BROWSER}.json}"
WEB_BROWSER_TIMEOUT_MS="${WEB_BROWSER_TIMEOUT_MS:-20000}"

HTTP_PID=""
DRIVER_PID=""
EDGE_PID=""
EDGE_USER_DATA_DIR=""
DRIVER_LOG="artifacts/smoke/web-browser-support/${BROWSER}-driver.log"
SERVER_LOG="artifacts/smoke/web-browser-support/http-server.log"
REPRODUCE_COMMAND="sh scripts/ci-web-browser-support.sh --browser ${BROWSER}"
if [ "$REQUIRE_PASSED" -eq 1 ]; then
  REPRODUCE_COMMAND="${REPRODUCE_COMMAND} --require-passed"
fi

cleanup() {
  if [ -n "$EDGE_PID" ]; then
    kill "$EDGE_PID" >/dev/null 2>&1 || true
    wait "$EDGE_PID" >/dev/null 2>&1 || true
  fi
  if [ -n "$DRIVER_PID" ]; then
    kill "$DRIVER_PID" >/dev/null 2>&1 || true
    wait "$DRIVER_PID" >/dev/null 2>&1 || true
  fi
  if [ -n "$HTTP_PID" ]; then
    kill "$HTTP_PID" >/dev/null 2>&1 || true
    wait "$HTTP_PID" >/dev/null 2>&1 || true
  fi
  if [ -n "$EDGE_USER_DATA_DIR" ]; then
    rm -rf "$EDGE_USER_DATA_DIR" 2>/dev/null || true
  fi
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

find_firefox() {
  if [ -n "${WEB_RUNTIME_FIREFOX_BIN:-}" ]; then
    printf '%s\n' "$WEB_RUNTIME_FIREFOX_BIN"
  elif [ -x "/Applications/Firefox.app/Contents/MacOS/firefox" ]; then
    printf '%s\n' "/Applications/Firefox.app/Contents/MacOS/firefox"
  elif command -v firefox >/dev/null 2>&1; then
    command -v firefox
  else
    printf '%s\n' ""
  fi
}

find_edge() {
  if [ -n "${WEB_RUNTIME_EDGE_BIN:-}" ]; then
    printf '%s\n' "$WEB_RUNTIME_EDGE_BIN"
  elif [ -x "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge" ]; then
    printf '%s\n' "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
  elif command -v microsoft-edge >/dev/null 2>&1; then
    command -v microsoft-edge
  elif command -v msedge >/dev/null 2>&1; then
    command -v msedge
  else
    printf '%s\n' ""
  fi
}

mkdir -p artifacts/smoke/web-browser-support
if [ "${WEB_BROWSER_SKIP_BUILD:-0}" != "1" ]; then
  moon build examples/showcase/web_wasm --target wasm-gc
fi

python3 -m http.server "$WEB_BROWSER_HTTP_PORT" --bind 127.0.0.1 > "$SERVER_LOG" 2>&1 &
HTTP_PID="$!"
wait_for_url "${WEB_BROWSER_BASE_URL}/" "static server" 30

FIREFOX_BIN=""
if [ "$BROWSER" = "edge" ]; then
  EDGE_BIN="$(find_edge)"
  if [ -n "$EDGE_BIN" ]; then
    EDGE_USER_DATA_DIR="$(mktemp -d "${TMPDIR:-/tmp}/moui-edge-support.XXXXXX")"
    "$EDGE_BIN" \
      --headless=new \
      --remote-debugging-address=127.0.0.1 \
      --remote-debugging-port="$WEB_BROWSER_CDP_PORT" \
      --enable-unsafe-webgpu \
      --enable-features=Vulkan,UnsafeWebGPU \
      --use-angle=swiftshader \
      --use-gl=angle \
      --use-vulkan=swiftshader \
      --no-sandbox \
      --disable-dev-shm-usage \
      --user-data-dir="$EDGE_USER_DATA_DIR" \
      about:blank \
      > "$DRIVER_LOG" 2>&1 &
    EDGE_PID="$!"
    wait_for_url "${WEB_BROWSER_CDP_URL}/json/version" "Edge CDP" 60 || true
  else
    printf '%s\n' 'Microsoft Edge was not found under /Applications or PATH.' > "$DRIVER_LOG"
  fi
elif [ "$BROWSER" = "firefox" ]; then
  GECKODRIVER_BIN="${WEB_RUNTIME_GECKODRIVER_BIN:-$(command -v geckodriver 2>/dev/null || true)}"
  FIREFOX_BIN="$(find_firefox)"
  if [ -n "$GECKODRIVER_BIN" ]; then
    "$GECKODRIVER_BIN" --port "$WEB_BROWSER_DRIVER_PORT" > "$DRIVER_LOG" 2>&1 &
    DRIVER_PID="$!"
  else
    printf '%s\n' 'geckodriver was not found on PATH.' > "$DRIVER_LOG"
  fi
else
  SAFARIDRIVER_BIN="${WEB_RUNTIME_SAFARIDRIVER_BIN:-$(command -v safaridriver 2>/dev/null || true)}"
  if [ -n "$SAFARIDRIVER_BIN" ]; then
    "$SAFARIDRIVER_BIN" -p "$WEB_BROWSER_DRIVER_PORT" > "$DRIVER_LOG" 2>&1 &
    DRIVER_PID="$!"
  else
    printf '%s\n' 'safaridriver was not found on PATH.' > "$DRIVER_LOG"
  fi
fi

if [ -n "$DRIVER_PID" ]; then
  wait_for_url "${WEB_BROWSER_DRIVER_URL}/status" "WebDriver" 30 || true
fi

if [ "$BROWSER" = "edge" ]; then
  RECORDER_ARGS="--base-url $WEB_BROWSER_BASE_URL --cdp-url $WEB_BROWSER_CDP_URL --manifest $WEB_BROWSER_MANIFEST --timeout-ms $WEB_BROWSER_TIMEOUT_MS"
  if [ "$REQUIRE_PASSED" -eq 1 ]; then
    RECORDER_ARGS="$RECORDER_ARGS --require-passed"
  fi
  printf '\n==> node scripts/record-web-runtime-presentation.mjs %s\n' "$RECORDER_ARGS"
  eval "node scripts/record-web-runtime-presentation.mjs $RECORDER_ARGS"
else
  PROBE_ARGS="--browser $BROWSER --base-url $WEB_BROWSER_BASE_URL --webdriver-url $WEB_BROWSER_DRIVER_URL --manifest $WEB_BROWSER_MANIFEST --timeout-ms $WEB_BROWSER_TIMEOUT_MS --reproduce-command '$REPRODUCE_COMMAND'"
  if [ "$BROWSER" = "firefox" ] && [ -n "$FIREFOX_BIN" ]; then
    PROBE_ARGS="$PROBE_ARGS --firefox-bin $FIREFOX_BIN"
  fi
  if [ "$REQUIRE_PASSED" -eq 1 ]; then
    PROBE_ARGS="$PROBE_ARGS --require-passed"
  fi
  printf '\n==> node scripts/probe-web-browser-support.mjs %s\n' "$PROBE_ARGS"
  eval "node scripts/probe-web-browser-support.mjs $PROBE_ARGS"
fi
