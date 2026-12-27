// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PeeGridSync",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PeeGridSync",
            targets: ["PeeGridSync"]
        )
    ],
    dependencies: [
        .package(path: "../PeeGridCore")
    ],
    targets: [
        .target(
            name: "PeeGridSync",
            dependencies: [
                .product(name: "PeeGridCore", package: "PeeGridCore")
            ]
        ),
        .testTarget(
            name: "PeeGridSyncTests",
            dependencies: [
                "PeeGridSync",
                .product(name: "PeeGridCore", package: "PeeGridCore")
            ]
        )
    ]
)
