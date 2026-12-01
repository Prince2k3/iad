import Foundation
import UIKit
import Testing
import AdCore
import AdRuntime
import AdFakeProvider
import AdTesting

@Suite(.serialized) @MainActor struct FakeProviderTests {
    @Test(arguments: [false, true])
    func sharedContractDriverUsesTheInjectedProviderHandle(lateReward: Bool) async throws {
        let provider = FakeAdProvider()
        provider.deferredRewardDelivery = true
        let placement = AdPlacement(id: PlacementID("contract"), format: .rewarded, route: AdRoute(providerIDs: [provider.id]))
        let ad = try await provider.loadRewarded(placement: placement, requestID: RequestID())
        let handle = try #require(provider.rewardedAds.first)
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        let presenter = UIViewController()
        window.rootViewController = presenter; window.makeKeyAndVisible(); window.layoutIfNeeded()
        defer { ad.dispose(); window.isHidden = true; window.rootViewController = nil }
        let reward = AdReward(amount: 1, type: "contract")
        let scenario = ProviderRewardedScenario(handle: ad, earn: { handle.earnReward(reward) },
            dismiss: { handle.dismiss() }, finishDelivery: { handle.rewardDelivery?.finish() })
        let result = await scenario.run(from: presenter,
            steps: lateReward ? [.dismiss, .earn, .earn, .finishDelivery] : [.earn, .earn, .dismiss, .finishDelivery])
        #expect(provider.presentationCount == 1)
        #expect(result.earnedRewards == [reward])
        #expect(result.dismissalCount == 1)
        #expect(result.deliveryEvents == [.earned(reward), .finished])
    }

    @Test func rewardedHasSeparateEarnControlAndIdempotentDisposal() async throws {
        let provider = FakeAdProvider()
        let placement = AdPlacement(id: PlacementID("rewarded"), format: .rewarded, route: AdRoute(providerIDs: [provider.id]))
        let ad = try await provider.loadRewarded(placement: placement, requestID: RequestID())
        let handle = try #require(provider.rewardedAds.first)
        handle.viewController.loadViewIfNeeded()
        func findEarn(_ view: UIView) -> UIButton? {
            if let button = view as? UIButton, button.accessibilityIdentifier == "iad.fake.earnReward" { return button }
            return view.subviews.lazy.compactMap { findEarn($0) }.first
        }
        let button = try #require(findEarn(handle.viewController.view))
        var rewards: [AdReward] = []
        let subscription = ad.observe { if case .rewardEarned(let reward) = $0 { rewards.append(reward) } }
        button.sendActions(for: .touchUpInside)
        #expect(rewards == [AdReward(amount: 1, type: "reward")])
        #expect(!handle.isDisposed)
        subscription.cancel()
        ad.dispose(); ad.dispose()
        #expect(provider.rewardedCreationCount == 1)
        #expect(provider.rewardedDisposalCount == 1)
        #expect(provider.rewardedAds.isEmpty)
    }

    private func waitUntil(_ predicate: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<1000 {
            if predicate() { return true }
            await Task.yield()
        }
        return predicate()
    }

