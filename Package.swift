// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Plovren",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "PlovrenCore",
            targets: ["PlovrenCore"]
        ),
        .library(
            name: "PlovrenMacOS",
            targets: ["PlovrenMacOS"]
        ),
        .executable(
            name: "PlovrenApp",
            targets: ["PlovrenApp"]
        )
    ],
    targets: [
        .target(
            name: "PlovrenCore"
        ),
        .target(
            name: "PlovrenMacOS",
            dependencies: ["PlovrenCore"]
        ),
        .executableTarget(
            name: "PlovrenApp",
            dependencies: ["PlovrenCore", "PlovrenMacOS"],
            resources: [
                .copy("Resources/PrivacyInfo.xcprivacy"),
                .copy("Resources/AppIcon.icns")
            ]
        ),
        .testTarget(
            name: "PlovrenCoreTests",
            dependencies: ["PlovrenCore"]
        )
    ]
)
