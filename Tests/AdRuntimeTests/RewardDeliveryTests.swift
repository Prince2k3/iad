import UIKit
import Foundation
import Testing
import AdCore
import AdRuntime
import AdFakeProvider

@Suite(.serialized) @MainActor
struct RewardDeliveryTests {
    @Test func authoritativeLateRewardOutlivesDismissalNextAdAndSceneWithoutRetainingScene() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 0))
        defer { fixture.close() }
        try fixture.attachPresenter()
        fixture.provider.deferredRewardDelivery = true
        var scene: SceneAds? = fixture.client.makeScene()
        weak var weakScene = scene
        scene?.setActive(true)
        #expect(scene?.registerAnchor(try #require(fixture.presenter)) == true)
        #expect(await scene?.prepare(fixture.rewarded) == true)
        let handle = try #require(fixture.provider.rewardedAds.first)
        var receipts: [AdRewardReceipt] = []
        var finished = 0
        var waiter: Task<PresentationOutcome, Never>? = Task { [scene = try #require(scene)] in
            await scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID(),
                onRewardDeliveryFinished: { finished += 1 }) { receipts.append($0) }
        }
        await fixture.drain()
        handle.dismiss()
        #expect(await waiter?.value == .dismissed)
        waiter = nil
        #expect(handle.isDisposed)
        #expect(finished == 0)
        scene?.dispose(); scene = nil
        await fixture.drain()
        #expect(weakScene == nil)
        // A separate attached window avoids UIKit's previous dismissal transition.
        let nextWindow = UIWindow(windowScene: try #require(fixture.window?.windowScene))
        let nextPresenter = UIViewController()
        nextWindow.rootViewController = nextPresenter; nextWindow.makeKeyAndVisible(); nextWindow.layoutIfNeeded()
        defer { nextWindow.isHidden = true; nextWindow.rootViewController = nil }
        #expect(fixture.scene.registerAnchor(nextPresenter))
        // The UI lease has ended even though the first receipt is still pending.
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let nextHandle = try #require(fixture.provider.interstitials.first)
        let next = Task { await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) }
        await fixture.drain()
        #expect(nextHandle.isPresented)
        let reward = AdReward(amount: 5, type: "coins")
        handle.earnReward(reward); handle.earnReward(reward)
        #expect(receipts.count == 1)
        #expect(receipts.first?.reward == reward)
        #expect(finished == 0)
        handle.rewardDelivery?.finish(); handle.rewardDelivery?.finish()
        handle.earnReward(AdReward(amount: 100, type: "ignored"))
        #expect(receipts.count == 1)
        #expect(finished == 1)
        nextHandle.dismiss()
        #expect(await next.value == .dismissed)
    }

    @Test func sceneDisconnectionEndsUIWithoutEndingAuthoritativeDelivery() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        fixture.provider.deferredRewardDelivery = true
        #expect(await fixture.scene.prepare(fixture.rewarded))
        let handle = try #require(fixture.provider.rewardedAds.first)
        var rewards = 0
        var finished = 0
        let task = Task {
            await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID(),
                onRewardDeliveryFinished: { finished += 1 }) { _ in rewards += 1 }
        }
        await fixture.drain()
        NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: fixture.window?.windowScene)
        await fixture.drain()
        #expect(await task.value == .cancelled)
        #expect(handle.isDisposed)
        #expect(finished == 0)
        handle.earnReward(AdReward(amount: 1, type: "late"))
        handle.rewardDelivery?.finish()
        #expect(rewards == 1)
        #expect(finished == 1)
    }

    @Test(arguments: ["cancel", "dispose", "disable"])
    func deferredDeliveryFinishesWhenActivityObserverPreventsInvocation(action: String) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        fixture.provider.deferredRewardDelivery = true
        #expect(await fixture.scene.prepare(fixture.rewarded))
        var finished = 0
        var task: Task<PresentationOutcome, Never>?
        let observer = fixture.scene.activity.observe {
            guard fixture.scene.activity.isInterrupted else { return }
            switch action {
            case "cancel": task?.cancel()
            case "dispose": fixture.scene.dispose()
            default: fixture.client.setDisabled(true)
            }
        }
        defer { observer.cancel() }
        task = Task {
            await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID(),
                onRewardDeliveryFinished: { finished += 1 }) { _ in Issue.record("Unexpected reward") }
        }
        _ = await task?.value
        #expect(finished == 1)
        #expect(fixture.provider.presentationCount == 0)
    }

    @Test(arguments: ["notReady", "cancel", "dispose", "wrongFormat", "inactive"])
    func earlyReturnsFinishDeliveryExactlyOnce(path: String) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        var finished = 0
        if path == "dispose" { fixture.scene.dispose() }
        if path == "inactive" { fixture.scene.setActive(false) }
        let task = Task {
            await fixture.scene.presentRewardedIfReady(path == "wrongFormat" ? fixture.interstitial : fixture.rewarded,
                opportunity: OpportunityID(), onRewardDeliveryFinished: { finished += 1 }) { _ in Issue.record("Unexpected reward") }
        }
        if path == "cancel" { task.cancel() }
        _ = await task.value
        #expect(finished == 1)
    }

    @Test func legacyRewardFinishesAtSDKTerminalAfterCancelledWaiter() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.rewarded))
        let handle = try #require(fixture.provider.rewardedAds.first)
        var finished = 0
        var rewards = 0
        let task = Task {
            await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID(),
                onRewardDeliveryFinished: { finished += 1 }) { _ in rewards += 1 }
        }
        await fixture.drain()
        task.cancel()
        #expect(await task.value == .cancelled)
        #expect(finished == 0)
        handle.earnReward(AdReward(amount: 1, type: "coin"))
        #expect(rewards == 1)
        handle.dismiss()
        #expect(finished == 1)
    }

    @Test(arguments: [false, true])
    func closedOrPreEarnedChannelCannotGrantOrInvoke(isClosed: Bool) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        fixture.provider.deferredRewardDelivery = true
        #expect(await fixture.scene.prepare(fixture.rewarded))
        let handle = try #require(fixture.provider.rewardedAds.first)
        if isClosed { handle.rewardDelivery?.finish() }
        else { handle.earnReward(AdReward(amount: 1, type: "early")) }
        var rewards = 0
        var finished = 0
        #expect(await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID(),
            onRewardDeliveryFinished: { finished += 1 }) { _ in rewards += 1 } == .skipped(.notReady))
        #expect(rewards == 0)
        #expect(finished == 1)
        #expect(fixture.provider.presentationCount == 0)
    }

    @Test func legacyTerminalReentryDuringRewardDiagnosticFinishesAfterReceipt() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.rewarded))
        let handle = try #require(fixture.provider.rewardedAds.first)
        var order: [String] = []
        let token = fixture.scene.observe { event in
            if event.kind == .rewardEarned { handle.dismiss() }
        }
        defer { token.cancel() }
        let task = Task {
            await fixture.scene.presentRewardedIfReady(fixture.rewarded, opportunity: OpportunityID(),
                onRewardDeliveryFinished: { order.append("finished") }) { _ in order.append("earned") }
        }
        await fixture.drain()
        handle.earnReward(AdReward(amount: 1, type: "coin"))
        #expect(await task.value == .dismissed)
        #expect(order == ["earned", "finished"])
    }

    @Test func finalityRespectsCancellationDuringDelivery() {
        let channel = ProviderRewardDelivery()
        var first: AdSubscription?
        var second: AdSubscription?
        var deliveries = 0
        first = channel.observe { event in
            if event == .finished { deliveries += 1; second?.cancel() }
        }
        second = channel.observe { event in
            if event == .finished { deliveries += 1; first?.cancel() }
        }
        channel.finish()
        #expect(deliveries == 1)
        first?.cancel(); second?.cancel()
    }

    @Test func channelFinalizesExactlyOnceWithReentrantObservers() {
        let channel = ProviderRewardDelivery()
        let reward = AdReward(amount: 1, type: "coin")
        var events: [ProviderRewardDelivery.Event] = []
        let token = channel.observe { event in
            events.append(event)
            if case .earned = event { channel.earn(reward); channel.finish() }
        }
        channel.earn(reward); channel.finish(); channel.earn(reward)
        #expect(events == [.earned(reward), .finished])
        var replay: [ProviderRewardDelivery.Event] = []
        let replayToken = channel.observe { replay.append($0) }
        #expect(replay == [.finished])
        token.cancel(); replayToken.cancel()
    }
}
