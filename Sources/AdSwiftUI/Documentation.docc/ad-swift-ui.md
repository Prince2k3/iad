# ``AdSwiftUI``

Integrate provider-agnostic advertising into SwiftUI and UIKit apps with iAd.

## Overview

iAd separates placement, scene ownership, and provider SDK behavior. Register named placements once, choose a provider at the application boundary, and use the same runtime with either UI framework.

The root package supports iOS and iPadOS 18 or later in Swift 6 language mode. It includes a network-free fake provider for development. The optional AdMob adapter lives in a separate package so the root package has no Google dependencies.

Start with <doc:iad-tutorials> to build a working app. The tutorials include complete code listings for SwiftUI and UIKit.

## Topics

### Getting started

- <doc:installation>
- <doc:iad-tutorials>

### SwiftUI banners

- ``AdBanner``

### Lifecycle and provider integration

- <doc:lifecycle-and-privacy>
- <doc:provider-adapters>
