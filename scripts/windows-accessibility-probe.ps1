[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [int]$ProcessId,
  [string]$OutFile = "",
  [int]$TimeoutMs = 30000,
  [string]$ProbeContract = ""
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$script:startedAt = [DateTime]::UtcNow
$script:actions = New-Object System.Collections.ArrayList
$script:keyboardFocus = New-Object System.Collections.ArrayList
$script:accessibilityFocus = New-Object System.Collections.ArrayList
$script:uiaEvents = New-Object System.Collections.ArrayList
$script:failures = New-Object System.Collections.ArrayList
$script:eventRecorderReady = $false
$script:desktopRoot = $null
$script:root = $null
$script:initialTree = $null
$script:finalTree = $null
$script:dialogObservation = $null
$script:canonicalNodes = @{}
$script:session = $null
$script:user = $null
$script:interactive = $false

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($ProbeContract)) {
  $ProbeContract = Join-Path $repoRoot "checks\accessibility-probe.json"
}
if ([string]::IsNullOrWhiteSpace($OutFile)) {
  $OutFile = Join-Path $repoRoot "artifacts\accessibility\windows\uia-probe.json"
}

function Add-Failure {
  param([string]$Message)
  [void]$script:failures.Add($Message)
}

function Initialize-EventRecorder {
  Add-Type -ReferencedAssemblies @(
    [System.Windows.Automation.AutomationElement].Assembly.Location,
    [System.Windows.Automation.AutomationEvent].Assembly.Location
  ) -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Windows.Automation;

public static class MouiUiaEventRecorder {
  sealed class Subscription {
    public AutomationEvent EventId;
    public AutomationElement Element;
    public AutomationEventHandler Handler;
  }

  static readonly object Gate = new object();
  static readonly List<string> Events = new List<string>();
  static readonly List<AutomationEventHandler> Handlers = new List<AutomationEventHandler>();
  static readonly List<AutomationFocusChangedEventHandler> FocusHandlers = new List<AutomationFocusChangedEventHandler>();
  static readonly List<Subscription> Subscriptions = new List<Subscription>();
  static int ProcessId;

  static void Record(object senderObject, string source, string eventName) {
    try {
      AutomationElement sender = (AutomationElement)senderObject;
      int pid = 0;
      string id = "";
      string name = "";
      string controlType = "";
      try { pid = (int)sender.GetCurrentPropertyValue(AutomationElement.ProcessIdProperty); } catch {}
      if (pid != 0 && pid != ProcessId) return;
      try { id = (string)sender.GetCurrentPropertyValue(AutomationElement.AutomationIdProperty); } catch {}
      try { name = (string)sender.GetCurrentPropertyValue(AutomationElement.NameProperty); } catch {}
      try { controlType = sender.Current.ControlType.ProgrammaticName; } catch {}
      lock (Gate) {
        Events.Add(string.Join("\u001f", new string[] {
          source,
          eventName,
          pid.ToString(CultureInfo.InvariantCulture),
          id,
          name,
          controlType,
          DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture)
        }));
      }
    } catch {}
  }

  public static void Subscribe(AutomationElement element, int processId, AutomationEvent eventId, string source) {
    ProcessId = processId;
    AutomationEventHandler handler = delegate(object senderObject, AutomationEventArgs args) {
      string eventName = "";
      try { eventName = args.EventId.ProgrammaticName; } catch {}
      Record(senderObject, source, eventName);
    };
    Automation.AddAutomationEventHandler(eventId, element, TreeScope.Subtree, handler);
    Handlers.Add(handler);
    Subscriptions.Add(new Subscription { EventId = eventId, Element = element, Handler = handler });
  }

  public static void SubscribeFocus(int processId) {
    ProcessId = processId;
    AutomationFocusChangedEventHandler handler = delegate(object senderObject, AutomationFocusChangedEventArgs args) {
      Record(senderObject, "focus", "AutomationFocusChanged");
    };
    Automation.AddAutomationFocusChangedEventHandler(handler);
    FocusHandlers.Add(handler);
  }

  public static string[] Drain() {
    lock (Gate) {
      string[] result = Events.ToArray();
      Events.Clear();
      return result;
    }
  }

  public static void Dispose() {
    foreach (Subscription subscription in Subscriptions) {
      try {
        Automation.RemoveAutomationEventHandler(
          subscription.EventId,
          subscription.Element,
          subscription.Handler
        );
      } catch {}
    }
    Subscriptions.Clear();
    Handlers.Clear();
    foreach (AutomationFocusChangedEventHandler handler in FocusHandlers) {
      try { Automation.RemoveAutomationFocusChangedEventHandler(handler); } catch {}
    }
    FocusHandlers.Clear();
  }
}
'@
  $script:eventRecorderReady = $true
}

