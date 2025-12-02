import ApplicationServices
import AppKit

// MARK: - Permission Check

/// The prompt option key for AXIsProcessTrustedWithOptions
/// Using the string value directly to avoid Swift 6 concurrency issues with the global constant
private let axTrustedPromptKey = "AXTrustedCheckOptionPrompt"

/// Check if accessibility permissions are granted, prompting if not
func checkAccessibilityPermissions(prompt: Bool = true) -> Bool {
    if prompt {
        let options = [axTrustedPromptKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    } else {
        return AXIsProcessTrusted()
    }
}

// MARK: - App Discovery

/// Find a running application by bundle identifier
func findRunningApp(bundleId: String) -> NSRunningApplication? {
    NSWorkspace.shared.runningApplications.first {
        $0.bundleIdentifier == bundleId
    }
}

/// Create an AXUIElement for an application
func createAppElement(pid: pid_t) -> AXUIElement {
    AXUIElementCreateApplication(pid)
}

// MARK: - Attribute Access

/// Get attribute value from an AX element (generic)
func getAttributeValue<T>(_ element: AXUIElement, _ attribute: String) -> T? {
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    guard result == .success else { return nil }
    return value as? T
}

/// Get all attribute names for an element
func getAttributeNames(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    let result = AXUIElementCopyAttributeNames(element, &names)
    guard result == .success, let names = names else { return [] }
    return names as! [String]
}

/// Get children of an element
func getChildren(_ element: AXUIElement) -> [AXUIElement] {
    getAttributeValue(element, kAXChildrenAttribute) ?? []
}

/// Get role of an element
func getRole(_ element: AXUIElement) -> String? {
    getAttributeValue(element, kAXRoleAttribute)
}

/// Get subrole of an element
func getSubrole(_ element: AXUIElement) -> String? {
    getAttributeValue(element, kAXSubroleAttribute)
}

/// Get title/name of an element
func getTitle(_ element: AXUIElement) -> String? {
    getAttributeValue(element, kAXTitleAttribute)
}

/// Get value of an element as Any
func getValue(_ element: AXUIElement) -> Any? {
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
    guard result == .success else { return nil }
    return value
}

/// Get value as string
func getValueString(_ element: AXUIElement) -> String? {
    if let value = getValue(element) {
        if let str = value as? String { return str }
        return String(describing: value)
    }
    return nil
}

/// Get description of an element
func getDescription(_ element: AXUIElement) -> String? {
    getAttributeValue(element, kAXDescriptionAttribute)
}

/// Get identifier of an element
func getIdentifier(_ element: AXUIElement) -> String? {
    getAttributeValue(element, "AXIdentifier")
}

/// Get help text of an element
func getHelp(_ element: AXUIElement) -> String? {
    getAttributeValue(element, kAXHelpAttribute)
}

/// Get rows from a table/outline element
func getRows(_ element: AXUIElement) -> [AXUIElement] {
    getAttributeValue(element, kAXRowsAttribute) ?? []
}

/// Get visible rows from a table/outline element
func getVisibleRows(_ element: AXUIElement) -> [AXUIElement] {
    getAttributeValue(element, kAXVisibleRowsAttribute) ?? []
}

/// Get cells from a row element
func getCells(_ element: AXUIElement) -> [AXUIElement] {
    if let cells: [AXUIElement] = getAttributeValue(element, "AXCells") {
        return cells
    }
    return getChildren(element)
}

// MARK: - Tree Traversal

/// Find elements matching a predicate using DFS
func findElements(
    in element: AXUIElement,
    maxDepth: Int = 20,
    where predicate: (AXUIElement) -> Bool
) -> [AXUIElement] {
    var results: [AXUIElement] = []
    findElementsDFS(element, depth: 0, maxDepth: maxDepth, predicate: predicate, results: &results)
    return results
}

private func findElementsDFS(
    _ element: AXUIElement,
    depth: Int,
    maxDepth: Int,
    predicate: (AXUIElement) -> Bool,
    results: inout [AXUIElement]
) {
    guard depth < maxDepth else { return }

    if predicate(element) {
        results.append(element)
    }

    for child in getChildren(element) {
        findElementsDFS(child, depth: depth + 1, maxDepth: maxDepth, predicate: predicate, results: &results)
    }
}

/// Find first element matching a predicate using DFS
func findFirstElement(
    in element: AXUIElement,
    maxDepth: Int = 20,
    where predicate: (AXUIElement) -> Bool
) -> AXUIElement? {
    if predicate(element) {
        return element
    }

    guard maxDepth > 0 else { return nil }

    for child in getChildren(element) {
        if let found = findFirstElement(in: child, maxDepth: maxDepth - 1, where: predicate) {
            return found
        }
    }

    return nil
}

// MARK: - Debug Helpers

/// Truncate a string for display
func truncate(_ str: String, _ maxLen: Int) -> String {
    if str.count <= maxLen { return str }
    return String(str.prefix(maxLen)) + "..."
}

/// Recursively dump the accessibility tree for debugging
func dumpElement(_ element: AXUIElement, depth: Int = 0, maxDepth: Int = 10) {
    guard depth < maxDepth else { return }

    let indent = String(repeating: "  ", count: depth)
    let role = getRole(element) ?? "?"
    let subrole = getSubrole(element)
    let title = getTitle(element)
    let value = getValueString(element)
    let desc = getDescription(element)
    let identifier = getIdentifier(element)

    var info = "[\(role)"
    if let sr = subrole { info += "/\(sr)" }
    info += "]"

    if let id = identifier { info += " id='\(id)'" }
    if let t = title, !t.isEmpty { info += " title='\(truncate(t, 50))'" }
    if let v = value, !v.isEmpty { info += " value='\(truncate(v, 50))'" }
    if let d = desc, !d.isEmpty { info += " desc='\(truncate(d, 50))'" }

    print("\(indent)\(info)")

    for child in getChildren(element) {
        dumpElement(child, depth: depth + 1, maxDepth: maxDepth)
    }
}
