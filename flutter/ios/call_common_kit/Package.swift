// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "call_common_kit",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "call-common-kit", targets: ["call_common_kit", "call_common_kit_deps"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        .package(url: "https://github.com/VIHATTeam/CallCommonKit.git", exact: "1.0.7"),
    ],
    targets: [
        .binaryTarget(name: "call_common_kit", path: "call_common_kit.xcframework"),
        .target(
            name: "call_common_kit_deps",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "CallCommonKit", package: "CallCommonKit"),
            ]
        ),
    ]
)
