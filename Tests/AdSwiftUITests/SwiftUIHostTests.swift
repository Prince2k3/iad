import Testing
import SwiftUI
import UIKit
import AdCore
import AdRuntime
import AdFakeProvider
@testable import AdSwiftUI

@Suite(.serialized) @MainActor struct SwiftUIHostTests {
    @Test func clientContextIsSharedUntilLastOwnerReleases() throws {
        let client = try AdClient(placements: [], providers: [])
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let firstOwner = UUID(), secondOwner = UUID()
        let first = SceneRegistry.acquire(client, scene: scene, owner: firstOwner)
        let repeated = SceneRegistry.acquire(client, scene: scene, owner: firstOwner)
        let second = SceneRegistry.acquire(client, scene: scene, owner: secondOwner)
        #expect(first === repeated)
        #expect(first === second)
        first.setActive(true)
        SceneRegistry.release(owner: firstOwner)
        #expect(!first.isDisposed)
        #expect(first.activity.isSceneActive)
        SceneRegistry.release(owner: secondOwner)
        #expect(first.isDisposed)
        #expect(!first.activity.isSceneActive)
        let replacementOwner = UUID()
        let replacement = SceneRegistry.acquire(client, scene: scene, owner: replacementOwner)
        #expect(replacement !== first)
        SceneRegistry.release(owner: replacementOwner)
    }

    @Test func temporaryWindowRemovalPreservesOwnedContextAndExternalContextIsCallerOwned() throws {
        let client = try AdClient(placements: [], providers: [])
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let anchor = AnchorController()
        anchor.configure(client: client, ads: nil)
        anchor.active = true
        let window = UIWindow(windowScene: scene)
        window.rootViewController = anchor; window.isHidden = false
        anchor.bind()
        let owned = try #require(anchor.ads)
        window.isHidden = true; window.rootViewController = nil
        anchor.bind()
        #expect(!owned.isDisposed)
        anchor.active = false
        anchor.bind()
        #expect(!owned.activity.isSceneActive)
        #expect(!owned.isDisposed)
        anchor.detach()
        #expect(owned.isDisposed)
        let external = client.makeScene()
        anchor.configure(client: nil, ads: external)
        anchor.detach()
        #expect(!external.isDisposed)
        external.dispose()
    }

    @Test func removingCurrentAnchorRestoresSurvivingRootWithoutRebinding() throws {
        let client = try AdClient(placements: [], providers: [])
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let first = AnchorController(), second = AnchorController()
        first.configure(client: client, ads: nil); second.configure(client: client, ads: nil)
        first.active = true; second.active = true
        let firstWindow = UIWindow(windowScene: scene), secondWindow = UIWindow(windowScene: scene)
        firstWindow.rootViewController = first; firstWindow.isHidden = false
        secondWindow.rootViewController = second; secondWindow.isHidden = false
        first.bind(); second.bind()
        let ads = try #require(second.ads)
        #expect(first.ads === ads)
        #expect(ads.anchor.controller === second)
        second.detach()
        #expect(!ads.isDisposed)
        #expect(ads.anchor.controller === first)
        #expect(ads.anchor.controller?.viewIfLoaded?.window === firstWindow)
        first.detach()
        #expect(ads.isDisposed)
        firstWindow.isHidden = true; secondWindow.isHidden = true
    }

    @Test func missingEnvironmentProducesEmptyContent() {
        let host = UIHostingController(rootView: AdBanner(PlacementID("missing")))
        host.loadViewIfNeeded()
        host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 0)
        host.view.layoutIfNeeded()
        #expect(host.children.isEmpty)
    }
    @Test func recompositionPreservesSessionAndPlacementChangeDisposesIt() async throws {
        let provider = FakeAdProvider()
        let first = PlacementID("one"), second = PlacementID("two")
        let placements = [first, second].map { AdPlacement(id: $0, format: .adaptiveBanner, route: AdRoute(providerIDs: [provider.id])) }
        let client = try AdClient(placements: placements, providers: [provider])
        client.setEligibility(.allowed(revision: 1), for: provider.id)
        let ads = client.makeScene(); ads.setActive(true)
        let host = UIHostingController(rootView: AdBanner(first).environment(\.sceneAds, ads))
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = host; window.isHidden = false
        host.view.layoutIfNeeded()
        for _ in 0..<100 { await Task.yield() }
        let original = try #require(provider.bannerSessions.first)
        host.rootView = AdBanner(first).environment(\.sceneAds, ads)
        host.view.layoutIfNeeded()
        for _ in 0..<50 { await Task.yield() }
        #expect(provider.bannerSessions.count == 1)
        host.rootView = AdBanner(second).environment(\.sceneAds, ads)
        host.view.layoutIfNeeded()
        for _ in 0..<100 { await Task.yield() }
        #expect(original.isDisposed)
        #expect(provider.bannerCreationCount == 2)
        #expect(provider.bannerSessions.count == 1)
        window.rootViewController = nil; window.isHidden = true
        ads.dispose()
    }
}
