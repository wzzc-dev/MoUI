import ApplicationServices
import AppKit
import CoreGraphics
import Foundation

func fail(_ message: String) -> Never {
  FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
  exit(1)
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success
    ? value
    : nil
}

func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
  attribute(element, name) as? String
}

func children(_ element: AXUIElement) -> [AXUIElement] {
  attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

func actions(_ element: AXUIElement) -> [String] {
  var value: CFArray?
  guard AXUIElementCopyActionNames(element, &value) == .success else { return [] }
  return value as? [String] ?? []
}

func find(_ element: AXUIElement, _ identifier: String) -> AXUIElement? {
  if stringAttribute(element, kAXIdentifierAttribute) == identifier {
    return element
  }
  for child in children(element) {
    if let match = find(child, identifier) {
      return match
    }
  }
  return nil
}

func findInApplication(_ app: AXUIElement, _ identifier: String) -> AXUIElement? {
  if let match = find(app, identifier) {
    return match
  }
  for child in attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
    if let match = find(child, identifier) {
      return match
    }
  }
  return nil
}

func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
  attribute(element, name) as? [AXUIElement] ?? []
}

func findRoleAndTitle(
  _ element: AXUIElement,
  role: String,
  title: String,
  depthLimit: Int
) -> AXUIElement? {
  if stringAttribute(element, kAXRoleAttribute) == role &&
      stringAttribute(element, kAXTitleAttribute) == title {
    return element
  }
  if depthLimit <= 0 { return nil }
  for child in elements(element, kAXChildrenAttribute) {
    if let match = findRoleAndTitle(child, role: role, title: title, depthLimit: depthLimit - 1) {
      return match
    }
  }
  return nil
}

func menuBarItem(_ app: AXUIElement, title: String) -> AXUIElement? {
  guard let raw = attribute(app, kAXMenuBarAttribute),
        CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
  let bar = unsafeBitCast(raw, to: AXUIElement.self)
  for item in elements(bar, kAXChildrenAttribute) {
    if stringAttribute(item, kAXTitleAttribute) == title {
      return item
    }
  }
  return nil
}

func menuItem(in barItem: AXUIElement, title: String) -> AXUIElement? {
  for menu in elements(barItem, kAXChildrenAttribute) {
    if let match = findRoleAndTitle(menu, role: kAXMenuItemRole, title: title, depthLimit: 6) {
      return match
    }
  }
  return nil
}

func captionWindowNumber() -> Int? {
  let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
  guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
    as? [[String: Any]] else {
    return nil
  }
  var best: (area: Double, number: Int)?
  for window in windows {
    let owner = window[kCGWindowOwnerName as String] as? String ?? ""
    let layer = window[kCGWindowLayer as String] as? Int ?? 0
    guard layer == 3000, owner == "旁白" || owner == "VoiceOver" else { continue }
    let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let width = (bounds["Width"] as? NSNumber)?.doubleValue ?? 0
    let height = (bounds["Height"] as? NSNumber)?.doubleValue ?? 0
    let area = width * height
    guard width >= 300, height >= 40 else { continue }
    if best == nil || area > best!.area {
      best = (area, window[kCGWindowNumber as String] as? Int ?? 0)
    }
  }
  return best?.number
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
  fail(
    "usage: macos-voiceover-ax.swift " +
    "<caption-window|activate|key|focus|press|inspect|has-dialog|windows> ..."
  )
}

