// swift-tools-version: 5.9

import PackageDescription

// Shared iOS and macOS source (`sharedDarwinSource: true` in pubspec.yaml).
let package = Package(
    name: "locate_now",
    platforms: [
        .iOS("15.0"),
        .macOS("12.0"),
    ],
    products: [
        .library(name: "locate-now", targets: ["locate_now"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "locate_now",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                // No tracking, no collected data, no required-reason APIs: nothing leaves the device.
                .process("PrivacyInfo.xcprivacy"),
            ]
        )
    ]
)
