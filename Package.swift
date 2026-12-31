// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Estran",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "EstranCore", targets: ["EstranCore"]),
        .library(name: "EstranRender", targets: ["EstranRender"]),
    ],
    targets: [
        .target(name: "EstranCore"),
        .target(name: "EstranRender", dependencies: ["EstranCore"]),
        .executableTarget(name: "Estran", dependencies: ["EstranCore", "EstranRender"]),
        .executableTarget(name: "EstranStudio", dependencies: ["EstranCore", "EstranRender"]),
        .executableTarget(name: "EstranBench", dependencies: ["EstranCore", "EstranRender"]),
        .testTarget(name: "EstranTests", dependencies: ["EstranCore", "EstranRender"]),
    ]
)
