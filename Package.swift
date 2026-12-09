// swift-tools-version:5.5
import PackageDescription

let package = Package(
    name: "Maccy",
    platforms: [.macOS(.v11)],
    targets: [
        .executableTarget(name: "Maccy", path: "Sources/Maccy")
    ]
)
