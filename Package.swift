// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Snappy",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Snappy",
            path: "Sources/Snappy",
            swiftSettings: [.unsafeFlags(["-Osize"])]
        )
    ]
)
