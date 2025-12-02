import Foundation
import ApplicationServices

/// Extraction method preference
enum ExtractionMethod: String, CaseIterable, Sendable {
    case auto         // Try AX first, then filesystem
    case accessibility // AX only
    case filesystem    // Filesystem only
}

/// Result of an extraction attempt
struct ExtractionResult: Sendable {
    let items: [StockItem]
    let method: ExtractionMethod
    let error: Error?

    var success: Bool { !items.isEmpty && error == nil }
}

/// Orchestrates stock data extraction with automatic fallback
struct StocksExporter: Sendable {
    let verbose: Bool
    let method: ExtractionMethod

    init(verbose: Bool = false, method: ExtractionMethod = .auto) {
        self.verbose = verbose
        self.method = method
    }

    /// Export stock data using the configured method
    func export() throws -> [StockItem] {
        switch method {
        case .accessibility:
            return try extractViaAccessibility()
        case .filesystem:
            return try extractViaFilesystem()
        case .auto:
            return try extractWithFallback()
        }
    }

    /// Dump the AX tree for debugging
    func dumpAccessibilityTree() throws {
        let extractor = AccessibilityExtractor(verbose: verbose)
        try extractor.dumpAccessibilityTree()
    }

    /// Print filesystem diagnostics
    func printFilesystemDiagnostics() {
        let extractor = FilesystemExtractor(verbose: verbose)
        extractor.printDiagnostics()
    }

    // MARK: - Private Methods

    /// Extract using Accessibility API only
    private func extractViaAccessibility() throws -> [StockItem] {
        // Check permissions first (simple check, no prompt)
        guard AXIsProcessTrusted() else {
            throw ExtractionError.accessibilityDenied
        }

        let extractor = AccessibilityExtractor(verbose: verbose)
        let items = try extractor.extract()

        if items.isEmpty {
            throw ExtractionError.noDataExtracted
        }

        return items
    }

    /// Extract using filesystem caches only
    private func extractViaFilesystem() throws -> [StockItem] {
        let extractor = FilesystemExtractor(verbose: verbose)
        let items = try extractor.extract()

        if items.isEmpty {
            throw ExtractionError.noDataExtracted
        }

        return items
    }

    /// Try AX first, fall back to filesystem
    private func extractWithFallback() throws -> [StockItem] {
        // Try Accessibility first (if Stocks is running)
        if let stocksApp = findRunningApp(bundleId: "com.apple.stocks") {
            if verbose {
                fputs("Stocks app is running (PID: \(stocksApp.processIdentifier)), trying Accessibility API...\n", stderr)
            }

            // Check AX permissions (simple check, no prompt)
            if AXIsProcessTrusted() {
                do {
                    let extractor = AccessibilityExtractor(verbose: verbose)
                    let items = try extractor.extract()

                    if !items.isEmpty {
                        if verbose {
                            fputs("Successfully extracted \(items.count) stocks via Accessibility API\n", stderr)
                        }
                        return items
                    }
                } catch {
                    if verbose {
                        fputs("Accessibility extraction failed: \(error)\n", stderr)
                        fputs("Falling back to filesystem cache...\n", stderr)
                    }
                }
            } else {
                if verbose {
                    fputs("Accessibility permissions not granted, falling back to filesystem...\n", stderr)
                }
            }
        } else {
            if verbose {
                fputs("Stocks app not running, using filesystem cache...\n", stderr)
            }
        }

        // Fall back to filesystem
        do {
            let extractor = FilesystemExtractor(verbose: verbose)
            let items = try extractor.extract()

            if !items.isEmpty {
                if verbose {
                    fputs("Successfully extracted \(items.count) stocks from filesystem cache\n", stderr)
                }
                return items
            }
        } catch {
            if verbose {
                fputs("Filesystem extraction failed: \(error)\n", stderr)
            }
            throw error
        }

        throw ExtractionError.noDataExtracted
    }
}

// MARK: - Convenience Functions

/// Quick export function for simple usage
func exportStocksWatchlist(
    verbose: Bool = false,
    method: ExtractionMethod = .auto
) throws -> [StockItem] {
    let exporter = StocksExporter(verbose: verbose, method: method)
    return try exporter.export()
}
