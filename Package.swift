// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ACENTProject",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "ACENTProject", path: "Sources/GitDesk", resources: [.copy("Resources/Fonts")]),
        .testTarget(name: "ACENTProjectTests", dependencies: ["ACENTProject"], path: "Tests/GitDeskTests")
    ]
)
