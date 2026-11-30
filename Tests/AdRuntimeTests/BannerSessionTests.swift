import Foundation
import UIKit
import Testing
import AdCore
import AdRuntime

@Suite(.serialized) @MainActor
struct BannerSessionTests {
    @Test(arguments: ["dispose", "disable", "interactionEnded"])
    func reentrantBannerInteractionBalancesItsActivityToken(_ action: String) async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        let provider = try #require(fixture.provider.bannerSessions.first)
        let observer = fixture.scene.activity.observe {
            guard fixture.scene.activity.isInterrupted else { return }
            switch action {
            case "dispose": session.dispose()
            case "disable": fixture.client.setDisabled(true)
            default: provider.emit(.interactionEnded)
            }
        }
        defer { observer.cancel() }
        provider.emit(.interactionBegan)
        #expect(!fixture.scene.activity.isInterrupted)
        #expect(fixture.scene.activity.canResumeActivity)
    }

    @Test func initialFailureWhileHiddenRetriesWhenHostReturns() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.bannerResults = [.noFill(delay: .seconds(2)), .ready()]
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        session.update(width: 320, visible: false)
        fixture.clock.advance(by: .seconds(2))
        await fixture.drain()
        fixture.clock.advance(by: .seconds(30))
        await fixture.drain()
        #expect(fixture.provider.bannerLoadCount == 1)
        session.update(width: 320, visible: true)
        await fixture.drain()
        #expect(fixture.provider.bannerLoadCount == 2)
        #expect(session.displaySize.height == 50)
    }

    @Test func failedInitialAcquisitionRetriesOnlyAfterBudgetedDelay() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.bannerResults = [.noFill(), .ready()]
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        fixture.clock.advance(by: .seconds(29))
        await fixture.drain()
        #expect(fixture.provider.bannerLoadCount == 1)
        fixture.clock.advance(by: .seconds(1))
        await fixture.drain()
        #expect(fixture.provider.bannerLoadCount == 2)
        #expect(session.displaySize.height == 50)
    }

    @Test func failedBannerDoesNotReloadOnEqualLayoutUpdates() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        fixture.provider.bannerResults = [.noFill()]
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        for _ in 0..<10 { session.update(width: 320, visible: true) }
        await fixture.drain()
        #expect(fixture.provider.bannerLoadCount == 1)
    }

    @Test func equalWidthDoesNotReloadAndRefreshIsProviderOwned() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        #expect(session.displaySize.height == 50)
        session.update(width: 320.5, visible: true)
        await fixture.drain()
        #expect(fixture.provider.bannerLoadCount == 1)
        let providerSession = try #require(fixture.provider.bannerSessions.first)
        providerSession.emit(.ready(size: .init(width: 320, height: 90), cycle: UUID()))
        #expect(session.displaySize.height == 90)
        providerSession.emit(.failed(AdFailure(kind: .network, message: "Offline"), contentStillValid: true))
        #expect(session.displaySize.height == 90)
        providerSession.emit(.contentInvalidated)
        #expect(session.displaySize.height == 0)
    }

    @Test func disposalRejectsLateEventsAndDisposesProvider() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        let providerSession = try #require(fixture.provider.bannerSessions.first)
        session.dispose()
        providerSession.emit(.ready(size: .init(width: 320, height: 90), cycle: UUID()))
        #expect(session.state == .disposed)
        #expect(providerSession.isDisposed)
        #expect(providerSession.observerCount == 0)
    }

    @Test func widthChangeCreatesOneNewRequest() async throws {
        let fixture = try RuntimeFixture()
        defer { fixture.close() }
        let session = try fixture.scene.makeBanner(fixture.banner)
        session.update(width: 320, visible: true)
        await fixture.drain()
        session.update(width: 700, visible: true)
        session.update(width: 700, visible: true)
        await fixture.drain()
        #expect(fixture.provider.bannerLoadCount == 2)
        #expect(session.displaySize.width == 700)
    }
}

@MainActor private final class OrientationProvider: BannerProviding {
    let id = ProviderID("orientation")
    let capabilities = ProviderCapabilities(formats: [.adaptiveBanner], bannerRefreshOwnership: .provider, presentationConcurrency: .application)
    var sessions: [OrientationSession] = []
    func initialize() async throws {}
    func makeBanner(placement: AdPlacement) throws -> any ProviderBannerSession {
        let session = OrientationSession(); sessions.append(session); return session
    }
}
@MainActor private final class OrientationSession: ProviderBannerSession {
    let viewController = UIViewController()
    var orientationChanged = false
    var callback: (@MainActor (ProviderBannerEvent) -> Void)?
    func observe(_ callback: @escaping @MainActor (ProviderBannerEvent) -> Void) -> AdSubscription {
        self.callback = callback
        return AdSubscription { [weak self] in self?.callback = nil }
    }
    func load(width: CGFloat, requestID: RequestID) { callback?(.ready(size: CGSize(width: width, height: 50), cycle: UUID())) }
    func updateVisibility(_ isVisible: Bool) {}
    func requiresReload(previousWidth: CGFloat, newWidth: CGFloat) -> Bool { orientationChanged }
    func dispose() { callback = nil }
}

extension BannerSessionTests {
    @Test func providerCanRequestReloadAtUnchangedWidth() async throws {
        let provider = OrientationProvider()
        let placement = AdPlacement(id: PlacementID("orientation"), format: .adaptiveBanner, route: AdRoute(providerIDs: [provider.id]))
        let client = try AdClient(placements: [placement], providers: [provider])
        client.setEligibility(.allowed(revision: 1), for: provider.id)
        let scene = client.makeScene(); scene.setActive(true)
        defer { scene.dispose() }
        let banner = try scene.makeBanner(placement.id)
        banner.update(width: 320, visible: true)
        for _ in 0..<60 { await Task.yield() }
        let first = try #require(provider.sessions.first)
        first.orientationChanged = true
        banner.update(width: 320, visible: true)
        for _ in 0..<60 { await Task.yield() }
        #expect(provider.sessions.count == 2)
        #expect(banner.displaySize == CGSize(width: 320, height: 50))
        banner.update(width: 320, visible: true)
        for _ in 0..<60 { await Task.yield() }
        #expect(provider.sessions.count == 2)
    }
}
