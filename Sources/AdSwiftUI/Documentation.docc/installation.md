# Installing iAd

Choose the SDK-free root package or add optional AdMob and consent packages from a local checkout.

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

## Run the examples

With XcodeGen installed:

```sh
xcodegen generate --spec Examples/project.yml
open Examples/iAdExamples.xcodeproj
```

Choose `SwiftUIFake` or `UIKitFake`.

## See Also

- <doc:iad-tutorials>
- <doc:lifecycle-and-privacy>
