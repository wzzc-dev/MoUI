#!/usr/bin/env swift

import ApplicationServices
import AppKit
import Foundation

private enum ProbeError: Error, CustomStringConvertible {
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
  let urlContains: String
  let maxDepth: Int

  static func parse() throws -> Options {
    var pid: pid_t?
    var urlContains = ""
    var maxDepth = 24
    var index = 1
    while index < CommandLine.arguments.count {
      switch CommandLine.arguments[index] {
      case "--pid":
        index += 1
        guard index < CommandLine.arguments.count,
              let value = Int32(CommandLine.arguments[index]), value > 0 else {
          throw ProbeError.usage("--pid requires a positive process id")
        }
        pid = value
      case "--url-contains":
        index += 1
        guard index < CommandLine.arguments.count else {
          throw ProbeError.usage("--url-contains requires a value")
        }
        urlContains = CommandLine.arguments[index]
      case "--max-depth":
        index += 1
        guard index < CommandLine.arguments.count,
              let value = Int(CommandLine.arguments[index]), value > 0 else {
          throw ProbeError.usage("--max-depth requires a positive integer")
        }
        maxDepth = value
      case "--help", "-h":
        throw ProbeError.usage(
          "Usage: web-accessibility-tree-dump --pid PID [--url-contains TEXT] [--max-depth N]"
        )
      default:
        throw ProbeError.usage("unknown argument: \(CommandLine.arguments[index])")
      }
      index += 1
    }
    guard let pid else { throw ProbeError.usage("--pid is required") }
    return Options(pid: pid, urlContains: urlContains, maxDepth: maxDepth)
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

private func boolAttribute(_ element: AXUIElement, _ name: String) -> Bool? {
  (attribute(element, name) as? NSNumber)?.boolValue
}

private func numberAttribute(_ element: AXUIElement, _ name: String) -> Double? {
  (attribute(element, name) as? NSNumber)?.doubleValue
}

private func elementsAttribute(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
  attribute(element, name) as? [AXUIElement] ?? []
}

private func actionNames(_ element: AXUIElement) -> [String] {
  var names: CFArray?
  guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
  return (names as? [String] ?? []).sorted()
}

private func scalarValue(_ value: CFTypeRef?) -> Any? {
  guard let value else { return nil }
  if let string = value as? String { return string }
  if let number = value as? NSNumber { return number }
  return nil
}

private func describeNode(_ element: AXUIElement, depth: Int) -> [String: Any] {
  var node: [String: Any] = [
    "role": stringAttribute(element, kAXRoleAttribute) ?? "",
    "subrole": stringAttribute(element, kAXSubroleAttribute) ?? "",
    "title": stringAttribute(element, kAXTitleAttribute) ?? "",
    "description": stringAttribute(element, kAXDescriptionAttribute) ?? "",
    "domIdentifier": stringAttribute(element, "AXDOMIdentifier") ?? "",
    "identifier": stringAttribute(element, kAXIdentifierAttribute) ?? "",
    "depth": depth,
    "actions": actionNames(element),
  ]
  for (key, name) in [
    ("value", kAXValueAttribute),
    ("valueDescription", kAXValueDescriptionAttribute),
    ("minValue", kAXMinValueAttribute),
    ("maxValue", kAXMaxValueAttribute),
  ] {
    if let value = scalarValue(attribute(element, name)) {
      node[key] = value
    }
  }
  for (key, name) in [
    ("enabled", kAXEnabledAttribute),
    ("focused", kAXFocusedAttribute),
    ("selected", kAXSelectedAttribute),
    ("expanded", kAXExpandedAttribute),
    ("modal", kAXModalAttribute),
  ] {
    if let value = boolAttribute(element, name) {
      node[key] = value
    }
  }
  return node
}

private struct WebAreaMatch {
  let url: String
  let windowTitle: String
  let nodes: [[String: Any]]
  let nodeCount: Int
}

private struct TreeScanner {
  let options: Options
  private var seen = Set<CFHashCode>()

  init(options: Options) {
    self.options = options
  }

  mutating func findWebArea(_ element: AXUIElement, depth: Int) -> WebAreaMatch? {
    if depth > options.maxDepth { return nil }
    let hash = CFHash(element)
    if seen.contains(hash) { return nil }
    seen.insert(hash)
    if stringAttribute(element, kAXRoleAttribute) == "AXWebArea" {
      let url = stringAttribute(element, "AXURL") ?? ""
      if options.urlContains.isEmpty || url.contains(options.urlContains) {
        let windowTitle: String
        if let windowValue = attribute(element, kAXWindowAttribute) {
          let window = unsafeBitCast(windowValue, to: AXUIElement.self)
          windowTitle = stringAttribute(window, kAXTitleAttribute) ?? ""
        } else {
          windowTitle = ""
        }
        let nodes = serializeWebSubtree(element, depth: 0)
        return WebAreaMatch(
          url: url,
          windowTitle: windowTitle,
          nodes: nodes,
          nodeCount: nodes.count
        )
      }
    }
    for child in elementsAttribute(element, kAXChildrenAttribute) {
      if let match = findWebArea(child, depth: depth + 1) { return match }
    }
    return nil
  }

  private func serializeWebSubtree(
    _ element: AXUIElement,
    depth: Int
  ) -> [[String: Any]] {
    if depth > options.maxDepth { return [] }
    var nodes = [describeNode(element, depth: depth)]
    for child in elementsAttribute(element, kAXChildrenAttribute) {
      nodes.append(contentsOf: serializeWebSubtree(child, depth: depth + 1))
    }
    return nodes
  }
}

private func run() throws {
  let options = try Options.parse()
  guard AXIsProcessTrusted() else {
    throw ProbeError.accessibility(
      "the invoking host is not trusted for macOS Accessibility; grant Accessibility permission and rerun"
    )
  }
  let app = AXUIElementCreateApplication(options.pid)
  var scanner = TreeScanner(options: options)
  guard let match = scanner.findWebArea(app, depth: 0) else {
    throw ProbeError.accessibility(
      "no AXWebArea matching \(options.urlContains.isEmpty ? "any URL" : options.urlContains) was found for pid \(options.pid)"
    )
  }
  let payload: [String: Any] = [
    "source": "macos-axuiElement-webarea",
    "pid": options.pid,
    "capturedAt": ISO8601DateFormatter().string(from: Date()),
    "host": ProcessInfo.processInfo.operatingSystemVersionString,
    "webArea": [
      "url": match.url,
      "windowTitle": match.windowTitle,
    ],
    "nodeCount": match.nodeCount,
    "nodes": match.nodes,
  ]
  let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
  FileHandle.standardOutput.write(data)
  FileHandle.standardOutput.write(Data([10]))
}

do {
  try run()
} catch {
  FileHandle.standardError.write(
    Data("web-accessibility-tree-dump: \(error)\n".utf8)
  )
  exit(2)
}
