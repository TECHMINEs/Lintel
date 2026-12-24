// swift-tools-version: 6.0
import PackageDescription

// The scoring model was fitted on drawings whose labels may not be used commercially. With LINTEL_RULES_ONLY set, it is left out and
// Lintel scores by rules written by hand. See docs/MODEL.md.
let scoring: [SwiftSetting] = Context.environment["LINTEL_RULES_ONLY"] == nil ? [] : [.define("RULES_ONLY")]

let package = Package(
    name: "Lintel",
    platforms: [.macOS(.v15), .iOS(.v17)],
    products: [
        .library(name: "LintelCore", targets: ["LintelCore"]),
        .executable(name: "lintel", targets: ["lintel"]),
        .executable(name: "LintelApp", targets: ["LintelApp"]),
        .executable(name: "StoreyApp", targets: ["StoreyApp"]),
    ],
    targets: [
        .target(name: "LintelCore", swiftSettings: scoring),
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
        // Storey, the planner for rooms and floors: a window around the one page that planner/ builds.
        .target(name: "StoreyCore"),
        .executableTarget(name: "StoreyApp", dependencies: ["StoreyCore"], exclude: ["Storey.html"]),
        .testTarget(name: "StoreyCoreTests", dependencies: ["StoreyCore"]),
    ]
)
