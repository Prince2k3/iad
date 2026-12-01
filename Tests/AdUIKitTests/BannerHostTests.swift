import Testing
import UIKit
import AdCore
import AdRuntime
import AdFakeProvider
import AdUIKit

@Suite(.serialized) @MainActor struct BannerHostTests {
    private func configuration(_ format: AdFormat = .adaptiveBanner) throws -> (AdClient, FakeAdProvider, SceneAds, PlacementID) {
        let provider = FakeAdProvider()
        let id = PlacementID("host")
        let client = try AdClient(placements: [AdPlacement(id: id, format: format, route: AdRoute(providerIDs: [provider.id]))], providers: [provider])
        client.setEligibility(.allowed(revision: 1), for: provider.id)
        let ads = client.makeScene(); ads.setActive(true)
        return (client, provider, ads, id)
    }
    private func drain() async { for _ in 0..<80 { await Task.yield() } }
    @Test func collapsedHostLoadsAndMountsWithoutHeight() async throws {
        let (_, provider, ads, id) = try configuration()
        let host = AdBannerViewController(placement: id, ads: ads)
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = host; window.isHidden = false
        host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 0)
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        await drain()
        #expect(provider.bannerLoadCount == 1)
        #expect(host.children.count == 1)
        #expect(provider.bannerSessions.first?.viewController.parent === host)
        #expect(host.occupiedHeight == 50)
        let providerSession = try #require(provider.bannerSessions.first)
        host.dispose(); window.isHidden = true
        #expect(providerSession.isDisposed)
        #expect(host.children.isEmpty)
    }
    @Test func containerInsetsContentAndKeepsBannerOutsideTabs() async throws {
        let (_, provider, ads, id) = try configuration()
        let tabs = UITabBarController()
        tabs.viewControllers = [UIViewController(), UIViewController()]
        let container = AdContainerViewController(content: tabs, banner: id, ads: ads)
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = container; window.isHidden = false
        container.view.layoutIfNeeded(); await drain(); container.view.layoutIfNeeded()
        #expect(tabs.parent === container)
        #expect(container.banner.parent === container)
        #expect(tabs.additionalSafeAreaInsets.bottom == 50)
        let count = provider.bannerLoadCount
        tabs.selectedIndex = 1; await drain()
        #expect(provider.bannerLoadCount == count)
        container.dispose(); window.isHidden = true
    }
    @Test func standardBannerIsCenteredAtCreativeSizeInWideHost() async throws {
        let (_, provider, ads, id) = try configuration(.standardBanner)
        defer { ads.dispose() }
        let host = AdBannerViewController(placement: id, ads: ads)
        host.loadViewIfNeeded()
        defer { host.dispose() }
        host.view.frame = CGRect(x: 0, y: 0, width: 600, height: 50)
        let session = try #require(host.session)
        session.update(width: 319, visible: true); await drain()
        #expect(provider.bannerLoadCount == 0)
        session.update(width: 600, visible: true); await drain()
        let creative = try #require(provider.bannerSessions.first?.viewController)
        #expect(session.displaySize == CGSize(width: 320, height: 50))
        #expect(host.occupiedHeight == 50)
        #expect(creative.view.frame == CGRect(x: 140, y: 0, width: 320, height: 50))
        session.update(width: 700, visible: true); await drain()
        #expect(provider.bannerLoadCount == 1)
    }
    @Test func rectangleRequiresWidthAndUsesProviderSize() async throws {
        let (_, provider, ads, id) = try configuration(.mediumRectangle)
        let host = AdBannerViewController(placement: id, ads: ads, spacePolicy: .reserve(height: 100))
        host.reload()
        #expect(host.session == nil)
        host.loadViewIfNeeded()
        #expect(host.occupiedHeight == 100)
        let session = try #require(host.session)
        session.update(width: 299, visible: true); await drain()
        #expect(provider.bannerLoadCount == 0)
        session.update(width: 400, visible: true); await drain()
        #expect(host.occupiedHeight == 250)
        #expect(session.displaySize == CGSize(width: 300, height: 250))
        host.dispose()
    }
}
