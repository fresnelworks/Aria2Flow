// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Aria2Flow",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "Aria2Core",
            targets: ["Aria2Core"]
        ),
        .executable(
            name: "Aria2Flow",
            targets: ["Aria2Flow"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
        .package(url: "https://github.com/fresnelworks/FresnelKit.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "Aria2Core",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "Aria2Flow",
            dependencies: [
                "Aria2Core",
                "FresnelKit",
                .product(name: "Sparkle", package: "Sparkle")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "Aria2CoreTests",
            dependencies: ["Aria2Core"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
