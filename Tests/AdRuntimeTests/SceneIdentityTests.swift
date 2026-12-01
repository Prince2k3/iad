import Foundation
import UIKit
import Testing
import AdCore
import AdRuntime
import AdFakeProvider
import AdTesting

@Suite(.serialized) @MainActor
struct SceneIdentityTests {
    @Test func disposedSceneIDCreatesFreshContextWhileLiveContextIsReused() throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        let id = SceneID()
        let original = fixture.client.makeScene(id: id)
        #expect(fixture.client.makeScene(id: id) === original)
        original.dispose()
        let replacement = fixture.client.makeScene(id: id)
        defer { replacement.dispose() }
        #expect(replacement !== original)
        #expect(!replacement.isDisposed)
        #expect(fixture.client.makeScene(id: id) === replacement)
    }

    @Test(arguments: [false, true])
    func disposedAndReplacementPresentationsWithSameIDRetainIndependentLifetimes(keepOriginalUntilDismissal: Bool) async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 0))
        defer { fixture.close() }
        try fixture.attachPresenter()
        let provider = FakeAdProvider(clock: fixture.clock, capabilities: ProviderCapabilities(
            formats: [.rewarded], presentationConcurrency: .scene))
        defer { provider.rewardedAds.forEach { $0.dismiss() } }
        let placement = PlacementID("scene-reward")
        let client = try AdClient(placements: [AdPlacement(id: placement, format: .rewarded,
            route: AdRoute(providerIDs: [provider.id]), policy: AdPolicy(cooldown: 0))],
            providers: [provider], clock: fixture.clock)
        client.setEligibility(.allowed(revision: 1), for: provider.id)
        let id = SceneID()
        let presenter = try #require(fixture.presenter)
        var original: SceneAds? = client.makeScene(id: id)
        weak var weakOriginal = original
        original?.setActive(true)
        #expect(original?.registerAnchor(presenter) == true)
        #expect(await original?.prepare(placement) == true)
        let originalHandle = try #require(provider.rewardedAds.first)
        var originalReceipts: [AdRewardReceipt] = []
        var originalWaiter: Task<PresentationOutcome, Never>? = Task { [scene = try #require(original)] in
            await scene.presentRewardedIfReady(placement, opportunity: OpportunityID()) { originalReceipts.append($0) }
        }
        await fixture.drain()
        originalWaiter?.cancel()
        #expect(await originalWaiter?.value == .cancelled)
        originalWaiter = nil
        original?.dispose()
        var replacement: SceneAds? = client.makeScene(id: id)
        weak var weakReplacement = replacement
        try #require(replacement !== original)
        let replacementWindow = UIWindow(windowScene: try #require(fixture.window?.windowScene))
        let replacementPresenter = UIViewController()
        replacementWindow.rootViewController = replacementPresenter
        replacementWindow.makeKeyAndVisible()
        replacementWindow.layoutIfNeeded()
        defer { replacementWindow.isHidden = true; replacementWindow.rootViewController = nil }
        replacement?.setActive(true)
        #expect(replacement?.registerAnchor(replacementPresenter) == true)
        #expect(await replacement?.prepare(placement) == true)
        let replacementHandle = try #require(provider.rewardedAds.last)
        try #require(replacementHandle !== originalHandle)
        #expect(await replacement?.presentRewardedIfReady(placement, opportunity: OpportunityID()) { _ in } == .skipped(.busy))
        if !keepOriginalUntilDismissal { original = nil }
        await fixture.drain()
        #expect(weakOriginal != nil)
        originalHandle.earnReward(AdReward(amount: 1, type: "old"))
        #expect(originalReceipts.count == 1)
        originalHandle.dismiss()
        original = nil
        await fixture.drain()
        #expect(weakOriginal == nil)
        var replacementReceipts: [AdRewardReceipt] = []
        var replacementWaiter: Task<PresentationOutcome, Never>? = Task { [scene = try #require(replacement)] in
            await scene.presentRewardedIfReady(placement, opportunity: OpportunityID()) { replacementReceipts.append($0) }
        }
        await fixture.drain()
        replacementWaiter?.cancel()
        #expect(await replacementWaiter?.value == .cancelled)
        replacementWaiter = nil
        replacement?.dispose()
        replacement = nil
        await fixture.drain()
        #expect(weakReplacement != nil)
        replacementHandle.earnReward(AdReward(amount: 1, type: "new"))
        #expect(replacementReceipts.count == 1)
        replacementHandle.dismiss()
        await fixture.drain()
        #expect(weakReplacement == nil)
        #expect(originalHandle.isDisposed)
        #expect(replacementHandle.isDisposed)
    }
}
