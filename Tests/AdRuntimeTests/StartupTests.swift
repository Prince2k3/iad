import Testing
import AdCore
import AdRuntime
import AdFakeProvider
import AdTesting

@Suite(.serialized) @MainActor
struct StartupTests {
    @Test func blockedEligibilityDoesNotInitializeOrLoad() async throws {
        let fixture = try RuntimeFixture(eligible: false)
        defer { fixture.close() }
        #expect(await fixture.scene.prepare(fixture.interstitial) == false)
        #expect(fixture.provider.initializeCount == 0)
        #expect(fixture.provider.interstitialLoadCount == 0)
        fixture.client.setEligibility(.allowed(revision: 1), for: fixture.provider.id)
        #expect(await fixture.scene.prepare(fixture.interstitial))
        #expect(fixture.provider.initializeCount == 1)
    }

    @Test func concurrentPreparationSharesStartupAndRequest() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        let first = Task { await fixture.scene.prepare(fixture.interstitial) }
        let second = Task { await fixture.scene.prepare(fixture.interstitial) }
        #expect(await first.value)
        #expect(await second.value)
        #expect(fixture.provider.initializeCount == 1)
        #expect(fixture.provider.interstitialLoadCount == 1)
    }

    @Test func preparationHookRunsBeforeInitialization() async throws {
        var called = false
        let fixture = try RuntimeFixture(prepareProvider: { _ in called = true })
        defer { fixture.close() }
        #expect(await fixture.scene.prepare(fixture.interstitial))
        #expect(called)
        #expect(fixture.provider.initializeCount == 1)
    }

    @Test func invalidConfigurationFailsBeforeRequests() throws {
        let provider = FakeAdProvider()
        #expect(throws: AdFailure.self) {
            try AdClient(placements: [], providers: [provider, provider])
        }
        let placement = AdPlacement(id: PlacementID("bad"), format: .interstitial, route: AdRoute(providerIDs: []))
        #expect(throws: AdFailure.self) { try AdClient(placements: [placement], providers: [provider]) }
        let negative = AdPlacement(id: PlacementID("bad"), format: .interstitial,
                                   route: AdRoute(providerIDs: [provider.id]), policy: AdPolicy(cooldown: -1))
        #expect(throws: AdFailure.self) { try AdClient(placements: [negative], providers: [provider]) }
    }

    @Test func startupTimeoutAllowsLaterExplicitRetry() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.initializationResult = .hang
        let first = Task { await fixture.scene.prepare(fixture.interstitial) }
        await fixture.drain()
        fixture.clock.advance(by: .seconds(15))
        #expect(await first.value == false)
        await fixture.drain()
        fixture.provider.initializationResult = .ready()
        #expect(await fixture.scene.prepare(fixture.interstitial))
        #expect(fixture.provider.initializeCount == 2)
    }
}
