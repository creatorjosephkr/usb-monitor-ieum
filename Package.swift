// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "ieum",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "ieum", targets: ["ieum"])
    ],
    targets: [
        .executableTarget(
            name: "ieum",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("WebKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("Network"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
