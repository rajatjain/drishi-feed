// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DrishiFeed",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DrishiFeed", targets: ["DrishiFeed"])],
    targets: [.executableTarget(name: "DrishiFeed", resources: [.copy("EPUB")])]
)
