// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Storey",
    platforms: [.macOS(.v15)],
    targets: [
        // What the page may ask of the app around it.
        .target(name: "StoreyCore"),
        // The app itself: a window around the one page that planner/ builds.
        .executableTarget(name: "StoreyApp", dependencies: ["StoreyCore"]),
        .testTarget(name: "StoreyCoreTests", dependencies: ["StoreyCore"]),
    ]
)
