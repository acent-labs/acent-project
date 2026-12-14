// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GitDesk",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "GitDesk", path: "Sources/GitDesk"),
        .testTarget(name: "GitDeskTests", dependencies: ["GitDesk"])
    ]
)
