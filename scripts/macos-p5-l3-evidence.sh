#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/docs/evidence/macos-p5-l3"
PROBE="moui_tests/tester/macos_p5_l3"
mkdir -p "$OUT"

cd "$ROOT"
{
  date -u
  git rev-parse HEAD
  sw_vers
  uname -m
  sysctl -n machdep.cpu.brand_string
  echo "launchctl managername=$(launchctl managername)"
} > "$OUT/host.txt" 2>&1

system_profiler SPDisplaysDataType > "$OUT/displays-independent.txt" 2>&1

moon run "$PROBE" --target native > "$OUT/probe-standard.txt" 2>&1

MOUI_P5_MODE=volume_hold moon run "$PROBE" --target native > "$OUT/probe-volume-hold.txt" 2>&1 &
VOLUME_PID=$!
sleep 3
osascript -e 'get volume settings' > "$OUT/volume-independent.txt" 2>&1 || true
wait "$VOLUME_PID"

MOUI_P5_MODE=power_hold moon run "$PROBE" --target native > "$OUT/probe-power-hold.txt" 2>&1 &
POWER_PID=$!
sleep 3
pmset -g assertions > "$OUT/power-assertions.txt" 2>&1 || true
pmset -g batt > "$OUT/power-battery.txt" 2>&1 || true
wait "$POWER_PID"

echo "evidence written to $OUT"
