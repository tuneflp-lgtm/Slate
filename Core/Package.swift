// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SlateCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "SlateCore", targets: ["SlateCore"])],
    targets: [
        .target(name: "SlateCore"),
        .testTarget(name: "SlateCoreTests", dependencies: ["SlateCore"], resources: [.copy("Fixtures")]),
    ]
)
