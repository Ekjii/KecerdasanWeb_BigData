// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SentimenLab",
    platforms: [.macOS("26.0")],  // Liquid Glass (glassEffect, glass button style)
    targets: [
        .executableTarget(
            name: "SentimenLab",
            path: "Sources/SentimenLab"
        )
    ]
)
