// swift-tools-version: 6.0
import PackageDescription

// Phase 1 scaffolding. SealCore holds platform-independent text rules (tags, title, preview) and is
// checked against the shared fixtures in /spec/fixtures by `swift run SealFixtureCheck`. The Xcode
// app project will depend on SealCore.
//
// The fixture check is an executable, not an XCTest target, so it runs with only the Command Line
// Tools installed (and in CI) without a test framework.
let package = Package(
    name: "Seal",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SealCore", targets: ["SealCore"]),
    ],
    targets: [
        .target(name: "SealCore"),
        .executableTarget(name: "SealFixtureCheck", dependencies: ["SealCore"]),
    ]
)
