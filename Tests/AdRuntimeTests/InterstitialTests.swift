import Testing
import AdRuntime
import AdCore

@Suite(.serialized) @MainActor
struct InterstitialTests {
    @Test func unavailableAdSkipsWithoutNetworkWork() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        #expect(await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) == .skipped(.notReady))
        #expect(fixture.provider.interstitialLoadCount == 0)
        #expect(fixture.clock.now == 0)
    }

    @Test func expirationEvictsUnpresentedHandle() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.interstitialResults = [.ready(lifetime: 10)]
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let handle = try #require(fixture.provider.interstitials.first)
        fixture.clock.advance(by: .seconds(10))
        #expect(fixture.scene.state(for: fixture.interstitial) == .idle)
        #expect(handle.isDisposed)
    }

    @Test func disablementAndRevisionInvalidateReadyInventory() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let first = try #require(fixture.provider.interstitials.first)
        fixture.client.setEligibility(.allowed(revision: 2), for: fixture.provider.id)
        #expect(first.isDisposed)
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let second = try #require(fixture.provider.interstitials.last)
        fixture.client.setDisabled(true)
        #expect(second.isDisposed)
        #expect(await fixture.scene.prepare(fixture.interstitial) == false)
    }

    @Test func backgroundCancelsLoadAndMemoryPressureEvictsReady() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.interstitialResults = [.hang]
        let task = Task { await fixture.scene.prepare(fixture.interstitial) }
        await fixture.drain()
        fixture.scene.setActive(false)
        #expect(await task.value == false)
        fixture.scene.setActive(true)
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let handle = try #require(fixture.provider.interstitials.last)
        fixture.scene.evictUnpresentedInventory()
        #expect(handle.isDisposed)
    }
}
