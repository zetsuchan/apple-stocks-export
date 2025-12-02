import Foundation

/// Extracts stock data from filesystem caches (fallback when AX is unavailable)
struct FilesystemExtractor: Sendable {
    let verbose: Bool

    // Known cache locations
    private let widgetContainer: String
    private let stockRecordPath: String
    private let cachedDataPath: String

    init(verbose: Bool = false) {
        self.verbose = verbose

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        self.widgetContainer = "\(home)/Library/Containers/com.apple.stocks.widget"
        self.stockRecordPath = "\(widgetContainer)/Data/Library/Caches/com.apple.news.public-production-143441/stock-record-source"
        self.cachedDataPath = "\(widgetContainer)/Data/Library/Caches/com.apple.stocks.widget/fsCachedData"
    }

    /// Check if cache files are accessible
    func checkAccess() -> (stockRecord: Bool, cachedData: Bool) {
        let fm = FileManager.default
        let stockRecordExists = fm.fileExists(atPath: stockRecordPath)
        let cachedDataExists = fm.fileExists(atPath: cachedDataPath)
        return (stockRecordExists, cachedDataExists)
    }

    /// Extract stock data from filesystem caches
    func extract() throws -> [StockItem] {
        var symbolsFromRecord: [String: StockItem] = [:]
        var priceData: [String: StockItem] = [:]

        // Step 1: Parse stock-record-source for symbols
        do {
            let symbols = try parseStockRecordSource()
            for symbol in symbols {
                symbolsFromRecord[symbol] = StockItem(symbol: symbol)
            }
            if verbose {
                fputs("Found \(symbols.count) symbols in stock-record-source\n", stderr)
            }
        } catch {
            if verbose {
                fputs("Warning: Could not parse stock-record-source: \(error)\n", stderr)
            }
        }

        // Step 2: Parse fsCachedData for price information
        do {
            priceData = try parseCachedDataFiles()
            if verbose {
                fputs("Found price data for \(priceData.count) symbols in cached data\n", stderr)
            }
        } catch {
            if verbose {
                fputs("Warning: Could not parse cached data: \(error)\n", stderr)
            }
        }

        // Step 3: Merge data - prefer price data as it's more complete
        var results: [String: StockItem] = [:]

        // Start with symbols from record
        for (symbol, item) in symbolsFromRecord {
            results[symbol] = item
        }

        // Merge/add price data (this has more info)
        for (symbol, item) in priceData {
            if let existing = results[symbol] {
                results[symbol] = existing.merging(with: item)
            } else {
                results[symbol] = item
            }
        }

        // If we have cached data but no record symbols, use cached data symbols
        if symbolsFromRecord.isEmpty && !priceData.isEmpty {
            return Array(priceData.values)
        }

        // Return only symbols that were in the record (those are the watched ones)
        // but enriched with price data
        if !symbolsFromRecord.isEmpty {
            return symbolsFromRecord.keys.compactMap { results[$0] }
        }

        return Array(results.values)
    }

    // MARK: - Stock Record Source Parsing

    /// Parse the binary stock-record-source file for symbols
    private func parseStockRecordSource() throws -> [String] {
        let url = URL(fileURLWithPath: stockRecordPath)
        let data = try Data(contentsOf: url)

        var symbols: Set<String> = []

        // The file contains JSON records embedded in binary data
        // Pattern: {"stockEntityID":"...","symbol":"XXX",...}
        if let content = String(data: data, encoding: .utf8) {
            symbols = extractSymbolsFromJSON(content)
        } else {
            // Try as binary with string extraction
            let content = extractStringsFromBinary(data)
            symbols = extractSymbolsFromJSON(content)
        }

        return Array(symbols).sorted()
    }

    /// Extract strings from binary data
    private func extractStringsFromBinary(_ data: Data) -> String {
        // Convert to string, replacing non-printable chars
        var result = ""
        var currentString = ""

        for byte in data {
            if byte >= 32 && byte < 127 {
                currentString.append(Character(UnicodeScalar(byte)))
            } else {
                if currentString.count > 3 {
                    result += currentString + " "
                }
                currentString = ""
            }
        }

        if currentString.count > 3 {
            result += currentString
        }

        return result
    }

