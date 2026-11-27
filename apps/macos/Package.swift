// swift-tools-version: 6.0
import PackageDescription

// Phase 1 scaffolding.
//  - SealCore: platform-independent text rules (tags, title, preview), checked against the shared
//    fixtures in /spec/fixtures by `swift run SealFixtureCheck`.
//  - SealSpike: throwaway AppKit/TextKit 2 editor spike. `swift run SealSpike` opens the editor;
//    `--snapshot out.png` and `--bench` are headless-ish helpers (see Sources/SealSpike/main.swift).
//
// Neither is an XCTest target, so everything runs with only the Command Line Tools installed.
let package = Package(
    name: "Seal",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SealCore", targets: ["SealCore"]),
        .library(name: "SealStore", targets: ["SealStore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(name: "SealCore"),
        // Local storage: notes, derived tags, FTS5 search, smart views. Depends on GRDB.
        .target(
            name: "SealStore",
            dependencies: [
                "SealCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        // AppKit/TextKit 2 markdown editor: styling, tag pills, list continuation, checkboxes.
        .target(
            name: "SealEditor",
            dependencies: ["SealCore"],
            // AppKit delegate protocols are not main-actor annotated; keep UI targets on Swift 5 mode.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Network sync: typed API client + the pull/push engine. All merge/apply decisions live in
        // SealStore; this target only moves data.
        .target(name: "SealSync", dependencies: ["SealStore", "SealCore"]),
        .executableTarget(name: "SealFixtureCheck", dependencies: ["SealCore"]),
        // End-to-end sync check: two simulated devices against the real Go server binary.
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
        // The macOS app: SwiftUI shell (sidebar / note list / editor) over SealStore + SealEditor.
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
