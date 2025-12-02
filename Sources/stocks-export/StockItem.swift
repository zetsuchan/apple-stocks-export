import Foundation

/// Represents a stock item with all available data
struct StockItem: Codable, Sendable {
    let symbol: String
    var name: String?
    var price: String?
    var change: String?
    var changePercent: String?
    var additionalInfo: [String: String]?

    /// CSV row representation
    var csvRow: String {
        let fields = [
            escapeCSV(symbol),
            escapeCSV(name ?? ""),
            escapeCSV(price ?? ""),
            escapeCSV(change ?? ""),
            escapeCSV(changePercent ?? "")
        ]
        return fields.joined(separator: ",")
    }

    /// CSV header row
    static var csvHeader: String {
        "Symbol,Name,Price,Change,Change%"
    }

    /// Escape a value for CSV format
    private func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}

// MARK: - Parsing Helpers

extension StockItem {
    /// Check if a string looks like a ticker symbol
    static func isTickerSymbol(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        // Ticker symbols: 1-6 uppercase letters, may include dots/hyphens for international/crypto
        // Examples: AAPL, BRK.A, ATOM-USD, ^GSPC (index)
        let pattern = "^\\^?[A-Z]{1,6}([.-][A-Z0-9]+)?$"
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    /// Check if a string looks like a price
    static func isPrice(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        // Prices: optional currency symbol, digits with optional commas and decimals
        let pattern = "^[$€£¥]?[0-9,]+\\.?[0-9]*$"
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    /// Check if a string looks like a change value
    static func isChange(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        // Changes: start with + or - followed by digits
        let pattern = "^[+-][0-9,]+\\.?[0-9]*$"
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    /// Check if a string looks like a percentage
    static func isPercentage(_ s: String) -> Bool {
        s.contains("%")
    }

    /// Parse an array of text values into a StockItem
    static func parse(from values: [String]) -> StockItem? {
        let cleaned = values.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !cleaned.isEmpty else { return nil }

        var symbol: String?
        var name: String?
        var price: String?
        var change: String?
        var changePercent: String?
        var others: [String] = []

        for value in cleaned {
            if isTickerSymbol(value) && symbol == nil {
                symbol = value
            } else if isPercentage(value) && changePercent == nil {
                changePercent = value
            } else if isChange(value) && change == nil {
                change = value
            } else if isPrice(value) && price == nil {
                price = value
            } else if name == nil && symbol != nil && !isPrice(value) {
                // First non-numeric value after symbol is likely the name
                name = value
            } else {
                others.append(value)
            }
        }

        // Must have at least a symbol
        guard let sym = symbol else { return nil }

        var item = StockItem(symbol: sym)
        item.name = name
        item.price = price
        item.change = change
        item.changePercent = changePercent

        if !others.isEmpty {
            item.additionalInfo = ["other": others.joined(separator: "; ")]
        }

        return item
    }
}

// MARK: - Merging

extension StockItem {
    /// Merge another StockItem's data into this one (fills missing fields)
    func merging(with other: StockItem) -> StockItem {
        var merged = self
        if merged.name == nil { merged.name = other.name }
        if merged.price == nil { merged.price = other.price }
        if merged.change == nil { merged.change = other.change }
        if merged.changePercent == nil { merged.changePercent = other.changePercent }
        if merged.additionalInfo == nil {
            merged.additionalInfo = other.additionalInfo
        } else if let otherInfo = other.additionalInfo {
            merged.additionalInfo?.merge(otherInfo) { current, _ in current }
        }
        return merged
    }
}

// MARK: - Comparable

extension StockItem: Comparable {
    static func < (lhs: StockItem, rhs: StockItem) -> Bool {
        lhs.symbol < rhs.symbol
    }

    static func == (lhs: StockItem, rhs: StockItem) -> Bool {
        lhs.symbol == rhs.symbol
    }
}

extension StockItem: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(symbol)
    }
}
