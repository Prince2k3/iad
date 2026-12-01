// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "iAd", platforms: [.iOS(.v18)],
    products: ["iAd", "AdCore", "AdRuntime", "AdUIKit", "AdSwiftUI", "AdFakeProvider", "AdTesting"].map { .library(name: $0, targets: [$0]) },
    targets: [
        .target(name: "iAd", dependencies: ["AdCore", "AdRuntime", "AdUIKit", "AdSwiftUI", "AdFakeProvider"]),
        .target(name: "AdCore"),
        .target(name: "AdRuntime", dependencies: ["AdCore"]),
        .target(name: "AdUIKit", dependencies: ["AdRuntime", "AdCore"]),
        .target(name: "AdSwiftUI", dependencies: ["AdUIKit", "AdRuntime", "AdCore"]),
        .target(name: "AdFakeProvider", dependencies: ["AdRuntime", "AdCore"]),
        .target(name: "AdTesting", dependencies: ["AdFakeProvider", "AdRuntime", "AdCore"]),
        .testTarget(name: "iAdTests", dependencies: ["iAd"]),
        .testTarget(name: "AdCoreTests", dependencies: ["AdCore"]),
        .testTarget(name: "AdRuntimeTests", dependencies: ["AdRuntime", "AdTesting"]),
        .testTarget(name: "AdUIKitTests", dependencies: ["AdUIKit", "AdTesting"]),
        .testTarget(name: "AdSwiftUITests", dependencies: ["AdSwiftUI", "AdTesting"]),
        .testTarget(name: "AdFakeProviderTests", dependencies: ["AdFakeProvider", "AdTesting"])
    ], swiftLanguageModes: [.v6]
)
