// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ACENTProject",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "ACENTProjectCore", targets: ["ACENTProjectCore"]),
        .executable(name: "ACENTProject", targets: ["ACENTProject"])
    ],
    targets: [
        .target(name: "ACENTProjectCore", path: "Sources/ACENTProject/Core"),
        .executableTarget(
            name: "ACENTProject",
            dependencies: ["ACENTProjectCore"],
            path: "Sources/ACENTProject",
            exclude: ["Core"],
            resources: [.copy("Resources/Fonts")]
        ),
        .testTarget(
            name: "ACENTProjectTests",
            dependencies: ["ACENTProject", "ACENTProjectCore"],
            path: "Tests/ACENTProjectTests"
        )
    ]
)
