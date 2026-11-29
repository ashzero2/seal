// swift-tools-version: 6.0
import PackageDescription

// No XCTest targets: everything must run with only the Command Line Tools installed.
let package = Package(
    name: "Seal",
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
        .target(
            name: "SealEditor",
            dependencies: ["SealCore"],
            // AppKit delegate protocols are not main-actor annotated; keep UI targets on Swift 5 mode.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(name: "SealSync", dependencies: ["SealStore", "SealCore"]),
        .executableTarget(name: "SealFixtureCheck", dependencies: ["SealCore"]),
        .executableTarget(
            name: "SealSyncCheck",
            dependencies: ["SealSync", "SealStore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "SealStoreCheck",
            dependencies: ["SealStore", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "SealSpike",
            dependencies: ["SealCore", "SealEditor"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SealApp",
            dependencies: [
                "SealCore", "SealStore", "SealEditor", "SealSync",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
