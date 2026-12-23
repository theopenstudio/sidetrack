// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Sidetrack",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Sidetrack", path: "Sources/Sidetrack"),
        .testTarget(name: "SidetrackTests", dependencies: ["Sidetrack"], path: "Tests/SidetrackTests"),
    ],
    swiftLanguageModes: [.v5]
)
