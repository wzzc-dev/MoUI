#!/usr/bin/env swift

import ApplicationServices
import AppKit
import Foundation

private struct Options {
  let pid: pid_t
  let timeout: TimeInterval
  let scenario: String?
  let dump: Bool

  static func parse() throws -> Options {
    var pid: pid_t?
    var timeout: TimeInterval = 20.0
    var scenario: String?
    var dump = false
    var index = 1
    while index < CommandLine.arguments.count {
      switch CommandLine.arguments[index] {
      case "--pid":
        index += 1
        guard index < CommandLine.arguments.count,
              let value = Int32(CommandLine.arguments[index]), value > 0 else {
          throw ScenarioError.usage("--pid requires a positive process id")
        }
        pid = value
      case "--timeout":
        index += 1
        guard index < CommandLine.arguments.count,
              let value = Double(CommandLine.arguments[index]), value > 0 else {
          throw ScenarioError.usage("--timeout requires positive seconds")
        }
        timeout = value
      case "--scenario":
        index += 1
        guard index < CommandLine.arguments.count else {
          throw ScenarioError.usage("--scenario requires a value")
        }
        scenario = CommandLine.arguments[index]
      case "--dump":
        dump = true
      case "--help", "-h":
        throw ScenarioError.usage(
          "Usage: macos-accessibility-scenarios --pid PID --scenario ID [--timeout SECONDS]\n" +
          "       macos-accessibility-scenarios --pid PID --dump\n" +
          "Scenarios: macos.menu.command, macos.dialog.modal, macos.text.ime, " +
          "macos.dynamic.live-region, macos.multiwindow"
        )
      default:
        throw ScenarioError.usage("unknown argument: \(CommandLine.arguments[index])")
      }
      index += 1
    }
    guard let pid else { throw ScenarioError.usage("--pid is required") }
    if !dump && scenario == nil {
      throw ScenarioError.usage("choose --scenario or --dump")
    }
    return Options(pid: pid, timeout: timeout, scenario: scenario, dump: dump)
  }
}

private enum ScenarioError: Error, CustomStringConvertible {
  case usage(String)
  case accessibility(String)
  case assertion(String)

  var description: String {
    switch self {
    case .usage(let message), .accessibility(let message), .assertion(let message):
      return message
    }
  }
}

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

private func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
  attribute(element, name) as? String
}

private func boolAttribute(_ element: AXUIElement, _ name: String) -> Bool? {
  (attribute(element, name) as? NSNumber)?.boolValue
}

private func elementsAttribute(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
  attribute(element, name) as? [AXUIElement] ?? []
}

private func actionNames(_ element: AXUIElement) -> [String] {
  var names: CFArray?
  guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
  return names as? [String] ?? []
}

private func jsonValue(_ value: CFTypeRef?) -> Any {
  guard let value else { return NSNull() }
  if let string = value as? String { return string }
  if let number = value as? NSNumber { return number }
  if CFGetTypeID(value) == AXValueGetTypeID() {
    let axValue = unsafeBitCast(value, to: AXValue.self)
    switch AXValueGetType(axValue) {
    case .cfRange:
      var range = CFRange()
      if AXValueGetValue(axValue, .cfRange, &range) {
        return ["location": range.location, "length": range.length]
      }
    case .cgPoint:
      var point = CGPoint.zero
      if AXValueGetValue(axValue, .cgPoint, &point) {
        return ["x": point.x, "y": point.y]
      }
    case .cgSize:
      var size = CGSize.zero
      if AXValueGetValue(axValue, .cgSize, &size) {
        return ["width": size.width, "height": size.height]
      }
    default:
      break
    }
  }
  return String(describing: value)
}

private func describeElement(_ element: AXUIElement) -> [String: Any] {
  let attributes: [(String, String)] = [
    ("identifier", kAXIdentifierAttribute),
    ("role", kAXRoleAttribute),
    ("subrole", kAXSubroleAttribute),
    ("title", kAXTitleAttribute),
    ("description", kAXDescriptionAttribute),
    ("value", kAXValueAttribute),
    ("valueDescription", kAXValueDescriptionAttribute),
    ("enabled", kAXEnabledAttribute),
    ("focused", kAXFocusedAttribute),
    ("selected", kAXSelectedAttribute),
    ("expanded", kAXExpandedAttribute),
    ("modal", kAXModalAttribute),
    ("selectedTextRange", kAXSelectedTextRangeAttribute),
  ]
  var result: [String: Any] = [:]
  for (key, name) in attributes {
    let value = attribute(element, name)
    if value != nil { result[key] = jsonValue(value) }
  }
  result["actions"] = actionNames(element)
  return result
}

