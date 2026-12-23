// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Portzilla",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Portzilla", path: "Sources/Portzilla"),
        .testTarget(name: "PortzillaTests", dependencies: ["Portzilla"], path: "Tests/PortzillaTests"),
    ]
)
