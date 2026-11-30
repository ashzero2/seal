// swift-tools-version: 6.0
import PackageDescription

// The macOS app. Rules, storage and sync live in the shared core (../../core).
// No XCTest targets: everything must run with only the Command Line Tools installed.
let package = Package(
    name: "Seal",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../../core"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "SealEditor",
            dependencies: [.product(name: "SealCore", package: "core")],
            resources: [.copy("Fonts")],
            // AppKit delegate protocols are not main-actor annotated; keep UI targets on Swift 5 mode.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SealSpike",
            dependencies: [.product(name: "SealCore", package: "core"), "SealEditor"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SealApp",
            dependencies: [
                .product(name: "SealCore", package: "core"),
                .product(name: "SealStore", package: "core"),
                .product(name: "SealSync", package: "core"),
                "SealEditor",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