private struct TreeSnapshot {
  var nodesByIdentifier: [String: AXUIElement] = [:]
  var serializedNodes: [[String: Any]] = []
  var nodeIdentifiers: [[String]] = []

  mutating func walk(_ element: AXUIElement, parentIdentifier: String?, depth: Int) {
    if depth > 128 { return }
    var node = describeElement(element)
    let identifier = node["identifier"] as? String
    if let identifier, !identifier.isEmpty {
      nodesByIdentifier[identifier] = element
    }
    node["parentIdentifier"] = parentIdentifier ?? NSNull()
    node["depth"] = depth
    serializedNodes.append(node)
    let nextParent = identifier ?? parentIdentifier
    for child in elementsAttribute(element, kAXChildrenAttribute) {
      walk(child, parentIdentifier: nextParent, depth: depth + 1)
    }
  }
}

private func waitUntil<T>(
  timeout: TimeInterval,
  interval: TimeInterval = 0.08,
  _ body: () -> T?
) -> T? {
  let deadline = Date().addingTimeInterval(timeout)
  repeat {
    if let value = body() { return value }
    RunLoop.current.run(until: Date().addingTimeInterval(interval))
  } while Date() < deadline
  return nil
}

private func snapshot(_ root: AXUIElement) -> TreeSnapshot {
  var result = TreeSnapshot()
  result.walk(root, parentIdentifier: nil, depth: 0)
  return result
}

private func waitForElement(
  _ identifier: String,
  root: AXUIElement,
  timeout: TimeInterval
) -> AXUIElement? {
  waitUntil(timeout: timeout) {
    snapshot(root).nodesByIdentifier[identifier]
  }
}

private func waitForMissingElement(
  _ identifier: String,
  root: AXUIElement,
  timeout: TimeInterval
) -> Bool {
  waitUntil(timeout: timeout) {
    let tree = snapshot(root)
    return tree.nodesByIdentifier[identifier] == nil ? true : nil
  } ?? false
}

private func perform(
  _ element: AXUIElement,
  action: String,
  id: String,
  records: inout [[String: Any]]
) throws {
  let error = AXUIElementPerformAction(element, action as CFString)
  let passed = error == .success
  records.append([
    "id": id,
    "action": action as String,
    "result": passed ? "passed" : "failed",
    "axError": error.rawValue,
  ])
  if !passed {
    throw ScenarioError.assertion("\(id) \(action) failed with AXError \(error.rawValue)")
  }
}

private func setAttribute(
  _ element: AXUIElement,
  attribute name: String,
  value: CFTypeRef,
  id: String,
  action: String,
  records: inout [[String: Any]]
) throws {
  var settable = DarwinBoolean(false)
  let settableError = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
  let error = settableError == .success && settable.boolValue
    ? AXUIElementSetAttributeValue(element, name as CFString, value)
    : settableError == .success ? .attributeUnsupported : settableError
  let passed = error == .success
  records.append([
    "id": id,
    "action": action,
    "result": passed ? "passed" : "failed",
    "axError": error.rawValue,
  ])
  if !passed {
    throw ScenarioError.assertion("\(id) \(action) failed with AXError \(error.rawValue)")
  }
}

private func focusedIdentifier(_ app: AXUIElement) -> String? {
  guard let focused = attribute(app, kAXFocusedUIElementAttribute) else { return nil }
  guard CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
  return stringAttribute(
    unsafeBitCast(focused, to: AXUIElement.self),
    kAXIdentifierAttribute
  )
}

private final class NotificationRecorder {
  private(set) var announcements: [[String: Any]] = []
  private var observer: AXObserver?
  private let app: AXUIElement

