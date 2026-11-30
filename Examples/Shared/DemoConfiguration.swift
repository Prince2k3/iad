import AdCore
import AdRuntime
import AdFakeProvider

@MainActor final class DemoConfiguration {
    static let shared = DemoConfiguration(diagnostics: { DemoWindowDiagnostics.shared.record($0) })
    static let footer = PlacementID("homeFooter")
    static let sponsor = PlacementID("articleSponsor")
    static let completed = PlacementID("levelCompleted")
    let provider: FakeAdProvider
    let client: AdClient
    init(diagnostics: (@MainActor (AdEvent) -> Void)? = nil) {
        let provider = FakeAdProvider()
        self.provider = provider
        let route = AdRoute(providerIDs: [provider.id])
        client = try! AdClient(placements: [
            AdPlacement(id: Self.footer, format: .adaptiveBanner, route: route),
            AdPlacement(id: Self.sponsor, format: .mediumRectangle, route: route),
            AdPlacement(id: Self.completed, format: .interstitial, route: route, policy: AdPolicy(cooldown: 0, maxPresentationsPerSession: 100))
        ], providers: [provider], diagnostics: diagnostics)
        client.setEligibility(.allowed(revision: 1), for: provider.id)
    }
    func script(_ selection: Int) {
        let result: FakeAdResult
        switch selection {
        case 1: result = .noFill()
        case 2: result = .failure(AdFailure(kind: .provider, message: "Demo failure"))
        default: result = .ready()
        }
        provider.bannerResults = [result, result]
        provider.interstitialResults = [result]
    }
}
