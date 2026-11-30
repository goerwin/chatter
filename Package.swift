// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Chatter",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Chatter", targets: ["Chatter"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")
    ],
    targets: [
        .executableTarget(
            name: "Chatter",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        ),
        .testTarget(name: "ChatterTests", dependencies: ["Chatter"])
    ],
    swiftLanguageModes: [.v6]
)
