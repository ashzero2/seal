// swift-tools-version: 6.0
import PackageDescription

// The shared Swift core, built for Android. Targets here only adapt it (device checks, JNI);
// rules, storage and sync decisions stay in the shared core (../../../core).

// With a static Swift stdlib, FoundationNetworking's libcurl needs its SSL and zlib linked explicitly.
let networking: [LinkerSetting] = ["ssl", "crypto", "z"].map { .linkedLibrary($0, .when(platforms: [.android])) }

let package = Package(
    name: "SealAndroid",
    products: [
        .library(name: "SealJNI", type: .dynamic, targets: ["SealJNI"])
    ],
    dependencies: [.package(path: "../../../core")],
    targets: [
        .target(name: "CJNI"),
        .target(
            name: "SealJNI",
            dependencies: [
                "CJNI",
                .product(name: "SealCore", package: "core"),
                .product(name: "SealStore", package: "core"),
                .product(name: "SealSync", package: "core"),
            ],
            linkerSettings: networking
        ),
        .executableTarget(
            name: "SealDeviceSyncCheck",
            dependencies: [
                .product(name: "SealSync", package: "core"),
                .product(name: "SealStore", package: "core"),
            ],
            linkerSettings: networking
        ),
    ]
)
