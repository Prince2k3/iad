import SwiftUI
import AdSwiftUI

struct ContentScreen: View {
    var body: some View {
        NavigationStack {
            List {
                Text("Your content remains the focus.")
            }
            .navigationTitle("iAd example")
            .adBanner(Placements.footer, edge: .bottom)
        }
    }
}
