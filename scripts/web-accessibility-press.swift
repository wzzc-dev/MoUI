#!/usr/bin/env swift

import ApplicationServices
import Foundation

private enum PressError: Error, CustomStringConvertible {
  case usage(String)
  case accessibility(String)

  var description: String {
    switch self {
    case .usage(let message), .accessibility(let message):
      return message
    }
  }
}

private struct Options {
  let pid: pid_t
  let domIdentifier: String
  let action: String
  let urlContains: String
  let maxDepth: Int

  static func parse() throws -> Options {
    var pid: pid_t?
    var domIdentifier = ""
    var action = "AXPress"
    var urlContains = ""
    var maxDepth = 32
    var index = 1
    while index < CommandLine.arguments.count {
      switch CommandLine.arguments[index] {
      case "--pid":
        index += 1
        guard index < CommandLine.arguments.count,
              let value = Int32(CommandLine.arguments[index]), value > 0 else {
          throw PressError.usage("--pid requires a positive process id")
        }
        pid = value
      case "--dom-identifier":
        index += 1
        guard index < CommandLine.arguments.count else {
          throw PressError.usage("--dom-identifier requires a value")
        }
        domIdentifier = CommandLine.arguments[index]
      case "--action":
        index += 1
        guard index < CommandLine.arguments.count else {
          throw PressError.usage("--action requires a value")
        }
        action = CommandLine.arguments[index]
      case "--url-contains":
        index += 1
        guard index < CommandLine.arguments.count else {
          throw PressError.usage("--url-contains requires a value")
        }
        urlContains = CommandLine.arguments[index]
      case "--max-depth":
        index += 1
        guard index < CommandLine.arguments.count,
              let value = Int(CommandLine.arguments[index]), value > 0 else {
          throw PressError.usage("--max-depth requires a positive integer")
        }
        maxDepth = value
      case "--help", "-h":
        throw PressError.usage(
          "Usage: web-accessibility-press --pid PID --dom-identifier ID [--action AXPress] [--url-contains TEXT] [--max-depth N]"
        )
      default:
        throw PressError.usage("unknown argument: \(CommandLine.arguments[index])")
      }
      index += 1
    }
    guard let pid else { throw PressError.usage("--pid is required") }
    guard !domIdentifier.isEmpty else {
      throw PressError.usage("--dom-identifier is required")
    }
    return Options(
      pid: pid,
      domIdentifier: domIdentifier,
      action: action,
      urlContains: urlContains,
      maxDepth: maxDepth
    )
  }
}

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
  return error == .success ? value : nil
}

private func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
  if let string = attribute(element, name) as? String { return string }
  if let url = attribute(element, name) as? URL { return url.absoluteString }
  if let url = attribute(element, name) as? NSURL { return url.absoluteString }
  return nil
}

private func elementsAttribute(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
  attribute(element, name) as? [AXUIElement] ?? []
}

private func actionNames(_ element: AXUIElement) -> [String] {
  var names: CFArray?
  guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
  return (names as? [String] ?? []).sorted()
}

private struct NodeScanner {
  let options: Options
  private var seen = Set<CFHashCode>()

  init(options: Options) {
    self.options = options
  }

  mutating func find(_ element: AXUIElement, depth: Int) -> AXUIElement? {
    if depth > options.maxDepth { return nil }
    let hash = CFHash(element)
    if seen.contains(hash) { return nil }
    seen.insert(hash)
    if stringAttribute(element, "AXDOMIdentifier") == options.domIdentifier {
      return element
    }
    for child in elementsAttribute(element, kAXChildrenAttribute) {
      if let match = find(child, depth: depth + 1) { return match }
    }
    return nil
  }
}

private func describe(_ element: AXUIElement) -> [String: Any] {
  [
    "role": stringAttribute(element, kAXRoleAttribute) ?? "",
    "subrole": stringAttribute(element, kAXSubroleAttribute) ?? "",
    "title": stringAttribute(element, kAXTitleAttribute) ?? "",
    "description": stringAttribute(element, kAXDescriptionAttribute) ?? "",
    "domIdentifier": stringAttribute(element, "AXDOMIdentifier") ?? "",
    "actions": actionNames(element),
  ]
}

private func run() throws {
  let options = try Options.parse()
  guard AXIsProcessTrusted() else {
    throw PressError.accessibility(
      "the invoking host is not trusted for macOS Accessibility; grant Accessibility permission and rerun"
    )
  }
  let app = AXUIElementCreateApplication(options.pid)
  var scanner = NodeScanner(options: options)
  guard let element = scanner.find(app, depth: 0) else {
    throw PressError.accessibility(
      "AXDOMIdentifier \(options.domIdentifier) was not found for pid \(options.pid)"
    )
  }
  let actions = actionNames(element)
  guard actions.contains(options.action) else {
    throw PressError.accessibility(
      "AXDOMIdentifier \(options.domIdentifier) does not expose \(options.action); actions=\(actions)"
    )
  }
  let target = describe(element)
  let status = AXUIElementPerformAction(element, options.action as CFString)
  guard status == .success else {
    throw PressError.accessibility(
      "AXUIElementPerformAction \(options.action) failed with status \(status.rawValue)"
    )
  }
  let payload: [String: Any] = [
    "source": "macos-axuiElement-perform-action",
    "pid": options.pid,
    "action": options.action,
    "status": "passed",
    "target": target,
  ]
  let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
  FileHandle.standardOutput.write(data)
  FileHandle.standardOutput.write(Data([10]))
}

do {
  try run()
} catch {
  FileHandle.standardError.write(
    Data("web-accessibility-press: \(error)\n".utf8)
  )
  exit(2)
}
