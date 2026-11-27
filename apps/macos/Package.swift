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
    ],
    targets: [
        .target(name: "SealCore"),
        .executableTarget(name: "SealFixtureCheck", dependencies: ["SealCore"]),
        .executableTarget(
            name: "SealSpike",
            dependencies: ["SealCore"],
            // AppKit delegate protocols are not main-actor annotated; keep the spike on Swift 5 mode.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