function Get-Prop {
  param($Element, $Property)
  if ($null -eq $Element) { return $null }
  try { return $Element.GetCurrentPropertyValue($Property) } catch { return $null }
}

function Get-StringProp {
  param($Element, $Property)
  $value = Get-Prop $Element $Property
  if ($null -eq $value) { return $null }
  return [string]$value
}

function Get-BoolProp {
  param($Element, $Property)
  $value = Get-Prop $Element $Property
  if ($null -eq $value) { return $null }
  return [bool]$value
}

function Get-Pattern {
  param($Element, $Pattern)
  if ($null -eq $Element) { return $null }
  try {
    $resolvedPattern = $null
    if ($Element.TryGetCurrentPattern($Pattern, [ref]$resolvedPattern)) {
      return $resolvedPattern
    }
  } catch {
    return $null
  }
  return $null
}

function Get-PatternNames {
  param($Element)
  if ($null -eq $Element) { return @() }
  try {
    return @($Element.GetSupportedPatterns() | ForEach-Object { $_.ProgrammaticName })
  } catch {
    return @()
  }
}

function Get-ControlTypeName {
  param($Element)
  try { return $Element.Current.ControlType.ProgrammaticName } catch { return "unknown" }
}

function Get-AutomationId {
  param($Element)
  return Get-StringProp $Element ([System.Windows.Automation.AutomationElement]::AutomationIdProperty)
}

function Get-ElementName {
  param($Element)
  return Get-StringProp $Element ([System.Windows.Automation.AutomationElement]::NameProperty)
}

function Get-RelationTarget {
  param($Element)
  if ($null -eq $Element) { return $null }
  return [pscustomobject]@{
    automationId = Get-AutomationId $Element
    name = Get-ElementName $Element
    controlType = Get-ControlTypeName $Element
  }
}

function Get-LiveSetting {
  param($Element)
  try {
    $value = $Element.GetCurrentPropertyValue([System.Windows.Automation.AutomationElement]::LiveSettingProperty)
    if ($null -eq $value) { return "unknown" }
    if ($value -is [System.Windows.Automation.AutomationLiveSetting]) {
      return $value.ToString()
    }
    return [string]$value
  } catch {
    return "unknown"
  }
}

function Get-NodeValue {
  param($Element, $RangePattern, $ValuePattern, $TogglePattern)
  $value = [ordered]@{}
  if ($null -ne $RangePattern) {
    try {
      $value.numeric = [ordered]@{
        current = [double]$RangePattern.Current.Value
        minimum = [double]$RangePattern.Current.Minimum
        maximum = [double]$RangePattern.Current.Maximum
        step = [double]$RangePattern.Current.SmallChange
        readOnly = [bool]$RangePattern.Current.IsReadOnly
      }
    } catch {}
  }
  if ($null -ne $ValuePattern) {
    try {
      $value.text = [string]$ValuePattern.Current.Value
      $value.value = [string]$ValuePattern.Current.Value
      $value.readOnly = [bool]$ValuePattern.Current.IsReadOnly
    } catch {}
  }
  if ($null -ne $TogglePattern) {
    try { $value.toggleState = $TogglePattern.Current.ToggleState.ToString() } catch {}
  }
  return $value
}

function Get-Relations {
  param($Element)
  $relations = [ordered]@{}
  try {
    $parent = [System.Windows.Automation.TreeWalker]::RawViewWalker.GetParent($Element)
    if ($null -ne $parent) { $relations.parent = Get-RelationTarget $parent }
  } catch {}
  $children = @()
  try {
    $child = [System.Windows.Automation.TreeWalker]::RawViewWalker.GetFirstChild($Element)
    while ($null -ne $child) {
      $children += Get-RelationTarget $child
      $child = [System.Windows.Automation.TreeWalker]::RawViewWalker.GetNextSibling($child)
    }
  } catch {}
  $relations.children = $children
  $labelledBy = Get-Prop $Element ([System.Windows.Automation.AutomationElement]::LabeledByProperty)
  if ($null -ne $labelledBy -and $labelledBy -is [System.Windows.Automation.AutomationElement]) {
    $relations.labelledBy = Get-RelationTarget $labelledBy
  }
  $controllerFor = Get-Prop $Element ([System.Windows.Automation.AutomationElement]::ControllerForProperty)
  if ($null -ne $controllerFor) {
    $relations.controllerFor = @(@($controllerFor) | Where-Object { $_ -is [System.Windows.Automation.AutomationElement] } | ForEach-Object { Get-RelationTarget $_ })
  }
  return $relations
}

