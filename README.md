# Apple Stocks Export

<p align="center">
  <img src="images/freeing-stocks-data.png" alt="Freeing the Stocks Data" width="400">
</p>

A Swift CLI tool that extracts your Apple Stocks watchlist to CSV format. Works on macOS Sequoia and later.

## The Problem

Apple provides no official way to export your Stocks watchlist. The data is sandboxed and backed by CloudKit with no public API.

## The Solution

This tool uses two extraction methods with automatic fallback:

1. **Accessibility API** (Primary) - Scrapes the running Stocks.app UI in real-time
2. **Filesystem Cache** (Fallback) - Parses cached widget data when app isn't running

<p align="center">
  <img src="images/dual-extraction.png" alt="Dual-Extraction Pipeline" width="400">
</p>

## Installation

```bash
# Clone and build
git clone https://github.com/zetsuchan/apple-stocks-export.git
cd apple-stocks-export
swift build -c release

# Optional: install to PATH
cp .build/release/stocks-export /usr/local/bin/
```

**Requirements:**
- macOS 13.0+ (Ventura or later)
- Xcode 16+ / Swift 6.0+

## Usage

```bash
# Basic export to stdout
stocks-export

# Export to file
stocks-export -o ~/Desktop/watchlist.csv

# JSON output
stocks-export --json

# Force specific extraction method
stocks-export --method accessibility  # Requires Stocks.app running
stocks-export --method filesystem     # Uses cached data

# Verbose mode
stocks-export -v

# Debug commands
stocks-export --dump-tree    # Dump Accessibility tree structure
stocks-export --diagnosefs   # Show filesystem cache locations
```

## Output Format

```csv
Symbol,Name,Price,Change,Change%
AAPL,Apple Inc.,203.96,+1.23,+0.61%
MSFT,Microsoft Corporation,378.91,-1.45,-0.38%
GLTR,abrdn Physical Precious Metals Basket,138.14,+0.56,+0.41%
```

## Permissions

### For Accessibility API method:
1. System Settings → Privacy & Security → Accessibility
2. Add Terminal.app (or the built binary)

### For Filesystem method:
- Usually works without additional permissions
- If needed: System Settings → Privacy & Security → Full Disk Access → Add Terminal.app

## How It Works

<p align="center">
  <img src="images/parallel-agents.png" alt="Parallel Agents at Work" width="400">
</p>

### Accessibility Extraction
- Finds `com.apple.stocks` process via `NSWorkspace`
- Creates `AXUIElement` for the application
- Traverses the accessibility tree using DFS
- Locates `AXTable` or `AXOutline` containing watchlist rows
- Extracts `AXStaticText` values from each row

### Filesystem Extraction
Parses cached data from the Stocks widget container:
```
~/Library/Containers/com.apple.stocks.widget/Data/Library/Caches/
├── com.apple.news.public-production-143441/stock-record-source  # Symbol list
└── com.apple.stocks.widget/fsCachedData/*                       # Price data
```

## Project Structure

```
Sources/stocks-export/
├── main.swift                   # CLI entry point (ArgumentParser)
├── StocksExporter.swift         # Orchestration + fallback logic
├── AccessibilityExtractor.swift # AX-based UI scraping
├── FilesystemExtractor.swift    # Cache file parsing
├── AccessibilityHelpers.swift   # AX utility functions
├── StockItem.swift              # Data model
└── CSVWriter.swift              # CSV/JSON output formatting
```

## Swift 6.2 Patterns Used

This project demonstrates several modern Swift patterns:

### Strict Concurrency Compliance
All types are marked `Sendable` for thread-safety verification:
```swift
struct StockItem: Codable, Sendable {
    let symbol: String
    var name: String?
    // ...
}
```

### Modern Error Handling
Custom error types with descriptive messages:
```swift
enum ExtractionError: Error, LocalizedError {
    case noStocksApp
    case accessibilityDenied
    case noWatchlistFound

    var errorDescription: String? {
        switch self {
        case .noStocksApp:
            return "Stocks.app is not running"
        // ...
        }
    }
}
```

### ArgumentParser for CLI
Declarative command-line interface:
```swift
@main
struct StocksExportCLI: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stocks-export",
        abstract: "Export Apple Stocks watchlist to CSV"
    )

    @Option(name: .shortAndLong)
    var output: String?

    @Flag(name: .long)
    var json: Bool = false
}
```

### Accessibility API Helpers
Type-safe wrappers around Core Foundation APIs:
```swift
func axValue<T>(_ element: AXUIElement, _ attr: String, as type: T.Type) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attr as CFString, &value) == .success else {
        return nil
    }
    return value as? T
}
```

### DFS Tree Traversal
Generic depth-first search for accessibility tree:
```swift
func dfs(_ root: AXUIElement, where predicate: (AXUIElement) -> Bool) -> [AXUIElement] {
    var result: [AXUIElement] = []
    var stack: [AXUIElement] = [root]

    while let node = stack.popLast() {
        if predicate(node) { result.append(node) }
        stack.append(contentsOf: axChildren(of: node))
    }
    return result
}
```

### Safe JSON Parsing
Defensive parsing of untyped JSON with fallbacks:
```swift
private func extractPriceData(from json: [String: Any], into item: inout StockItem) {
    if let query = json["query"] as? [String: Any],
       let results = query["results"] as? [String: Any],
       let item = results["item"] as? [String: Any] {
        // Navigate nested structure safely
    }
}
```

## Limitations

- **Accessibility method** requires Stocks.app to be running and visible
- **Filesystem method** uses cached data which may be slightly stale
- Multiple watchlists: exports the currently active/visible watchlist
- Some international symbols may have incomplete data

## License

MIT License - See [LICENSE](LICENSE) for details.

## Contributing

Issues and PRs welcome. Please ensure code compiles with Swift 6.0+ strict concurrency checks.
