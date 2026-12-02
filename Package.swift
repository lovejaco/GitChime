// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "GitChime",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "GitChime", targets: ["GitChime"]),
        .library(name: "GitChimeCore", targets: ["GitChimeCore"])
    ],
    targets: [
        .target(
            name: "GitChimeCore",
            path: "Sources/GitChimeCore"
        ),
        .executableTarget(
            name: "GitChime",
            dependencies: ["GitChimeCore"],
            path: "Sources/GitChime"
        ),
        .testTarget(
            name: "GitChimeCoreTests",
            dependencies: ["GitChimeCore"],
            path: "Tests/GitChimeCoreTests"
        )
    ]
)
