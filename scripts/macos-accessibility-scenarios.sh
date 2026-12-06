#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat <<'EOF'
Usage: scripts/macos-accessibility-scenarios.sh <record|capture|validate> [args...]

  record    Fetch the pinned release Skia environment and record AX L2 scenarios.
  capture   Capture owner-authorized VoiceOver L3 scenario captions.
  validate  Validate the AX L2 and/or VoiceOver L3 manifests.
EOF
}

load_skia_env() {
  local output key value
  output="$(bash "$repo_root/moui_skia/scripts/fetch-release-skia.sh" \
    --platform macos --arch auto --config Release --link-mode static --print-env)"
  while IFS='=' read -r key value; do
    case "$key" in
      MOUI_SKIA_*)
        export "$key=$value"
        ;;
    esac
  done <<< "$output"
}

if [[ $# -eq 0 ]]; then
  usage >&2
  exit 2
fi

mode="$1"
shift
case "$mode" in
  record)
    load_skia_env
    exec node "$repo_root/scripts/record-macos-accessibility-scenarios.mjs" "$@"
    ;;
  capture)
    exec node "$repo_root/scripts/capture-macos-voiceover-scenarios.mjs" "$@"
    ;;
  validate)
    exec node "$repo_root/scripts/validate-macos-accessibility-scenarios.mjs" "$@"
    ;;
  --help|-h)
    usage
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
