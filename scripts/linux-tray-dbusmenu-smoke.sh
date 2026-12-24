#!/usr/bin/env bash
set -euo pipefail

# Host-gated L2 smoke for the Linux StatusNotifierItem dbusmenu path.
#
# The fixture uses the app-facing tray service, just like a MoUI app. The shell
# driver owns an isolated session bus, starts a minimal StatusNotifierWatcher,
# then uses gdbus introspection/calls to verify the SNI Menu property, the
# dbusmenu layout ids/labels, Event("clicked") -> TrayEventKind::Action,
# EventGroup timestamp/clicked -> TrayEventKind::Action handling, and removal
# of both the SNI and menu objects.
#
# Usage:
#   scripts/linux-tray-dbusmenu-smoke.sh --run
#
# Evidence: artifacts/linux-tray-dbusmenu/

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "${1:-}" != "--run" ]]; then
  echo "usage: scripts/linux-tray-dbusmenu-smoke.sh --run" >&2
  exit 2
fi

skip() {
  printf 'SKIP: %s\n' "$1" >&2
  exit 77
}

fail() {
  printf 'linux-tray-dbusmenu smoke failed: %s\n' "$1" >&2
  exit 1
}

if [[ "$(uname -s)" != "Linux" ]]; then
  skip "this smoke requires a Linux host with a session D-Bus and X11"
fi

for tool in dbus-run-session gdbus python3 jq moon sed awk grep; do
  command -v "$tool" >/dev/null 2>&1 || skip "missing required tool: $tool"
done

if ! python3 -c 'import gi; gi.require_version("Gio", "2.0"); gi.require_version("GLib", "2.0"); from gi.repository import Gio, GLib' >/dev/null 2>&1; then
  skip "python3 Gio/GLib bindings are not installed (python3-gi)"
fi

if [[ "${MOUI_TRAY_DBUSMENU_SMOKE_INNER:-}" != "1" ]]; then
  if [[ -z "${DISPLAY:-}" ]]; then
    command -v xvfb-run >/dev/null 2>&1 ||
      skip "no DISPLAY and xvfb-run is not installed"
  fi
  export MOUI_TRAY_DBUSMENU_SMOKE_INNER=1
  if [[ -z "${DISPLAY:-}" ]]; then
    exec dbus-run-session -- xvfb-run -a -s "-screen 0 1024x768x24" \
      bash "$0" --run
  else
    exec dbus-run-session -- bash "$0" --run
  fi
fi

[[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]] ||
  skip "dbus-run-session did not provide DBUS_SESSION_BUS_ADDRESS"
[[ -n "${DISPLAY:-}" ]] || skip "the smoke fixture requires DISPLAY"

evidence_dir="$ROOT/artifacts/linux-tray-dbusmenu"
mkdir -p "$evidence_dir"
smoke_log="$evidence_dir/smoke.log"
host_log="$evidence_dir/host.txt"
command_log="$evidence_dir/commands.log"
watcher_log="$evidence_dir/watcher.log"
fixture_log="$evidence_dir/fixture.log"
gdbus_log="$evidence_dir/gdbus.log"
: >"$smoke_log"
: >"$host_log"
: >"$command_log"
: >"$watcher_log"
: >"$fixture_log"
: >"$gdbus_log"

watcher_pid=""
fixture_pid=""
shim_dir=""

cleanup() {
  if [[ -n "$fixture_pid" ]] && kill -0 "$fixture_pid" 2>/dev/null; then
    kill -TERM "$fixture_pid" 2>/dev/null || true
    for _ in $(seq 1 20); do
      kill -0 "$fixture_pid" 2>/dev/null || break
      sleep 0.1
    done
    kill -KILL "$fixture_pid" 2>/dev/null || true
  fi
  if [[ -n "$watcher_pid" ]] && kill -0 "$watcher_pid" 2>/dev/null; then
    kill -TERM "$watcher_pid" 2>/dev/null || true
  fi
  [[ -z "$shim_dir" ]] || rm -rf "$shim_dir"
}
trap cleanup EXIT

