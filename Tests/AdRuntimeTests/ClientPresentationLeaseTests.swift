import Foundation
import UIKit
import Testing
import AdCore
@testable import AdRuntime
import AdFakeProvider
import AdTesting

@Suite(.serialized) @MainActor
struct ClientPresentationLeaseTests {
    @Test(arguments: [AdFormat.interstitial, .rewarded])
    func externalUIExcludesEveryProviderAndNewSceneUntilExplicitCancellation(format: AdFormat) async throws {
        let fixture = try LeaseFixture()
        defer { fixture.close() }
        #expect(await fixture.first.prepare(fixture.id(0, format)))
        #expect(await fixture.second.prepare(fixture.id(1, format)))
        let scope = try #require(fixture.client.beginPresentationExclusion())
        #expect(fixture.first.activity.isInterrupted)
        #expect(fixture.second.activity.isInterrupted)
        #expect(await fixture.present(fixture.first, index: 0, format: format) == .skipped(.busy))
        #expect(await fixture.present(fixture.second, index: 1, format: format) == .skipped(.busy))
        let fresh = fixture.client.makeScene()
        fresh.setActive(true)
        defer { fresh.dispose() }
        #expect(fresh.registerAnchor(try #require(fixture.windows[1].rootViewController)))
        #expect(fresh.activity.isInterrupted)
        #expect(await fresh.prepare(fixture.id(1, format)))
        #expect(await fixture.present(fresh, index: 1, format: format) == .skipped(.busy))
        #expect(fixture.providers.allSatisfy { $0.presentationCount == 0 })
        scope.cancel(); scope.cancel()
        #expect(!fixture.first.activity.isInterrupted)
        #expect(!fixture.second.activity.isInterrupted)
        #expect(!fresh.activity.isInterrupted)
        let task = Task { await fixture.present(fixture.first, index: 0, format: format) }
        await fixture.drain()
        #expect(fixture.providers[0].presentationCount == 1)
        #expect(fixture.client.beginPresentationExclusion() == nil)
        fixture.dismiss(0, format)
        #expect(await task.value == .dismissed)
    }

    @Test func onlyTheOwningTokenCanReleaseTheClientLease() throws {
        let fixture = try LeaseFixture()
        defer { fixture.close() }
        let first = try #require(fixture.client.acquireFullScreenLease())
        #expect(fixture.client.acquireFullScreenLease() == nil)
        fixture.client.releaseFullScreenLease(UUID())
        #expect(fixture.client.acquireFullScreenLease() == nil)
        fixture.client.releaseFullScreenLease(first)
        let second = try #require(fixture.client.acquireFullScreenLease())
        fixture.client.releaseFullScreenLease(first)
        #expect(fixture.client.acquireFullScreenLease() == nil)
        fixture.client.releaseFullScreenLease(second)
    }

    @Test(arguments: [AdFormat.interstitial, .rewarded], [AdFormat.interstitial, .rewarded])
    func differentProvidersCannotOverlapAcrossSceneContexts(firstFormat: AdFormat, secondFormat: AdFormat) async throws {
        let fixture = try LeaseFixture()
        defer { fixture.close() }
        #expect(await fixture.first.prepare(fixture.id(0, firstFormat)))
        #expect(await fixture.second.prepare(fixture.id(1, secondFormat)))
        let task = Task { await fixture.present(fixture.first, index: 0, format: firstFormat) }
        await fixture.drain()
        #expect(fixture.providers[0].presentationCount == 1)
        #expect(await fixture.present(fixture.second, index: 1, format: secondFormat) == .skipped(.busy))
        #expect(fixture.providers[1].presentationCount == 0)
        fixture.dismiss(0, firstFormat)
        #expect(await task.value == .dismissed)
        let next = Task { await fixture.present(fixture.second, index: 1, format: secondFormat) }
        await fixture.drain()
        #expect(fixture.providers[1].presentationCount == 1)
        fixture.dismiss(1, secondFormat)
        #expect(await next.value == .dismissed)
    }