  init(pid: pid_t, app: AXUIElement) throws {
    self.app = app
    var created: AXObserver?
    let createError = AXObserverCreateWithInfoCallback(
      pid,
      { _, _, notification, info, refcon in
        guard let refcon else { return }
        let recorder = Unmanaged<NotificationRecorder>.fromOpaque(refcon).takeUnretainedValue()
        let dictionary = info as NSDictionary
        recorder.announcements.append([
          "notification": notification as String,
          "text": dictionary[kAXAnnouncementKey as String] as? String ?? "",
          "priority": dictionary[kAXPriorityKey as String] ?? NSNull(),
        ])
      },
      &created
    )
    guard createError == .success, let created else {
      throw ScenarioError.accessibility(
        "AXObserver creation failed with AXError \(createError.rawValue)"
      )
    }
    observer = created
    let addError = AXObserverAddNotification(
      created,
      app,
      kAXAnnouncementRequestedNotification as CFString,
      Unmanaged.passUnretained(self).toOpaque()
    )
    guard addError == .success else {
      throw ScenarioError.accessibility(
        "AX announcement subscription failed with AXError \(addError.rawValue)"
      )
    }
    CFRunLoopAddSource(
      CFRunLoopGetCurrent(),
      AXObserverGetRunLoopSource(created),
      .defaultMode
    )
  }

  deinit {
    if let observer {
      AXObserverRemoveNotification(
        observer,
        app,
        kAXAnnouncementRequestedNotification as CFString
      )
      CFRunLoopRemoveSource(
        CFRunLoopGetCurrent(),
        AXObserverGetRunLoopSource(observer),
        .defaultMode
      )
    }
  }
}

private func isRole(_ element: AXUIElement, _ role: String) -> Bool {
  stringAttribute(element, kAXRoleAttribute) == role
}

private func findDescendant(
  _ root: AXUIElement,
  role: String,
  title: String,
  depthLimit: Int = 8
) -> AXUIElement? {
  if isRole(root, role) && stringAttribute(root, kAXTitleAttribute) == title {
    return root
  }
  if depthLimit <= 0 { return nil }
  for child in elementsAttribute(root, kAXChildrenAttribute) {
    if let match = findDescendant(child, role: role, title: title, depthLimit: depthLimit - 1) {
      return match
    }
  }
  return nil
}

private func menuBar(_ app: AXUIElement) -> AXUIElement? {
  if let value = attribute(app, kAXMenuBarAttribute) {
    if CFGetTypeID(value) == AXUIElementGetTypeID() {
      return unsafeBitCast(value, to: AXUIElement.self)
    }
  }
  if let match = findDescendant(app, role: kAXMenuBarRole, title: "", depthLimit: 3) {
    return match
  }
  for element in snapshot(app).serializedNodes {
    _ = element
  }
  return nil
}

private func menuBarItem(_ menuBar: AXUIElement, title: String) -> AXUIElement? {
  for item in elementsAttribute(menuBar, kAXChildrenAttribute) {
    if stringAttribute(item, kAXTitleAttribute) == title {
      return item
    }
  }
  return nil
}

private func menuItem(in item: AXUIElement, title: String) -> AXUIElement? {
  for menu in elementsAttribute(item, kAXChildrenAttribute) {
    if let match = findDescendant(menu, role: kAXMenuItemRole, title: title, depthLimit: 6) {
      return match
    }
  }
  return nil
}

private func statusText(_ app: AXUIElement) -> String? {
  guard let element = snapshot(app).nodesByIdentifier["a11y.status"] else { return nil }
  return stringAttribute(element, kAXValueAttribute)
    ?? stringAttribute(element, kAXTitleAttribute)
    ?? stringAttribute(element, kAXDescriptionAttribute)
}

private func statusCount(_ text: String) -> Int? {
  guard let range = text.range(of: "Actions:") else { return nil }
  let suffix = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
  return Int(suffix.split(separator: " ").first.map(String.init) ?? "")
}

private func windows(_ app: AXUIElement) -> [AXUIElement] {
  elementsAttribute(app, kAXWindowsAttribute)
}

private func windowTitles(_ app: AXUIElement) -> [String] {
  windows(app).map {
    stringAttribute($0, kAXTitleAttribute) ?? stringAttribute($0, kAXDescriptionAttribute) ?? ""
  }
}

private func windowIdentifierSets(_ app: AXUIElement) -> [[String]] {
  windows(app).map { window in
    let tree = snapshot(window)
    return tree.serializedNodes.compactMap { $0["identifier"] as? String }.filter { !$0.isEmpty }
  }
}

private func mainWindowTitle(_ app: AXUIElement) -> String? {
  guard let value = attribute(app, kAXMainWindowAttribute),
        CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
  let window = unsafeBitCast(value, to: AXUIElement.self)
  return stringAttribute(window, kAXTitleAttribute)
}

