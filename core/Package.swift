// swift-tools-version: 6.0
import PackageDescription

// Shuin's shared core: text rules, storage and sync, used by the macOS app and (via JNI) Android.
// Platform-neutral by rule: no AppKit, no UIKit. No XCTest targets: checks are executables, so
// everything runs with only the Command Line Tools installed.
let package = Package(
    name: "ShuinShared",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ShuinCore", targets: ["ShuinCore"]),
        .library(name: "ShuinStore", targets: ["ShuinStore"]),
        .library(name: "ShuinSync", targets: ["ShuinSync"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(name: "ShuinCore"),
        .target(
            name: "ShuinStore",
            dependencies: [
                "ShuinCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .target(name: "ShuinSync", dependencies: ["ShuinStore", "ShuinCore"]),
        .executableTarget(name: "ShuinFixtureCheck", dependencies: ["ShuinCore"]),
        .executableTarget(
            name: "ShuinStoreCheck",
            dependencies: ["ShuinStore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "ShuinSyncCheck",
            dependencies: ["ShuinSync", "ShuinStore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
