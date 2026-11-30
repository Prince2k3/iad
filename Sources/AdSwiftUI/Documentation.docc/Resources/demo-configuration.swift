import AdCore
import AdRuntime
import AdFakeProvider

enum Placements {
    static let footer = PlacementID("home-footer")
    static let sponsor = PlacementID("article-sponsor")
    static let completed = PlacementID("item-completed")
}

@MainActor
func makeDemoClient() throws -> AdClient {
    let provider = FakeAdProvider()
    let route = AdRoute(providerIDs: [provider.id])
    let client = try AdClient(placements: [
        AdPlacement(id: Placements.footer, format: .adaptiveBanner, route: route),
        AdPlacement(id: Placements.sponsor, format: .mediumRectangle, route: route),
        AdPlacement(id: Placements.completed, format: .interstitial, route: route)
    ], providers: [provider])

    // This provider is entirely local. Real providers need a privacy eligibility decision.
    client.setEligibility(.allowed(revision: 1), for: provider.id)
    return client
}