private func nodeDescription(_ tree: TreeSnapshot, _ identifier: String) -> [String: Any]? {
  guard let element = tree.nodesByIdentifier[identifier] else { return nil }
  return describeElement(element)
}

private func baseResult(app: pid_t, scenario: String, startedAt: String) -> [String: Any] {
  let formatter = ISO8601DateFormatter()
  formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  return [
    "scenario": scenario,
    "result": "failed",
    "pid": Int(app),
    "startedAt": startedAt,
    "endedAt": formatter.string(from: Date()),
    "observations": [:],
    "nativeTree": ["source": "ax-api", "nodes": []],
    "actions": [],
    "announcements": [],
    "environment": [
      "source": "NSWorkspace",
      "textScale": 1.0,
      "accessibilityContrast": NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
      "reducedMotion": NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
    ],
    "failures": [],
  ]
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
  if !condition() { throw ScenarioError.assertion(message) }
}

private func runMenuScenario(_ app: AXUIElement, options: Options) throws -> [String: Any] {
  var result = baseResult(app: options.pid, scenario: "macos.menu.command", startedAt: ISO8601DateFormatter().string(from: Date()))
  var actions: [[String: Any]] = []
  let recorder = try NotificationRecorder(pid: options.pid, app: app)
  guard let status = waitForElement("a11y.status", root: app, timeout: options.timeout) else {
    throw ScenarioError.assertion("a11y.status is missing from the live AX tree")
  }
  let beforeText = stringAttribute(status, kAXValueAttribute)
    ?? stringAttribute(status, kAXTitleAttribute)
    ?? stringAttribute(status, kAXDescriptionAttribute) ?? ""
  guard let beforeCount = statusCount(beforeText) else {
    throw ScenarioError.assertion("a11y.status does not contain an observed Actions count: \(beforeText)")
  }
  guard let bar = menuBar(app) else {
    throw ScenarioError.assertion(
      "the app exposes no AXMenuBar; start Showcase with MOUI_ACCESSIBILITY_PROBE=1"
    )
  }
  guard let barItem = menuBarItem(bar, title: "Accessibility Probe") else {
    throw ScenarioError.assertion(
      "AXMenuBar has no 'Accessibility Probe' item; observed titles: \(elementsAttribute(bar, kAXChildrenAttribute).compactMap { stringAttribute($0, kAXTitleAttribute) })"
    )
  }
  try require(boolAttribute(barItem, kAXEnabledAttribute) != false, "the Accessibility Probe menu item is disabled")
  let barDescription = describeElement(barItem)
  try perform(barItem, action: kAXPressAction, id: "menu:Accessibility Probe", records: &actions)
  guard let item = waitUntil(timeout: options.timeout, {
    menuItem(in: barItem, title: "Probe menu action")
  }) else {
    throw ScenarioError.assertion("the opened menu has no 'Probe menu action' AXMenuItem")
  }
  try require(boolAttribute(item, kAXEnabledAttribute) != false, "Probe menu action is disabled")
  let itemDescription = describeElement(item)
  try perform(item, action: kAXPressAction, id: "menu-item:Probe menu action", records: &actions)
  guard let afterStatus = waitUntil(timeout: options.timeout, { () -> String? in
    guard let element = snapshot(app).nodesByIdentifier["a11y.status"] else { return nil }
    let text = stringAttribute(element, kAXValueAttribute)
      ?? stringAttribute(element, kAXTitleAttribute)
      ?? stringAttribute(element, kAXDescriptionAttribute) ?? ""
    return statusCount(text).map { $0 > beforeCount } == true ? text : nil
  }) else {
    throw ScenarioError.assertion(
      "menu activation did not increment the live status; before=\(beforeText)"
    )
  }
  guard waitUntil(timeout: options.timeout, { () -> Bool? in
    recorder.announcements.contains { !(($0["text"] as? String) ?? "").isEmpty } ? true : nil
  }) != nil else {
    throw ScenarioError.assertion("menu activation emitted no AXAnnouncementRequested text")
  }
  let announcements = recorder.announcements.filter {
    !(($0["text"] as? String) ?? "").isEmpty
  }
  result["result"] = "passed"
  result["actions"] = actions
  result["announcements"] = announcements
  result["nativeTree"] = [
    "source": "ax-api",
    "nodes": [barDescription, itemDescription],
  ]
  result["observations"] = [
    "statusBefore": beforeText,
    "statusBeforeCount": beforeCount,
    "statusAfter": afterStatus,
    "menuBarItem": barDescription,
    "menuItem": itemDescription,
    "announcementText": announcements.compactMap { $0["text"] as? String },
  ]
  return result
}

