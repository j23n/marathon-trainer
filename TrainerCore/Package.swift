// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrainerCore",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [.library(name: "TrainerCore", targets: ["TrainerCore"])],
    targets: [
        .target(name: "TrainerCore"),
        .testTarget(name: "TrainerCoreTests", dependencies: ["TrainerCore"]),
    ]
)