{
  echo "host=$(hostname)"
  echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "uname=$(uname -a)"
  echo "os_release=$(grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release | tr '\n' ' ')"
  echo "session_type=${XDG_SESSION_TYPE:-unset}"
  echo "current_desktop=${XDG_CURRENT_DESKTOP:-unset}"
  echo "display=$DISPLAY"
  echo "dbus=$DBUS_SESSION_BUS_ADDRESS"
  echo "python=$(python3 --version 2>&1)"
  echo "moon=$(moon version 2>&1 | head -n 1)"
  echo "gdbus=$(gdbus help 2>&1 | head -n 1)"
} | tee -a "$smoke_log" >"$host_log"

run_logged() {
  local label="$1"
  shift
  printf '+ %s' "$label" >>"$command_log"
  printf ' %q' "$@" >>"$command_log"
  printf '\n' >>"$command_log"
  local output status
  set +e
  output="$("$@" 2>&1)"
  status=$?
  set -e
  printf '%s\n' "$output" | tee -a "$gdbus_log"
  return "$status"
}

wait_for_log() {
  local file="$1" pattern="$2" label="$3" timeout="${4:-30}"
  local deadline=$(( $(date +%s) + timeout ))
  while (( $(date +%s) < deadline )); do
    grep -Fq "$pattern" "$file" 2>/dev/null && return 0
    if [[ -n "$fixture_pid" ]] && ! kill -0 "$fixture_pid" 2>/dev/null; then
      fail "fixture exited while waiting for $label; see $fixture_log"
    fi
    sleep 0.2
  done
  fail "timed out waiting for $label (pattern: $pattern)"
}

shim_dir="$(mktemp -d "${TMPDIR:-/tmp}/moui-tray-vulkan-shim.XXXXXX")"
vulkan_so="/usr/lib/x86_64-linux-gnu/libvulkan.so.1"
if [[ -e "$vulkan_so" ]]; then
  ln -s "$vulkan_so" "$shim_dir/libvulkan.so"
  echo "vulkan_link_shim=$shim_dir/libvulkan.so -> $vulkan_so" | tee -a "$smoke_log"
else
  echo "vulkan_link_shim=unavailable (build may fail if Skia requires -lvulkan)" | tee -a "$smoke_log"
fi

echo "building native tray fixture" | tee -a "$smoke_log"
if [[ -n "$(find "$shim_dir" -name libvulkan.so -print -quit)" ]]; then
  export LIBRARY_PATH="$shim_dir${LIBRARY_PATH:+:$LIBRARY_PATH}"
fi
moon build moui_tests/tester/linux_tray_dbusmenu_smoke --target native \
  >>"$smoke_log" 2>&1

fixture_exe="$ROOT/_build/native/debug/build/wzzc-dev/moui_tests/tester/linux_tray_dbusmenu_smoke/linux_tray_dbusmenu_smoke.exe"
[[ -x "$fixture_exe" ]] || fail "fixture executable was not built: $fixture_exe"

python3 "$ROOT/scripts/linux-tray-dbusmenu-watcher.py" \
  >"$watcher_log" 2>&1 &
watcher_pid=$!
wait_for_log "$watcher_log" "WATCHER_READY" "StatusNotifierWatcher startup"

MOUI_LINUX_WINDOWING=x11 \
MOUI_SKIA_RENDERER=skia-raster \
  stdbuf -oL -eL "$fixture_exe" >"$fixture_log" 2>&1 &
fixture_pid=$!
wait_for_log "$fixture_log" "MOUI_TRAY_DBUSMENU_SET_OK" "native tray.set"
wait_for_log "$fixture_log" "MOUI_TRAY_DBUSMENU_READY" "native tray fixture readiness"
wait_for_log "$watcher_log" "WATCHER_REGISTER " "SNI registration"

registration_line="$(grep -F "WATCHER_REGISTER " "$watcher_log" | tail -n 1)"
sender="$(printf '%s\n' "$registration_line" | sed -n 's/.*sender=\([^ ]*\).*/\1/p')"
sni_path="$(printf '%s\n' "$registration_line" | sed -n 's/.*item=\([^ ]*\).*/\1/p')"
[[ -n "$sender" ]] || fail "could not parse the fixture bus name from: $registration_line"
[[ -n "$sni_path" ]] || fail "could not parse the SNI object path from: $registration_line"
menu_path="$sni_path/Menu"
echo "fixture_sender=$sender" | tee -a "$smoke_log"
echo "sni_path=$sni_path" | tee -a "$smoke_log"
echo "menu_path=$menu_path" | tee -a "$smoke_log"

