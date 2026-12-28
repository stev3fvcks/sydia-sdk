// swift-tools-version: 5.9
import PackageDescription

// SydiaSDK ships an Objective-C core (works back to iOS 12 / macOS 10.15) and
// a Swift overlay for modern apps. The package is built in Swift 5 language
// mode so the Objective-C completion-handler API stays usable from old targets
// without requiring Swift concurrency.
let package = Package(
    name: "SydiaSDK",
    platforms: [
        .iOS(.v12),
        .macOS(.v10_15),
    ],
    products: [
        .library(name: "SydiaSDK", targets: ["SydiaSDK"]),
        .library(name: "SydiaSDKSwift", targets: ["SydiaSDKSwift"]),
    ],
    targets: [
        .target(
            name: "SydiaSDK",
            path: "Sources/SydiaSDK",
            publicHeadersPath: "include"
        ),
        .target(
            name: "SydiaSDKSwift",
            dependencies: ["SydiaSDK"]
        ),
        .testTarget(
            name: "SydiaSDKTests",
            dependencies: ["SydiaSDK", "SydiaSDKSwift"]
        ),
    ]
)
