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
  $ArtifactDir = Join-Path $RepoRoot "artifacts\accessibility\windows\screenreader"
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
$sessionPath = Join-Path $runDir "session.json"
$nvdaLogPath = Join-Path $runDir "nvda.log"
$appLog = Join-Path $runDir "showcase.stderr.log"
$appStdout = Join-Path $runDir "showcase.stdout.log"
$l2Log = Join-Path $runDir "uia-l2.log"
$recordLog = Join-Path $runDir "record.log"
$l2Manifest = Join-Path $RepoRoot "artifacts\accessibility\windows\manifest.json"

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
  param([string]$FilePath, [string[]]$Arguments, [string]$LogPath)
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
  $taskName = "MoUI-Windows-ScreenReader-L3-" + $RunId
  $scriptPath = (Resolve-Path $PSCommandPath).Path
  $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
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
    $principal = New-ScheduledTaskPrincipal -UserId $identity -LogonType Interactive -RunLevel Highest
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
      throw "interactive screen-reader task wrote no status file"
    }
    Get-Content -LiteralPath $statusPath -Raw | Write-Output
    $exit = Get-ExitCode $statusPath
    if ($exit -ne 0) { exit $exit }
  } finally {
    try { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false } catch {}
  }
  exit 0
}

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName Microsoft.VisualBasic
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MouiReaderKeys {
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
  [DllImport("user32.dll", EntryPoint="GetKeyState")] public static extern short GetKeyState(int vk);
}
'@

