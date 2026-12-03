// swift-tools-version: 6.0
import PackageDescription

// The macOS app. Rules, storage and sync live in the shared core (../../core).
// No XCTest targets: everything must run with only the Command Line Tools installed.
let package = Package(
    name: "Shuin",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../../core"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "ShuinEditor",
            dependencies: [.product(name: "ShuinCore", package: "core")],
            resources: [.copy("Fonts")],
            // AppKit delegate protocols are not main-actor annotated; keep UI targets on Swift 5 mode.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "ShuinSpike",
            dependencies: [.product(name: "ShuinCore", package: "core"), "ShuinEditor"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "ShuinApp",
            dependencies: [
                .product(name: "ShuinCore", package: "core"),
                .product(name: "ShuinStore", package: "core"),
                .product(name: "ShuinSync", package: "core"),
                "ShuinEditor",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
