import SwiftUI
import AdCore
import AdRuntime
import AdSwiftUI

struct ContentScreen: View {
    @Environment(\.sceneAds) private var ads
    @State private var item = 1
    @State private var outcome = "Ready"

    var body: some View {
        NavigationStack {
            List {
                Text("Item \(item)")
                Button("Prepare ad") {
                    Task {
                        guard let ads else { return }
                        outcome = await ads.prepare(Placements.completed) ? "Ad ready" : "No ad available"
                    }
                }
                Button("Complete item") {
                    Task {
                        if let ads {
                            let result = await ads.presentIfReady(
                                Placements.completed, opportunity: OpportunityID()
                            )
                            outcome = String(describing: result)
                        }
                        item += 1
                    }
                }
                Text(outcome)
            }
            .navigationTitle("iAd example")
            .adBanner(Placements.footer, edge: .bottom)
        }
    }
}
