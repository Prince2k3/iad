import Foundation
import Testing
import AdCore
import AdRuntime
import UIKit

@Suite(.serialized) @MainActor
struct LifecycleRaceTests {
    @Test(arguments: ["disable", "privacy", "background", "dispose"])
    func mutationDuringLoadRejectsStaleInventory(_ mutation: String) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.interstitialResults = [.ready(delay: .seconds(10))]
        let task = Task { await fixture.scene.prepare(fixture.interstitial) }
        await fixture.drain()
        switch mutation {
        case "disable": fixture.client.setDisabled(true)
        case "privacy": fixture.client.setEligibility(.blocked("Changed"), for: fixture.provider.id)
        case "background": fixture.scene.setActive(false)
        default: fixture.scene.dispose()
        }
        fixture.clock.advance(by: .seconds(10))
        #expect(await task.value == false)
        await fixture.drain()
        #expect(fixture.provider.interstitials.isEmpty)
        #expect(!fixture.scene.activity.isInterrupted)
    }

    @Test func appCooldownAppliesAcrossSceneContexts() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 120))
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let firstHandle = try #require(fixture.provider.interstitials.first)
        let first = Task { await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) }
        await fixture.drain()
        firstHandle.dismiss()
        #expect(await first.value == .dismissed)
        let secondScene = fixture.client.makeScene()
        secondScene.setActive(true)
        let windowScene = try #require(fixture.window?.windowScene)
        let secondWindow = UIWindow(windowScene: windowScene)
        let secondPresenter = UIViewController()
        secondWindow.rootViewController = secondPresenter
        secondWindow.makeKeyAndVisible()
        #expect(secondScene.registerAnchor(secondPresenter))
        defer { secondScene.dispose(); secondWindow.isHidden = true; secondWindow.rootViewController = nil }
        #expect(await secondScene.prepare(fixture.interstitial))
        #expect(await secondScene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) == .skipped(.cooldown))
    }

    @Test func failureToPresentReleasesReservationAndFrequencyCount() async throws {
        let fixture = try RuntimeFixture(policy: AdPolicy(cooldown: 120, maxPresentationsPerSession: 1))
        defer { fixture.close() }
        try fixture.attachPresenter()
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let handle = try #require(fixture.provider.interstitials.first)
        handle.presentationFailure = AdFailure(kind: .presentation, message: "Scripted presentation failure")
        let task = Task { await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) }
        guard case .failed = await task.value else { Issue.record("Expected normalized failure"); return }
        #expect(!fixture.scene.activity.isInterrupted)
        #expect(await fixture.scene.prepare(fixture.interstitial))
        let next = try #require(fixture.provider.interstitials.first)
        let second = Task { await fixture.scene.presentIfReady(fixture.interstitial, opportunity: OpportunityID()) }
        await fixture.drain()
        #expect(fixture.provider.presentationCount == 1)
        next.dismiss()
        #expect(await second.value == .dismissed)
    }

    @Test func impressionEventsAreNotSynthesizedFromVisibility() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        #expect(!fixture.events.contains { $0.kind == .impression })
        let provider = try #require(fixture.provider.bannerSessions.first)
        let cycle = try #require(provider.currentCycle)
        provider.emit(.impression(cycle: cycle))
        provider.emit(.impression(cycle: cycle))
        #expect(fixture.events.filter { $0.kind == .impression }.count == 1)
    }
}
