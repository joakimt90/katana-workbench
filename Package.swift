// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KatanaWorkbench",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "KatanaWorkbench", targets: ["KatanaWorkbench"])],
    targets: [
        .executableTarget(name: "KatanaWorkbench"),
        .testTarget(name: "KatanaWorkbenchTests", dependencies: ["KatanaWorkbench"])
    ]
)