    /// Extract symbols from JSON-like content
    private func extractSymbolsFromJSON(_ content: String) -> Set<String> {
        var symbols: Set<String> = []

        // Look for "symbol":"XXX" patterns
        let pattern = #""symbol"\s*:\s*"([^"]+)""#
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let range = NSRange(content.startIndex..., in: content)
            let matches = regex.matches(in: content, options: [], range: range)

            for match in matches {
                if let symbolRange = Range(match.range(at: 1), in: content) {
                    let symbol = String(content[symbolRange])
                    symbols.insert(symbol)
                }
            }
        }

        return symbols
    }

    // MARK: - Cached Data Parsing

    /// Parse fsCachedData files for price information
    private func parseCachedDataFiles() throws -> [String: StockItem] {
        let fm = FileManager.default
        var results: [String: StockItem] = [:]

        guard fm.fileExists(atPath: cachedDataPath) else {
            throw ExtractionError.filesystemError("Cached data directory not found")
        }

        let files = try fm.contentsOfDirectory(atPath: cachedDataPath)

        for file in files {
            let filePath = "\(cachedDataPath)/\(file)"
            do {
                let items = try parseCachedDataFile(at: filePath)
                for item in items {
                    if let existing = results[item.symbol] {
                        results[item.symbol] = existing.merging(with: item)
                    } else {
                        results[item.symbol] = item
                    }
                }
            } catch {
                // Skip files that can't be parsed
                if verbose {
                    fputs("  Skipping \(file): \(error)\n", stderr)
                }
            }
        }

        return results
    }

    /// Parse a single cached data file
    private func parseCachedDataFile(at path: String) throws -> [StockItem] {
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url)

        // Try to parse as JSON
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            return []
        }

        var items: [StockItem] = []

        // The cached data format has symbol as top-level key
        // Example: {"GLTR":{"query":{"results":{"item":{"response":{...}}}}}}
        for (symbol, value) in json {
            // Skip non-symbol keys
            guard StockItem.isTickerSymbol(symbol) else { continue }

            var item = StockItem(symbol: symbol)

            // Try to extract price data from the nested structure
            if let data = value as? [String: Any] {
                extractPriceData(from: data, into: &item)
            }

            items.append(item)
        }

        return items
    }

    /// Extract price data from nested JSON structure
    /// Format: {"SYMBOL": {"query": {"results": {"item": {"response": {"data-series": {...}}}}}}}
    private func extractPriceData(from json: [String: Any], into item: inout StockItem) {
        // Try to navigate the Apple Stocks cache format:
        // query -> results -> item -> response -> data-series -> series -> values
        if let query = json["query"] as? [String: Any],
           let results = query["results"] as? [String: Any],
           let resultItem = results["item"] as? [String: Any],
           let response = resultItem["response"] as? [String: Any],
           let dataSeries = response["data-series"] as? [String: Any],
           let series = dataSeries["series"] as? [String: Any] {

            // Extract from values -> value array
            if let values = series["values"] as? [String: Any],
               let valueArray = values["value"] as? [[String: Any]] {
                for v in valueArray {
                    if let id = v["id"] as? String, id == "close" {
                        // Use max as the most recent price, or min as fallback
                        if let maxPrice = v["max"] as? String {
                            item.price = maxPrice
                        } else if let minPrice = v["min"] as? String {
                            item.price = minPrice
                        }
                    }
                }
            }

            // Try to get the latest price from the "p" array (time series)
            if let pArray = series["p"] as? [[String: Any]], let lastPoint = pArray.last {
                if let vArray = lastPoint["v"] as? [String], vArray.count >= 1 {
                    // v array: [close, high, low, open, volume]
                    item.price = vArray[0]
                }
            }
        }

        // Fallback: search recursively for price values
        if item.price == nil {
            searchForPriceValues(in: json, into: &item)
        }
    }

    /// Recursively search for price values in JSON (fallback)
    private func searchForPriceValues(in json: [String: Any], into item: inout StockItem, depth: Int = 0) {
        guard depth < 10 else { return }

        for (key, value) in json {
            let lowKey = key.lowercased()

            // Skip timestamp-like numbers
            if let strValue = value as? String {
                // Skip if it looks like a timestamp (10+ digit number)
                if strValue.count >= 10, Int64(strValue) != nil, strValue.first != "-" && strValue.first != "+" {
                    continue
                }

                if (lowKey == "close" || lowKey == "price" || lowKey == "last") && item.price == nil {
                    item.price = strValue
                } else if lowKey == "change" && item.change == nil {
                    item.change = strValue
                } else if (lowKey == "changepercent" || lowKey == "change_percent" || lowKey == "pctchange") && item.changePercent == nil {
                    item.changePercent = strValue
                } else if (lowKey == "name" || lowKey == "companyname" || lowKey == "shortname") && item.name == nil {
                    item.name = strValue
                }
            } else if let numValue = value as? NSNumber {
                let doubleVal = numValue.doubleValue
                // Skip timestamps (values in the billions, typical Unix timestamps)
                if doubleVal > 1_000_000_000 && doubleVal < 2_000_000_000 {
                    continue
                }

                if (lowKey == "close" || lowKey == "price" || lowKey == "last" || lowKey == "regularmarketprice") && item.price == nil {
                    item.price = formatNumber(numValue)
                } else if (lowKey == "change" || lowKey == "regularmarketchange") && item.change == nil {
                    let formatted = formatNumber(numValue)
                    item.change = doubleVal >= 0 ? "+\(formatted)" : formatted
                } else if (lowKey.contains("percent") || lowKey.contains("pct")) && item.changePercent == nil {
                    item.changePercent = String(format: "%+.2f%%", doubleVal)
                }
            } else if let nested = value as? [String: Any] {
                searchForPriceValues(in: nested, into: &item, depth: depth + 1)
            } else if let array = value as? [[String: Any]] {
                for nested in array {
                    searchForPriceValues(in: nested, into: &item, depth: depth + 1)
                }
            }
        }
    }

    /// Format a number for display
    private func formatNumber(_ num: NSNumber) -> String {
        let value = num.doubleValue
        if value > 100 {
            return String(format: "%.2f", value)
        } else if value > 1 {
            return String(format: "%.2f", value)
        } else {
            return String(format: "%.4f", value)
        }
    }
}

