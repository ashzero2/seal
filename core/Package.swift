// swift-tools-version: 6.0
import PackageDescription

// Seal's shared core: text rules, storage and sync, used by the macOS app and (via JNI) Android.
// Platform-neutral by rule: no AppKit, no UIKit. No XCTest targets: checks are executables, so
// everything runs with only the Command Line Tools installed.
let package = Package(
    name: "SealShared",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SealCore", targets: ["SealCore"]),
        .library(name: "SealStore", targets: ["SealStore"]),
        .library(name: "SealSync", targets: ["SealSync"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(name: "SealCore"),
        .target(
            name: "SealStore",
            dependencies: [
                "SealCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .target(name: "SealSync", dependencies: ["SealStore", "SealCore"]),
        .executableTarget(name: "SealFixtureCheck", dependencies: ["SealCore"]),
        .executableTarget(
            name: "SealStoreCheck",
            dependencies: ["SealStore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "SealSyncCheck",
            dependencies: ["SealSync", "SealStore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
