// swift-tools-version: 6.0
import PackageDescription
import Foundation

let ferroWebSwiftPath = ProcessInfo.processInfo.environment["FERRO_WEB_SWIFT_PATH"]
    ?? "../../../ferro-web/hosts/swift"
let ferroUISwiftPath = ProcessInfo.processInfo.environment["FERRO_UI_SWIFT_PATH"]
    ?? "../../../ferro-ui/hosts/swift-ferro-ui"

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
        .package(path: ferroUISwiftPath),
    ],
    targets: [
        .target(
            name: "FerroDesignerKit",
            dependencies: [
                .product(name: "FerroWebConnectorsKit", package: "swift"),
                .product(name: "FerroWebConnectorsOAuth", package: "swift"),
                .product(name: "FerroWebConnectorsAgent", package: "swift"),
                .product(name: "FerroWebConnectorsMobbin", package: "swift"),
                .product(name: "FerroUIKit", package: "swift-ferro-ui"),
            ],
            resources: [
                .embedInCode("Engine/theme.wasm"),
                .embedInCode("Engine/theme-v1.schema.json"),
                .embedInCode("Engine/theme-style-v1.schema.json"),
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
                .product(name: "FerroUIKit", package: "swift-ferro-ui"),
                .product(name: "FerroUIAssistant", package: "swift-ferro-ui"),
                .product(name: "FerroUIWindow", package: "swift-ferro-ui"),
            ],
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "FerroDesignerKitTests",
            dependencies: [
                "FerroDesignerKit",
                // The interface tests host the app's own screens.
                "FerroDesigner",
                .product(name: "FerroWebConnectorsKit", package: "swift"),
                .product(name: "FerroWebConnectorsOAuth", package: "swift"),
                .product(name: "FerroWebConnectorsAgent", package: "swift"),
                .product(name: "FerroWebConnectorsMobbin", package: "swift"),
                .product(name: "FerroUIKit", package: "swift-ferro-ui"),
                .product(name: "FerroUIAssistant", package: "swift-ferro-ui"),
            ],
            resources: [.copy("OfficialThemes")]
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