private func runDialogScenario(_ app: AXUIElement, options: Options) throws -> [String: Any] {
  var result = baseResult(app: options.pid, scenario: "macos.dialog.modal", startedAt: ISO8601DateFormatter().string(from: Date()))
  var actions: [[String: Any]] = []
  guard let button = waitForElement("a11y.button", root: app, timeout: options.timeout) else {
    throw ScenarioError.assertion("a11y.button is missing from the live AX tree")
  }
  guard let status = snapshot(app).nodesByIdentifier["a11y.status"] else {
    throw ScenarioError.assertion("a11y.status is missing from the live AX tree")
  }
  let beforeText = stringAttribute(status, kAXValueAttribute)
    ?? stringAttribute(status, kAXTitleAttribute)
    ?? stringAttribute(status, kAXDescriptionAttribute) ?? ""
  try perform(button, action: kAXPressAction, id: "a11y.button", records: &actions)
  guard let dialog = waitForElement("a11y.dialog", root: app, timeout: options.timeout) else {
    throw ScenarioError.assertion("AXPress on a11y.button did not expose a11y.dialog")
  }
  try require(boolAttribute(dialog, kAXModalAttribute) == true, "a11y.dialog does not expose AXModal=true")
  let dialogDescription = describeElement(dialog)
  let openedFocus = focusedIdentifier(app)
  try perform(dialog, action: kAXCancelAction, id: "a11y.dialog", records: &actions)
  try require(
    waitForMissingElement("a11y.dialog", root: app, timeout: options.timeout),
    "AXCancel did not remove a11y.dialog"
  )
  let closedFocus = focusedIdentifier(app)
  result["result"] = "passed"
  result["actions"] = actions
  result["nativeTree"] = ["source": "ax-api", "nodes": [dialogDescription]]
  result["observations"] = [
    "statusBefore": beforeText,
    "dialog": dialogDescription,
    "focusedElementWhileOpen": openedFocus ?? NSNull(),
    "focusedElementAfterDismiss": closedFocus ?? NSNull(),
  ]
  return result
}

private func runTextScenario(_ app: AXUIElement, options: Options) throws -> [String: Any] {
  var result = baseResult(app: options.pid, scenario: "macos.text.ime", startedAt: ISO8601DateFormatter().string(from: Date()))
  var actions: [[String: Any]] = []
  guard let textfield = waitForElement("a11y.textfield", root: app, timeout: options.timeout) else {
    throw ScenarioError.assertion("a11y.textfield is missing from the live AX tree")
  }
  let beforeValue = stringAttribute(textfield, kAXValueAttribute) ?? ""
  try setAttribute(
    textfield,
    attribute: kAXFocusedAttribute,
    value: kCFBooleanTrue,
    id: "a11y.textfield",
    action: "AXFocus",
    records: &actions
  )
  guard waitUntil(timeout: options.timeout, { focusedIdentifier(app) == "a11y.textfield" ? true : nil }) != nil else {
    throw ScenarioError.assertion("AXFocus did not focus a11y.textfield")
  }
  guard let focusedTextfield = snapshot(app).nodesByIdentifier["a11y.textfield"] else {
    throw ScenarioError.assertion("a11y.textfield is unavailable after focus")
  }
  let scenarioText = "scenario text 你好"
  try setAttribute(
    focusedTextfield,
    attribute: kAXValueAttribute,
    value: scenarioText as CFString,
    id: "a11y.textfield",
    action: "AXSetValue(\(scenarioText))",
    records: &actions
  )
  guard let updated = waitUntil(timeout: options.timeout, { () -> AXUIElement? in
    guard let element = snapshot(app).nodesByIdentifier["a11y.textfield"],
          stringAttribute(element, kAXValueAttribute) == scenarioText else { return nil }
    return element
  }) else {
    throw ScenarioError.assertion("AXSetValue did not update a11y.textfield to \(scenarioText)")
  }
  var range = CFRange(location: 0, length: 8)
  guard let rangeValue = AXValueCreate(.cfRange, &range) else {
    throw ScenarioError.assertion("failed to create an AX text range")
  }
  try setAttribute(
    updated,
    attribute: kAXSelectedTextRangeAttribute,
    value: rangeValue,
    id: "a11y.textfield",
    action: "AXSetSelection(0,8)",
    records: &actions
  )
  guard let selection = waitUntil(timeout: options.timeout, { () -> [String: Any]? in
    guard let element = snapshot(app).nodesByIdentifier["a11y.textfield"],
          let value = attribute(element, kAXSelectedTextRangeAttribute),
          let observed = jsonValue(value) as? [String: Any],
          observed["location"] as? Int == 0,
          observed["length"] as? Int == 8 else { return nil }
    return observed
  }) else {
    throw ScenarioError.assertion("AXSelectedTextRange did not report 0,8 on a11y.textfield")
  }
  try perform(updated, action: kAXConfirmAction, id: "a11y.textfield", records: &actions)
  let description = describeElement(updated)
  result["result"] = "passed"
  result["actions"] = actions
  result["nativeTree"] = ["source": "ax-api", "nodes": [description]]
  result["observations"] = [
    "valueBefore": beforeValue,
    "valueAfter": scenarioText,
    "selectedTextRange": selection,
    "focusedElement": focusedIdentifier(app) ?? NSNull(),
    "textfield": description,
  ]
  return result
}

