// swift-tools-version:5.9
import PackageDescription

// DeetsCore holds everything that isn't UI: standard-drink math, plan windows and projections,
// The Usual, dot sizing and the DrinkControl importer. It builds and tests on Linux and macOS.
let package = Package(
    name: "DeetsCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DeetsCore", targets: ["DeetsCore"])
    ],
    targets: [
        .target(name: "DeetsCore"),
        .testTarget(name: "DeetsCoreTests", dependencies: ["DeetsCore"])
    ]
)
