// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Dew",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Dew"),
        .testTarget(name: "DewTests", dependencies: ["Dew"]),
    ]
)
