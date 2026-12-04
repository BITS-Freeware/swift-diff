// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "swift-diff",
    products: [
        .library(name: "Diff", targets: ["Diff"]),
    ],
    targets: [
        .target(name: "Diff", path: "Sources/Diff"),
        .testTarget(
            name: "DiffTests",
            dependencies: ["Diff"],
            path: "Tests",
            resources: [.copy("Fixtures")],
        ),
    ]
)
