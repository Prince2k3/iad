import UIKit
import Foundation
import Testing
import AdCore
import AdRuntime
import AdFakeProvider

@Suite(.serialized) @MainActor
struct RewardedTests {
    @Test func rewardCallbackOutlivesDisposedSceneAndCancelledCaller() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 0))
        defer { fixture.close() }
        try fixture.attachPresenter()
        var scene: SceneAds? = fixture.client.makeScene()
        weak var weakScene = scene
        scene?.setActive(true)
        #expect(scene?.registerAnchor(try #require(fixture.presenter)) == true)
        #expect(await scene?.prepare(fixture.rewarded) == true)
        let handle = try #require(fixture.provider.rewardedAds.first)
        var receipts: [AdRewardReceipt] = []
        var task: Task<PresentationOutcome, Never>? = Task { [scene = try #require(scene)] in
            await scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID()) { receipts.append($0) }
        }
        await fixture.drain()
        task?.cancel()
        #expect(await task?.value == .cancelled)
        task = nil
        scene?.dispose()
        scene = nil
        await fixture.drain()
        #expect(weakScene != nil)
        handle.earnReward(AdReward(amount: 1, type: "coins"))
        handle.earnReward(AdReward(amount: 1, type: "coins"))
        #expect(receipts.count == 1)
        handle.dismiss()
        await fixture.drain()
        #expect(handle.isDisposed)
        #expect(weakScene == nil)
    }

    @Test func rewardedReceiptSurvivesCancelledWaiterAndDeduplicates() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.rewarded))
        let handle = try #require(fixture.provider.rewardedAds.first)
        let opportunity = OpportunityID()
        var receipts: [AdRewardReceipt] = []
        let task = Task { await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: opportunity) { receipts.append($0) } }
        await fixture.drain()
        task.cancel()
        #expect(await task.value == .cancelled)
        let reward = AdReward(amount: 3, type: "coins")
        handle.earnReward(reward)
        handle.earnReward(reward)
        #expect(receipts == [AdRewardReceipt(opportunityID: opportunity, placementID: fixture.rewarded, providerID: fixture.provider.id, sceneID: fixture.scene.id, reward: reward)])
        #expect(!handle.isDisposed)
        handle.dismiss()
        #expect(handle.isDisposed)
    }

    @Test(arguments: ["dismiss", "fail", "expired", "cancel", "dispose", "disconnect"])
    func terminalPathsNeverGrantRewards(_ path: String) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.rewarded))
        let handle = try #require(fixture.provider.rewardedAds.first)
        var count = 0
        if path == "expired" { fixture.clock.advance(by: .seconds(3600)) }
        let task = Task { await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID()) { _ in count += 1 } }
        if path == "cancel" { task.cancel() }
        await fixture.drain()
        switch path {
        case "fail": handle.fail(AdFailure(kind: .presentation, message: "failed"))
        case "dispose": fixture.scene.dispose(); handle.dismiss()
        case "disconnect":
            NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: fixture.window?.windowScene)
            await fixture.drain()
        default: handle.dismiss()
        }
        _ = await task.value
        handle.earnReward(AdReward(amount: 1, type: "coins"))
        #expect(count == 0)
    }

    @Test(arguments: ["disabled", "privacy", "background", "dispose", "timeout"])
    func staleLoadsDoNotBecomeInventory(_ mutation: String) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.rewardedResults = [.ready(delay: .seconds(100))]
        let task = Task { await fixture.scene.prepare(fixture.rewarded) }
        await fixture.drain()
        switch mutation {
        case "disabled": fixture.client.setDisabled(true)
        case "privacy": fixture.client.setEligibility(.blocked("changed"), for: fixture.provider.id)
        case "background": fixture.scene.setActive(false)
        case "dispose": fixture.scene.dispose()
        default: fixture.clock.advance(by: .seconds(15)); await fixture.drain()
        }
        fixture.clock.advance(by: .seconds(100))
        #expect(await task.value == false)
        await fixture.drain()
        #expect(fixture.provider.rewardedAds.isEmpty)
    }

    @Test func invalidFormatsBlockedAndNoFill() async throws {
        let fixture = try RuntimeFixture(eligible: false)
        defer { fixture.close() }
        #expect(await fixture.scene.prepare(fixture.rewarded) == false)
        #expect(fixture.scene.state(for: fixture.rewarded) == .blocked)
        #expect(fixture.provider.rewardedLoadCount == 0)
        #expect(await fixture.scene.prepare(fixture.banner) == false)
        #expect(throws: AdFailure.self) { try fixture.scene.makeBanner(fixture.rewarded) }
        #expect(throws: AdFailure.self) { try fixture.provider.makeBanner(placement: AdPlacement(id: fixture.rewarded, format: .rewarded, route: AdRoute(providerIDs: [fixture.provider.id]))) }
        #expect(await fixture.scene.presentRewardedIfReady(fixture.interstitial, opportunity: OpportunityID()) { _ in } == .skipped(.unsupportedFormat))
        #expect(await fixture.scene.presentIfReady(fixture.rewarded, opportunity: OpportunityID()) == .skipped(.unsupportedFormat))
        fixture.client.setEligibility(.allowed(revision: 1), for: fixture.provider.id)
        fixture.provider.rewardedResults = [.noFill()]
        #expect(await fixture.scene.prepare(fixture.rewarded) == false)
        #expect(fixture.provider.rewardedLoadCount == 1)
    }

    @Test func fullScreenReservationIsSharedAcrossFormatsAndScenes() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 0))
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.rewarded))
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let handle = try #require(fixture.provider.rewardedAds.first)
        let task = Task { await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID()) { _ in } }
        await fixture.drain()
        #expect(await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) == .skipped(.busy))
        let other = fixture.client.makeScene()
        other.setActive(true)
        let window = UIWindow(windowScene: try #require(fixture.window?.windowScene))
        let presenter = UIViewController()
        window.rootViewController = presenter
        window.makeKeyAndVisible()
        defer { other.dispose(); window.isHidden = true; window.rootViewController = nil }
        #expect(other.registerAnchor(presenter))
        #expect(await other.prepare(fixture.interstitial))
        #expect(await other.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) == .skipped(.busy))
        handle.dismiss()
        #expect(await task.value == .dismissed)
    }

    @Test func rewardObserverCanReenterAndDisposeWithoutDuplicatingOrLosingReceipt() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.rewarded))
        let handle = try #require(fixture.provider.rewardedAds.first)
        let reward = AdReward(amount: 2, type: "lives")
        var receipts = 0
        let subscription = fixture.scene.observe { event in
            if event.kind == .rewardEarned {
                handle.earnReward(reward)
                NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: fixture.window?.windowScene)
                fixture.scene.dispose()
            }
        }
        defer { subscription.cancel() }
        let task = Task { await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID()) { _ in
            receipts += 1
            handle.earnReward(reward)
        } }
        await fixture.drain()
        handle.earnReward(reward)
        await fixture.drain()
        #expect(receipts == 1)
        #expect(fixture.events.filter { $0.kind == .rewardEarned }.count == 1)
        _ = await task.value
    }
}
