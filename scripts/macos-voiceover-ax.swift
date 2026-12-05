import ApplicationServices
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
  fail("usage: macos-voiceover-ax.swift <caption-window|focus|press|inspect|has-dialog> ...")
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
