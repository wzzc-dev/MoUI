#!/usr/bin/env bash
# Run the Expand-ZipArchive regression on hosts that provide pwsh. GitHub's
# ubuntu runner ships PowerShell 7; local Linux hosts without it report a
# skip instead of failing the pr profile.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if ! command -v pwsh >/dev/null 2>&1; then
  echo "skipping fetch-release-skia extraction regression: pwsh not available"
  exit 0
fi

pwsh -NoProfile -File "$script_dir/fetch-release-skia-extract.ps1"
