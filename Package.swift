// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "KeyCut",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "KeyCutCore",
            targets: ["KeyCutCore"]
        ),
        .executable(
            name: "KeyCutApp",
            targets: ["KeyCutApp"]
        ),
        // The agent CLI, bundled as KeyCut.app/Contents/Helpers/keycut (Scripts/package_app.sh).
        .executable(
            name: "keycut",
            targets: ["KeyCutCLI"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0"),
        .package(url: "https://github.com/roypadina/PadinaDesignSystem", exact: "0.1.1")
    ],
    targets: [
        .target(
            name: "KeyCutCore"
        ),
        .executableTarget(
            name: "KeyCutApp",
            dependencies: ["KeyCutCore", "PadinaDesignSystem", .product(name: "Sparkle", package: "Sparkle")],
            // Sparkle.framework is embedded in Contents/Frameworks (Scripts/package_app.sh).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(
            name: "KeyCutCLI",
            dependencies: ["KeyCutCore"]
        ),
        .testTarget(
            name: "KeyCutCoreTests",
            dependencies: ["KeyCutCore"]
        ),
        .testTarget(
            name: "KeyCutScreenshotTests",
            dependencies: ["KeyCutApp", "KeyCutCore", "PadinaDesignSystem"]
        )
    ]
)