echo "STEP introspect SNI and dbusmenu objects" | tee -a "$smoke_log"
run_logged "gdbus introspect SNI" \
  gdbus introspect --session --dest "$sender" --object-path "$sni_path" \
  | tee -a "$smoke_log"
run_logged "gdbus introspect dbusmenu" \
  gdbus introspect --session --dest "$sender" --object-path "$menu_path" \
  | tee -a "$smoke_log"

menu_property="$(run_logged "gdbus Get SNI Menu" \
  gdbus call --session --dest "$sender" --object-path "$sni_path" \
  --method org.freedesktop.DBus.Properties.Get \
  org.kde.StatusNotifierItem Menu)"
printf '%s\n' "$menu_property" | tee -a "$smoke_log"
reported_menu_path="$(printf '%s\n' "$menu_property" | sed -n "s/.*objectpath '\([^']*\)'.*/\1/p")"
[[ "$reported_menu_path" != "/" ]] ||
  fail "SNI Menu property is still /"
[[ "$reported_menu_path" == "$menu_path" ]] ||
  fail "SNI Menu property is $reported_menu_path, expected $menu_path"
echo "SNI_MENU_PROPERTY_OK path=$reported_menu_path" | tee -a "$smoke_log"

echo "STEP GetLayout" | tee -a "$smoke_log"
layout="$(run_logged "gdbus GetLayout" \
  gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.GetLayout 0 -- -1 '[]')"
printf '%s\n' "$layout" | tee -a "$smoke_log"
printf '%s\n' "$layout" | grep -Fq "<'Open'>" ||
  fail "GetLayout is missing the Open leaf label"
printf '%s\n' "$layout" | grep -Fq "<'Quit'>" ||
  fail "GetLayout is missing the Quit leaf label"
printf '%s\n' "$layout" | grep -Eq '\(1, \{[^)]*label.*Open' ||
  fail "GetLayout is missing leaf node id 1 for Open"
printf '%s\n' "$layout" | grep -Eq '\(2, \{[^)]*label.*Quit' ||
  fail "GetLayout is missing leaf node id 2 for Quit"
echo "DBUSMENU_LAYOUT_IDS_LABELS_OK" | tee -a "$smoke_log"

echo "STEP GetGroupProperties" | tee -a "$smoke_log"
group_properties="$(run_logged "gdbus GetGroupProperties" \
  gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.GetGroupProperties '[1,2]' '[]')"
printf '%s\n' "$group_properties" | tee -a "$smoke_log"
printf '%s\n' "$group_properties" | grep -Fq "<'Open'>" ||
  fail "GetGroupProperties is missing the Open label"
printf '%s\n' "$group_properties" | grep -Fq "<'Quit'>" ||
  fail "GetGroupProperties is missing the Quit label"
echo "DBUSMENU_GROUP_PROPERTIES_OK" | tee -a "$smoke_log"

echo "STEP GetProperty" | tee -a "$smoke_log"
first_property="$(run_logged "gdbus GetProperty" \
  gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.GetProperty 1 label)"
printf '%s\n' "$first_property" | tee -a "$smoke_log"
printf '%s\n' "$first_property" | grep -Fq "<'Open'>" ||
  fail "GetProperty(1, label) did not return Open"
echo "DBUSMENU_PROPERTY_OK node=1 label=Open" | tee -a "$smoke_log"

echo "STEP AboutToShow" | tee -a "$smoke_log"
about_to_show="$(run_logged "gdbus AboutToShow" \
  gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.AboutToShow 0)"
printf '%s\n' "$about_to_show" | tee -a "$smoke_log"
printf '%s\n' "$about_to_show" | grep -Fq "true" ||
  fail "AboutToShow did not reply true"