function Send-Key {
  param([byte]$VirtualKey, [byte]$ScanCode)
  [MouiReaderKeys]::keybd_event($VirtualKey, $ScanCode, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [MouiReaderKeys]::keybd_event($VirtualKey, $ScanCode, 2, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 60
}

function Send-NvdaNumpad3 {
  [MouiReaderKeys]::keybd_event(0x2D, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 50
  [MouiReaderKeys]::keybd_event(0x22, 0x51, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 70
  [MouiReaderKeys]::keybd_event(0x22, 0x51, 2, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 50
  [MouiReaderKeys]::keybd_event(0x2D, 0, 2, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 50
}

function Read-NewSpeechLines {
  param([string]$Path, [ref]$Offset)
  $entries = @()
  if (-not (Test-Path -LiteralPath $Path)) { return $entries }
  try {
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open,
      [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
  } catch {
    return $entries
  }
  try {
    $stream.Position = [long]$Offset.Value
    $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
    $chunk = $reader.ReadToEnd()
    $Offset.Value = $stream.Position
    $reader.Dispose()
  } finally {
    $stream.Dispose()
  }
  foreach ($line in ($chunk -split "`r?`n")) {
    if ($line -match '^Speaking \[(.*)\]\s*$') {
      $payload = [regex]::Replace($Matches[1],
        '[A-Za-z][A-Za-z0-9_.]*Command\s*\([^)]*\)', '')
      $tokens = @()
      foreach ($match in [regex]::Matches($payload, "'((?:[^'\\]|\\.)*)'")) {
        $tokens += $match.Groups[1].Value
      }
      $spoken = (($tokens | Where-Object { $_.Trim().Length -gt 0 }) -join " ").Trim()
      if ($spoken.Length -gt 0) {
        $entries += [pscustomobject]@{ text = $spoken; at = [DateTime]::UtcNow }
      }
    }
  }
  return $entries
}

function Match-Identifier {
  param([string]$Text)
  $t = $Text.ToLowerInvariant()
  if ($t.Contains("open probe dialog")) { return "a11y.button" }
  if ($t.Contains("enable feature")) { return "a11y.checkbox" }
  if ($t.Contains("coverage")) { return "a11y.slider" }
  if ($t.Contains("probe text")) { return "a11y.textfield" }
  if ($t.Contains("probe dialog")) { return "a11y.dialog" }
  if ($t.Contains("project tree")) { return "a11y.tree" }
  if ($t.Contains("responsive grid")) { return "a11y.grid" }
  if ($t.Contains("scrollable content") -or $t.Contains("probe scroll area")) { return "a11y.scroll" }
  if ($t.Contains("actions:")) { return "a11y.status" }
  if ($t.Contains("probe alert")) { return "a11y.alert" }
  if ($t.Contains("moonbit logo")) { return "a11y.image" }
  if ($t.Contains("probe separator")) { return "a11y.separator" }
  return $null
}

$exitCode = 0
$app = $null
$nvda = $null
try {
  $sessionId = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
  if ($sessionId -le 0) {
    throw "Windows screen-reader capture cannot run in session 0"
  }
  $sessionStart = [DateTime]::UtcNow
  $localNow = [DateTime]::Now
  $localUtcOffsetMinutes = [int][System.TimeZoneInfo]::Local.GetUtcOffset($localNow).TotalMinutes
  $localDate = $localNow.ToString("yyyy-MM-dd")
  $hostName = $env:COMPUTERNAME
  $build = [System.Environment]::OSVersion.Version.ToString()
  $user = (whoami)
  Write-Status ("SESSION=" + $sessionId)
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
    if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force }
    $msvcEnv = Join-Path $RepoRoot "scripts\windows\msvc_env.ps1"
    $vcpkgCandidates = @(
      (Join-Path $RepoRoot ".tools\vcpkg-msvc"),
      "C:\Users\chuang\code\MoUI\.tools\vcpkg-msvc"
    )
    $vcpkg = $vcpkgCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not (Test-Path -LiteralPath $msvcEnv) -or [string]::IsNullOrWhiteSpace($vcpkg)) {
      throw "MSVC environment or vcpkg zlib is unavailable"
    }
    & $msvcEnv -VcpkgRoot $vcpkg | Out-Null
    $buildExit = Invoke-CapturedProcess "moon" @(
      "build", "examples/showcase/windows_skia", "--target", "native"
    ) (Join-Path $runDir "build.log")
    Write-Status ("BUILD_EXIT=" + $buildExit)
    if (-not (Test-Path -LiteralPath $exe)) { throw "Showcase build produced no executable" }
  }

  # Refresh the separate UIA L2 baseline at the exact capture commit.
  Write-Status "L2_BEGIN=1"
  $l2Exit = Invoke-CapturedProcess "powershell.exe" @(
    "-NoProfile", "-ExecutionPolicy", "Bypass",
    "-File", (Join-Path $RepoRoot "scripts\windows-accessibility-evidence.ps1"),
    "-SkipBuild", "-TimeoutMs", [string]$TimeoutMs
  ) $l2Log
  Write-Status ("L2_EXIT=" + $l2Exit)
  if (-not (Test-Path -LiteralPath $l2Manifest)) {
    throw "UIA L2 manifest was not produced"
  }

  $env:MOUI_ACCESSIBILITY_PROBE = "1"
  $env:MOUI_ACCESSIBILITY_EVIDENCE = "1"
  $env:MOUI_FIRST_FRAME_EXIT = "0"
  $app = Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe) -PassThru `
    -RedirectStandardOutput $appStdout -RedirectStandardError $appLog
  Write-Status ("APP_PID=" + $app.Id)
  Start-Sleep -Seconds 4

  $nvdaExe = "C:\Program Files\NVDA\nvda_noUIAccess.exe"
  $nvdaRoot = "C:\Program Files\NVDA"
  if (-not (Test-Path -LiteralPath $nvdaExe)) { throw "NVDA is not installed at $nvdaRoot" }
  $nvdaVersion = (Get-Item -LiteralPath $nvdaExe).VersionInfo.ProductVersion
  Write-Status ("NVDA_VERSION=" + $nvdaVersion)
  Remove-Item -LiteralPath $nvdaLogPath -Force -ErrorAction SilentlyContinue
  $nvda = Start-Process -FilePath $nvdaExe `
    -ArgumentList @("-l", "10", "-f", $nvdaLogPath, "-m", "-d") -PassThru
  Write-Status ("NVDA_PID=" + $nvda.Id)
  Start-Sleep -Seconds 6
  $nvdaRunningAtBegin = -not $nvda.HasExited
  if (-not $nvdaRunningAtBegin) { throw "NVDA exited before navigation" }

  $offset = 0L
  $startupSpeech = Read-NewSpeechLines -Path $nvdaLogPath -Offset ([ref]$offset)
  $recorded = @{}
  $navigation = New-Object System.Collections.ArrayList
  $separatorSpoken = $null

  function Add-Navigation {
    param([string]$Identifier, [string]$Action, [string]$Traversal)
    if ($null -eq $Identifier) { return }
    if ($Identifier -eq "a11y.separator") {
      if ($null -eq $script:separatorSpoken) {
        $script:separatorSpoken = $Traversal
      }
      return
    }
    if ($script:recorded.ContainsKey($Identifier)) { return }
    $script:recorded[$Identifier] = $true
    [void]$script:navigation.Add([ordered]@{
      at = [DateTime]::UtcNow.ToString("o")
      action = $Action
      identifier = $Identifier
      focusTraversal = $Traversal
      result = "observed"
    })
  }

  foreach ($entry in $startupSpeech) {
    Add-Navigation (Match-Identifier $entry.text) "NVDA-startup" "desktop -> Showcase probe"
  }

  $desktop = [System.Windows.Automation.AutomationElement]::RootElement
  $condition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $app.Id)
  $elements = $desktop.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
  Write-Status ("ELEMENTS=" + $elements.Count)
  function Find-Node {
    param([string]$Identifier)
    for ($i = 0; $i -lt $elements.Count; $i += 1) {
      $element = $elements[$i]
      try {
        if ($element.Current.AutomationId -eq $Identifier) { return $element }
      } catch {}
    }
    return $null
  }

  $button = Find-Node "a11y.button"
  if ($null -eq $button) { throw "UIA tree is missing a11y.button" }
  try { $button.SetFocus() } catch {}
  try { [Microsoft.VisualBasic.Interaction]::AppActivate($app.Id) } catch {}
  Start-Sleep -Milliseconds 800
  foreach ($entry in (Read-NewSpeechLines -Path $nvdaLogPath -Offset ([ref]$offset))) {
    Add-Navigation (Match-Identifier $entry.text) "AutomationElement.SetFocus(a11y.button)" "probe window -> a11y.button"
  }

  if (([MouiReaderKeys]::GetKeyState(0x90) -band 1) -ne 0) {
    Send-Key 0x90 0x45
    Start-Sleep -Milliseconds 800
    Write-Status "NUMLOCK=off"
  } else {
    Write-Status "NUMLOCK=already-off"
  }

  $navigable = @(
    "a11y.button", "a11y.checkbox", "a11y.slider", "a11y.textfield",
    "a11y.tree", "a11y.grid", "a11y.scroll", "a11y.status",
    "a11y.alert", "a11y.image"
  )
  for ($step = 0; $step -lt 42; $step += 1) {
    Send-NvdaNumpad3
    Start-Sleep -Milliseconds 280
    foreach ($entry in (Read-NewSpeechLines -Path $nvdaLogPath -Offset ([ref]$offset))) {
      Add-Navigation (Match-Identifier $entry.text) "NVDA+numpad3" "flattened object navigation step $($step + 1)"
    }
    $missing = @($navigable | Where-Object { -not $recorded.ContainsKey($_) })
    if ($missing.Count -eq 0 -and $null -ne $separatorSpoken) { break }
  }
  Write-Status ("NAV_COUNT=" + $navigation.Count)

  # The dialog is a separate top-level window and is reached by invoking the button.
  $dialog = $null
  try {
    $invoke = $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $invoke.Invoke()
  } catch {
    Write-Status ("DIALOG_INVOKE_ERROR=" + $_.Exception.Message)
  }
  Start-Sleep -Seconds 2
  $allWindows = $desktop.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
  for ($i = 0; $i -lt $allWindows.Count; $i += 1) {
    try {
      if ($allWindows[$i].Current.AutomationId -eq "a11y.dialog") { $dialog = $allWindows[$i]; break }
    } catch {}
  }
  if ($null -ne $dialog) {
    try { $dialog.SetFocus() } catch {}
    Start-Sleep -Milliseconds 800
  }
  foreach ($entry in (Read-NewSpeechLines -Path $nvdaLogPath -Offset ([ref]$offset))) {
    Add-Navigation (Match-Identifier $entry.text) "InvokePattern.Invoke(a11y.button)+AutomationElement.SetFocus(a11y.dialog)" "probe window -> a11y.dialog"
  }
  if ($null -ne $dialog) {
    try {
      $windowPattern = $dialog.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern)
      $windowPattern.Close()
    } catch {
      Write-Status ("DIALOG_CLOSE_ERROR=" + $_.Exception.Message)
    }
  }
  Start-Sleep -Seconds 1
  foreach ($entry in (Read-NewSpeechLines -Path $nvdaLogPath -Offset ([ref]$offset))) {
    Add-Navigation (Match-Identifier $entry.text) "NVDA-live-region" "dialog -> probe live region"
  }

  $nvdaRunningAtEnd = -not $nvda.HasExited
  $q = Start-Process -FilePath $nvdaExe -ArgumentList @("-q") -PassThru -Wait
  Write-Status ("NVDA_QUIT=" + $q.ExitCode)
  Start-Sleep -Seconds 2
  $sessionEnd = [DateTime]::UtcNow
  try { $app.Kill() } catch {}

  $language = "unknown"
  if (Test-Path -LiteralPath $nvdaLogPath) {
    $langLine = Select-String -LiteralPath $nvdaLogPath -Pattern "LangChangeCommand \('([^']+)'\)" `
      -AllMatches | Select-Object -First 1
    if ($null -ne $langLine) {
      $language = $langLine.Matches[0].Groups[1].Value.Replace("_", "-")
    }
  }

  $architecture = if ([Environment]::Is64BitOperatingSystem) { "x86_64" } else { "x86" }
  $session = [ordered]@{
    runId = $RunId
    host = $hostName
    os = "Windows " + $build
    windowsBuild = $build
    architecture = $architecture
    session = $sessionId
    interactive = [Environment]::UserInteractive
    user = $user
    localDate = $localDate
    localUtcOffsetMinutes = $localUtcOffsetMinutes
    startedAt = $sessionStart.ToString("o")
    endedAt = $sessionEnd.ToString("o")
    command = "powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-screenreader-evidence.ps1 -RunId $RunId -TimeoutMs $TimeoutMs"
    driveMethod = "uia-focus-plus-invoke-plus-nvda-object-navigation"
    nvda = [ordered]@{
      installed = $true
      exePath = $nvdaExe
      installPath = $nvdaRoot
      version = $nvdaVersion
      pid = $nvda.Id
      language = $language
      logPath = $nvdaLogPath
      runningAtBegin = $nvdaRunningAtBegin
      runningAtEnd = $nvdaRunningAtEnd
    }
    app = [ordered]@{
      pid = $app.Id
      exePath = $exe
      route = "showcase/accessibility-probe"
    }
    l2ManifestPath = $l2Manifest
    navigation = @($navigation)
    separatorObserved = ($null -ne $separatorSpoken)
  }
  $sessionJson = $session | ConvertTo-Json -Depth 8
  [System.IO.File]::WriteAllText($sessionPath, $sessionJson,
    (New-Object System.Text.UTF8Encoding($false)))
  Write-Status ("SESSION_FILE=" + $sessionPath)

  $recordArgs = @(
    (Join-Path $RepoRoot "scripts\record-windows-screenreader-evidence.mjs"),
    "--record",
    "--session", $sessionPath,
    "--nvda-log", $nvdaLogPath,
    "--l2-manifest", $l2Manifest,
    "--manifest", $ManifestPath,
    "--command", $session.command,
    "--require-passed"
  )
  if ($AllowDirty) { $recordArgs += "--allow-dirty" }
  $recordExit = Invoke-CapturedProcess "node" $recordArgs $recordLog
  Write-Status ("RECORD_EXIT=" + $recordExit)
  if (Test-Path -LiteralPath $ManifestPath) {
    $manifestHash = (Get-FileHash -LiteralPath $ManifestPath -Algorithm SHA256).Hash
    Write-Status ("MANIFEST=" + $ManifestPath)
    Write-Status ("MANIFEST_SHA256=" + $manifestHash)
  }
  if ($recordExit -ne 0 -or $l2Exit -ne 0) { $exitCode = 1 }
} catch {
  Write-Status ("FATAL=" + $_.Exception.Message)
  $exitCode = 1
  try {
    & node (Join-Path $RepoRoot "scripts\record-windows-screenreader-evidence.mjs") `
      --write-blocked --session $sessionPath --nvda-log $nvdaLogPath `
      --l2-manifest $l2Manifest --manifest $ManifestPath `
      --command "powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-screenreader-evidence.ps1 -RunId $RunId"
  } catch {}
} finally {
  if ($null -ne $nvda) { try { $nvda.Kill() } catch {} }
  if ($null -ne $app) { try { $app.Kill() } catch {} }
  Write-Status ("EXIT=" + $exitCode)
  Write-Status "DONE"
}
if ($exitCode -ne 0) { exit $exitCode }