function Get-ObservedActions {
  param($Id, $Patterns)
  $actions = @()
  foreach ($pattern in $Patterns) {
    if ($pattern -like "InvokePattern*") {
      if ($Id -eq "a11y.textfield") { $actions += "submit" } else { $actions += "activate" }
    }
    if ($pattern -like "TogglePattern*") { $actions += "activate" }
    if ($pattern -like "ValuePattern*") { $actions += "set_text" }
    if ($pattern -like "RangeValuePattern*") { $actions += "set_numeric_value" }
    if ($pattern -like "ExpandCollapsePattern*") { $actions += "expand"; $actions += "collapse" }
    if ($pattern -like "SelectionItemPattern*") { $actions += "select" }
    if ($pattern -like "ScrollPattern*") { $actions += "scroll" }
    if ($pattern -like "WindowPattern*") { $actions += "dismiss" }
  }
  return @($actions | Select-Object -Unique)
}

function Get-NodeDescriptor {
  param($Element, [string]$Id, $ContractActions)
  if ($null -eq $Element) { return $null }
  $controlType = Get-ControlTypeName $Element
  $patterns = Get-PatternNames $Element
  $toggle = Get-Pattern $Element ([System.Windows.Automation.TogglePattern]::Pattern)
  $range = Get-Pattern $Element ([System.Windows.Automation.RangeValuePattern]::Pattern)
  $valuePattern = Get-Pattern $Element ([System.Windows.Automation.ValuePattern]::Pattern)
  $expanded = "unknown"
  $expandPattern = Get-Pattern $Element ([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
  if ($null -ne $expandPattern) {
    try { $expanded = $expandPattern.Current.ExpandCollapseState.ToString() } catch {}
  }
  $selected = $null
  $selection = Get-Pattern $Element ([System.Windows.Automation.SelectionItemPattern]::Pattern)
  if ($null -ne $selection) {
    try { $selected = [bool]$selection.Current.IsSelected } catch {}
  }
  $collection = [ordered]@{}
  try {
    $size = Get-Prop $Element ([System.Windows.Automation.AutomationElement]::SizeOfSetProperty)
    $position = Get-Prop $Element ([System.Windows.Automation.AutomationElement]::PositionInSetProperty)
    if ($null -ne $size) { $collection.sizeOfSet = [int]$size }
    if ($null -ne $position) { $collection.positionInSet = [int]$position }
  } catch {}
  $state = [ordered]@{
    enabled = Get-BoolProp $Element ([System.Windows.Automation.AutomationElement]::IsEnabledProperty)
    offscreen = Get-BoolProp $Element ([System.Windows.Automation.AutomationElement]::IsOffscreenProperty)
    hasKeyboardFocus = Get-BoolProp $Element ([System.Windows.Automation.AutomationElement]::HasKeyboardFocusProperty)
    keyboardFocusable = Get-BoolProp $Element ([System.Windows.Automation.AutomationElement]::IsKeyboardFocusableProperty)
    expanded = $expanded
    selected = $selected
    live = Get-LiveSetting $Element
  }
  if ($null -ne $toggle) {
    try { $state.checked = $toggle.Current.ToggleState.ToString() } catch {}
  }
  $rect = $null
  try {
    $bounds = $Element.Current.BoundingRectangle
    if (-not $bounds.IsEmpty) {
      $rect = [ordered]@{ x = $bounds.X; y = $bounds.Y; width = $bounds.Width; height = $bounds.Height }
    }
  } catch {}
  return [pscustomobject]@{
    id = $Id
    automationId = Get-AutomationId $Element
    name = Get-ElementName $Element
    role = $script:roleById[$Id]
    controlType = $controlType
    className = Get-StringProp $Element ([System.Windows.Automation.AutomationElement]::ClassNameProperty)
    frameworkId = Get-StringProp $Element ([System.Windows.Automation.AutomationElement]::FrameworkIdProperty)
    value = Get-NodeValue $Element $range $valuePattern $toggle
    state = $state
    collection = $collection
    relations = Get-Relations $Element
    patterns = @($patterns)
    actions = @(Get-ObservedActions $Id $patterns)
    declaredActions = @($ContractActions)
    boundingRectangle = $rect
  }
}

function Find-Node {
  param([string]$Id)
  $processCondition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::ProcessIdProperty,
    $ProcessId
  )
  $idCondition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::AutomationIdProperty,
    $Id
  )
  $condition = New-Object System.Windows.Automation.AndCondition(
    $processCondition,
    $idCondition
  )
  try {
    return [System.Windows.Automation.AutomationElement]::RootElement.FindFirst(
      [System.Windows.Automation.TreeScope]::Descendants,
      $condition
    )
  } catch {
    return $null
  }
}

