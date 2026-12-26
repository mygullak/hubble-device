// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HubbleDevice",
    // macOS is only here so the tests run without a simulator
    platforms: [.iOS(.v14), .macOS(.v12)],
    products: [
        .library(name: "HubbleDevice", targets: ["HubbleDevice"])
    ],
    dependencies: [
        .package(url: "https://github.com/fingerprintjs/fingerprint-ios", from: "4.4.0")
    ],
    targets: [
        .target(
            name: "HubbleDevice",
            dependencies: [
                .product(
                    name: "Fingerprint",
                    package: "fingerprint-ios",
                    condition: .when(platforms: [.iOS])
                )
            ],
            path: "device-ios/Sources/HubbleDevice",
            resources: [.process("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(
            name: "HubbleDeviceTests",
            dependencies: ["HubbleDevice"],
            path: "device-ios/Tests/HubbleDeviceTests"
        ),
    ]
)
