[CmdletBinding()]
param(
  [string]$Package = "examples/showcase/windows_skia",
  [switch]$BuildOnly,
  [string]$VcpkgRoot = "",
  [switch]$EnableWebView2,
  [string]$WebView2SdkRoot = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = (Resolve-Path (Join-Path $scriptDir "..\..")).Path
. (Join-Path $scriptDir "webview2_sdk.ps1")

function Require-Path {
  param(
    [string]$PathValue,
    [string]$Message
  )

  if (-not (Test-Path -LiteralPath $PathValue)) {
    throw $Message
  }
}

function Convert-PackagePath {
  param([string]$Value)
  return ($Value -replace '/', '\')
}

. (Join-Path $scriptDir "msvc_env.ps1") -VcpkgRoot $VcpkgRoot
Enable-MsvcC11Atomics
$webView2 = $null
if ($EnableWebView2 -or -not [string]::IsNullOrWhiteSpace($WebView2SdkRoot)) {
  $webView2 = Enable-WebView2BuildEnvironment $WebView2SdkRoot
}

if (-not (Get-Command moon -ErrorAction SilentlyContinue)) {
  throw "MoonBit toolchain is not available in PATH. Install moon and try again."
}

Push-Location $repoRoot
try {
  Write-Host "==> repo root: $repoRoot"
  Write-Host "==> package: $Package"
  Write-Host "==> renderer route: native Skia mainline"
  if ($webView2) {
    Write-Host "==> WebView2 bridge: enabled with static loader; Evergreen Runtime required"
  } else {
    Write-Host "==> WebView2 bridge: fallback unavailable build"
  }
  & moon build $Package --target native
  if ($LASTEXITCODE -ne 0) {
    throw "moon build failed with exit code $LASTEXITCODE"
  }
  if (-not $BuildOnly) {
    Write-Host "==> Build succeeded. Run the executable from _build or package it with package_windows_app_msvc.ps1."
  }
}
finally {
  Pop-Location
}
