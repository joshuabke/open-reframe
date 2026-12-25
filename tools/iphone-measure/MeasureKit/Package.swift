// swift-tools-version: 6.0
// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import PackageDescription

let package = Package(
    name: "MeasureKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "MeasureKit", targets: ["MeasureKit"])],
    dependencies: [.package(path: "../../../ReframeCore")],
    targets: [
        .target(name: "MeasureSupport"),
        .target(name: "MeasureKit", dependencies: ["MeasureSupport", "ReframeCore"]),
        .executableTarget(name: "measure-tool", dependencies: ["MeasureKit"]),
        .testTarget(name: "MeasureKitTests", dependencies: ["MeasureKit"]),
    ]
)
