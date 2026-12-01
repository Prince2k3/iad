import Testing
import SwiftUI
import UIKit
import iAd

@MainActor
private struct ImportedBanner: View {
    @Environment(\.sceneAds) private var ads
    let placement: PlacementID

    var body: some View {
        AdBanner(placement, spacePolicy: .reserve(height: 50))
    }
}

@MainActor @Suite("iAd umbrella import")
struct ImportTests {
    @Test func exposesSharedConfigurationAndBothUIFrameworks() throws {
        let placement = PlacementID("umbrella.banner")
        let provider = FakeAdProvider()
        let client = try AdClient(placements: [AdPlacement(id: placement, format: .standardBanner,
            route: AdRoute(providerIDs: [provider.id]))], providers: [provider])
        client.setEligibility(.allowed(revision: 1), for: provider.id)
        let scene = client.makeScene()
        defer { scene.dispose() }
        let content = ImportedBanner(placement: placement).adHost(client: client)
        let host = UIHostingController(rootView: content)
        let container = AdContainerViewController(content: host, banner: placement, ads: scene)
        #expect(container.content === host)
        #expect(client.eligibility(for: provider.id) == .allowed(revision: 1))
    }
}
