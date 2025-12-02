// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "stocks-export",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "stocks-export", targets: ["stocks-export"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0")
    ],
    targets: [
        .executableTarget(
            name: "stocks-export",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            swiftSettings: [
                .unsafeFlags(["-parse-as-library"])
            ],
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AppKit")
            ]
        )
    ]
)
