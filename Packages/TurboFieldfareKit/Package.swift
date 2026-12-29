// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TurboFieldfareKit",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
    ],
    products: [
        .library(name: "TurboFieldfare", targets: ["TurboFieldfare"]),
        .library(name: "TurboFieldfareRepackCore", targets: ["TurboFieldfareRepackCore"]),
        .library(name: "TurboFieldfareServerCore", targets: ["TurboFieldfareServerCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.101.3"),
    ],
    targets: [
        .target(
            name: "TurboFieldfareFormat",
            path: "Sources/TurboFieldfareFormat"
        ),
        .target(
            name: "TurboFieldfare",
            dependencies: [
                "TurboFieldfareFormat",
                .product(name: "Tokenizers", package: "swift-transformers"),
                .product(name: "Hub", package: "swift-transformers"),
            ],
            path: "Sources/TurboFieldfare",
            resources: [
                .copy("Metal"),
            ]
        ),
        .target(
            name: "TurboFieldfareRepackCore",
            dependencies: ["TurboFieldfareFormat"],
            path: "Sources/TurboFieldfareRepack/Core"
        ),
        .target(
            name: "TurboFieldfareServerCore",
            dependencies: [
                "TurboFieldfare",
                .product(name: "NIOCore", package: "swift-nio", condition: .when(platforms: [.macOS])),
                .product(name: "NIOPosix", package: "swift-nio", condition: .when(platforms: [.macOS])),
                .product(name: "NIOHTTP1", package: "swift-nio", condition: .when(platforms: [.macOS])),
            ],
            path: "Sources/TurboFieldfareServer/Core"
        ),
    ]
)
