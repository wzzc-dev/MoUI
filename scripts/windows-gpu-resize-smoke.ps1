param(
  [string] $ShowcaseExe = "",
  [string] $LogDir = "artifacts/platform-evidence/windows",
  [int] $TimeoutSeconds = 60,
  [switch] $Run
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (!$Run) {
  Write-Host "Dry run. Pass -Run on an interactive matching Windows host to drive the Showcase border drag."
  Write-Host "The hosted windows-2022 runner is Session 0 and cannot create the interactive HWND this smoke needs."
  exit 0
}

if (!$ShowcaseExe) {
  $candidates = Get-ChildItem -LiteralPath (Join-Path $repoRoot "_build/native") -Recurse -File -Filter "*.exe" -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match "examples[\\/]showcase[\\/]windows_skia" } |
    Sort-Object LastWriteTime -Descending
  if ($candidates.Count -gt 0) {
    $ShowcaseExe = $candidates[0].FullName
  }
}
if (!$ShowcaseExe -or !(Test-Path -LiteralPath $ShowcaseExe -PathType Leaf)) {
  throw "Showcase windows_skia executable not found. Run scripts/windows-platform-evidence.sh first or pass -ShowcaseExe."
}

$logDirPath = if ([System.IO.Path]::IsPathRooted($LogDir)) { $LogDir } else { Join-Path $repoRoot $LogDir }
New-Item -ItemType Directory -Force -Path $logDirPath | Out-Null
$stdoutLog = Join-Path $logDirPath "gpu-resize-showcase.log"
$stderrLog = Join-Path $logDirPath "gpu-resize-showcase.err.log"
$statusLog = Join-Path $logDirPath "gpu-resize-status.log"

$exeDir = Split-Path -Parent $ShowcaseExe
if (!(Test-Path -LiteralPath (Join-Path $exeDir "icudtl.dat") -PathType Leaf)) {
  Write-Warning "icudtl.dat is not staged next to the executable; run scripts/windows-platform-evidence.sh before this smoke."
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class MoUIGpuResizeNative {
  [StructLayout(LayoutKind.Sequential)]
  public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll", SetLastError = true)] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll", SetLastError = true)] public static extern void mouse_event(uint dwFlags, int dx, int dy, uint dwData, UIntPtr dwExtraInfo);
}
"@

$env:MOUI_SKIA_PLATFORM = "windows"
$env:MOUI_SKIA_RENDERER = "gpu"
$env:MOUI_PDFIUM_DISABLE_PREBUILD_PDFIUM = "1"
Remove-Item Env:\MOUI_FIRST_FRAME_EXIT -ErrorAction SilentlyContinue

$process = Start-Process -FilePath $ShowcaseExe -WorkingDirectory $exeDir `
  -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog -PassThru
$status = "failed"
$reason = ""
$beforeWidth = 0
$afterWidth = 0
try {
  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  $handle = [IntPtr]::Zero
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 500
    $process.Refresh()
    if ($process.HasExited) {
      throw "Showcase exited before the resize probe (exit $($process.ExitCode)); see $stdoutLog"
    }
    if ($process.MainWindowHandle -ne [IntPtr]::Zero) {
      $handle = $process.MainWindowHandle
      break
    }
  }
  if ($handle -eq [IntPtr]::Zero) {
    throw "Showcase window handle not found within $TimeoutSeconds seconds"
  }

  $before = New-Object -TypeName "MoUIGpuResizeNative+RECT"
  if (![MoUIGpuResizeNative]::GetWindowRect($handle, [ref]$before)) {
    throw "GetWindowRect failed before the drag"
  }
  $beforeWidth = $before.Right - $before.Left
  if ($beforeWidth -le 0) { throw "invalid window width before the drag: $beforeWidth" }

  [MoUIGpuResizeNative]::SetForegroundWindow($handle) | Out-Null
  Start-Sleep -Milliseconds 500

  # Drag the bottom-right sizing border inward in small steps, mimicking a
  # user live resize rather than a single WM_SIZE. This is the path that used
  # to drop to the CPU presenter and freeze the presented picture.
  $startX = $before.Right - 8
  $startY = $before.Bottom - 8
  $endX = $startX - 160
  $endY = $startY - 120
  [MoUIGpuResizeNative]::SetCursorPos($startX, $startY) | Out-Null
  Start-Sleep -Milliseconds 200
  [MoUIGpuResizeNative]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  for ($step = 1; $step -le 12; $step++) {
    $x = [int]($startX + (($endX - $startX) * $step / 12))
    $y = [int]($startY + (($endY - $startY) * $step / 12))
    [MoUIGpuResizeNative]::SetCursorPos($x, $y) | Out-Null
    Start-Sleep -Milliseconds 100
  }
  [MoUIGpuResizeNative]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Seconds 3

  $process.Refresh()
  if ($process.HasExited) {
    throw "Showcase exited during the resize probe (exit $($process.ExitCode))"
  }
  $after = New-Object -TypeName "MoUIGpuResizeNative+RECT"
  if (![MoUIGpuResizeNative]::GetWindowRect($handle, [ref]$after)) {
    throw "GetWindowRect failed after the drag"
  }
  $afterWidth = $after.Right - $after.Left
  if ([Math]::Abs($afterWidth - $beforeWidth) -lt 50) {
    throw "window width did not change enough to prove a resize (before=$beforeWidth after=$afterWidth)"
  }

  $combined = ""
  foreach ($path in @($stdoutLog, $stderrLog)) {
    if (Test-Path -LiteralPath $path -PathType Leaf) {
      $combined += (Get-Content -LiteralPath $path -Raw) + "`n"
    }
  }
  if ($combined -match "Skia GPU presenter deactivated; switching to the CPU presenter") {
    throw "the resize probe fell back to the CPU presenter; the GPU swap-chain resize regressed"
  }
  if ($combined -match "DXGI_ERROR_INVALID_CALL") {
    throw "the resize probe hit DXGI_ERROR_INVALID_CALL"
  }

  $status = "passed"
  $reason = "width $beforeWidth -> $afterWidth; no CPU-presenter fallback and no DXGI_ERROR_INVALID_CALL"
} finally {
  if ($process -and !$process.HasExited) {
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
  }
  @(
    "Windows GPU resize smoke:"
    "  status=$status"
    "  reason=$reason"
    "  showcase_exe=$ShowcaseExe"
    "  width_before=$beforeWidth"
    "  width_after=$afterWidth"
    "  stdout_log=$stdoutLog"
    "  stderr_log=$stderrLog"
  ) | Set-Content -LiteralPath $statusLog
  Get-Content -LiteralPath $statusLog
}

if ($status -ne "passed") {
  exit 1
}
