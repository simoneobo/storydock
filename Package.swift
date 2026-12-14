// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StoryDock",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "StoryDockCore", targets: ["StoryDockCore"]),
        .executable(name: "storydock-probe", targets: ["storydock-probe"]),
        .executable(name: "StoryDock", targets: ["StoryDock"])
    ],
    dependencies: [
        .package(url: "https://github.com/attaswift/BigInt.git", from: "5.0.0")
    ],
    targets: [
        .target(
            name: "StoryDockCore",
            dependencies: [.product(name: "BigInt", package: "BigInt")]
        ),
        .executableTarget(name: "storydock-probe", dependencies: ["StoryDockCore"]),
        .executableTarget(name: "StoryDock", dependencies: ["StoryDockCore"]),
        .testTarget(
            name: "StoryDockCoreTests",
            dependencies: ["StoryDockCore", .product(name: "BigInt", package: "BigInt")],
            resources: [.copy("Fixtures")]
        )
    ]
)
