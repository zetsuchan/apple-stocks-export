import Foundation

/// Handles CSV output formatting and writing
struct CSVWriter {

    /// Write stock items to CSV format
    /// - Parameters:
    ///   - items: Array of stock items to write
    ///   - includeHeader: Whether to include the header row
    ///   - path: Optional file path; writes to stdout if nil
    static func write(items: [StockItem], includeHeader: Bool, to path: String?) throws {
        var lines: [String] = []

        if includeHeader {
            lines.append(StockItem.csvHeader)
        }

        // Sort by symbol for consistent output
        let sorted = items.sorted()
        lines.append(contentsOf: sorted.map { $0.csvRow })

        let output = lines.joined(separator: "\n") + "\n"

        if let path = path {
            let expandedPath = NSString(string: path).expandingTildeInPath
            try output.write(toFile: expandedPath, atomically: true, encoding: .utf8)
        } else {
            // Write to stdout
            print(output, terminator: "")
        }
    }

    /// Write to stdout only
    static func writeToStdout(items: [StockItem], includeHeader: Bool) {
        try? write(items: items, includeHeader: includeHeader, to: nil)
    }
}

// MARK: - JSON Output (Alternative format)

extension CSVWriter {
    /// Write stock items as JSON
    static func writeJSON(items: [StockItem], to path: String?) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let sorted = items.sorted()
        let data = try encoder.encode(sorted)

        guard let jsonString = String(data: data, encoding: .utf8) else {
            throw CSVWriterError.encodingFailed
        }

        if let path = path {
            let expandedPath = NSString(string: path).expandingTildeInPath
            try jsonString.write(toFile: expandedPath, atomically: true, encoding: .utf8)
        } else {
            print(jsonString)
        }
    }
}

enum CSVWriterError: Error, CustomStringConvertible {
    case encodingFailed
    case fileWriteFailed(String)

    var description: String {
        switch self {
        case .encodingFailed:
            return "Failed to encode data"
        case .fileWriteFailed(let path):
            return "Failed to write to file: \(path)"
        }
    }
}