    @Test(arguments: [AdFormat.interstitial, .rewarded], ["cancel", "dispose", "disconnect", "failure"])
    func lifetimeTracksSDKTerminalEvents(format: AdFormat, ending: String) async throws {
        let fixture = try LeaseFixture()
        defer { fixture.close() }
        #expect(await fixture.first.prepare(fixture.id(0, format)))
        #expect(await fixture.second.prepare(fixture.id(1, format)))
        let task = Task { await fixture.present(fixture.first, index: 0, format: format) }
        await fixture.drain()
        task.cancel()
        #expect(await task.value == .cancelled)
        if ending == "dispose" { fixture.first.dispose() }
        #expect(await fixture.present(fixture.second, index: 1, format: format) == .skipped(.busy))
        switch ending {
        case "disconnect":
            NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: fixture.windows[0].windowScene)
            await fixture.drain()
            // Both contexts belong to the disconnected UIWindowScene; attach a fresh context.
            fixture.replaceSecond()
            #expect(await fixture.second.prepare(fixture.id(1, format)))
        case "failure": fixture.fail(0, format)
        default: fixture.dismiss(0, format)
        }
        let next = Task { await fixture.present(fixture.second, index: 1, format: format) }
        await fixture.drain()
        #expect(fixture.providers[1].presentationCount == 1)
        fixture.dismiss(1, format)
        #expect(await next.value == .dismissed)
    }

    @Test(arguments: [AdFormat.interstitial, .rewarded])
    func cancellationAndDisposalFromStartedObserverKeepLeaseUntilTerminal(format: AdFormat) async throws {
        let fixture = try LeaseFixture()
        defer { fixture.close() }
        #expect(await fixture.first.prepare(fixture.id(0, format)))
        #expect(await fixture.second.prepare(fixture.id(1, format)))
        var task: Task<PresentationOutcome, Never>?
        let token = fixture.first.observe { event in
            if event.kind == .presentationStarted { task?.cancel(); fixture.first.dispose() }
        }
        defer { token.cancel() }
        task = Task { await fixture.present(fixture.first, index: 0, format: format) }
        #expect(await task?.value == .cancelled)
        #expect(fixture.providers[0].presentationCount == 1)
        #expect(await fixture.present(fixture.second, index: 1, format: format) == .skipped(.busy))
        fixture.dismiss(0, format)
        let next = Task { await fixture.present(fixture.second, index: 1, format: format) }
        await fixture.drain()
        #expect(fixture.providers[1].presentationCount == 1)
        fixture.dismiss(1, format)
        #expect(await next.value == .dismissed)
    }

    @Test(arguments: [AdFormat.interstitial, .rewarded])
    func cancellationFromActivityObserverBeforeInvocationReleasesLease(format: AdFormat) async throws {
        let fixture = try LeaseFixture()
        defer { fixture.close() }
        #expect(await fixture.first.prepare(fixture.id(0, format)))
        #expect(await fixture.second.prepare(fixture.id(1, format)))
        var task: Task<PresentationOutcome, Never>?
        let observation = fixture.first.activity.observe {
            if fixture.first.activity.isInterrupted { task?.cancel() }
        }
        defer { observation.cancel() }
        task = Task { await fixture.present(fixture.first, index: 0, format: format) }
        #expect(await task?.value == .cancelled)
        #expect(fixture.providers[0].presentationCount == 0)
        let next = Task { await fixture.present(fixture.second, index: 1, format: format) }
        await fixture.drain()
        #expect(fixture.providers[1].presentationCount == 1)
        fixture.dismiss(1, format)
        #expect(await next.value == .dismissed)
    }
}

@MainActor private final class LeaseFixture {
    let providers: [FakeAdProvider]
    let client: AdClient
    let first: SceneAds
    var second: SceneAds
    let windows: [UIWindow]
    init() throws {
        let clock = ManualAdClock()
        providers = ["first", "second"].map {
            FakeAdProvider(id: ProviderID($0), clock: clock,
                           capabilities: ProviderCapabilities(formats: [.interstitial, .rewarded], presentationConcurrency: .scene))
        }
        var placements: [AdPlacement] = []
        for index in 0..<2 {
            for format in [AdFormat.interstitial, .rewarded] {
                placements.append(AdPlacement(id: PlacementID("\(index)-\(format.rawValue)"), format: format,
                    route: AdRoute(providerIDs: [providers[index].id]), policy: AdPolicy(cooldown: 0, maxPresentationsPerSession: 20)))
            }
        }
        client = try AdClient(placements: placements, providers: providers, clock: clock)
        for provider in providers { client.setEligibility(.allowed(revision: 1), for: provider.id) }
        first = client.makeScene(); second = client.makeScene()
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        windows = [first, second].map { context in
            let window = UIWindow(windowScene: windowScene)
            let presenter = UIViewController()
            window.rootViewController = presenter; window.makeKeyAndVisible(); window.layoutIfNeeded()
            context.setActive(true)
            #expect(context.registerAnchor(presenter))
            return window
        }
    }
    func id(_ index: Int, _ format: AdFormat) -> PlacementID { PlacementID("\(index)-\(format.rawValue)") }
    func present(_ scene: SceneAds, index: Int, format: AdFormat) async -> PresentationOutcome {
        if format == .rewarded {
            return await scene.presentRewardedIfReady(id(index, format), opportunity: OpportunityID()) { _ in }
        }
        return await scene.presentIfReady(id(index, format), opportunity: OpportunityID())
    }
    func dismiss(_ index: Int, _ format: AdFormat) {
        if format == .rewarded { providers[index].rewardedAds.first?.dismiss() }
        else { providers[index].interstitials.first?.dismiss() }
    }
    func fail(_ index: Int, _ format: AdFormat) {
        let failure = AdFailure(kind: .presentation, message: "terminal")
        if format == .rewarded { providers[index].rewardedAds.first?.fail(failure) }
        else { providers[index].interstitials.first?.emit(.failedToPresent(failure)) }
    }
    func replaceSecond() {
        second = client.makeScene(id: second.id)
        second.setActive(true)
        #expect(second.registerAnchor(windows[1].rootViewController!))
    }
    func drain() async { for _ in 0..<100 { await Task.yield() } }
    func close() {
        for provider in providers {
            provider.interstitials.forEach { $0.dismiss() }
            provider.rewardedAds.forEach { $0.dismiss() }
        }
        first.dispose(); second.dispose()
        for window in windows { window.isHidden = true; window.rootViewController = nil }
    }
}
