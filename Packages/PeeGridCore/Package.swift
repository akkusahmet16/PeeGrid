// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PeeGridCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PeeGridCore",
            targets: ["PeeGridCore"]
        )
    ],
    targets: [
        .target(
            name: "PeeGridCore",
            dependencies: []
        ),
        .testTarget(
            name: "PeeGridCoreTests",
            dependencies: ["PeeGridCore"]
        )
    ]
)
