// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Floater",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Floater", targets: ["Floater"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")
    ],
    targets: [
        .executableTarget(
            name: "Floater",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        ),
        .testTarget(name: "FloaterTests", dependencies: ["Floater"])
    ],
    swiftLanguageModes: [.v6]
)