switch arguments[1] {
case "caption-window":
  guard let number = captionWindowNumber() else {
    fail("VoiceOver caption window not found")
  }
  print(number)
case "focus":
  guard arguments.count >= 4, let pid = pid_t(arguments[2]) else {
    fail("focus requires <pid> <identifier>")
  }
  let app = AXUIElementCreateApplication(pid)
  guard let element = findInApplication(app, arguments[3]) else {
    fail("accessibility element not found: \(arguments[3])")
  }
  let error = AXUIElementSetAttributeValue(
    element,
    kAXFocusedAttribute as CFString,
    kCFBooleanTrue
  )
  guard error == .success else {
    fail("could not focus \(arguments[3]): AXError \(error.rawValue)")
  }
  if let raw = attribute(app, kAXMainWindowAttribute) {
    let window = unsafeBitCast(raw, to: AXUIElement.self)
    _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
  }
  print("focused \(arguments[3])")
case "activate":
  guard arguments.count >= 3, let pid = pid_t(arguments[2]) else {
    fail("activate requires <pid>")
  }
  guard let app = NSRunningApplication(processIdentifier: pid) else {
    fail("no running application for pid \(pid)")
  }
  let activated = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
  guard activated else { fail("could not activate pid \(pid)") }
  print("activated \(pid)")
case "key":
  guard arguments.count >= 4, let pid = pid_t(arguments[2]),
        let keyCode = UInt16(arguments[3]) else {
    fail("key requires <pid> <keyCode> [--vo] [--shift] [--command] [--no-activate]")
  }
  guard let app = NSRunningApplication(processIdentifier: pid) else {
    fail("no running application for pid \(pid)")
  }
  var flags: CGEventFlags = []
  var activate = true
  for option in arguments.dropFirst(4) {
    switch option {
    case "--vo":
      flags.insert(.maskControl)
      flags.insert(.maskAlternate)
    case "--shift":
      flags.insert(.maskShift)
    case "--command":
      flags.insert(.maskCommand)
    case "--no-activate":
      activate = false
    default:
      fail("unknown key option: \(option)")
    }
  }
  if activate {
    _ = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    usleep(250_000)
  }
  guard let source = CGEventSource(stateID: .combinedSessionState) else {
    fail("could not create a CGEventSource")
  }
  guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
    fail("could not create CGEvent key events")
  }
  down.flags = flags
  up.flags = flags
  down.post(tap: .cghidEventTap)
  usleep(30_000)
  up.post(tap: .cghidEventTap)
  print("sent key \(keyCode) to \(pid)")
case "type":
  guard arguments.count >= 4, let pid = pid_t(arguments[2]) else {
    fail("type requires <pid> <text>")
  }
  guard let app = NSRunningApplication(processIdentifier: pid) else {
    fail("no running application for pid \(pid)")
  }
  _ = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
  usleep(150_000)
  let text = arguments[3]
  guard let source = CGEventSource(stateID: .combinedSessionState) else {
    fail("could not create a CGEventSource")
  }
  let utf16 = Array(text.utf16)
  if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
    down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
    down.post(tap: .cghidEventTap)
  }
  if let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
    up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
    up.post(tap: .cghidEventTap)
  }
  print("typed \(text.count) characters into \(pid)")
case "press":
  guard arguments.count >= 5, let pid = pid_t(arguments[2]) else {
    fail("press requires <pid> <identifier> <action>")
  }
  let app = AXUIElementCreateApplication(pid)
  guard let element = findInApplication(app, arguments[3]) else {
    fail("accessibility element not found: \(arguments[3])")
  }
  let error = AXUIElementPerformAction(element, arguments[4] as CFString)
  guard error == .success else {
    fail("could not perform \(arguments[4]) on \(arguments[3]): AXError \(error.rawValue)")
  }
  print("performed \(arguments[4]) on \(arguments[3])")
case "inspect":
  guard arguments.count >= 4, let pid = pid_t(arguments[2]) else {
    fail("inspect requires <pid> <identifier>")
  }
  let app = AXUIElementCreateApplication(pid)
  guard let element = findInApplication(app, arguments[3]) else {
    print(JSONString(["exists": false]).render())
    exit(0)
  }
  print(
    JSONString([
      "exists": true,
      "identifier": arguments[3],
      "role": stringAttribute(element, kAXRoleAttribute) ?? "",
      "description": stringAttribute(element, kAXDescriptionAttribute) ?? "",
      "value": stringAttribute(element, kAXValueAttribute) ?? "",
      "actions": actions(element),
    ]).render()
  )
case "has-dialog":
  guard arguments.count >= 3, let pid = pid_t(arguments[2]) else {
    fail("has-dialog requires <pid>")
  }
  let app = AXUIElementCreateApplication(pid)
  print(findInApplication(app, "a11y.dialog") == nil ? "false" : "true")
