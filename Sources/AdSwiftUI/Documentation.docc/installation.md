# Installing iAd

Install the SDK-free root package and select external providers separately.

## Requirements

Use iOS or iPadOS 18 or later and a Swift 6-compatible Xcode toolchain. The project has been verified with Xcode 27.2. Source modules have specific names: import `AdSwiftUI`, `AdUIKit`, `AdRuntime`, or `AdCore` according to the APIs you use.

## Add the root package

In Xcode, choose File > Add Package Dependencies and enter `https://github.com/Prince2k3/iad.git`. Select the `main` branch for the development version. Add `AdCore`, `AdRuntime`, and your UI product to your application target. Add `AdFakeProvider` to follow the network-free tutorials.

| Product | Purpose |
| --- | --- |
| AdCore | Placement IDs, formats, policies, outcomes, and events |
| AdRuntime | Provider registration, eligibility, scene contexts, and sessions |
| AdSwiftUI | Banner view, scene environment, and view modifiers |
| AdUIKit | Banner controller and content container |
| AdFakeProvider | Scriptable local creatives with visible expansion and close controls |
| AdTesting | Manual clock and event recorder for deterministic tests |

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
