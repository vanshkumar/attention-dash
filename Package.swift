// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AttentionDash",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "AttentionDash", targets: ["AttentionDash"])],
    targets: [
        .executableTarget(name: "AttentionDash"),
        .testTarget(name: "AttentionDashTests", dependencies: ["AttentionDash"])
    ]
)
