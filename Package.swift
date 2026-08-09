// swift-tools-version:5.9
import PackageDescription

// The executable product is lowercase `loopa` (it doubles as the CLI users
// type). `swift run loopa` works; `swift run Loopa` does not — during
// development use ./scripts/dev-run.sh, which builds release and launches
// the real menu-bar app.
let package = Package(
    name: "Loopa",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "loopa", targets: ["loopa"])
    ],
    targets: [
        .executableTarget(
            name: "loopa",
            path: "Sources/Loopa"
        )
    ]
)
