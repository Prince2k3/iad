import SwiftUI
import UIKit
import AdCore
import AdRuntime
import AdUIKit
import AdSwiftUI

@main struct DemoApp: App {
    var body: some Scene {
        WindowGroup(id: "iad-demo") { DemoRoot().adHost(client: DemoConfiguration.shared.client) }
    }
}

private struct DemoRoot: View {
    @Environment(\.sceneAds) private var ads
    @Environment(\.openWindow) private var openWindow
    @State private var removed = false
    @State private var script = 0
    @State private var generation = 0
    @State private var level = 1
    @State private var ticks = 0
    @State private var outcome = "Ready to play"
    var body: some View {
        VStack(spacing: 0) {
            TabView {
                NavigationStack {
                    Form {
                        if UIDevice.current.userInterfaceIdiom == .pad {
                            Section("Windows") {
                                Button("New window") { openWindow(id: "iad-demo") }
                                    .accessibilityIdentifier("demo.newWindow")
                                Text(ads?.id.rawValue.uuidString ?? "Connecting scene")
                                    .font(.caption).accessibilityIdentifier("demo.sceneID")
                                Text(DemoWindowDiagnostics.shared.snapshot)
                                    .font(.caption2).lineLimit(2)
                                    .accessibilityIdentifier("demo.sceneContexts")
                            }
                        }
                        Section("Game") {
                            Text("Level \(level)")
                            Text("Active ticks: \(ticks)").accessibilityIdentifier("demo.ticks")
                            Text(ads?.activity.canResumeActivity == true ? "Activity running" : "Activity paused")
                            Button("Prepare Ad") {
                                Task { outcome = await ads?.prepare(DemoConfiguration.completed) == true ? "Ad prepared" : "Ad unavailable" }
                            }.accessibilityIdentifier("demo.prepare")
                            Button("Next Level") {
                                Task {
                                    if let ads { outcome = String(describing: await ads.presentIfReady(DemoConfiguration.completed, opportunity: OpportunityID())) }
                                    level += 1
                                }
                            }.accessibilityIdentifier("demo.next")
                            Text(outcome).accessibilityIdentifier("demo.outcome")
                        }
                        Section("Fake inventory") {
                            Picker("Result", selection: $script) { Text("Ready").tag(0); Text("No fill").tag(1); Text("Failure").tag(2) }
                            Button("Apply and reload") { DemoConfiguration.shared.script(script); generation += 1; ads?.evictUnpresentedInventory() }
                            Toggle("Remove ads", isOn: $removed).accessibilityIdentifier("demo.removeAds")
                                .onChange(of: removed) { _, value in DemoConfiguration.shared.client.setDisabled(value) }
                        }
                    }.navigationTitle("iAd Demo")
                }.tabItem { Label("Play", systemImage: "gamecontroller") }
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 20) {
                            Text("An article with a sponsor").font(.title)
                            Text("The rectangle below reserves its actual 300 × 250 size after inventory is ready.")
                            AdBanner(DemoConfiguration.sponsor).id(generation)
                            Text("Article content continues below the sponsor.")
                        }.padding()
                    }.navigationTitle("Article")
                }.tabItem { Label("Article", systemImage: "doc.text") }
            }
            AdBanner(DemoConfiguration.footer)
        }
        .id(generation)
        .background(DemoSceneProbe(ads: ads).frame(width: 0, height: 0))
        .task(id: ads?.id) {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if ads?.activity.canResumeActivity == true { ticks += 1 }
            }
        }
    }
}

/// Reads only this root's actual window; no application-global key-window lookup.
private struct DemoSceneProbe: UIViewRepresentable {
    let ads: SceneAds?
    func makeUIView(context: Context) -> DemoSceneProbeView { DemoSceneProbeView() }
    func updateUIView(_ view: DemoSceneProbeView, context: Context) {
        view.ads = ads
        view.recordScene()
    }
}

private final class DemoSceneProbeView: UIView {
    weak var ads: SceneAds?
    override func didMoveToWindow() { super.didMoveToWindow(); recordScene() }
    func recordScene() {
        guard let ads, let scene = window?.windowScene else { return }
        Task { @MainActor [weak ads, weak scene] in
            guard let ads, let scene else { return }
            DemoWindowDiagnostics.shared.register(ads, windowScene: scene)
        }
    }
}

/// Each preview owns its fake provider, scripts, client and scene independently.
private struct BannerScenarioPreview: View {
    private let configuration: DemoConfiguration
    private let ads: SceneAds
    private let result: String
    init(selection: Int, result: String) {
        let configuration = DemoConfiguration()
        configuration.script(selection)
        self.configuration = configuration
        ads = configuration.client.makeScene()
        self.result = result
    }
    var body: some View {
        VStack(spacing: 16) {
            Text(result)
            AdBanner(DemoConfiguration.footer, spacePolicy: .reserve(height: 50))
            AdBanner(DemoConfiguration.sponsor, spacePolicy: .reserve(height: 250))
        }
        .padding()
        .environment(\.sceneAds, ads)
        .onAppear { ads.setActive(true) }
        .onDisappear { ads.dispose() }
    }
}

#Preview("Ready inventory") { BannerScenarioPreview(selection: 0, result: "Ready") }
#Preview("No inventory") { BannerScenarioPreview(selection: 1, result: "No fill") }
#Preview("Provider failure") { BannerScenarioPreview(selection: 2, result: "Failed") }
