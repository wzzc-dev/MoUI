[CmdletBinding()]
param(
  [string]$RepoRoot = "",
  [string]$ArtifactDir = "",
  [string]$ManifestPath = "",
  [string]$RunId = "",
  [int]$TimeoutMs = 30000,
  [switch]$SkipBuild,
  [switch]$AllowDirty,
  [switch]$InteractiveInvocation
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
  $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
}
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)
if ([string]::IsNullOrWhiteSpace($ArtifactDir)) {
  $ArtifactDir = Join-Path $RepoRoot "artifacts\accessibility\windows"
} elseif (-not [System.IO.Path]::IsPathRooted($ArtifactDir)) {
  $ArtifactDir = Join-Path $RepoRoot $ArtifactDir
}
$ArtifactDir = [System.IO.Path]::GetFullPath($ArtifactDir)
if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
  $ManifestPath = Join-Path $ArtifactDir "manifest.json"
} elseif (-not [System.IO.Path]::IsPathRooted($ManifestPath)) {
  $ManifestPath = Join-Path $RepoRoot $ManifestPath
}
$ManifestPath = [System.IO.Path]::GetFullPath($ManifestPath)
if ([string]::IsNullOrWhiteSpace($RunId)) {
  $RunId = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ") + "-" +
    ([guid]::NewGuid().ToString("N").Substring(0, 6))
}
$runDir = Join-Path $ArtifactDir ("runs\" + $RunId)
New-Item -ItemType Directory -Force -Path $runDir | Out-Null
$statusPath = Join-Path $runDir "runner.status"
$buildLog = Join-Path $runDir "build.log"
$probeLog = Join-Path $runDir "probe-console.log"
$appLog = Join-Path $runDir "showcase.stderr.log"
$appStdout = Join-Path $runDir "showcase.stdout.log"
$probeOut = Join-Path $runDir "uia-probe.json"

function Write-Status {
  param([string]$Message)
  [System.IO.File]::AppendAllText($statusPath, $Message + [Environment]::NewLine)
}

function Get-ExitCode {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { return 1 }
  $line = Get-Content -LiteralPath $Path -Raw -ErrorAction SilentlyContinue |
    Select-String -Pattern '(?m)^EXIT=(\d+)$' -AllMatches | Select-Object -Last 1
  if ($null -eq $line) { return 1 }
  return [int]$line.Matches[0].Groups[1].Value
}

function Invoke-CapturedProcess {
  param(
    [string]$FilePath,
    [string[]]$Arguments,
    [string]$LogPath
  )
  $previous = $ErrorActionPreference
  $ErrorActionPreference = "Continue"
  try {
    & $FilePath @Arguments 2>&1 | Tee-Object -FilePath $LogPath | Out-Null
    return $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previous
  }
}

if ([System.Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0 -and
    -not $InteractiveInvocation) {
  Write-Status "SESSION=0"
  Write-Status "OUTER=1"
  $taskName = "MoUI-Windows-A11y-Evidence-" + $RunId
  $scriptPath = (Resolve-Path $PSCommandPath).Path
  $arguments = @(
    "-NoProfile",
    "-ExecutionPolicy", "Bypass",
    "-File", ('"' + $scriptPath + '"'),
    "-RepoRoot", ('"' + $RepoRoot + '"'),
    "-ArtifactDir", ('"' + $ArtifactDir + '"'),
    "-ManifestPath", ('"' + $ManifestPath + '"'),
    "-RunId", $RunId,
    "-TimeoutMs", [string]$TimeoutMs,
    "-InteractiveInvocation"
  )
  if ($SkipBuild) { $arguments += "-SkipBuild" }
  if ($AllowDirty) { $arguments += "-AllowDirty" }
  try {
    $action = New-ScheduledTaskAction -Execute "powershell.exe" `
      -Argument ($arguments -join " ") -WorkingDirectory $RepoRoot
    $principal = New-ScheduledTaskPrincipal -UserId (whoami) -LogonType Interactive -RunLevel Highest
    Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Force | Out-Null
    Start-ScheduledTask -TaskName $taskName
    $deadline = [DateTime]::UtcNow.AddMinutes(20)
    while ([DateTime]::UtcNow -lt $deadline) {
      Start-Sleep -Seconds 2
      if (Test-Path -LiteralPath $statusPath) {
        $statusText = Get-Content -LiteralPath $statusPath -Raw
        if ($statusText -match "DONE|FATAL") { break }
      }
    }
    if (-not (Test-Path -LiteralPath $statusPath)) {
      throw "interactive evidence task wrote no status file"
    }
    Get-Content -LiteralPath $statusPath -Raw | Write-Output
    $exit = Get-ExitCode $statusPath
    if ($exit -ne 0) { exit $exit }
  } finally {
    try { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false } catch {}
  }
  exit 0
}

$exitCode = 0
try {
  $session = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
  if ($session -le 0) {
    throw "Windows UIA evidence cannot run in session 0; run this script from an interactive matching-host session"
  }
  $hostName = $env:COMPUTERNAME
  $build = [System.Environment]::OSVersion.Version.ToString()
  Write-Status ("SESSION=" + $session)
  Write-Status ("HOST=" + $hostName)
  Write-Status ("OS=Windows " + $build)
  Write-Status "OUTER=0"

  $exe = Join-Path $RepoRoot "_build\native\debug\build\examples\showcase\windows_skia\windows_skia.exe"
  if ($SkipBuild) {
    Write-Status "BUILD=skipped"
    if (-not (Test-Path -LiteralPath $exe)) {
      throw "Showcase binary is missing at $exe"
    }
  } else {
    Get-Process windows_skia -ErrorAction SilentlyContinue | Stop-Process -Force
    if (Test-Path -LiteralPath $exe) {
      Remove-Item -LiteralPath $exe -Force
    }
    $msvcEnv = Join-Path $RepoRoot "scripts\windows\msvc_env.ps1"
    if (-not (Test-Path -LiteralPath $msvcEnv)) {
      throw "missing MSVC environment helper: $msvcEnv"
    }
    $vcpkgCandidates = @(
      (Join-Path $RepoRoot ".tools\vcpkg-msvc"),
      "C:\Users\chuang\code\MoUI\.tools\vcpkg-msvc"
    )
    $vcpkg = $vcpkgCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($vcpkg)) {
      throw "vcpkg zlib triplet is not available; run scripts/windows/setup_msvc_deps.ps1 -InstallZlib"
    }
    & $msvcEnv -VcpkgRoot $vcpkg | Out-Null
    Write-Status ("BUILD_COMMAND=moon build examples/showcase/windows_skia --target native")
    $buildExit = Invoke-CapturedProcess "moon" @(
      "build",
      "examples/showcase/windows_skia",
      "--target",
      "native"
    ) $buildLog
    Write-Status ("BUILD_EXIT=" + $buildExit)
    if (-not (Test-Path -LiteralPath $exe)) {
      throw "Showcase build produced no executable"
    }
    $artifactLine = Select-String -Path $buildLog -Pattern "windows_skia.exe" -SimpleMatch
    if ($null -eq $artifactLine -and $buildExit -ne 0) {
      throw "Showcase build failed and produced no artifact marker"
    }
  }

  $probe = Join-Path $RepoRoot "scripts\windows-accessibility-probe.ps1"
  $contract = Join-Path $RepoRoot "checks\accessibility-probe.json"
  $record = Join-Path $RepoRoot "scripts\record-windows-accessibility-evidence.mjs"
  if (-not (Test-Path -LiteralPath $probe) -or
      -not (Test-Path -LiteralPath $contract) -or
      -not (Test-Path -LiteralPath $record)) {
    throw "Windows UIA evidence scripts are incomplete"
  }

  $env:MOUI_ACCESSIBILITY_PROBE = "1"
  $env:MOUI_ACCESSIBILITY_EVIDENCE = "1"
  $env:MOUI_FIRST_FRAME_EXIT = "0"
  $process = Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe) -PassThru `
    -RedirectStandardOutput $appStdout -RedirectStandardError $appLog
  Write-Status ("PID=" + $process.Id)
  Start-Sleep -Seconds 5
  try {
    $probeExit = Invoke-CapturedProcess "powershell.exe" @(
      "-NoProfile",
      "-ExecutionPolicy", "Bypass",
      "-File", $probe,
      "-ProcessId", [string]$process.Id,
      "-OutFile", $probeOut,
      "-ProbeContract", $contract,
      "-TimeoutMs", [string]$TimeoutMs
    ) $probeLog
  } finally {
    try { $process.Kill() } catch {}
    Start-Sleep -Seconds 2
  }
  Write-Status ("PROBE_EXIT=" + $probeExit)
  if (-not (Test-Path -LiteralPath $probeOut)) {
    throw "UIA probe wrote no result artifact"
  }

  $commandText =
    "powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-accessibility-evidence.ps1" +
    " -RunId " + $RunId + " -TimeoutMs " + $TimeoutMs
  if ($SkipBuild) { $commandText += " -SkipBuild" }
  $recordArgs = @(
    $record,
    "--probe-json", $probeOut,
    "--app-log", $appLog,
    "--manifest", $ManifestPath,
    "--command", $commandText,
    "--require-passed"
  )
  if ($AllowDirty) { $recordArgs += "--allow-dirty" }
  $recordExit = Invoke-CapturedProcess "node" $recordArgs (Join-Path $runDir "record.log")
  Write-Status ("RECORD_EXIT=" + $recordExit)
  if (Test-Path -LiteralPath $ManifestPath) {
    $manifestHash = (Get-FileHash -LiteralPath $ManifestPath -Algorithm SHA256).Hash
    $probeHash = (Get-FileHash -LiteralPath $probeOut -Algorithm SHA256).Hash
    $appHash = (Get-FileHash -LiteralPath $appLog -Algorithm SHA256).Hash
    Write-Status ("MANIFEST=" + $ManifestPath)
    Write-Status ("MANIFEST_SHA256=" + $manifestHash)
    Write-Status ("PROBE_SHA256=" + $probeHash)
    Write-Status ("APP_LOG_SHA256=" + $appHash)
  }
  if ($recordExit -ne 0 -or $probeExit -ne 0) { $exitCode = 1 }
} catch {
  Write-Status ("FATAL=" + $_.Exception.Message)
  $exitCode = 1
} finally {
  Write-Status ("EXIT=" + $exitCode)
  Write-Status "DONE"
}
if ($exitCode -ne 0) { exit $exitCode }
