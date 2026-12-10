// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Islafy",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "Islafy",
            path: "Sources"
        )
    ]
)
