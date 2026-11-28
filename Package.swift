// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sommelier",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SommelierKit", targets: ["SommelierKit"]),
        .executable(name: "sommelier", targets: ["sommelier"]),
        .executable(name: "SommelierGUI", targets: ["SommelierApp"]),
        .executable(name: "sommelier-tests", targets: ["SommelierTests"]),
    ],
    targets: [
        .target(
            name: "SommelierKit",
            path: "Sources/SommelierKit"
        ),
        .executableTarget(
            name: "sommelier",
            dependencies: ["SommelierKit"],
            path: "Sources/sommelier"
        ),
        .executableTarget(
            name: "SommelierApp",
            dependencies: ["SommelierKit"],
            path: "Sources/SommelierApp",
            swiftSettings: [.unsafeFlags(["-parse-as-library"])]
        ),
        .executableTarget(
            name: "SommelierTests",
            dependencies: ["SommelierKit"],
            path: "Sources/SommelierTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
