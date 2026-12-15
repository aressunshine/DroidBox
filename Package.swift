// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DroidBox",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "DroidBox",
            targets: ["DroidBox"]
        ),
        .executable(
            name: "droidbox-mcp",
            targets: ["DroidBoxMCP"]
        )
    ],
    targets: [
        .executableTarget(
            name: "DroidBox",
            path: "Sources/DroidBox"
        ),
        .executableTarget(
            name: "DroidBoxMCP",
            path: "Sources/DroidBoxMCP"
        ),
        .testTarget(
            name: "DroidBoxTests",
            dependencies: ["DroidBox"],
            path: "Tests/DroidBoxTests"
        )
    ]
)
