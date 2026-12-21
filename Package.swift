// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ResearchOverlay",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "ResearchOverlay", targets: ["ResearchOverlay"])],
    targets: [
        .executableTarget(name: "ResearchOverlay"),
        .testTarget(name: "ResearchOverlayTests", dependencies: ["ResearchOverlay"], path: "Tests")
    ]
)
