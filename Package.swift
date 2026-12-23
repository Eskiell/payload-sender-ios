// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PayloadSenderCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "PayloadCore", targets: ["PayloadCore"])],
    targets: [
        .target(name: "PayloadCore"),
        .testTarget(name: "PayloadCoreTests", dependencies: ["PayloadCore"])
    ]
)
