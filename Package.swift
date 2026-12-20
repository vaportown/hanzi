// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HanziKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "HanziKit", targets: ["HanziKit"])],
    dependencies: [
        .package(url: "https://github.com/open-spaced-repetition/swift-fsrs", exact: "6.0.0")
    ],
    targets: [
        .target(name: "HanziKit", dependencies: [.product(name: "FSRS", package: "swift-fsrs")], path: "Core",
                resources: [.copy("Passages.json")]),
        .testTarget(name: "HanziKitTests", dependencies: ["HanziKit"], path: "Tests")
    ]
)
