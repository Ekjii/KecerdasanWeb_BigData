// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SentimenLab",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SentimenLab",
            path: "Sources/SentimenLab"
        )
    ]
)
