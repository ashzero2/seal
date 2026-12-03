// swift-tools-version: 6.0
import PackageDescription

// The shared Swift core, built for Android. Targets here only adapt it (device checks, JNI);
// rules, storage and sync decisions stay in the shared core (../../../core).

// With a static Swift stdlib, FoundationNetworking's libcurl needs its SSL and zlib linked explicitly.
let networking: [LinkerSetting] = ["ssl", "crypto", "z"].map { .linkedLibrary($0, .when(platforms: [.android])) }

let package = Package(
    name: "ShuinAndroid",
    products: [
        .library(name: "ShuinJNI", type: .dynamic, targets: ["ShuinJNI"])
    ],
    dependencies: [.package(path: "../../../core")],
    targets: [
        .target(name: "CJNI"),
        .target(
            name: "ShuinJNI",
            dependencies: [
                "CJNI",
                .product(name: "ShuinCore", package: "core"),
                .product(name: "ShuinStore", package: "core"),
                .product(name: "ShuinSync", package: "core"),
            ],
            linkerSettings: networking
        ),
        .executableTarget(
            name: "ShuinDeviceSyncCheck",
            dependencies: [
                .product(name: "ShuinSync", package: "core"),
                .product(name: "ShuinStore", package: "core"),
            ],
            linkerSettings: networking
        ),
    ]
)
