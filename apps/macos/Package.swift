// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DrishiFeed",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DrishiFeed", targets: ["DrishiFeed"])],
    dependencies: [.package(path: "../../../drishi-ai")],
    targets: [
        .executableTarget(name: "DrishiFeed", dependencies: [.product(name: "DrishiAI", package: "drishi-ai"), .product(name: "DrishiAIUI", package: "drishi-ai")], resources: [.copy("EPUB")]),
        .testTarget(name: "DrishiFeedTests", dependencies: ["DrishiFeed"])
    ]
)
