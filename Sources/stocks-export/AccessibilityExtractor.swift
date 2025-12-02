import ApplicationServices
import AppKit
import Foundation

/// Extracts stock data from the running Stocks app using Accessibility API
struct AccessibilityExtractor: Sendable {
    private let stocksBundleId = "com.apple.stocks"
    let verbose: Bool

    init(verbose: Bool = false) {
        self.verbose = verbose
    }

    /// Dump the AX tree for debugging
    func dumpAccessibilityTree() throws {
        guard let stocksApp = findRunningApp(bundleId: stocksBundleId) else {
            throw ExtractionError.stocksNotRunning
        }

        let appElement = createAppElement(pid: stocksApp.processIdentifier)

        print("=== Stocks App Accessibility Tree ===")
        print("PID: \(stocksApp.processIdentifier)")
        print("")

        dumpElement(appElement, maxDepth: 15)
    }

    /// Extract watchlist data from the running Stocks app
    func extract() throws -> [StockItem] {
        // Step 1: Find Stocks app
        guard let stocksApp = findRunningApp(bundleId: stocksBundleId) else {
            throw ExtractionError.stocksNotRunning
        }

        if verbose {
            fputs("Found Stocks app (PID: \(stocksApp.processIdentifier))\n", stderr)
        }

        // Step 2: Get app element
        let appElement = createAppElement(pid: stocksApp.processIdentifier)

        // Step 3: Get main window
        guard let windows: [AXUIElement] = getAttributeValue(appElement, kAXWindowsAttribute),
              let mainWindow = windows.first else {
            throw ExtractionError.noWindowFound
        }

        if verbose {
            let windowTitle = getTitle(mainWindow) ?? "untitled"
            fputs("Found main window: \(windowTitle)\n", stderr)
        }

        // Step 4: Find the watchlist table/outline
        guard let watchlistElement = findWatchlistElement(in: mainWindow) else {
            throw ExtractionError.watchlistNotFound
        }

        if verbose {
            let role = getRole(watchlistElement) ?? "unknown"
            fputs("Found watchlist element: \(role)\n", stderr)
        }

        // Step 5: Extract stock items from rows
        return extractStockItems(from: watchlistElement)
    }

    /// Find the watchlist container element (AXTable, AXOutline, or AXList)
    private func findWatchlistElement(in window: AXUIElement) -> AXUIElement? {
        // Strategy 1: Look for AXOutline (common for list views in macOS)
        if let outline = findFirstElement(in: window, where: { getRole($0) == "AXOutline" }) {
            let rows = getRows(outline)
            if !rows.isEmpty {
                return outline
            }
        }

        // Strategy 2: Look for AXTable
        if let table = findFirstElement(in: window, where: { getRole($0) == "AXTable" }) {
            let rows = getRows(table)
            if !rows.isEmpty {
                return table
            }
        }

        // Strategy 3: Look for AXList
        if let list = findFirstElement(in: window, where: { getRole($0) == "AXList" }) {
            return list
        }

        // Strategy 4: Look for a scroll area containing rows
        let scrollAreas = findElements(in: window, where: { getRole($0) == "AXScrollArea" })
        for scrollArea in scrollAreas {
            let rows = findElements(in: scrollArea, maxDepth: 5, where: { getRole($0) == "AXRow" })
            if rows.count > 1 {
                return scrollArea
            }
        }

        // Strategy 5: Look for groups containing static text (might be a custom list)
        let groups = findElements(in: window, where: { getRole($0) == "AXGroup" })
        for group in groups {
            let texts = findElements(in: group, maxDepth: 3, where: { getRole($0) == "AXStaticText" })
            if texts.count > 5 {
                return group
            }
        }

        return nil
    }

    /// Extract stock items from the watchlist element
    private func extractStockItems(from container: AXUIElement) -> [StockItem] {
        var items: [StockItem] = []

        // Get rows from the container
        let rows: [AXUIElement]
        let role = getRole(container)

        if role == "AXOutline" || role == "AXTable" {
            // Use the rows attribute for outline/table
            rows = getRows(container)
        } else {
            // Find row elements via DFS
            rows = findElements(in: container, maxDepth: 5, where: { getRole($0) == "AXRow" })
        }

        if verbose {
            fputs("Found \(rows.count) rows\n", stderr)
        }

        for row in rows {
            if let item = extractStockItem(from: row) {
                items.append(item)
            }
        }

        // If no rows found, try extracting from groups or cells directly
        if items.isEmpty {
            let cells = findElements(in: container, maxDepth: 5, where: {
                let r = getRole($0)
                return r == "AXCell" || r == "AXGroup"
            })

            for cell in cells {
                if let item = extractStockItem(from: cell) {
                    items.append(item)
                }
            }
        }

        return items
    }

    /// Extract a single stock item from a row element
    private func extractStockItem(from row: AXUIElement) -> StockItem? {
        // Get all text content from the row
        var textValues: [String] = []
        collectTextValues(from: row, into: &textValues, maxDepth: 5)

        if verbose {
            let preview = textValues.prefix(5).joined(separator: " | ")
            fputs("  Row text: \(preview)\n", stderr)
        }

        // Filter empty values
        let values = textValues.filter { !$0.isEmpty }

        guard !values.isEmpty else { return nil }

        // Parse using StockItem's parser
        return StockItem.parse(from: values)
    }

    /// Recursively collect all text values from an element
    private func collectTextValues(from element: AXUIElement, into values: inout [String], maxDepth: Int) {
        guard maxDepth > 0 else { return }

        let role = getRole(element)

        // Collect text from static text elements
        if role == "AXStaticText" {
            if let value = getValueString(element) ?? getTitle(element) {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    values.append(trimmed)
                }
            }
        }

        // Also check for value on cells/groups
        if role == "AXCell" || role == "AXGroup" {
            if let value = getValueString(element), !value.isEmpty {
                values.append(value)
            }
        }

        // Check title attribute
        if let title = getTitle(element), !title.isEmpty, role != "AXStaticText" {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !values.contains(trimmed) {
                values.append(trimmed)
            }
        }

        // Recurse into children
        for child in getChildren(element) {
            collectTextValues(from: child, into: &values, maxDepth: maxDepth - 1)
        }
    }
}

// MARK: - Errors

enum ExtractionError: Error, CustomStringConvertible {
    case accessibilityDenied
    case stocksNotRunning
    case noWindowFound
    case watchlistNotFound
    case noDataExtracted
    case filesystemError(String)

    var description: String {
        switch self {
        case .accessibilityDenied:
            return """
            Accessibility permissions not granted.
            Please enable in: System Settings > Privacy & Security > Accessibility
            Add Terminal.app (or the application running this tool).
            """
        case .stocksNotRunning:
            return "Stocks app is not running. Please open Stocks.app and show your watchlist first."
        case .noWindowFound:
            return "Could not find Stocks window. Make sure the app is visible (not minimized)."
        case .watchlistNotFound:
            return "Could not locate the watchlist. Make sure the watchlist is visible in the Stocks app."
        case .noDataExtracted:
            return "No stock data could be extracted from the watchlist."
        case .filesystemError(let msg):
            return "Filesystem error: \(msg)"
        }
    }
}
