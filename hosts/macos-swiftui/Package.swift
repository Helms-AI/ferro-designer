// swift-tools-version: 6.0
import PackageDescription
import Foundation

let ferroWebSwiftPath = ProcessInfo.processInfo.environment["FERRO_WEB_SWIFT_PATH"]
    ?? "../../../ferro-web/hosts/swift"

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
    dependencies: [
        .package(path: ferroWebSwiftPath),
    ],
    targets: [
        .target(
            name: "FerroDesignerKit",
            dependencies: [
                .product(name: "FerroWebConnectorsKit", package: "swift"),
                .product(name: "FerroWebConnectorsOAuth", package: "swift"),
                .product(name: "FerroWebConnectorsMobbin", package: "swift"),
            ]
        ),
        .executableTarget(
            name: "FerroDesignerCli",
            dependencies: ["FerroDesignerKit"]
        ),
        .executableTarget(
            name: "FerroDesigner",
            dependencies: [
                "FerroDesignerKit",
                .product(name: "FerroWebConnectorsKit", package: "swift"),
                .product(name: "FerroWebConnectorsOAuth", package: "swift"),
                .product(name: "FerroWebConnectorsMobbin", package: "swift"),
                .product(name: "FerroWebConnectorsUI", package: "swift"),
            ]
        ),
        .testTarget(
            name: "FerroDesignerKitTests",
            dependencies: [
                "FerroDesignerKit",
                .product(name: "FerroWebConnectorsKit", package: "swift"),
                .product(name: "FerroWebConnectorsOAuth", package: "swift"),
                .product(name: "FerroWebConnectorsMobbin", package: "swift"),
            ]
        ),
        .testTarget(
            name: "FerroDesignerCliTests",
            dependencies: [
                "FerroDesignerCli",
                "FerroDesignerKit",
                .product(name: "FerroWebConnectorsKit", package: "swift"),
            ]
        ),
    ]
)
