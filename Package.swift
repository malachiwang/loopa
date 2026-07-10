// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Loopa",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "loopa",
            path: "Sources/Loopa"
        )
    ]
)
