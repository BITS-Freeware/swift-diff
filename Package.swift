// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "swift-diff",
    products: [
        .library(name: "Diff", targets: ["Diff"]),
        .executable(name: "DiffBench", targets: ["DiffBench"]),
    ],
    targets: [
        .target(name: "Diff", path: "Sources/Diff"),
        .executableTarget(name: "DiffBench", dependencies: ["Diff"], path: "Sources/DiffBench"),
        .testTarget(
            name: "DiffTests",
            dependencies: ["Diff"],
            path: "Tests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
