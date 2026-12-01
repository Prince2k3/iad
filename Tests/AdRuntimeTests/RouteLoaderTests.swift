import Foundation
import Testing
import AdCore
@testable import AdRuntime
import AdFakeProvider
import AdTesting

@Suite(.serialized) @MainActor
struct RouteLoaderTests {
    @Test func timeoutDoesNotWaitForNoncooperativeCallbackAndDiscardsLateValue() async throws {
        let clock = ManualAdClock()
        var callback: CheckedContinuation<Int, Never>?
        var discarded: Int?
        let task = Task { @MainActor in
            try await withAdTimeout(clock: clock, seconds: 15, discard: { discarded = $0 }) {
                await withCheckedContinuation { callback = $0 }
            }
        }
        for _ in 0..<40 { await Task.yield() }
        #expect(callback != nil)
        clock.advance(by: .seconds(15))
        switch await task.result {
        case .success: Issue.record("Noncooperative callback escaped its deadline")
        case .failure(let error): #expect((error as? AdFailure)?.kind == .timeout)
        }
        callback?.resume(returning: 42)
        for _ in 0..<40 { await Task.yield() }
        #expect(discarded == 42)
    }

    @Test func exhaustedRouteFailsWithoutUnboundedRetry() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.interstitialResults = [.noFill()]
        #expect(await fixture.scene.prepare(fixture.interstitial) == false)
        guard case .failed(let failure) = fixture.scene.state(for: fixture.interstitial) else {
            Issue.record("Expected exhausted route failure"); return
        }
        #expect(failure.kind == .noFill)
        #expect(fixture.provider.interstitialLoadCount == 1)
    }

    @Test func hungLoadExpiresAtAttemptDeadline() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.interstitialResults = [.hang]
        let task = Task { await fixture.scene.prepare(fixture.interstitial) }
        await fixture.drain()
        fixture.clock.advance(by: .seconds(14))
        await fixture.drain()
        #expect(fixture.scene.state(for: fixture.interstitial) == .loading)
        fixture.clock.advance(by: .seconds(1))
        #expect(await task.value == false)
        #expect(fixture.provider.interstitialLoadCount == 1)
    }

    @Test func standardBannerRoutesToFallbackAndReportsFixedCreativeSize() async throws {
        let clock = ManualAdClock()
        let first = FakeAdProvider(id: ProviderID("first"), clock: clock)
        let second = FakeAdProvider(id: ProviderID("second"), clock: clock)
        first.bannerResults = [.noFill()]
        let placement = AdPlacement(id: PlacementID("standard"), format: .standardBanner,
                                    route: AdRoute(providerIDs: [first.id, second.id]))
        let client = try AdClient(placements: [placement], providers: [first, second], clock: clock)
        for provider in [first, second] { client.setEligibility(.allowed(revision: 1), for: provider.id) }
        let scene = client.makeScene(); scene.setActive(true)
        defer { scene.dispose() }
        let banner = try scene.makeBanner(placement.id)
        banner.update(width: 500, visible: true)
        for _ in 0..<100 { await Task.yield() }
        #expect(first.bannerLoadCount == 1)
        #expect(second.bannerLoadCount == 1)
        #expect(first.bannerSessions.isEmpty)
        #expect(banner.providerController === second.bannerSessions.first?.viewController)
        #expect(banner.displaySize == CGSize(width: 320, height: 50))
    }

    @Test func routeFallsBackInConfiguredOrder() async throws {
        let clock = ManualAdClock()
        let first = FakeAdProvider(id: ProviderID("first"), clock: clock)
        let second = FakeAdProvider(id: ProviderID("second"), clock: clock)
        first.interstitialResults = [.noFill()]
        let id = PlacementID("fallback")
        let client = try AdClient(placements: [AdPlacement(id: id, format: .interstitial,
                                                         route: AdRoute(providerIDs: [first.id, second.id]))],
                                  providers: [first, second], clock: clock)
        client.setEligibility(.allowed(revision: 1), for: first.id)
        client.setEligibility(.allowed(revision: 1), for: second.id)
        let scene = client.makeScene(); scene.setActive(true)
        defer { scene.dispose() }
        #expect(await scene.prepare(id))
        #expect(first.interstitialLoadCount == 1)
        #expect(second.interstitialLoadCount == 1)
    }
}
