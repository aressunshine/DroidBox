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
        )
    ],
    targets: [
        .executableTarget(
            name: "DroidBox",
            path: "Sources/DroidBox"
        )
    ]
)