private func runDynamicScenario(_ app: AXUIElement, options: Options) throws -> [String: Any] {
  var result = baseResult(app: options.pid, scenario: "macos.dynamic.live-region", startedAt: ISO8601DateFormatter().string(from: Date()))
  var actions: [[String: Any]] = []
  let recorder = try NotificationRecorder(pid: options.pid, app: app)
  guard let status = waitForElement("a11y.status", root: app, timeout: options.timeout),
        let alert = snapshot(app).nodesByIdentifier["a11y.alert"] else {
    throw ScenarioError.assertion("a11y.status and a11y.alert must both exist in the live AX tree")
  }
  guard let checkbox = snapshot(app).nodesByIdentifier["a11y.checkbox"] else {
    throw ScenarioError.assertion("a11y.checkbox is missing from the live AX tree")
  }
  let beforeText = stringAttribute(status, kAXValueAttribute)
    ?? stringAttribute(status, kAXTitleAttribute)
    ?? stringAttribute(status, kAXDescriptionAttribute) ?? ""
  guard let beforeCount = statusCount(beforeText) else {
    throw ScenarioError.assertion("a11y.status does not contain an observed Actions count: \(beforeText)")
  }
  let checkboxBefore = (attribute(checkbox, kAXValueAttribute) as? NSNumber)?.doubleValue
  try perform(checkbox, action: kAXPressAction, id: "a11y.checkbox", records: &actions)
  guard let afterText = waitUntil(timeout: options.timeout, { () -> String? in
    guard let element = snapshot(app).nodesByIdentifier["a11y.status"] else { return nil }
    let text = stringAttribute(element, kAXValueAttribute)
      ?? stringAttribute(element, kAXTitleAttribute)
      ?? stringAttribute(element, kAXDescriptionAttribute) ?? ""
    return statusCount(text).map { $0 > beforeCount } == true ? text : nil
  }) else {
    throw ScenarioError.assertion("the live status did not advance after the checkbox AXPress")
  }
  guard let toggled = waitUntil(timeout: options.timeout, { () -> Double? in
    guard let element = snapshot(app).nodesByIdentifier["a11y.checkbox"],
          let value = (attribute(element, kAXValueAttribute) as? NSNumber)?.doubleValue,
          value != checkboxBefore else { return nil }
    return value
  }) else {
    throw ScenarioError.assertion("a11y.checkbox AXValue did not change")
  }
  guard waitUntil(timeout: options.timeout, { () -> Bool? in
    recorder.announcements.contains { !(($0["text"] as? String) ?? "").isEmpty } ? true : nil
  }) != nil else {
    throw ScenarioError.assertion("the live-region change emitted no AXAnnouncementRequested text")
  }
  let announcements = recorder.announcements.filter {
    !(($0["text"] as? String) ?? "").isEmpty
  }
  result["result"] = "passed"
  result["actions"] = actions
  result["announcements"] = announcements
  result["nativeTree"] = [
    "source": "ax-api",
    "nodes": [describeElement(status), describeElement(alert), describeElement(checkbox)],
  ]
  result["observations"] = [
    "statusBefore": beforeText,
    "statusBeforeCount": beforeCount,
    "statusAfter": afterText,
    "checkboxValueBefore": checkboxBefore ?? NSNull(),
    "checkboxValueAfter": toggled,
    "announcementText": announcements.compactMap { $0["text"] as? String },
  ]
  return result
}