    @Test func clockHonorsDeadlinesAndCancellation() async throws {
        let clock = ManualAdClock(now: 10)
        let sleeper = Task { try await clock.sleep(for: .seconds(2)) }
        #expect(await waitUntil { clock.pendingSleeperCount == 1 })
        clock.advance(by: .seconds(1))
        #expect(clock.pendingSleeperCount == 1)
        clock.advance(by: .seconds(1))
        try await sleeper.value
        #expect(clock.now == 12)
        #expect(clock.pendingSleeperCount == 0)
        let cancelled = Task { try await clock.sleep(for: .seconds(10)) }
        #expect(await waitUntil { clock.pendingSleeperCount == 1 })
        cancelled.cancel()
        do { try await cancelled.value; Issue.record("Cancelled sleep unexpectedly completed") }
        catch { #expect(error is CancellationError) }
        #expect(clock.pendingSleeperCount == 0)
    }

    @Test func bannerRefreshAndIndependentSubscriptions() async throws {
        let provider = FakeAdProvider()
        let placement = AdPlacement(id: PlacementID("footer"), format: .adaptiveBanner, route: AdRoute(providerIDs: [provider.id]))
        let session = try provider.makeBanner(placement: placement)
        var first: [ProviderBannerEvent] = []
        var second: [ProviderBannerEvent] = []
        let a = session.observe { first.append($0) }
        let b = session.observe { second.append($0) }
        session.load(width: 320, requestID: RequestID())
        #expect(await waitUntil { first.count == 1 && second.count == 1 })
        let fake = try #require(provider.bannerSessions.first)
        let cycle = UUID()
        fake.emit(.ready(size: CGSize(width: 320, height: 50), cycle: cycle))
        a.cancel(); a.cancel()
        fake.emit(.impression(cycle: cycle))
        #expect(first.count == 2)
        #expect(second.count == 3)
        #expect(provider.bannerLoadCount == 1)
        session.dispose()
        fake.emit(.clicked)
        #expect(second.count == 3)
        #expect(fake.observerCount == 0)
        b.cancel()
    }

    @Test func scriptedInterstitialFailureAndExpiry() async throws {
        let clock = ManualAdClock(now: 20)
        let provider = FakeAdProvider(clock: clock)
        let placement = AdPlacement(id: PlacementID("break"), format: .interstitial, route: AdRoute(providerIDs: [provider.id]))
        provider.interstitialResults = [.noFill(), .ready(lifetime: 40)]
        do {
            _ = try await provider.loadInterstitial(placement: placement, requestID: RequestID())
            Issue.record("Expected scripted no fill")
        } catch let failure as AdFailure { #expect(failure.kind == .noFill) }
        let loaded = try await provider.loadInterstitial(placement: placement, requestID: RequestID())
        #expect(loaded.expiresAt == 60)
        #expect(provider.interstitialLoadCount == 2)
        #expect(provider.interstitials.count == 1)
    }

    @Test func disposalCancelsDelayedBanner() async throws {
        let clock = ManualAdClock()
        let provider = FakeAdProvider(clock: clock)
        provider.bannerResults = [.ready(delay: .seconds(10))]
        let placement = AdPlacement(id: PlacementID("footer"), format: .adaptiveBanner, route: AdRoute(providerIDs: [provider.id]))
        let session = try provider.makeBanner(placement: placement)
        var received = 0
        let token = session.observe { _ in received += 1 }
        session.load(width: 320, requestID: RequestID())
        #expect(await waitUntil { clock.pendingSleeperCount == 1 })
        session.dispose()
        #expect(await waitUntil { clock.pendingSleeperCount == 0 })
        clock.advance(by: .seconds(10))
        #expect(received == 0)
        token.cancel()
    }
    @Test func disposedHandlesLeaveActiveRegistryAndDeallocate() async throws {
        let provider = FakeAdProvider()
        let bannerPlacement = AdPlacement(id: PlacementID("footer"), format: .adaptiveBanner, route: AdRoute(providerIDs: [provider.id]))
        var banner: (any ProviderBannerSession)? = try provider.makeBanner(placement: bannerPlacement)
        weak var weakBanner = banner as? FakeBannerSession
        #expect(provider.bannerSessions.count == 1)
        banner?.dispose()
        banner?.dispose()
        #expect(provider.bannerSessions.isEmpty)
        #expect(provider.bannerCreationCount == 1)
        #expect(provider.bannerDisposalCount == 1)
        banner = nil
        #expect(weakBanner == nil)

        let fullscreenPlacement = AdPlacement(id: PlacementID("break"), format: .interstitial, route: AdRoute(providerIDs: [provider.id]))
        var interstitial: (any ProviderInterstitial)? = try await provider.loadInterstitial(placement: fullscreenPlacement, requestID: RequestID())
        weak var weakInterstitial = interstitial as? FakeInterstitial
        #expect(provider.interstitials.count == 1)
        interstitial?.dispose()
        interstitial?.dispose()
        #expect(provider.interstitials.isEmpty)
        #expect(provider.interstitialCreationCount == 1)
        #expect(provider.interstitialDisposalCount == 1)
        interstitial = nil
        #expect(weakInterstitial == nil)
    }

    @Test func visibleExpansionControlEmitsInteractionLifecycle() throws {
        let provider = FakeAdProvider()
        let placement = AdPlacement(id: PlacementID("footer"), format: .adaptiveBanner, route: AdRoute(providerIDs: [provider.id]))
        let session = try provider.makeBanner(placement: placement)
        var events: [ProviderBannerEvent] = []
        let subscription = session.observe { events.append($0) }
        session.viewController.loadViewIfNeeded()
        let buttons = session.viewController.view.subviews.flatMap(\.subviews).compactMap { $0 as? UIButton }
        let expand = try #require(buttons.first { $0.accessibilityIdentifier == "iad.fake.expand" })
        expand.sendActions(for: .touchUpInside)
        expand.sendActions(for: .touchUpInside)
        #expect(events == [.interactionBegan, .interactionEnded])
        #expect(expand.accessibilityValue == "Collapsed")
        session.dispose()
        subscription.cancel()
    }

    @Test func dismissalDuringPresentationStartSuppressesImpression() async throws {
        let provider = FakeAdProvider()
        let placement = AdPlacement(id: PlacementID("break"), format: .interstitial, route: AdRoute(providerIDs: [provider.id]))
        let handle = try await provider.loadInterstitial(placement: placement, requestID: RequestID())
        let fake = try #require(handle as? FakeInterstitial)
        let presenter = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = presenter
        window.isHidden = false
        presenter.loadViewIfNeeded()
        defer { window.isHidden = true; fake.dispose() }
        #expect(fake.canPresent(from: presenter))
        var events: [ProviderInterstitialEvent] = []
        let subscription = fake.observe { [weak fake] event in
            events.append(event)
            if event == .presentationStarted { fake?.dismiss() }
        }
        fake.present(from: presenter)
        #expect(events == [.presentationStarted, .dismissed])
        #expect(!fake.isPresented)
        subscription.cancel()
    }

}
