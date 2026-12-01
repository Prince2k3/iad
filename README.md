---
title: iAd
tags: [iad, swiftui, uikit, advertising]
created: 2026-11-30
updated: 2026-11-30
status: active
type: guide
related:
  - "[[Sources/AdSwiftUI/AdBanner.swift]]"
  - "[[Sources/AdUIKit/AdContainerViewController.swift]]"
---

# iAd

Provider-agnostic advertising for SwiftUI and UIKit. Declare where ads belong; iAd manages loading, scene ownership, adaptive layout, and deliberate presentation through independently selected providers.

Inspired by the original iAd integration principles: small APIs, content-first layout, graceful no-fill behavior, and interstitials at natural breaks.

## Requirements

- iOS / iPadOS 18 or later.
- Swift 6 language mode and a compatible Xcode toolchain. Verified with Xcode 27.2.
- Swift Package Manager. XcodeGen is needed only to generate this repository's example projects.

Supported formats: adaptive banners, fixed 320 × 50 banners, fixed 300 × 250 rectangles, interstitials, and opt-in rewarded ads. The root package has no third-party SDK dependencies. A deterministic fake provider is included; external SDK integrations are separate repositories.

## Installation

### Root package

In Xcode, choose **File → Add Package Dependencies**, enter `https://github.com/Prince2k3/iad.git`, and select the `main` branch for the development version.

Add the products your application imports:

| Product | Purpose |
| --- | --- |
| `AdCore` | Placements, formats, policies, events, and outcomes |
| `AdRuntime` | Client configuration, provider registration, eligibility, and scene contexts |
| `AdSwiftUI` | Banner views, environment, and modifiers |
| `AdUIKit` | Banner host controller and content container |
| `AdFakeProvider` | Network-free provider for development and previews |
| `AdTesting` | Manual clock and event recorder for tests |

For a package manifest, use `.package(url: "https://github.com/Prince2k3/iad.git", branch: "main")` and reference products with the package identity `iad`, for example `.product(name: "AdSwiftUI", package: "iad")`.

### External providers

Provider integrations live in independent repositories. Select the products you need at the application boundary; SwiftUI/UIKit placement calls remain provider-neutral.

