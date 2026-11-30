import UIKit
import Observation
import AdCore
import AdRuntime

/// Sample-only diagnostics for checking real multi-window scene and host isolation.
@MainActor @Observable final class DemoWindowDiagnostics {
    static let shared = DemoWindowDiagnostics()
    private var scenes: [SceneID: DemoWindowRecord] = [:]
    private var footerHosts: [SceneID: HostID] = [:]

    func record(_ event: AdEvent) {
        guard event.kind == .loaded, event.placementID == DemoConfiguration.footer,
              let sceneID = event.sceneID, let hostID = event.hostID else { return }
        footerHosts[sceneID] = hostID
    }

    func register(_ ads: SceneAds, windowScene: UIWindowScene) {
        if let record = scenes[ads.id], record.ads === ads, record.scene === windowScene { return }
        scenes[ads.id] = DemoWindowRecord(ads: ads, scene: windowScene)
    }

    /// A row exists only after a live, real window scene has loaded its own footer.
    var snapshot: String {
        scenes.compactMap { id, record -> String? in
            guard let ads = record.ads, !ads.isDisposed, let scene = record.scene,
                  let host = footerHosts[id] else { return nil }
            return "\(id.rawValue.uuidString)|\(scene.session.persistentIdentifier)|\(host.rawValue.uuidString)"
        }.sorted().joined(separator: "\n")
    }
}

@MainActor private final class DemoWindowRecord {
    weak var ads: SceneAds?
    weak var scene: UIWindowScene?
    init(ads: SceneAds, scene: UIWindowScene) { self.ads = ads; self.scene = scene }
}
