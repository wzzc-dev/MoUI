$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "../../..")).Path
$fetchScript = Join-Path $repoRoot "moui_skia/scripts/fetch-release-skia.ps1"
if (!(Test-Path -LiteralPath $fetchScript -PathType Leaf)) {
  throw "missing fetch script: $fetchScript"
}

# Load only Expand-ZipArchive so the regression runs without downloading Skia.
$source = Get-Content -LiteralPath $fetchScript -Raw
$functionMatch = [regex]::Match($source, "(?ms)^function Expand-ZipArchive \{.*?^\}")
if (!$functionMatch.Success) {
  throw "could not locate Expand-ZipArchive in $fetchScript"
}
Invoke-Expression $functionMatch.Value

Add-Type -AssemblyName System.IO.Compression.FileSystem

$workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("moui-skia-extract-" + [Guid]::NewGuid().ToString("N"))
try {
  $payload = Join-Path $workRoot "payload"
  New-Item -ItemType Directory -Force -Path (Join-Path $payload "include/core") | Out-Null
  New-Item -ItemType Directory -Force -Path (Join-Path $payload "lib") | Out-Null
  Set-Content -LiteralPath (Join-Path $payload "include/core/SkSurface.h") -Value "// header"
  Set-Content -LiteralPath (Join-Path $payload "lib/libskia.a") -Value "fake-static-lib"

  $archive = Join-Path $workRoot "Skia test absolute path.zip"
  [System.IO.Compression.ZipFile]::CreateFromDirectory($payload, $archive)

  $isWindowsHost = $false
  if ($PSVersionTable.PSVersion.Major -ge 6) {
    $isWindowsHost = $IsWindows
  } elseif ($env:OS -eq "Windows_NT") {
    $isWindowsHost = $true
  }

  function Assert-Extracted {
    param([string] $Destination)
    foreach ($relative in @("include/core/SkSurface.h", "lib/libskia.a")) {
      $path = Join-Path $Destination $relative
      if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "missing extracted file: $path"
      }
    }
  }

  if (!$isWindowsHost) {
    $fakeBin = Join-Path $workRoot "fake-bin"
    New-Item -ItemType Directory -Force -Path $fakeBin | Out-Null
    $fakeTar = Join-Path $fakeBin "tar.exe"
    $fakeTarSource = @'
#!/usr/bin/env bash
set -eu
log="${FAKE_TAR_LOG:?}"
printf '%s\n' "$@" >> "$log"
if [[ "${FAKE_TAR_FAIL:-0}" == "1" ]]; then
  echo "fake tar forced failure" >&2
  exit 128
fi
for arg in "$@"; do
  case "$arg" in
    /*|[A-Za-z]:[\\/]*)
      echo "fake tar refusing drive-letter/absolute argument: $arg" >&2
      exit 128
      ;;
  esac
done
exec tar "$@"
'@
    # The here-string inherits this file's CRLF line endings, which breaks the
    # fake tar shebang on Linux (`bash\r`). Normalize before writing.
    $fakeTarSource = $fakeTarSource.Replace("`r`n", "`n")
    [System.IO.File]::WriteAllText($fakeTar, $fakeTarSource, [System.Text.UTF8Encoding]::new($false))
    & chmod +x $fakeTar

    $env:PATH = "$fakeBin$([System.IO.Path]::PathSeparator)$env:PATH"
    $tarLog = Join-Path $workRoot "tar-args.log"
    $env:FAKE_TAR_LOG = $tarLog

    $firstDestination = Join-Path $workRoot "dest with space"
    Expand-ZipArchive -Archive $archive -Destination $firstDestination
    Assert-Extracted -Destination $firstDestination

    $arguments = Get-Content -LiteralPath $tarLog
    if ($arguments -notcontains (Split-Path -Leaf $archive)) {
      throw "tar.exe did not receive the archive as a relative leaf name: $($arguments -join ' ')"
    }
    foreach ($argument in $arguments) {
      if ($argument -match "^/" -or $argument -match "^[A-Za-z]:[\\/]") {
        throw "tar.exe received an absolute path: $argument"
      }
    }

    # A failing tar.exe must fall back to the managed extractor instead of
    # failing the whole Skia download.
    $env:FAKE_TAR_FAIL = "1"
    $fallbackDestination = Join-Path $workRoot "fallback dest"
    Expand-ZipArchive -Archive $archive -Destination $fallbackDestination
    Assert-Extracted -Destination $fallbackDestination
    Remove-Item Env:\FAKE_TAR_FAIL
  } else {
    # Windows: exercise the real bsdtar with an absolute archive path. This is
    # the exact shape that used to fail with exit 128 on the evidence runners.
    $destination = Join-Path $workRoot "windows dest"
    Expand-ZipArchive -Archive $archive -Destination $destination
    Assert-Extracted -Destination $destination
  }

  Write-Host "fetch-release-skia extraction regression: ok"
  # The fallback path deliberately runs a failing fake tar.exe. PowerShell
  # keeps that native exit status in LASTEXITCODE, so make the regression's
  # own success explicit instead of inheriting it.
  exit 0
} finally {
  Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue
}