// MARK: - Diagnostics

extension FilesystemExtractor {
    /// Print diagnostic information about available cache files
    func printDiagnostics() {
        let fm = FileManager.default

        print("=== Filesystem Cache Diagnostics ===")
        print("")

        // Check widget container
        print("Widget Container: \(widgetContainer)")
        print("  Exists: \(fm.fileExists(atPath: widgetContainer))")
        print("")

        // Check stock-record-source
        print("Stock Record Source: \(stockRecordPath)")
        if fm.fileExists(atPath: stockRecordPath) {
            print("  Exists: true")
            if let attrs = try? fm.attributesOfItem(atPath: stockRecordPath),
               let size = attrs[.size] as? Int64 {
                print("  Size: \(size) bytes")
            }
            if let symbols = try? parseStockRecordSource() {
                print("  Symbols found: \(symbols.count)")
                print("  Sample: \(symbols.prefix(10).joined(separator: ", "))")
            }
        } else {
            print("  Exists: false")
        }
        print("")

        // Check cached data
        print("Cached Data Directory: \(cachedDataPath)")
        if fm.fileExists(atPath: cachedDataPath) {
            print("  Exists: true")
            if let files = try? fm.contentsOfDirectory(atPath: cachedDataPath) {
                print("  Files: \(files.count)")
            }
        } else {
            print("  Exists: false")
        }
    }
}
