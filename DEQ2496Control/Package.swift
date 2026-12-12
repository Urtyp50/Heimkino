// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // Platform-independent protocol logic (builds and tests on macOS and Linux).
    .target(name: "DEQ2496Kit"),
    .testTarget(name: "DEQ2496KitTests", dependencies: ["DEQ2496Kit"]),
]

var products: [Product] = [
    .library(name: "DEQ2496Kit", targets: ["DEQ2496Kit"]),
]

#if os(macOS)
// SwiftUI + CoreMIDI app, macOS only.
targets.append(.executableTarget(name: "DEQ2496App", dependencies: ["DEQ2496Kit"]))
products.append(.executable(name: "DEQ2496App", targets: ["DEQ2496App"]))
#endif

let package = Package(
    name: "DEQ2496Control",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