case "menu-open":
  guard arguments.count >= 4, let pid = pid_t(arguments[2]) else {
    fail("menu-open requires <pid> <menuTitle>")
  }
  let app = AXUIElementCreateApplication(pid)
  guard let item = menuBarItem(app, title: arguments[3]) else {
    fail("menu bar item not found: \(arguments[3])")
  }
  let error = AXUIElementPerformAction(item, kAXPressAction as CFString)
  guard error == .success else {
    fail("could not open menu \(arguments[3]): AXError \(error.rawValue)")
  }
  print(
    JSONString([
      "opened": arguments[3],
      "role": stringAttribute(item, kAXRoleAttribute) ?? "",
      "actions": actions(item),
    ]).render()
  )
case "menu-press":
  guard arguments.count >= 5, let pid = pid_t(arguments[2]) else {
    fail("menu-press requires <pid> <menuTitle> <itemTitle>")
  }
  let app = AXUIElementCreateApplication(pid)
  guard let barItem = menuBarItem(app, title: arguments[3]) else {
    fail("menu bar item not found: \(arguments[3])")
  }
  let openError = AXUIElementPerformAction(barItem, kAXPressAction as CFString)
  guard openError == .success else {
    fail("could not open menu \(arguments[3]): AXError \(openError.rawValue)")
  }
  usleep(300_000)
  guard let item = menuItem(in: barItem, title: arguments[4]) else {
    fail("menu item not found: \(arguments[4])")
  }
  let error = AXUIElementPerformAction(item, kAXPressAction as CFString)
  guard error == .success else {
    fail("could not press menu item \(arguments[4]): AXError \(error.rawValue)")
  }
  print(
    JSONString([
      "menu": arguments[3],
      "item": arguments[4],
      "role": stringAttribute(item, kAXRoleAttribute) ?? "",
      "actions": actions(item),
    ]).render()
  )
case "windows":
  guard arguments.count >= 3, let pid = pid_t(arguments[2]) else {
    fail("windows requires <pid>")
  }
  let app = AXUIElementCreateApplication(pid)
  let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
  let mainWindow: AXUIElement? = attribute(app, kAXMainWindowAttribute).flatMap {
    guard CFGetTypeID($0) == AXUIElementGetTypeID() else { return nil }
    return unsafeBitCast($0, to: AXUIElement.self)
  }
  let descriptions = windows.map { window in
    [
      "title": stringAttribute(window, kAXTitleAttribute) ?? "",
      "role": stringAttribute(window, kAXRoleAttribute) ?? "",
      "main": mainWindow.map { CFEqual($0, window) } ?? false,
    ] as [String: Any]
  }
  print(JSONString(["count": windows.count, "windows": descriptions]).render())
case "raise-window":
  guard arguments.count >= 4, let pid = pid_t(arguments[2]) else {
    fail("raise-window requires <pid> <title>")
  }
  let app = AXUIElementCreateApplication(pid)
  let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
  let title = arguments[3]
  guard let window = windows.first(where: {
    stringAttribute($0, kAXTitleAttribute) == title
  }) else {
    fail("window not found: \(title)")
  }
  let raiseError = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
  guard raiseError == .success else {
    fail("could not raise \(title): AXError \(raiseError.rawValue)")
  }
  _ = AXUIElementSetAttributeValue(
    window,
    kAXMainAttribute as CFString,
    kCFBooleanTrue
  )
  _ = AXUIElementSetAttributeValue(
    window,
    kAXFocusedAttribute as CFString,
    kCFBooleanTrue
  )
  print(
    JSONString([
      "raised": title,
      "role": stringAttribute(window, kAXRoleAttribute) ?? "",
    ]).render()
  )
default:
  fail("unknown mode: \(arguments[1])")
}

struct JSONString {
  let value: Any
  init(_ value: Any) { self.value = value }
  func render() -> String {
    guard JSONSerialization.isValidJSONObject(value),
      let data = try? JSONSerialization.data(withJSONObject: value, options: []),
      let text = String(data: data, encoding: .utf8)
    else {
      return "{}"
    }
    return text
  }
}
