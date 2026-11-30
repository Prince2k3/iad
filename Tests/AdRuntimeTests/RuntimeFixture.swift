import Foundation
import UIKit
import Testing
import AdCore
import AdRuntime
import AdFakeProvider
import AdTesting

@MainActor
final class RuntimeFixture {
    let clock: ManualAdClock
    let provider: FakeAdProvider
    let client: AdClient
    let scene: SceneAds
    let banner = PlacementID("banner")
    let interstitial = PlacementID("interstitial")
    let rewarded = PlacementID("rewarded")
    var events: [AdEvent] = []
    private var subscription: AdSubscription?
    private(set) var window: UIWindow?
    private(set) var presenter: UIViewController?

    init(eligible: Bool = true, policy: AdPolicy = AdPolicy(),
         extraProviders: [FakeAdProvider] = [], route: [ProviderID]? = nil,
         prepareProvider: @escaping @MainActor (ProviderID) async throws -> Void = { _ in }) throws {
        let clock = ManualAdClock()
        self.clock = clock
        let provider = FakeAdProvider(clock: clock)
        self.provider = provider
        let providers = [provider] + extraProviders
        let route = AdRoute(providerIDs: route ?? providers.map(\.id))
        client = try AdClient(placements: [
            AdPlacement(id: banner, format: .adaptiveBanner, route: route, policy: policy),
            AdPlacement(id: interstitial, format: .interstitial, route: route, policy: policy),
            AdPlacement(id: rewarded, format: .rewarded, route: route, policy: policy)
        ], providers: providers, clock: clock, prepareProvider: prepareProvider)
        scene = client.makeScene()
        scene.setActive(true)
        if eligible { for provider in providers { client.setEligibility(.allowed(revision: 1), for: provider.id) } }
        subscription = scene.observe { [weak self] in self?.events.append($0) }
    }

    func attachPresenter() throws {
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        let presenter = UIViewController()
        presenter.view.backgroundColor = .systemBackground
        window.rootViewController = presenter
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        self.window = window
        self.presenter = presenter
        #expect(scene.registerAnchor(presenter))
    }

    func drain() async { for _ in 0..<60 { await Task.yield() } }
    func close() {
        provider.interstitials.forEach { $0.dismiss() }
        provider.rewardedAds.forEach { $0.dismiss() }
        scene.dispose()
        subscription?.cancel(); subscription = nil
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil; presenter = nil
    }
}