- [AdMob and optional consent](https://github.com/Prince2k3/iad-admob)
- [Unity Ads](https://github.com/Prince2k3/iad-unityads)

The adapter repositories contain SDK installation, configuration, privacy, examples, and compatibility details. They remain private evaluation candidates until their referenced core revision is published.

## Shared configuration

Add this file to either example integration below. Keep one `AdClient` at the application composition root. Placement IDs stay independent of provider ad-unit IDs.

```swift
import AdCore
import AdRuntime
import AdFakeProvider

enum Placements {
    static let footer = PlacementID("home-footer")
    static let sponsor = PlacementID("article-sponsor")
    static let completed = PlacementID("item-completed")
}

@MainActor
func makeDemoClient() throws -> AdClient {
    let provider = FakeAdProvider()
    let route = AdRoute(providerIDs: [provider.id])
    let client = try AdClient(placements: [
        AdPlacement(id: Placements.footer, format: .adaptiveBanner, route: route),
        AdPlacement(id: Placements.sponsor, format: .mediumRectangle, route: route),
        AdPlacement(id: Placements.completed, format: .interstitial, route: route)
    ], providers: [provider])

    // This provider is entirely local. Real providers need a privacy eligibility decision.
    client.setEligibility(.allowed(revision: 1), for: provider.id)
    return client
}
```

The fake provider is entirely local, so this example explicitly allows it. Real providers start with unknown eligibility and must remain blocked until your application's privacy flow permits requests.

## SwiftUI

Retain the client outside `WindowGroup` content. `.adHost(client:)` supplies a stable context for each actual window scene.

```swift
import SwiftUI
import AdRuntime
import AdSwiftUI

@main @MainActor
struct ExampleApp: App {
    private let client: AdClient

    init() {
        do { client = try makeDemoClient() }
        catch { fatalError("Invalid advertising configuration: \(error)") }
    }

    var body: some Scene {
        WindowGroup {
            ContentScreen()
                .adHost(client: client)
        }
    }
}
```

The screen reads `sceneAds` from the environment and uses the same placements for its banner and interstitial. Tap **Prepare ad**, then **Complete item** to try the fake full-screen creative.

```swift
import SwiftUI
import AdCore
import AdRuntime
import AdSwiftUI

struct ContentScreen: View {
    @Environment(\.sceneAds) private var ads
    @State private var item = 1
    @State private var outcome = "Ready"

    var body: some View {
        NavigationStack {
            List {
                Text("Item \(item)")
                Button("Prepare ad") {
                    Task {
                        guard let ads else { return }
                        outcome = await ads.prepare(Placements.completed) ? "Ad ready" : "No ad available"
                    }
                }
                Button("Complete item") {
                    Task {
                        if let ads {
                            let result = await ads.presentIfReady(
                                Placements.completed, opportunity: OpportunityID()
                            )
                            outcome = String(describing: result)
                        }
                        item += 1
                    }
                }
                Text(outcome)
            }
            .navigationTitle("iAd example")
            .adBanner(Placements.footer, edge: .bottom)
        }
    }
}
```

If no interstitial is ready, `presentIfReady` skips immediately and the item still advances. Loading never triggers automatic presentation. Use one `OpportunityID` for one logical transition. The scene remembers the most recent 256 opportunity IDs to suppress duplicate attempts.

For a persistent banner beside a root native `TabView`, compose sibling views as below and apply `.adHost(client:)` outside `TabbedScreen`. Native tab bars can ignore an ancestor's safe-area inset; `.adBanner` is appropriate for ordinary screen content.

```swift
import SwiftUI
import AdSwiftUI

struct TabbedScreen: View {
    var body: some View {
        VStack(spacing: 0) {
            TabView {
                Tab("Home", systemImage: "house") { Text("Home") }
                Tab("Saved", systemImage: "bookmark") { Text("Saved items") }
            }
            AdBanner(Placements.footer)
        }
    }
}
```

Use `AdBanner(Placements.sponsor)` for an inline rectangle. It needs at least 300 points of available width. Empty banners collapse by default; import `AdUIKit` and pass `.reserve(height: 50)` to reserve explicit space instead.

## UIKit

Use the same shared configuration. In a scene-based UIKit app, the app delegate owns the client and selects the scene delegate:

```swift
import UIKit
import AdRuntime

@main @MainActor
final class ExampleAppDelegate: UIResponder, UIApplicationDelegate {
    let adClient: AdClient

    override init() {
        do { adClient = try makeDemoClient() }
        catch { fatalError("Invalid advertising configuration: \(error)") }
        super.init()
    }

    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: session.role)
        configuration.delegateClass = ExampleSceneDelegate.self
        return configuration
    }
}
```

Remove storyboard-based root configuration and enable a default application scene configuration in the app's Info settings. The scene delegate installs the container, registers a same-window presenter, and forwards lifecycle events:

```swift
import UIKit
import AdRuntime
import AdUIKit

@MainActor
final class ExampleSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var ads: SceneAds?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene,
              let app = UIApplication.shared.delegate as? ExampleAppDelegate else { return }
        let ads = app.adClient.makeScene()
        self.ads = ads

        let content = ExampleContentController(ads: ads)
        let root = AdContainerViewController(content: content, banner: Placements.footer, ads: ads)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = root
        self.window = window
        window.makeKeyAndVisible()

        ads.registerAnchor(root)
        ads.setActive(windowScene.activationState == .foregroundActive)
    }

    func sceneDidBecomeActive(_ scene: UIScene) { ads?.setActive(true) }
    func sceneWillResignActive(_ scene: UIScene) { ads?.setActive(false) }
    func sceneDidDisconnect(_ scene: UIScene) {
        ads?.dispose()
        ads = nil
    }
}
```

A content controller receives `SceneAds` directly. It can prepare an interstitial and present from its own controller at a suitable transition:

```swift
import UIKit
import AdCore
import AdRuntime

@MainActor
final class ExampleContentController: UIViewController {
    private let ads: SceneAds
    private let status = UILabel()
    private var item = 1

    init(ads: SceneAds) {
        self.ads = ads
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(ads:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Item 1"
        status.numberOfLines = 0

        let prepare = UIButton(type: .system)
        prepare.setTitle("Prepare ad", for: .normal)
        prepare.addTarget(self, action: #selector(prepareInterstitial), for: .touchUpInside)
        let complete = UIButton(type: .system)
        complete.setTitle("Complete item", for: .normal)
        complete.addTarget(self, action: #selector(completeItem), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [status, prepare, complete])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20)
        ])
    }

    @objc private func prepareInterstitial() {
        Task { status.text = await ads.prepare(Placements.completed) ? "Ad ready" : "No ad available" }
    }

    @objc private func completeItem() {
        Task {
            let result = await ads.presentIfReady(
                Placements.completed, opportunity: OpportunityID(), from: self
            )
            item += 1
            status.text = "Item \(item): \(result)"
        }
    }
}
```

For a custom inline layout, embed `AdBannerViewController(placement:ads:)` using normal UIKit child containment and update constraints through `onHeightChange`. Explicitly call `dispose()` when removing a standalone host. The repository's UIKit samples demonstrate inline rectangles and a persistent banner outside tab content.

## DocC documentation and tutorials

The package includes a native DocC catalog in `Sources/AdSwiftUI/Documentation.docc`, with API documentation, lifecycle/provider guides, and two guided tutorials:

1. **Add iAd to a SwiftUI app** — register placements, display a banner, and present at a natural break.
2. **Add iAd to a UIKit app** — own scenes, install a container, and manage controller presentation.

Each tutorial includes complete Swift code listings. In Xcode, select the **AdSwiftUI** scheme and choose **Product → Build Documentation**. To build from the command line:

```sh
xcodegen generate --spec Examples/project.yml
xcodebuild docbuild   -project Examples/iAdExamples.xcodeproj   -scheme AdSwiftUI   -destination 'generic/platform=iOS Simulator'   -derivedDataPath .build/documentation
```

Open the generated `AdSwiftUI.doccarchive` from the build's products in Xcode's documentation viewer and start with **iAd tutorials**. The catalog lives in the package source tree; `/docs/` remains local and ignored.

## Example applications and tests

```sh
xcodegen generate --spec Examples/project.yml
open Examples/iAdExamples.xcodeproj
```

Choose **SwiftUIFake** or **UIKitFake**. Real-provider examples and verification suites live in their respective adapter repositories.

With an available simulator UDID:

```sh
Scripts/test-core.sh "$IAD_SIMULATOR_UDID"
```

The core suite covers lifecycle, timeouts, fallback, layout, interruption handling, SwiftUI ownership, and iPad window isolation. Adapter repositories separately verify their SDK bridges and test-mode inventory.
