import Testing
import AdRuntime
import AdCore

@Suite(.serialized) @MainActor
struct PresentationTests {
    @Test func disablingFromActivityObserverDoesNotInvokeDisposedAd() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let subscription = fixture.scene.activity.observe {
            if fixture.scene.activity.isInterrupted { fixture.client.setDisabled(true) }
        }
        defer { subscription.cancel() }
        #expect(await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) == .skipped(.ineligible))
        #expect(fixture.provider.presentationCount == 0)
        #expect(!fixture.scene.activity.isInterrupted)
    }

    @Test func presentationCleanupOutlivesDisposedSceneAndCancelledCaller() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 0))
        defer { fixture.close() }
        try fixture.attachPresenter()
        var scene: SceneAds? = fixture.client.makeScene()
        weak var weakScene = scene
        scene?.setActive(true)
        #expect(scene?.registerAnchor(try #require(fixture.presenter)) == true)
        #expect(await scene?.prepare(fixture.interstitial) == true)
        let handle = try #require(fixture.provider.interstitials.first)
        var task: Task<PresentationOutcome, Never>? = Task { [scene = try #require(scene)] in
            await scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID())
        }
        await fixture.drain()
        task?.cancel()
        #expect(await task?.value == .cancelled)
        task = nil
        scene?.dispose()
        scene = nil
        await fixture.drain()
        #expect(weakScene != nil)
        handle.dismiss()
        await fixture.drain()
        #expect(handle.isDisposed)
        #expect(weakScene == nil)
    }

    @Test func dismissalConsumesHandleAndDuplicateOpportunityIsSkipped() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 0))
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let handle = try #require(fixture.provider.interstitials.first)
        let opportunity = OpportunityID()
        let task = Task { await fixture.scene.presentIfReady(fixture.interstitial, opportunity: opportunity) }
        await fixture.drain()
        #expect(fixture.provider.presentationCount == 1)
        #expect(fixture.scene.activity.isInterrupted)
        handle.dismiss()
        #expect(await task.value == .dismissed)
        #expect(!fixture.scene.activity.isInterrupted)
        #expect(handle.isDisposed)
        #expect(await fixture.scene.presentIfReady(fixture.interstitial, opportunity: opportunity) == .skipped(.duplicateOpportunity))
    }

    @Test func cancellationAfterInvocationKeepsPresentationReservation() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 0))
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let handle = try #require(fixture.provider.interstitials.first)
        let task = Task { await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) }
        await fixture.drain()
        task.cancel()
        #expect(await task.value == .cancelled)
        #expect(!handle.isDisposed)
        #expect(fixture.scene.activity.isInterrupted)
        #expect(await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) == .skipped(.busy))
        handle.dismiss()
        #expect(handle.isDisposed)
        #expect(!fixture.scene.activity.isInterrupted)
    }

    @Test func missingSceneAnchorDoesNotPresent() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        #expect(await fixture.scene.prepare(fixture.interstitial))
        #expect(await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) == .skipped(.hostUnavailable))
        #expect(fixture.provider.presentationCount == 0)
    }
}
