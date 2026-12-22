// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lintel",
    platforms: [.macOS(.v15), .iOS(.v17)],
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
            path: "Sources",
            // The iPhone app compiles LintelShared too, so both apps count, save and export with the same code.
            sources: ["LintelApp", "LintelShared"],
            resources: [.copy("Resources")]
        ),
        .testTarget(name: "LintelCoreTests", dependencies: ["LintelCore"]),
    ]
)