wait_for_log "$fixture_log" "kind=menu_opened" "MenuOpened event delivery"

echo "STEP EventGroup(empty)" | tee -a "$smoke_log"
empty_group_reply="$(run_logged "gdbus EventGroup empty" \
  gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.EventGroup '[]')"
printf '%s\n' "$empty_group_reply" | tee -a "$smoke_log"
printf '%s\n' "$empty_group_reply" | grep -Fq "(uint32 0,)" ||
  fail "EventGroup([]) did not return timestamp 0"
echo "DBUSMENU_EVENTGROUP_EMPTY_TIMESTAMP_OK timestamp=0" | tee -a "$smoke_log"

echo "STEP EventGroup(mixed clicked, ignored, duplicate)" | tee -a "$smoke_log"
event_group_reply="$(run_logged "gdbus EventGroup mixed" \
  gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.EventGroup \
  "[(2, 'clicked', <@i 0>, uint32 100), (1, 'hovered', <@i 0>, uint32 250), (99, 'clicked', <@i 0>, uint32 300), (2, 'clicked', <@i 0>, uint32 400)]")"
printf '%s\n' "$event_group_reply" | tee -a "$smoke_log"
printf '%s\n' "$event_group_reply" | grep -Fq "(uint32 400,)" ||
  fail "EventGroup mixed events did not return the largest timestamp 400"
wait_for_log "$fixture_log" "kind=action action=quit" "EventGroup Action delivery"
sleep 0.3
quit_actions="$(grep -Fc "kind=action action=quit" "$fixture_log" || true)"
total_actions="$(grep -Fc "kind=action action=" "$fixture_log" || true)"
[[ "$quit_actions" == "1" ]] ||
  fail "EventGroup expected one Action(quit), observed $quit_actions"
[[ "$total_actions" == "1" ]] ||
  fail "EventGroup delivered unexpected actions: observed $total_actions, expected only quit"
echo "DBUSMENU_EVENTGROUP_ACTION_TIMESTAMP_OK action=quit timestamp=400 dedup=1 ignored=2" |
  tee -a "$smoke_log"

echo "STEP Event(clicked, node 1)" | tee -a "$smoke_log"
event_reply="$(run_logged "gdbus Event clicked" \
  gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.Event 1 clicked '<0>')"
printf '%s\n' "$event_reply" | tee -a "$smoke_log"
wait_for_log "$fixture_log" "kind=action action=open" "Action event delivery"
wait_for_log "$fixture_log" "MOUI_TRAY_DBUSMENU_REMOVE_OK" "tray.remove"
echo "DBUSMENU_EVENT_ACTION_OK action=open" | tee -a "$smoke_log"

echo "STEP verify SNI and dbusmenu objects are gone" | tee -a "$smoke_log"
set +e
after_sni="$(gdbus call --session --dest "$sender" --object-path "$sni_path" \
  --method org.freedesktop.DBus.Properties.Get \
  org.kde.StatusNotifierItem Menu 2>&1)"
sni_status=$?
after_menu="$(gdbus call --session --dest "$sender" --object-path "$menu_path" \
  --method com.canonical.dbusmenu.AboutToShow 0 2>&1)"
menu_status=$?
set -e
printf '+ gdbus call removed SNI\n%s\n' "$after_sni" | tee -a "$gdbus_log"
printf '+ gdbus call removed dbusmenu\n%s\n' "$after_menu" | tee -a "$gdbus_log"
printf '+ gdbus call removed SNI --dest %s --object-path %s --method org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierItem Menu\n' \
  "$sender" "$sni_path" >>"$command_log"
printf '+ gdbus call removed dbusmenu --dest %s --object-path %s --method com.canonical.dbusmenu.AboutToShow 0\n' \
  "$sender" "$menu_path" >>"$command_log"
(( sni_status != 0 )) || fail "SNI interface still answers after tray.remove"
(( menu_status != 0 )) || fail "dbusmenu interface still answers after tray.remove"
echo "DBUSMENU_REMOVE_BOTH_OBJECTS_OK" | tee -a "$smoke_log"

echo "linux-tray-dbusmenu smoke passed (L2 only)" | tee -a "$smoke_log"