function Wait-Node {
  param([string]$Id, [int]$Milliseconds = $TimeoutMs)
  $deadline = [DateTime]::UtcNow.AddMilliseconds($Milliseconds)
  do {
    $element = Find-Node $Id
    if ($null -ne $element) { return $element }
    Start-Sleep -Milliseconds 120
  } while ([DateTime]::UtcNow -lt $deadline)
  return $null
}

function Wait-MissingNode {
  param([string]$Id, [int]$Milliseconds = $TimeoutMs)
  $deadline = [DateTime]::UtcNow.AddMilliseconds($Milliseconds)
  do {
    if ($null -eq (Find-Node $Id)) { return $true }
    Start-Sleep -Milliseconds 120
  } while ([DateTime]::UtcNow -lt $deadline)
  return $false
}

function Get-FocusedDescriptor {
  param([string]$Phase)
  try {
    $focused = [System.Windows.Automation.AutomationElement]::FocusedElement
    return [pscustomobject]@{
      phase = $Phase
      automationId = Get-AutomationId $focused
      name = Get-ElementName $focused
      controlType = Get-ControlTypeName $focused
    }
  } catch {
    return [pscustomobject]@{ phase = $Phase; automationId = $null; name = $null; controlType = $null }
  }
}

function Add-Action {
  param(
    [string]$Phase,
    [string]$Id,
    [string]$Action,
    [string]$Detail = ""
  )
  [void]$script:actions.Add([pscustomobject]@{
    phase = $Phase
    id = $Id
    action = $Action
    detail = $Detail
    result = "passed"
    source = "uia-client"
  })
}

function Assert-Node {
  param($Element, [string]$Id, [string]$ExpectedControlType)
  if ($null -eq $Element) { throw "UIA tree is missing $Id" }
  $actual = Get-ControlTypeName $Element
  if ($actual -ne $ExpectedControlType) {
    throw "$Id has unexpected UIA control type $actual (expected $ExpectedControlType)"
  }
}

function Take-TreeSnapshot {
  param([string]$Label)
  if ($null -eq $script:root) { throw "UIA root window is unavailable for $Label" }
  $all = @()
  try {
    $all += $script:root
    $all += @($script:root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition))
  } catch {
    throw "UIA tree walk failed for ${Label}: $($_.Exception.Message)"
  }
  $nodes = @()
  foreach ($element in $all) {
    if ($null -eq $element) { continue }
    $id = Get-AutomationId $element
    try {
      $nodes += [pscustomobject]@{
        automationId = $id
        name = Get-ElementName $element
        controlType = Get-ControlTypeName $element
        patterns = Get-PatternNames $element
        hasKeyboardFocus = Get-BoolProp $element ([System.Windows.Automation.AutomationElement]::HasKeyboardFocusProperty)
      }
    } catch {}
  }
  return [pscustomobject]@{ label = $Label; nodeCount = $nodes.Count; nodes = $nodes }
}

function Add-EventHandler {
  param($AutomationEvent, [string]$Name)
  try {
    $scope = if ($null -ne $script:desktopRoot) { $script:desktopRoot } else { $script:root }
    [MouiUiaEventRecorder]::Subscribe($scope, $ProcessId, $AutomationEvent, $Name)
  } catch {
    [void]$script:failures.Add("UIA event subscription failed for ${Name}: $($_.Exception.Message)")
  }
}

function Drain-UiaEvents {
  if (-not $script:eventRecorderReady) { return @() }
  return @([MouiUiaEventRecorder]::Drain() | ForEach-Object {
    $fields = $_ -split [char]0x1f
    if ($fields.Count -lt 7) { return }
    [pscustomobject]@{
      source = $fields[0]
      event = $fields[1]
      pid = [int]$fields[2]
      automationId = $fields[3]
      name = $fields[4]
      controlType = $fields[5]
      timestamp = $fields[6]
    }
  })
}