private func runMultiWindowScenario(_ app: AXUIElement, options: Options) throws -> [String: Any] {
  var result = baseResult(app: options.pid, scenario: "macos.multiwindow", startedAt: ISO8601DateFormatter().string(from: Date()))
  var actions: [[String: Any]] = []
  guard let mainTitle = waitForElement("scenario.multiwindow.main.title", root: app, timeout: options.timeout) else {
    throw ScenarioError.assertion("scenario.multiwindow.main.title is missing from the live AX tree")
  }
  let windowsBefore = windows(app)
  guard windowsBefore.count == 1 else {
    throw ScenarioError.assertion("expected one main window before opening Inspector; observed \(windowsBefore.count)")
  }
  let titlesBefore = windowTitles(app)
  guard let openButton = snapshot(app).nodesByIdentifier["scenario.multiwindow.open"] else {
    throw ScenarioError.assertion("scenario.multiwindow.open is missing from the main window")
  }
  guard let status = snapshot(app).nodesByIdentifier["scenario.multiwindow.status"] else {
    throw ScenarioError.assertion("scenario.multiwindow.status is missing from the main window")
  }
  let statusBefore = stringAttribute(status, kAXValueAttribute)
    ?? stringAttribute(status, kAXTitleAttribute)
    ?? stringAttribute(status, kAXDescriptionAttribute) ?? ""
  try perform(openButton, action: kAXPressAction, id: "scenario.multiwindow.open", records: &actions)
  guard let inspectorTitle = waitUntil(timeout: options.timeout, { () -> AXUIElement? in
    waitForElement("scenario.multiwindow.inspector.title", root: app, timeout: 0.1)
  }) else {
    throw ScenarioError.assertion("Open Inspector did not expose scenario.multiwindow.inspector.title")
  }
  guard waitUntil(timeout: options.timeout, { () -> Bool? in
    windows(app).count == 2 ? true : nil
  }) != nil else {
    throw ScenarioError.assertion("expected two AX windows after Open Inspector; observed \(windows(app).count)")
  }
  let titlesAfter = windowTitles(app)
  let identifierSets = windowIdentifierSets(app)
  guard identifierSets.count == 2,
        identifierSets[0].contains("scenario.multiwindow.main.title") !=
          identifierSets[1].contains("scenario.multiwindow.main.title"),
        identifierSets[0].contains("scenario.multiwindow.inspector.title") !=
          identifierSets[1].contains("scenario.multiwindow.inspector.title") else {
    throw ScenarioError.assertion("main and inspector titles are not in distinct AX windows")
  }
  let windowElements = windows(app)
  guard let mainWindow = windowElements.first(where: {
    snapshot($0).nodesByIdentifier["scenario.multiwindow.main.title"] != nil
  }), let inspectorWindow = windowElements.first(where: {
    snapshot($0).nodesByIdentifier["scenario.multiwindow.inspector.title"] != nil
  }) else {
    throw ScenarioError.assertion("could not resolve the main and inspector AXWindow elements")
  }
  try perform(mainWindow, action: kAXRaiseAction, id: "window:main", records: &actions)
  guard waitUntil(timeout: options.timeout, { () -> Bool? in
    mainWindowTitle(app) == "MoUI Multi-Window" ? true : nil
  }) != nil else {
    throw ScenarioError.assertion(
      "AXRaise did not make the main window key; observed \(mainWindowTitle(app) ?? "none")"
    )
  }
  let mainBeforeFocus = mainWindowTitle(app)
  guard let focusButton = snapshot(app).nodesByIdentifier["scenario.multiwindow.focus"] else {
    throw ScenarioError.assertion("scenario.multiwindow.focus is missing from the main window")
  }
  try perform(focusButton, action: kAXPressAction, id: "scenario.multiwindow.focus", records: &actions)
  guard let mainAfterFocus = waitUntil(timeout: options.timeout, { () -> String? in
    guard let title = mainWindowTitle(app), title == "MoUI Inspector" else { return nil }
    return title
  }) else {
    throw ScenarioError.assertion(
      "Focus Inspector did not make the inspector window key; observed \(mainWindowTitle(app) ?? "none")"
    )
  }
  guard let closeButton = snapshot(app).nodesByIdentifier["scenario.multiwindow.close"] else {
    throw ScenarioError.assertion("scenario.multiwindow.close is missing from the main window")
  }
  try perform(closeButton, action: kAXPressAction, id: "scenario.multiwindow.close", records: &actions)
  guard waitUntil(timeout: options.timeout, { () -> Bool? in
    waitForMissingElement("scenario.multiwindow.inspector.title", root: app, timeout: 0.1) &&
    windows(app).count == 1 ? true : nil
  }) != nil else {
    throw ScenarioError.assertion(
      "Close Inspector did not restore one AX window; observed \(windows(app).count)"
    )
  }
  let titlesClosed = windowTitles(app)
  result["result"] = "passed"
  result["actions"] = actions
  result["nativeTree"] = [
    "source": "ax-api",
    "nodes": [
      describeElement(mainTitle),
      describeElement(inspectorTitle),
      describeElement(openButton),
      describeElement(focusButton),
      describeElement(closeButton),
    ],
  ]
  result["observations"] = [
    "windowsBefore": windowsBefore.count,
    "windowTitlesBefore": titlesBefore,
    "windowsAfterOpen": 2,
    "windowTitlesAfterOpen": titlesAfter,
    "windowIdentifierSetsAfterOpen": identifierSets,
    "statusBefore": statusBefore,
    "mainWindowTitleBeforeFocus": mainBeforeFocus ?? NSNull(),
    "mainWindowTitleAfterFocus": mainAfterFocus,
    "mainWindowTitle": stringAttribute(mainWindow, kAXTitleAttribute) ?? "",
    "inspectorWindowTitle": stringAttribute(inspectorWindow, kAXTitleAttribute) ?? "",
    "windowsAfterClose": windows(app).count,
    "windowTitlesAfterClose": titlesClosed,
    "inspectorTitle": stringAttribute(inspectorTitle, kAXTitleAttribute) ?? "",
  ]
  return result
}

