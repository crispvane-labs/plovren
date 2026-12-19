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
            // AppIcon.icns and PrivacyInfo.xcprivacy are copied into Plovren.app/Contents/Resources by
            // scripts/build_app.sh. They are deliberately not SwiftPM resources: a SwiftPM resource
            // bundle makes the compiler embed an absolute build-machine path in the executable.
            exclude: ["Resources"]
        ),
        .testTarget(
            name: "PlovrenCoreTests",
            dependencies: ["PlovrenCore"]
        ),
        .testTarget(
            name: "PlovrenMacOSTests",
            dependencies: ["PlovrenCore", "PlovrenMacOS"]
        ),
        .testTarget(
            name: "PlovrenAppTests",
            dependencies: ["PlovrenCore", "PlovrenMacOS", "PlovrenApp"]
        )
    ]
)
