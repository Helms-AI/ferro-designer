// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FerroDesigner",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "FerroDesigner", targets: ["FerroDesigner"]),
        .executable(name: "ferro-designer", targets: ["FerroDesignerCli"]),
        .library(name: "FerroDesignerKit", targets: ["FerroDesignerKit"]),
    ],
    targets: [
        .target(
            name: "FerroDesignerKit"
        ),
        .executableTarget(
            name: "FerroDesignerCli",
            dependencies: ["FerroDesignerKit"]
        ),
        .executableTarget(
            name: "FerroDesigner",
            dependencies: ["FerroDesignerKit"]
        ),
        .testTarget(
            name: "FerroDesignerKitTests",
            dependencies: ["FerroDesignerKit"]
        ),
        .testTarget(
            name: "FerroDesignerCliTests",
            dependencies: ["FerroDesignerCli", "FerroDesignerKit"]
        ),
    ]
)