private func runScenario(_ options: Options) throws -> [String: Any] {
  let trusted = AXIsProcessTrusted()
  guard trusted else {
    throw ScenarioError.accessibility(
      "Accessibility permission is not enabled; grant it in Privacy & Security > Accessibility"
    )
  }
  let app = AXUIElementCreateApplication(options.pid)
  guard waitUntil(timeout: options.timeout, { windows(app).first }) != nil else {
    throw ScenarioError.accessibility("AX did not expose a window for pid \(options.pid)")
  }
  guard let scenario = options.scenario else {
    throw ScenarioError.usage("--scenario is required")
  }
  switch scenario {
  case "macos.menu.command":
    return try runMenuScenario(app, options: options)
  case "macos.dialog.modal":
    return try runDialogScenario(app, options: options)
  case "macos.text.ime":
    return try runTextScenario(app, options: options)
  case "macos.dynamic.live-region":
    return try runDynamicScenario(app, options: options)
  case "macos.multiwindow":
    return try runMultiWindowScenario(app, options: options)
  default:
    throw ScenarioError.usage("unknown scenario: \(scenario)")
  }
}

private func dumpTree(_ options: Options) -> [String: Any] {
  let app = AXUIElementCreateApplication(options.pid)
  let tree = snapshot(app)
  return [
    "result": "dump",
    "pid": Int(options.pid),
    "nodeCount": tree.serializedNodes.count,
    "nodes": tree.serializedNodes,
  ]
}

private func writeJSON(_ value: [String: Any]) {
  let data = try! JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
  FileHandle.standardOutput.write(data)
  FileHandle.standardOutput.write(Data("\n".utf8))
}

do {
  let options = try Options.parse()
  if options.dump {
    writeJSON(dumpTree(options))
    exit(0)
  }
  writeJSON(try runScenario(options))
} catch {
  let message = String(describing: error)
  let formatter = ISO8601DateFormatter()
  formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  var failure: [String: Any] = [
    "scenario": (try? Options.parse())?.scenario ?? NSNull(),
    "result": "failed",
    "startedAt": formatter.string(from: Date()),
    "endedAt": formatter.string(from: Date()),
    "observations": [:],
    "nativeTree": ["source": "ax-api", "nodes": []],
    "actions": [],
    "announcements": [],
    "failures": [message],
  ]
  if let options = try? Options.parse() {
    failure["pid"] = Int(options.pid)
  }
  writeJSON(failure)
  fputs("macOS accessibility scenario failed: \(message)\n", stderr)
  exit(1)
}
