// swift-tools-version: 6.0
// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import PackageDescription

let package = Package(
    name: "ReframeCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ReframeCore", targets: ["ReframeCore"]),
    ],
    targets: [
<<<<<<< HEAD
        .target(name: "ReframeCore", path: ".", exclude: ["reframe-tool", "Tests"], sources: ["Timeline", "Crop", "Render"]),
=======
        .target(name: "ReframeCore", path: ".", exclude: ["reframe-tool", "Tests"], sources: ["Timeline", "Crop"]),
>>>>>>> origin/main
        .executableTarget(name: "reframe-tool", dependencies: ["ReframeCore"], path: "reframe-tool"),
        .testTarget(name: "ReframeCoreTests", dependencies: ["ReframeCore"], path: "Tests/ReframeCoreTests"),
    ]
)
