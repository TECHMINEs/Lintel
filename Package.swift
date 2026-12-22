// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lintel",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "LintelCore", targets: ["LintelCore"]),
        .executable(name: "lintel", targets: ["lintel"]),
        .executable(name: "LintelApp", targets: ["LintelApp"]),
    ],
    targets: [
        .target(name: "LintelCore"),
        .executableTarget(name: "lintel", dependencies: ["LintelCore"]),
        .executableTarget(
            name: "LintelApp",
            dependencies: ["LintelCore"],
            resources: [.copy("Resources")]
        ),
        .testTarget(name: "LintelCoreTests", dependencies: ["LintelCore"]),
    ]
)
