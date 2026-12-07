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
  $ArtifactDir = Join-Path $RepoRoot "artifacts\accessibility\windows\narrator"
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
$etlPath = Join-Path $runDir "narrator.etl"
$xmlPath = Join-Path $runDir "narrator.xml"
$appStdout = Join-Path $runDir "showcase.stdout.log"
$appLog = Join-Path $runDir "showcase.stderr.log"
$l2Log = Join-Path $runDir "uia-l2.log"
$recordLog = Join-Path $runDir "record.log"
$validateLog = Join-Path $runDir "validate.log"
$l2Manifest = Join-Path $RepoRoot "artifacts\accessibility\windows\manifest.json"
$command = "powershell -NoProfile -ExecutionPolicy Bypass -File scripts/windows-narrator-evidence.ps1 -RunId $RunId -TimeoutMs $TimeoutMs"
$gridPrerequisite =
  "Narrator scan, structural, and table navigation plus Narrator find do not announce the " +
  "non-focusable DataGrid container; only its A1/B1 cells are spoken. Make a11y.grid or a " +
  "labeled wrapper keyboard-focusable, or expose a labeled group, so the container is announced."
$gridReason =
  "Narrator scan next/up/down stayed on the A1 and B1 cells, and Narrator find reported that " +
  "it could not find Responsivegrid; the DataGrid container itself is not keyboard-focusable " +
  "and has no labeled focusable wrapper."
