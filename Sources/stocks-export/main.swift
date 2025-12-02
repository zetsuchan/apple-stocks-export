import ArgumentParser
import Foundation
import ApplicationServices

@main
struct StocksExportCLI: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stocks-export",
        abstract: "Export Apple Stocks watchlist to CSV",
        discussion: """
        Extracts your Apple Stocks watchlist and exports it to CSV format.

        By default, tries the Accessibility API first (requires Stocks.app running
        and accessibility permissions), then falls back to reading cached data files.

        PERMISSIONS:
        - Accessibility: System Settings > Privacy & Security > Accessibility
          Add Terminal.app (or the application running this tool)

        - Full Disk Access (optional, for filesystem fallback):
          System Settings > Privacy & Security > Full Disk Access
          Add Terminal.app

        EXAMPLES:
          stocks-export                          # Output to stdout
          stocks-export -o watchlist.csv         # Output to file
          stocks-export --method filesystem      # Force filesystem method
          stocks-export --dump-tree              # Debug: show AX tree
        """,
        version: "1.0.0"
    )

    // MARK: - Arguments

    @Option(name: .shortAndLong, help: "Output file path (default: stdout)")
    var output: String?

    @Flag(name: .long, help: "Exclude header row from CSV")
    var noHeader: Bool = false

    @Flag(name: .shortAndLong, help: "Verbose output for debugging")
    var verbose: Bool = false

    @Option(name: .shortAndLong, help: "Extraction method: auto, accessibility, filesystem")
    var method: String = "auto"

    @Flag(name: .long, help: "Output as JSON instead of CSV")
    var json: Bool = false

    @Flag(name: .long, help: "Dump Accessibility tree structure (for debugging)")
    var dumpTree: Bool = false

    @Flag(name: .long, help: "Show filesystem cache diagnostics")
    var diagnosefs: Bool = false

    // MARK: - Run

    mutating func run() throws {
        // Handle special modes first
        if diagnosefs {
            let extractor = FilesystemExtractor(verbose: true)
            extractor.printDiagnostics()
            return
        }

        if dumpTree {
            // Check permissions with prompt
            if !checkAccessibilityPermissions(prompt: true) {
                fputs("Accessibility permissions required. Please grant access in System Settings.\n", stderr)
                throw ExitCode(1)
            }

            let exporter = StocksExporter(verbose: true)
            do {
                try exporter.dumpAccessibilityTree()
            } catch {
                fputs("Error: \(error)\n", stderr)
                throw ExitCode(1)
            }
            return
        }

        // Parse extraction method
        let extractionMethod: ExtractionMethod
        switch method.lowercased() {
        case "auto":
            extractionMethod = .auto
        case "accessibility", "ax":
            extractionMethod = .accessibility
        case "filesystem", "fs", "cache":
            extractionMethod = .filesystem
        default:
            fputs("Invalid method '\(method)'. Use: auto, accessibility, filesystem\n", stderr)
            throw ExitCode(1)
        }

        // Create exporter
        let exporter = StocksExporter(verbose: verbose, method: extractionMethod)

        // Extract data
        let items: [StockItem]
        do {
            items = try exporter.export()
        } catch let error as ExtractionError {
            fputs("Error: \(error.description)\n", stderr)
            throw ExitCode(1)
        } catch {
            fputs("Error: \(error)\n", stderr)
            throw ExitCode(1)
        }

        if items.isEmpty {
            fputs("Warning: No stocks found in watchlist\n", stderr)
            // Still output empty CSV with header if requested
        }

        // Determine if header should be included (default: true, unless --no-header)
        let includeHeader = !noHeader

        // Write output
        do {
            if json {
                try CSVWriter.writeJSON(items: items, to: output)
            } else {
                try CSVWriter.write(items: items, includeHeader: includeHeader, to: output)
            }
        } catch {
            fputs("Error writing output: \(error)\n", stderr)
            throw ExitCode(1)
        }

        // Print summary to stderr in verbose mode
        if verbose {
            fputs("\nExported \(items.count) stocks", stderr)
            if let output = output {
                fputs(" to \(output)", stderr)
            }
            fputs("\n", stderr)
        }
    }
}