function Get-ProcessWindow {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $condition = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::ProcessIdProperty,
    $ProcessId
  )
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  do {
    try {
      $window = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $condition)
      if ($null -ne $window) { return $window }
    } catch {}
    Start-Sleep -Milliseconds 150
  } while ([DateTime]::UtcNow -lt $deadline)
  return $null
}

function Write-ProbeResult {
  param([string]$Result)
  $canonical = @()
  foreach ($control in $script:contract.controls) {
    if ($script:canonicalNodes.ContainsKey($control.id)) {
      $canonical += $script:canonicalNodes[$control.id]
    }
  }
  $requiredIds = @($script:contract.controls | ForEach-Object { $_.id })
  $missing = @()
  foreach ($requiredId in $requiredIds) {
    if ([string]::IsNullOrEmpty($requiredId)) { continue }
    if (-not $script:canonicalNodes.ContainsKey($requiredId)) {
      $missing += $requiredId
    }
  }
  $payload = [pscustomobject]@{
    schemaVersion = 1
    source = "uia-client"
    result = $Result
    host = $env:COMPUTERNAME
    session = $script:session
    user = $script:user
    interactive = $script:interactive
    pid = $ProcessId
    startedAt = $script:startedAt.ToString("o")
    completedAt = [DateTime]::UtcNow.ToString("o")
    nativeTree = [pscustomobject]@{
      source = "uia-client"
      requiredIdentifiers = $requiredIds
      missingIdentifiers = $missing
      nodes = $canonical
      nodeCount = $canonical.Count
      initial = $script:initialTree
      final = $script:finalTree
      dialog = $script:dialogObservation
    }
    actions = @($script:actions)
    keyboardFocus = @($script:keyboardFocus)
    accessibilityFocus = @($script:accessibilityFocus)
    announcements = @($script:uiaEvents | Where-Object { $_.event -match "Notification|LiveRegion|Announcement" })
    uiaEvents = @($script:uiaEvents)
    uiaEventCount = @($script:uiaEvents).Count
    environment = [ordered]@{
      uiaClient = "System.Windows.Automation"
      windowsBuild = [System.Environment]::OSVersion.Version.ToString()
      host = $env:COMPUTERNAME
    }
    contractDiagnostics = [ordered]@{
      path = $ProbeContract
      rawLength = if ($null -eq $script:contractRaw) { -1 } else { $script:contractRaw.Length }
      contractType = if ($null -eq $script:contract) { "null" } else { $script:contract.GetType().FullName }
      contractKeys = if ($null -eq $script:contract) { @() } else { @($script:contract.PSObject.Properties.Name) }
      controlCount = @($script:contract.controls).Count
      controlsType = if ($null -eq $script:contract.controls) { "null" } else { $script:contract.controls.GetType().FullName }
      controlsJson = ($script:contract.controls | ConvertTo-Json -Compress -Depth 3)
      canonicalKeys = @($script:canonicalNodes.Keys)
    }
    failures = @($script:failures)
    unverifiedCapabilities = @(
      "narrator",
      "nvda",
      "screen-reader-spoken-output",
      "uia-text-selection-pattern",
      "uia-slider-increment-decrement-pattern",
      "uia-tree-expand-collapse-select-patterns"
    )
  }
  $json = $payload | ConvertTo-Json -Depth 20
  $directory = Split-Path -Parent $OutFile
  if (-not [string]::IsNullOrWhiteSpace($directory)) {
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
  }
  [System.IO.File]::WriteAllText($OutFile, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
  if ($Result -eq "failed") {
    Write-Error ("Windows UIA probe failed: " + ($script:failures -join "; "))
    exit 1
  }
  Write-Output $json
}

$script:contractRaw = Get-Content -Raw -Path $ProbeContract
$script:contract = $script:contractRaw | ConvertFrom-Json
$script:contractLoadedType = if ($null -eq $script:contract) { "null" } else { $script:contract.GetType().FullName }
$script:contractLoadedCount = @($script:contract.controls).Count
$script:roleById = @{
  "a11y.button" = "button"
  "a11y.checkbox" = "checkbox"
  "a11y.slider" = "slider"
  "a11y.textfield" = "text_field"
  "a11y.dialog" = "dialog"
  "a11y.tree" = "tree"
  "a11y.grid" = "grid"
  "a11y.scroll" = "scroll_view"
  "a11y.status" = "status"
  "a11y.alert" = "alert"
  "a11y.image" = "image"
  "a11y.separator" = "separator"
}

try {
  $script:session = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
  $script:user = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
  $script:interactive = $script:session -ne 0
  if (-not $script:interactive) {
    throw "UIA client is running in session 0; launch it through an interactive matching-host session"
  }
  $script:root = Get-ProcessWindow
  if ($null -eq $script:root) {
    throw "UIA did not expose a top-level window for pid $ProcessId"
  }
  $script:desktopRoot = [System.Windows.Automation.AutomationElement]::RootElement
  [void]$script:keyboardFocus.Add((Get-FocusedDescriptor "before-dialog"))
  # The modal dialog becomes a new top-level UIA root. Subscribe on the
  # desktop subtree so notification delivery survives that root transition.
  Initialize-EventRecorder
  Add-EventHandler ([System.Windows.Automation.AutomationElementIdentifiers]::LiveRegionChangedEvent) "LiveRegionChanged"
  Add-EventHandler ([System.Windows.Automation.AutomationElementIdentifiers]::NotificationEvent) "Notification"
  [MouiUiaEventRecorder]::SubscribeFocus($ProcessId)

  $button = Wait-Node "a11y.button"
  Assert-Node $button "a11y.button" "ControlType.Button"
  $script:initialTree = Take-TreeSnapshot "initial"
  $script:canonicalNodes["a11y.button"] = Get-NodeDescriptor $button "a11y.button" $script:contract.controls[0].actions

  $invoke = Get-Pattern $button ([System.Windows.Automation.InvokePattern]::Pattern)
  if ($null -eq $invoke) { throw "a11y.button does not expose InvokePattern" }
  $invoke.Invoke()
  Add-Action "dialog-open" "a11y.button" "activate" "InvokePattern.Invoke"
  $dialog = Wait-Node "a11y.dialog"
  Assert-Node $dialog "a11y.dialog" "ControlType.Window"
  $windowPattern = Get-Pattern $dialog ([System.Windows.Automation.WindowPattern]::Pattern)
  if ($null -eq $windowPattern) { throw "a11y.dialog does not expose WindowPattern" }
  $isModal = $false
  try { $isModal = [bool]$windowPattern.Current.IsModal } catch {}
  $dialogDescriptor = Get-NodeDescriptor $dialog "a11y.dialog" $script:contract.controls[4].actions
  $script:canonicalNodes["a11y.dialog"] = $dialogDescriptor
  $script:dialogObservation = [pscustomobject]@{
    openedBy = "a11y.button.InvokePattern.Invoke"
    name = Get-ElementName $dialog
    controlType = Get-ControlTypeName $dialog
    isModal = $isModal
    dismissedBy = "a11y.dialog.WindowPattern.Close"
    present = $true
    dismissed = $false
    node = $dialogDescriptor
  }
  [void]$script:accessibilityFocus.Add((Get-FocusedDescriptor "dialog-open"))
  if (-not $isModal) { Add-Failure "a11y.dialog did not report IsModal=true through WindowPattern" }
  $windowPattern.Close()
  Add-Action "dialog-close" "a11y.dialog" "dismiss" "WindowPattern.Close"
  if (-not (Wait-MissingNode "a11y.dialog")) { throw "WindowPattern.Close did not remove a11y.dialog" }
  $script:dialogObservation.dismissed = $true
  [void]$script:keyboardFocus.Add((Get-FocusedDescriptor "after-dialog"))
  $script:root = Get-ProcessWindow
  if ($null -eq $script:root) { throw "UIA did not restore a top-level window after dialog dismissal" }

  $checkbox = Wait-Node "a11y.checkbox"
  Assert-Node $checkbox "a11y.checkbox" "ControlType.CheckBox"
  $toggle = Get-Pattern $checkbox ([System.Windows.Automation.TogglePattern]::Pattern)
  if ($null -eq $toggle) { throw "a11y.checkbox does not expose TogglePattern" }
  $beforeToggle = $toggle.Current.ToggleState
  $focusBeforeCheckbox = Get-FocusedDescriptor "before-checkbox-action"
  $toggle.Toggle()
  Add-Action "checkbox-toggle" "a11y.checkbox" "activate" "TogglePattern.Toggle"
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  do {
    $checkbox = Find-Node "a11y.checkbox"
    $toggle = Get-Pattern $checkbox ([System.Windows.Automation.TogglePattern]::Pattern)
    if ($null -ne $toggle -and $toggle.Current.ToggleState -ne $beforeToggle) { break }
    Start-Sleep -Milliseconds 120
  } while ([DateTime]::UtcNow -lt $deadline)
  $afterToggle = Get-Pattern (Find-Node "a11y.checkbox") ([System.Windows.Automation.TogglePattern]::Pattern)
  if ($null -eq $afterToggle -or $afterToggle.Current.ToggleState -eq $beforeToggle) {
    throw "TogglePattern.Toggle did not change a11y.checkbox state"
  }
  [void]$script:accessibilityFocus.Add([pscustomobject]@{
    phase = "checkbox-action"
    before = $focusBeforeCheckbox
    after = Get-FocusedDescriptor "after-checkbox-action"
    moved = $focusBeforeCheckbox.automationId -ne (Get-FocusedDescriptor "after-checkbox-action").automationId
  })

  $slider = Wait-Node "a11y.slider"
  Assert-Node $slider "a11y.slider" "ControlType.Slider"
  $range = Get-Pattern $slider ([System.Windows.Automation.RangeValuePattern]::Pattern)
  if ($null -eq $range) { throw "a11y.slider does not expose RangeValuePattern" }
  $beforeSlider = [double]$range.Current.Value
  $range.SetValue(0.7)
  Add-Action "slider-set-value" "a11y.slider" "set_numeric_value" "RangeValuePattern.SetValue(0.7)"
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  do {
    $slider = Find-Node "a11y.slider"
    $range = Get-Pattern $slider ([System.Windows.Automation.RangeValuePattern]::Pattern)
    if ($null -ne $range -and [math]::Abs([double]$range.Current.Value - 0.7) -lt 0.0001) { break }
    Start-Sleep -Milliseconds 120
  } while ([DateTime]::UtcNow -lt $deadline)
  $sliderAfter = Get-Pattern (Find-Node "a11y.slider") ([System.Windows.Automation.RangeValuePattern]::Pattern)
  if ($null -eq $sliderAfter -or [math]::Abs([double]$sliderAfter.Current.Value - 0.7) -ge 0.0001) {
    throw "RangeValuePattern.SetValue did not set a11y.slider to 0.7"
  }

  $textfield = Wait-Node "a11y.textfield"
  Assert-Node $textfield "a11y.textfield" "ControlType.Edit"
  $textfield.SetFocus()
  Add-Action "textfield-focus" "a11y.textfield" "focus" "AutomationElement.SetFocus"
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  do {
    $focused = Get-FocusedDescriptor "textfield-focus"
    if ($focused.automationId -eq "a11y.textfield") { break }
    Start-Sleep -Milliseconds 120
  } while ([DateTime]::UtcNow -lt $deadline)
  $focusedText = Get-FocusedDescriptor "textfield-focus"
  [void]$script:keyboardFocus.Add($focusedText)
  if ($focusedText.automationId -ne "a11y.textfield") {
    throw "AutomationElement.SetFocus did not move UIA focus to a11y.textfield"
  }
  $textfield = Find-Node "a11y.textfield"
  $valuePattern = Get-Pattern $textfield ([System.Windows.Automation.ValuePattern]::Pattern)
  if ($null -eq $valuePattern -or $valuePattern.Current.IsReadOnly) {
    throw "a11y.textfield does not expose a writable ValuePattern"
  }
  $valuePattern.SetValue("native UIA probe")
  Add-Action "textfield-set-value" "a11y.textfield" "set_text" "ValuePattern.SetValue(native UIA probe)"
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  do {
    $textfield = Find-Node "a11y.textfield"
    $valuePattern = Get-Pattern $textfield ([System.Windows.Automation.ValuePattern]::Pattern)
    if ($null -ne $valuePattern -and $valuePattern.Current.Value -eq "native UIA probe") { break }
    Start-Sleep -Milliseconds 120
  } while ([DateTime]::UtcNow -lt $deadline)
  $textAfter = Get-Pattern (Find-Node "a11y.textfield") ([System.Windows.Automation.ValuePattern]::Pattern)
  if ($null -eq $textAfter -or $textAfter.Current.Value -ne "native UIA probe") {
    throw "ValuePattern.SetValue did not update a11y.textfield"
  }
  $submit = Get-Pattern (Find-Node "a11y.textfield") ([System.Windows.Automation.InvokePattern]::Pattern)
  if ($null -eq $submit) { throw "a11y.textfield does not expose InvokePattern for submit" }
  $submit.Invoke()
  Add-Action "textfield-submit" "a11y.textfield" "submit" "InvokePattern.Invoke"

  $tree = Wait-Node "a11y.tree"
  Assert-Node $tree "a11y.tree" "ControlType.Tree"
  $expand = Get-Pattern $tree ([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
  if ($null -ne $expand) {
    $treeState = $expand.Current.ExpandCollapseState.ToString()
    if ($treeState -eq "Expanded") {
      $expand.Collapse()
      Add-Action "tree-collapse" "a11y.tree" "collapse" "ExpandCollapsePattern.Collapse"
      Start-Sleep -Milliseconds 200
      $tree = Wait-Node "a11y.tree"
      $expand = Get-Pattern $tree ([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    }
    if ($null -ne $expand) {
      $expand.Expand()
      Add-Action "tree-expand" "a11y.tree" "expand" "ExpandCollapsePattern.Expand"
      Start-Sleep -Milliseconds 200
    }
  }
  $tree = Wait-Node "a11y.tree"
  $select = Get-Pattern $tree ([System.Windows.Automation.SelectionItemPattern]::Pattern)
  if ($null -ne $select) {
    $select.Select()
    Add-Action "tree-select" "a11y.tree" "select" "SelectionItemPattern.Select"
  }

  $scroll = Wait-Node "a11y.scroll"
  Assert-Node $scroll "a11y.scroll" "ControlType.Pane"
  $scrollPattern = Get-Pattern $scroll ([System.Windows.Automation.ScrollPattern]::Pattern)
  if ($null -eq $scrollPattern) { throw "a11y.scroll does not expose ScrollPattern" }
  if ($scrollPattern.Current.VerticallyScrollable) {
    $scrollPattern.Scroll([System.Windows.Automation.ScrollAmount]::NoAmount, [System.Windows.Automation.ScrollAmount]::LargeIncrement)
  } elseif ($scrollPattern.Current.HorizontallyScrollable) {
    $scrollPattern.Scroll([System.Windows.Automation.ScrollAmount]::LargeIncrement, [System.Windows.Automation.ScrollAmount]::NoAmount)
  } else {
    throw "a11y.scroll reports no scrollable axis"
  }
  Add-Action "scroll" "a11y.scroll" "scroll" "ScrollPattern.Scroll"

  Start-Sleep -Milliseconds 500
  $script:uiaEvents = @(Drain-UiaEvents)
  $script:finalTree = Take-TreeSnapshot "final"

  $expectedControls = [ordered]@{
    "a11y.button" = "ControlType.Button"
    "a11y.checkbox" = "ControlType.CheckBox"
    "a11y.slider" = "ControlType.Slider"
    "a11y.textfield" = "ControlType.Edit"
    "a11y.tree" = "ControlType.Tree"
    "a11y.grid" = "ControlType.DataGrid"
    "a11y.scroll" = "ControlType.Pane"
    "a11y.status" = "ControlType.Text"
    "a11y.alert" = "ControlType.Text"
    "a11y.image" = "ControlType.Image"
    "a11y.separator" = "ControlType.Separator"
  }
  foreach ($entry in $expectedControls.GetEnumerator()) {
    $element = Find-Node $entry.Key
    Assert-Node $element $entry.Key $entry.Value
    $controlContract = $script:contract.controls | Where-Object { $_.id -eq $entry.Key } | Select-Object -First 1
    $script:canonicalNodes[$entry.Key] = Get-NodeDescriptor $element $entry.Key $controlContract.actions
  }
  if ($null -eq $script:canonicalNodes["a11y.dialog"]) {
    Add-Failure "a11y.dialog observation was not captured"
  }
  if (@($script:actions).Count -lt 8) {
    Add-Failure "UIA probe exercised fewer actions than the required dialog/focus/action trace"
  }
  $liveEvents = @($script:uiaEvents | Where-Object { $_.event -match "Notification|LiveRegion" })
  if ($liveEvents.Count -eq 0) {
    Add-Failure "UIA client observed no live-region or notification event"
  }
  if ($script:failures.Count -gt 0) {
    Write-ProbeResult "failed"
  } else {
    Write-ProbeResult "passed"
  }
} catch {
  Add-Failure $_.Exception.Message
  try { $script:initialTree = Take-TreeSnapshot "failure" } catch {}
  Write-ProbeResult "failed"
} finally {
  if ($script:eventRecorderReady) {
    try { [MouiUiaEventRecorder]::Dispose() } catch {}
  }
}
