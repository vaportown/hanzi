// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HanziKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "HanziKit", targets: ["HanziKit"]),
               .library(name: "AmbientKit", targets: ["AmbientKit"])],
    dependencies: [
        .package(url: "https://github.com/open-spaced-repetition/swift-fsrs", exact: "6.0.0")
    ],
    targets: [
        .target(name: "AmbientKit", path: "Ambient", resources: [.copy("Prompts.tsv"), .copy("Recall.tsv")]),
        .target(name: "HanziKit", dependencies: ["AmbientKit", .product(name: "FSRS", package: "swift-fsrs")], path: "Core",
                resources: [.copy("Passages.json"), .copy("Taiwan")]),
        .testTarget(name: "HanziKitTests", dependencies: ["HanziKit", "AmbientKit"], path: "Tests")
    ]
)
