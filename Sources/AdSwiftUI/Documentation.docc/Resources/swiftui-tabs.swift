import SwiftUI
import AdSwiftUI

struct TabbedScreen: View {
    var body: some View {
        VStack(spacing: 0) {
            TabView {
                Tab("Home", systemImage: "house") { Text("Home") }
                Tab("Saved", systemImage: "bookmark") { Text("Saved items") }
            }
            AdBanner(Placements.footer)
        }
    }
}
