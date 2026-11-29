// swift-tools-version: 6.0
import PackageDescription

// The shared Swift core, built for Android. Targets here only adapt it (device checks, JNI);
// rules, storage and sync decisions stay in apps/macos's SealCore, SealStore and SealSync.

// With a static Swift stdlib, FoundationNetworking's libcurl needs its SSL and zlib linked explicitly.
let networking: [LinkerSetting] = ["ssl", "crypto", "z"].map { .linkedLibrary($0, .when(platforms: [.android])) }

let package = Package(
    name: "SealAndroid",
    products: [
        .library(name: "SealJNI", type: .dynamic, targets: ["SealJNI"])
    ],
    dependencies: [.package(path: "../../macos")],
    targets: [
        .target(name: "CJNI"),
        .target(
            name: "SealJNI",
            dependencies: [
                "CJNI",
                .product(name: "SealCore", package: "macos"),
                .product(name: "SealStore", package: "macos"),
            ],
            linkerSettings: networking
        ),
        .executableTarget(
            name: "SealDeviceSyncCheck",
            dependencies: [
                .product(name: "SealSync", package: "macos"),
                .product(name: "SealStore", package: "macos"),
            ],
            linkerSettings: networking
        ),
    ]
)
