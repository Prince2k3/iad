# Installing iAd

Install the SDK-free root package and select external providers separately.

## Requirements

Use iOS or iPadOS 18 or later and Swift 6.

## Add the package

In Xcode, choose File > Add Package Dependencies and enter `https://github.com/Prince2k3/iad.git`. Add the `iAd` product to your application target, then use one import for shared configuration, SwiftUI, UIKit, and the network-free fake provider:

```swift
import iAd
```

`AdTesting` provides optional manual clocks and event recorders for test targets. Existing component products remain available for apps and adapters that depend on them directly.

## Add an external provider

Add the provider's own repository URL in Xcode and choose its library products. Follow that repository's SDK-specific installation and privacy instructions. The root package does not contain provider SDK packages.

## Run the examples

With XcodeGen installed:

```sh
xcodegen generate --spec Examples/project.yml
open Examples/iAdExamples.xcodeproj
```

Choose `SwiftUIFake` or `UIKitFake`. SDK-backed examples belong to the external provider repositories.

## See Also

- <doc:iad-tutorials>
- <doc:lifecycle-and-privacy>
