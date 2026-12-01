import Foundation
import Testing
import AdCore

@Suite struct PlacementTests {
    @Test func mediumRectangleRequiresEnoughWidth() {
        #expect(!AdFormat.mediumRectangle.fits(availableWidth: 299))
        #expect(AdFormat.mediumRectangle.fits(availableWidth: 300))
        #expect(!AdFormat.adaptiveBanner.fits(availableWidth: .infinity))
        #expect(!AdFormat.adaptiveBanner.fits(availableWidth: 0))
    }
    @Test func standardBannerRequiresFinite320PointWidth() {
        for width: CGFloat in [-1, 0, 319.99, .infinity, -.infinity, .nan] {
            #expect(!AdFormat.standardBanner.fits(availableWidth: width))
        }
        #expect(AdFormat.standardBanner.fits(availableWidth: 320))
        #expect(AdFormat.standardBanner.fits(availableWidth: 800))
        #expect(AdFormat.standardBanner.rawValue == "standardBanner")
        #expect(AdFormat.adaptiveBanner.rawValue == "adaptiveBanner")
        #expect(AdFormat.mediumRectangle.rawValue == "mediumRectangle")
    }
    @Test func identifiersPreserveIdentity() {
        #expect(PlacementID("footer") == PlacementID(rawValue: "footer"))
        #expect(ProviderID("fake") == ProviderID(rawValue: "fake"))
        let uuid = UUID()
        #expect(SceneID(uuid) == SceneID(rawValue: uuid))
        #expect(RequestID() != RequestID())
        #expect(OpportunityID() != OpportunityID())
        #expect(HostID() != HostID())
    }
    @Test func defaultsAreConservative() {
        let policy = AdPolicy()
        #expect(policy.cooldown == 120)
        #expect(policy.maxPresentationsPerSession == 5)
        #expect(policy.attemptTimeout == 15)
        #expect(policy.routeTimeout == 30)
        #expect(policy.retryDelay == 30)
    }
    @Test func eventsRetainLoadCycleIdentity() {
        let cycle = UUID()
        let request = RequestID()
        let event = AdEvent(kind: .impression, timestamp: 10, requestID: request, cycleID: cycle)
        #expect(event.requestID == request)
        #expect(event.cycleID == cycle)
        #expect(event.metadata.isEmpty)
    }
}