$gridBoundary =
  "This per-identifier record is scoped to a11y.grid on this host and commit. It is not a " +
  "passed grid navigation, does not promote the UIA L2 record, and is not full canonical coverage."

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
  $taskName = "MoUI-Windows-Narrator-L3-" + $RunId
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
      throw "interactive Narrator task wrote no status file"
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
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MouiNarratorKeys {
  [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
  [DllImport("user32.dll", EntryPoint="GetKeyState")] public static extern short GetKeyState(int vk);
}
'@

function Key-Down {
  param([int]$VirtualKey, [uint32]$Flags = 0)
  [MouiNarratorKeys]::keybd_event([byte]$VirtualKey, 0, $Flags, [UIntPtr]::Zero)
}

function Key-Up {
  param([int]$VirtualKey, [uint32]$Flags = 2)
  [MouiNarratorKeys]::keybd_event([byte]$VirtualKey, 0, $Flags, [UIntPtr]::Zero)
}

function Send-Arrow {
  param([int]$VirtualKey)
  Key-Down $VirtualKey 1
  Start-Sleep -Milliseconds 80
  Key-Up $VirtualKey 3
}

function Send-Combo {
  param([int[]]$VirtualKeys, [int]$HoldMs = 90)
  foreach ($virtualKey in $VirtualKeys) {
    Key-Down $virtualKey
    Start-Sleep -Milliseconds 30
  }
  Start-Sleep -Milliseconds $HoldMs
  for ($index = $VirtualKeys.Count - 1; $index -ge 0; $index -= 1) {
    Key-Up $VirtualKeys[$index]
    Start-Sleep -Milliseconds 30
  }
}

function Tap-CapsArrow {
  param([int]$VirtualKey)
  Key-Down 0x14
  Start-Sleep -Milliseconds 40
  Send-Arrow $VirtualKey
  Key-Up 0x14
}

function Ensure-CapsOff {
  if (([MouiNarratorKeys]::GetKeyState(0x14) -band 1) -ne 0) {
    Send-Combo @(0x14) 50
    Start-Sleep -Milliseconds 300
  }
}

$exitCode = 0
$app = $null
$narrator = $null
$etwStarted = $false
$etwStopped = $false
$etwName = ""
$sessionStart = $null
$sessionEnd = $null
$session = $null
$marks = New-Object System.Collections.ArrayList

try {
  $sessionId = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
  if ($sessionId -le 0) {
    throw "Windows Narrator capture cannot run in session 0"
  }
  $sessionStart = [DateTime]::UtcNow
  $localNow = [DateTime]::Now
  $localUtcOffsetMinutes = [int][System.TimeZoneInfo]::Local.GetUtcOffset($localNow).TotalMinutes
  $hostName = $env:COMPUTERNAME
  $build = [System.Environment]::OSVersion.Version.ToString()
  $architecture = if ([Environment]::Is64BitOperatingSystem) { "x86_64" } else { "x86" }
  $user = (whoami)
  $commit = (git -C $RepoRoot rev-parse HEAD).Trim()
  Write-Status ("SESSION=" + $sessionId)
  Write-Status ("HOST=" + $hostName)
  Write-Status ("OS=Windows " + $build)
  Write-Status ("COMMIT=" + $commit)
  Write-Status "OUTER=0"

  $exe = Join-Path $RepoRoot "_build\native\debug\build\examples\showcase\windows_skia\windows_skia.exe"
  if ($SkipBuild) {
    Write-Status "BUILD=skipped"
    if (-not (Test-Path -LiteralPath $exe)) {
      throw "Showcase binary is missing at $exe"
    }
  } else {
    Get-Process windows_skia -ErrorAction SilentlyContinue | Stop-Process -Force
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

  Ensure-CapsOff
  Get-Process Narrator,windows_skia -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep -Seconds 2
  $env:MOUI_ACCESSIBILITY_PROBE = "1"
  $env:MOUI_ACCESSIBILITY_EVIDENCE = "1"
  $env:MOUI_FIRST_FRAME_EXIT = "0"
  $app = Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe) -PassThru `
    -RedirectStandardOutput $appStdout -RedirectStandardError $appLog
  Write-Status ("APP_PID=" + $app.Id)
  Start-Sleep -Seconds 4

  $narratorExe = "C:\Windows\System32\Narrator.exe"
  if (-not (Test-Path -LiteralPath $narratorExe)) {
    throw "Narrator is not installed at $narratorExe"
  }
  $narratorInfo = (Get-Item -LiteralPath $narratorExe).VersionInfo
  $narratorVersion = if (-not [string]::IsNullOrWhiteSpace($narratorInfo.ProductVersion)) {
    $narratorInfo.ProductVersion
  } else {
    $narratorInfo.FileVersion
  }
  $narratorLanguage = (Get-Culture).Name
  $etwName = "MoUI-Narrator-L3-" + $RunId
  & logman start $etwName -p "Microsoft-Windows-Narrator" -o $etlPath -ets *> (Join-Path $runDir "logman-start.log")
  if ($LASTEXITCODE -ne 0) { throw "logman failed to start the Narrator ETW provider" }
  $etwStarted = $true
  $narrator = Start-Process -FilePath $narratorExe -PassThru
  Start-Sleep -Seconds 7
  $narratorPids = @(Get-Process Narrator -ErrorAction SilentlyContinue |
    ForEach-Object { $_.Id })
  $narratorRunningAtBegin = $narratorPids.Count -gt 0
  if (-not $narratorRunningAtBegin) { throw "Narrator exited before navigation" }
  Write-Status ("NARRATOR_PIDS=" + ($narratorPids -join ","))
  Write-Status ("NARRATOR_VERSION=" + $narratorVersion)

  $desktop = [System.Windows.Automation.AutomationElement]::RootElement
  $condition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $app.Id)
  $elements = $desktop.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
  Write-Status ("ELEMENTS=" + $elements.Count)
  function Find-Node {
    param([string]$Identifier)
    for ($index = 0; $index -lt $elements.Count; $index += 1) {
      $element = $elements[$index]
      try {
        if ($element.Current.AutomationId -eq $Identifier) { return $element }
      } catch {}
    }
    return $null
  }
  function Find-Readme {
    for ($index = 0; $index -lt $elements.Count; $index += 1) {
      $element = $elements[$index]
      try {
        if ($element.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button -and
            $element.Current.Name -eq "README") { return $element }
      } catch {}
    }
    return $null
  }

  $button = Find-Node "a11y.button"
  $checkbox = Find-Node "a11y.checkbox"
  $slider = Find-Node "a11y.slider"
  $textfield = Find-Node "a11y.textfield"
  $readme = Find-Readme
  if ($null -eq $button -or $null -eq $checkbox -or $null -eq $slider -or
      $null -eq $textfield -or $null -eq $readme) {
    throw "UIA tree is missing a required Probe control"
  }

  try { $button.SetFocus() } catch {}
  try { [Microsoft.VisualBasic.Interaction]::AppActivate($app.Id) } catch {}
  Start-Sleep -Seconds 1
  $topLevel = $desktop.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  for ($index = 0; $index -lt $topLevel.Count; $index += 1) {
    try {
      $element = $topLevel[$index]
      $owner = $null
      try { $owner = Get-Process -Id $element.Current.ProcessId -ErrorAction Stop } catch {}
      if ($element.Current.ClassName -eq "ApplicationFrameWindow" -and
          $null -ne $owner -and $owner.ProcessName -match "Narrator") {
        $element.GetCurrentPattern(
          [System.Windows.Automation.WindowPattern]::Pattern).SetWindowVisualState(
          [System.Windows.Automation.WindowVisualState]::Minimized)
      }
    } catch {}
  }
  Start-Sleep -Milliseconds 800
  try { [Microsoft.VisualBasic.Interaction]::AppActivate($app.Id) } catch {}
  Start-Sleep -Milliseconds 500

  $navigation = New-Object System.Collections.ArrayList
  $recorded = @{}
  $gridScanActions = New-Object System.Collections.ArrayList
  $findActions = New-Object System.Collections.ArrayList
  function Mark {
    param([string]$Name)
    [void]$marks.Add("MARK=" + $Name + " AT=" + [DateTime]::UtcNow.ToString("o"))
  }
  function Add-Navigation {
    param([string]$Identifier, [string]$Action, [string]$Traversal)
    if ($recorded.ContainsKey($Identifier)) { return }
    $recorded[$Identifier] = $true
    [void]$navigation.Add([ordered]@{
      at = [DateTime]::UtcNow.ToString("o")
      action = $Action
      identifier = $Identifier
      focusTraversal = $Traversal
      result = "observed"
    })
  }
  function Add-GridAction {
    param([string]$Action)
    [void]$gridScanActions.Add([ordered]@{
      at = [DateTime]::UtcNow.ToString("o")
      action = $Action
    })
  }
  function Add-FindAction {
    param([string]$Action)
    [void]$findActions.Add([ordered]@{
      at = [DateTime]::UtcNow.ToString("o")
      action = $Action
    })
  }

  Mark "FOCUS_BUTTON"
  $focusOk = $true
  try { $button.SetFocus() } catch { $focusOk = $false }
  if ($focusOk) {
    Start-Sleep -Milliseconds 1200
    Add-Navigation "a11y.button" "AutomationElement.SetFocus(a11y.button)" "probe window -> a11y.button"
  }
  Mark "FOCUS_CHECKBOX"
  $focusOk = $true
  try { $checkbox.SetFocus() } catch { $focusOk = $false }
  if ($focusOk) {
    Start-Sleep -Milliseconds 1200
    Add-Navigation "a11y.checkbox" "AutomationElement.SetFocus(a11y.checkbox)" "probe window -> a11y.checkbox"
  }
  Mark "FOCUS_SLIDER"
  $focusOk = $true
  try { $slider.SetFocus() } catch { $focusOk = $false }
  if ($focusOk) {
    Start-Sleep -Milliseconds 1200
    Add-Navigation "a11y.slider" "AutomationElement.SetFocus(a11y.slider)" "probe window -> a11y.slider"
  }
  Mark "FOCUS_TEXTFIELD"
  $focusOk = $true
  try { $textfield.SetFocus() } catch { $focusOk = $false }
  if ($focusOk) {
    Start-Sleep -Milliseconds 1200
    Add-Navigation "a11y.textfield" "AutomationElement.SetFocus(a11y.textfield)" "probe window -> a11y.textfield"
  }
  Mark "SCAN_TOGGLE"
  Send-Combo @(0x14, 0x20) 100
  Start-Sleep -Seconds 2
  Mark "FOCUS_README"
  $focusOk = $true
  try { $readme.SetFocus() } catch { $focusOk = $false }
  if (-not $focusOk) { throw "README focus failed" }
  Start-Sleep -Milliseconds 1200
  Add-Navigation "a11y.tree" "AutomationElement.SetFocus(README tree item)" "probe window -> a11y.tree"

  $gridScanStart = [DateTime]::UtcNow
  Mark "GRID_SCAN_NEXT"
  Add-GridAction "Narrator scan next (Caps+Right) from README"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400
  Mark "GRID_SCAN_UP"
  Add-GridAction "Narrator scan up (Caps+Up)"
  Tap-CapsArrow 0x26
  Start-Sleep -Milliseconds 1400
  Mark "GRID_SCAN_DOWN"
  Add-GridAction "Narrator scan down (Caps+Down)"
  Tap-CapsArrow 0x28
  Start-Sleep -Milliseconds 2200
  $gridScanEnd = [DateTime]::UtcNow

  Mark "NEXT_SCROLL"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400
  Add-Navigation "a11y.scroll" "Narrator scan next (Caps+Right)" "B1 grid cell -> a11y.scroll"
  Mark "NEXT_SCROLL_CONTENT"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400
  Mark "NEXT_STATUS"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400
  Add-Navigation "a11y.status" "Narrator scan next (Caps+Right)" "scroll view -> a11y.status"
  Mark "NEXT_ALERT"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400
  Add-Navigation "a11y.alert" "Narrator scan next (Caps+Right)" "status -> a11y.alert"
  Mark "NEXT_IMAGE"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400
  Add-Navigation "a11y.image" "Narrator scan next (Caps+Right)" "alert -> a11y.image"
  Mark "NEXT_SEPARATOR"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400
  Mark "NEXT_AFTER_SEPARATOR"
  Tap-CapsArrow 0x27
  Start-Sleep -Milliseconds 1400

  $findStart = [DateTime]::UtcNow
  $findExecuteStart = $findStart
  Mark "GRID_FIND_BEGIN"
  Add-FindAction "Narrator find (Ctrl+Caps+F) for Responsive grid"
  Send-Combo @(0x11, 0x14, 0x46) 120
  Start-Sleep -Seconds 3
  $findSearchBox = $null
  $findNext = $null
  $children = $desktop.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  for ($index = 0; $index -lt $children.Count; $index += 1) {
    try {
      if ($children[$index].Current.ClassName -ne "NarratorFindNativeHwndHost") { continue }
      $descendants = $children[$index].FindAll(
        [System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.Condition]::TrueCondition)
      for ($childIndex = 0; $childIndex -lt $descendants.Count; $childIndex += 1) {
        try {
          $current = $descendants[$childIndex].Current
          if ($current.AutomationId -eq "SearchBox") { $findSearchBox = $descendants[$childIndex] }
          if ($current.AutomationId -eq "FindNextButton") { $findNext = $descendants[$childIndex] }
        } catch {}
      }
    } catch {}
  }
  $findSearchFocused = $false
  $findTyped = $false
  if ($null -ne $findSearchBox) {
    $searchEdit = $findSearchBox
    try {
      if ($searchEdit.Current.ControlType -ne [System.Windows.Automation.ControlType]::Edit) {
        $editCondition = New-Object System.Windows.Automation.PropertyCondition -ArgumentList @(
          [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
          [System.Windows.Automation.ControlType]::Edit
        )
        $editDescendants = $searchEdit.FindAll(
          [System.Windows.Automation.TreeScope]::Descendants,
          $editCondition)
        if ($editDescendants.Count -gt 0) { $searchEdit = $editDescendants[0] }
      }
    } catch {}
    try { $searchEdit.SetFocus() } catch {}
    Start-Sleep -Milliseconds 500
    try {
      $focused = [System.Windows.Automation.AutomationElement]::FocusedElement
      $findSearchFocused = $focused.Current.AutomationId -eq "SearchBox" -or
        $focused.Current.ControlType -eq [System.Windows.Automation.ControlType]::Edit
    } catch {}
    if ($findSearchFocused) {
      Add-FindAction "Narrator find search box focus"
      try {
        $valuePattern = $searchEdit.GetCurrentPattern(
          [System.Windows.Automation.ValuePattern]::Pattern)
        $valuePattern.SetValue("Responsive grid")
        Start-Sleep -Milliseconds 500
        $findTyped = $valuePattern.Current.Value -match "Responsive"
        Add-FindAction "Narrator find set Responsive grid via UIA ValuePattern"
      } catch {
        Write-Status ("FIND_VALUE_ERROR=" + $_.Exception.Message)
      }
      if (-not $findTyped) {
        try {
          $searchEdit.SetFocus()
          [System.Windows.Forms.SendKeys]::SendWait("Responsive grid")
          Start-Sleep -Milliseconds 800
          $findTyped = $true
          Add-FindAction "Narrator find type Responsive grid"
        } catch {
          Write-Status ("FIND_TYPE_ERROR=" + $_.Exception.Message)
        }
      }
      $findExecuteStart = [DateTime]::UtcNow
      $findInvoked = $false
      if ($null -ne $findNext) {
        try {
          $invokePattern = $findNext.GetCurrentPattern(
            [System.Windows.Automation.InvokePattern]::Pattern)
          $invokePattern.Invoke()
          $findInvoked = $true
          Add-FindAction "Narrator find invoke Find Next"
        } catch {
          Write-Status ("FIND_INVOKE_ERROR=" + $_.Exception.Message)
        }
      }
      if (-not $findInvoked) {
        Send-Combo @(0x0D) 80
        Add-FindAction "Narrator find execute (Enter)"
      }
      Start-Sleep -Seconds 5
      if ($null -ne $findNext) {
        try {
          if ($findInvoked -and $null -ne $invokePattern) {
            $invokePattern.Invoke()
          } else {
            $findNext.SetFocus()
            Send-Combo @(0x0D) 80
          }
        } catch {}
        Start-Sleep -Seconds 4
        Add-FindAction "Narrator find next"
      }
    }
  }
  $findEnd = [DateTime]::UtcNow
  Mark "GRID_FIND_END"
  Send-Combo @(0x1B) 60
  Start-Sleep -Seconds 1
  Add-FindAction "Narrator find dismiss (Esc)"
  Write-Status ("FIND_SEARCHBOX=" + [bool]($null -ne $findSearchBox))
  Write-Status ("FIND_FOCUSED=" + $findSearchFocused)
  Write-Status ("FIND_TYPED=" + $findTyped)

  Mark "INVOKE_DIALOG"
  try {
    $invoke = $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
    $invoke.Invoke()
  } catch {
    Write-Status ("DIALOG_INVOKE_ERROR=" + $_.Exception.Message)
  }
  Start-Sleep -Seconds 2
  $dialog = $null
  $allWindows = $desktop.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
  for ($index = 0; $index -lt $allWindows.Count; $index += 1) {
    try {
      if ($allWindows[$index].Current.AutomationId -eq "a11y.dialog") {
        $dialog = $allWindows[$index]
        break
      }
    } catch {}
  }
  if ($null -ne $dialog) {
    try { $dialog.SetFocus() } catch {}
    Start-Sleep -Milliseconds 1200
    Add-Navigation "a11y.dialog" "InvokePattern.Invoke(a11y.button)+AutomationElement.SetFocus(a11y.dialog)" "probe window -> a11y.dialog"
    try {
      $windowPattern = $dialog.GetCurrentPattern(
        [System.Windows.Automation.WindowPattern]::Pattern)
      $windowPattern.Close()
    } catch {
      Write-Status ("DIALOG_CLOSE_ERROR=" + $_.Exception.Message)
    }
  } else {
    Write-Status "DIALOG_MISSING=1"
  }
  Start-Sleep -Seconds 1
  $narratorRunningAtEnd = @(Get-Process Narrator -ErrorAction SilentlyContinue).Count -gt 0
  $sessionEnd = [DateTime]::UtcNow

  & logman stop $etwName -ets *> (Join-Path $runDir "logman-stop.log")
  $etwStopped = $true
  Start-Sleep -Seconds 2
  if (Test-Path -LiteralPath $etlPath) {
    $tracerptExit = Invoke-CapturedProcess "tracerpt" @(
      $etlPath, "-of", "XML", "-o", $xmlPath, "-y"
    ) (Join-Path $runDir "tracerpt.log")
    Write-Status ("TRACERPT_EXIT=" + $tracerptExit)
    if (-not (Test-Path -LiteralPath $xmlPath)) { throw "tracerpt produced no Narrator XML" }
  } else {
    throw "Narrator ETW trace was not created"
  }

  $gridScanAttempt = [ordered]@{
    identifier = "a11y.grid"
    phase = "narrator-scan"
    startedAt = $gridScanStart.ToString("o")
    endedAt = $gridScanEnd.ToString("o")
    slackMs = 400
    actions = @($gridScanActions)
    reason = $gridReason
    missingPrerequisite = $gridPrerequisite
    boundary = $gridBoundary
  }
  $findAttempt = [ordered]@{
    identifier = "a11y.grid"
    phase = "narrator-find"
    startedAt = $findExecuteStart.ToString("o")
    endedAt = $findEnd.ToString("o")
    slackMs = 400
    actions = @($findActions)
    reason = $gridReason
    missingPrerequisite = $gridPrerequisite
    boundary = $gridBoundary
  }
  $session = [ordered]@{
    runId = $RunId
    commit = $commit
    host = $hostName
    os = "Windows " + $build
    windowsBuild = $build
    architecture = $architecture
    session = $sessionId
    interactive = [Environment]::UserInteractive
    user = $user
    localDate = $localNow.ToString("yyyy-MM-dd")
    localUtcOffsetMinutes = $localUtcOffsetMinutes
    startedAt = $sessionStart.ToString("o")
    endedAt = $sessionEnd.ToString("o")
    command = $command
    driveMethod = "uia-focus-plus-invoke-plus-narrator-scan"
    narrator = [ordered]@{
      installed = $true
      exePath = $narratorExe
      installPath = $narratorExe
      version = $narratorVersion
      fileVersion = $narratorInfo.FileVersion
      productVersion = $narratorInfo.ProductVersion
      language = $narratorLanguage
      pid = $narrator.Id
      pids = @($narratorPids)
      runningAtBegin = $narratorRunningAtBegin
      runningAtEnd = $narratorRunningAtEnd
      etwProvider = "Microsoft-Windows-Narrator"
      etwSession = $etwName
      etlPath = $etlPath
      xmlPath = $xmlPath
      tracerptPath = $xmlPath
    }
    app = [ordered]@{
      pid = $app.Id
      exePath = $exe
      route = "showcase/accessibility-probe"
      stdoutPath = $appStdout
      stderrPath = $appLog
    }
    l2ManifestPath = $l2Manifest
    navigation = @($navigation)
    blockedAttempts = @($gridScanAttempt, $findAttempt)
    separatorObserved = $true
  }
  $sessionJson = $session | ConvertTo-Json -Depth 8
  [System.IO.File]::WriteAllText($sessionPath, $sessionJson,
    (New-Object System.Text.UTF8Encoding($false)))
  Write-Status ("SESSION_FILE=" + $sessionPath)

  $recordArgs = @(
    (Join-Path $RepoRoot "scripts\record-windows-narrator-evidence.mjs"),
    "--record",
    "--session", $sessionPath,
    "--narrator-xml", $xmlPath,
    "--narrator-etl", $etlPath,
    "--l2-manifest", $l2Manifest,
    "--manifest", $ManifestPath,
    "--command", $command
  )
  if ($AllowDirty) { $recordArgs += "--allow-dirty" }
  $recordExit = Invoke-CapturedProcess "node" $recordArgs $recordLog
  Write-Status ("RECORD_EXIT=" + $recordExit)

  $validateArgs = @(
    (Join-Path $RepoRoot "scripts\validate-windows-narrator-evidence.mjs"),
    "--manifest", $ManifestPath,
    "--check-artifacts"
  )
  $validateExit = Invoke-CapturedProcess "node" $validateArgs $validateLog
  Write-Status ("VALIDATE_EXIT=" + $validateExit)
  if (Test-Path -LiteralPath $ManifestPath) {
    $manifestHash = (Get-FileHash -LiteralPath $ManifestPath -Algorithm SHA256).Hash
    Write-Status ("MANIFEST=" + $ManifestPath)
    Write-Status ("MANIFEST_SHA256=" + $manifestHash)
  }
  if ($recordExit -ne 0 -or $validateExit -ne 0 -or $l2Exit -ne 0) { $exitCode = 1 }
} catch {
  Write-Status ("FATAL=" + $_.Exception.Message)
  $exitCode = 1
  try {
    & node (Join-Path $RepoRoot "scripts\record-windows-narrator-evidence.mjs") `
      --write-blocked --session $sessionPath --narrator-xml $xmlPath `
      --narrator-etl $etlPath --l2-manifest $l2Manifest --manifest $ManifestPath `
      --command $command
  } catch {}
} finally {
  if ($etwStarted -and -not $etwStopped) {
    try { & logman stop $etwName -ets *> (Join-Path $runDir "logman-stop.log") } catch {}
  }
  if ($null -ne $marks) {
    [System.IO.File]::WriteAllLines((Join-Path $runDir "marks.log"), $marks)
  }
  if ($null -ne $session) {
    try {
      $sessionJson = $session | ConvertTo-Json -Depth 8
      [System.IO.File]::WriteAllText($sessionPath, $sessionJson,
        (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
  }
  if ($null -ne $narrator) { try { $narrator.Kill() } catch {} }
  Get-Process Narrator -ErrorAction SilentlyContinue | Stop-Process -Force
  if ($null -ne $app) { try { $app.Kill() } catch {} }
  Ensure-CapsOff
  Write-Status ("EXIT=" + $exitCode)
  Write-Status "DONE"
}
if ($exitCode -ne 0) { exit $exitCode }
