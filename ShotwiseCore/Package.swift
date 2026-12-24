// swift-tools-version: 6.0
// Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import PackageDescription

let package = Package(
    name: "ShotwiseCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ShotwiseCore", targets: ["ShotwiseCore"]),
    ],
    targets: [
        .target(name: "ShotwiseCore", path: ".", exclude: ["shotwise-tool", "Tests"], sources: ["Timeline", "Crop", "Cuts", "Proxy"]),
        .executableTarget(name: "shotwise-tool", dependencies: ["ShotwiseCore"], path: "shotwise-tool"),
        .testTarget(name: "ShotwiseCoreTests", dependencies: ["ShotwiseCore"], path: "Tests/ShotwiseCoreTests", resources: [.copy("TestVideo/long-b-groups.mov")]),
    ]
)
