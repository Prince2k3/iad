import SwiftUI
import UIKit
import AdRuntime

@MainActor final class WeakAnchor {
    weak var controller: UIViewController?
    init(_ controller: UIViewController) { self.controller = controller }
}
@MainActor final class SceneContextEntry {
    weak var client: AdClient?
    weak var scene: UIWindowScene?
    let ads: SceneAds
    var owners: Set<UUID> = []
    var anchors: [UUID: WeakAnchor] = [:]
    init(client: AdClient, scene: UIWindowScene, ads: SceneAds) { self.client = client; self.scene = scene; self.ads = ads }
}

/// Ownership follows mounted roots, including temporary window detachment during presentation.
@MainActor enum SceneRegistry {
    static var contexts: [SceneContextEntry] = []
    static func acquire(_ client: AdClient, scene: UIWindowScene, owner: UUID, anchor: UIViewController? = nil) -> SceneAds {
        if let entry = contexts.first(where: { $0.client === client && $0.scene === scene && !$0.ads.isDisposed }) {
            entry.owners.insert(owner)
            if let anchor { entry.anchors[owner] = WeakAnchor(anchor) }
            return entry.ads
        }
        let entry = SceneContextEntry(client: client, scene: scene, ads: client.makeScene())
        entry.owners.insert(owner)
        if let anchor { entry.anchors[owner] = WeakAnchor(anchor) }
        contexts.append(entry)
        return entry.ads
    }
    static func restoreAnchor(for ads: SceneAds) {
        guard ads.anchor.controller?.viewIfLoaded?.window == nil,
              let entry = contexts.first(where: { $0.ads === ads }) else { return }
        restoreAnchor(in: entry)
    }
    private static func restoreAnchor(in entry: SceneContextEntry) {
        let ads = entry.ads
        guard ads.anchor.controller?.viewIfLoaded?.window == nil else { return }
        for reference in entry.anchors.values {
            if let controller = reference.controller, ads.registerAnchor(controller) { return }
        }
    }
    static func release(owner: UUID) {
        let ownedEntries = contexts.filter { $0.owners.contains(owner) }
        for entry in ownedEntries {
            entry.owners.remove(owner)
            if let controller = entry.anchors.removeValue(forKey: owner)?.controller {
                entry.ads.anchor.clear(ifMatching: controller)
            }
            if entry.owners.isEmpty {
                contexts.removeAll { $0 === entry }
                entry.ads.setActive(false)
                entry.ads.dispose()
            } else {
                restoreAnchor(in: entry)
            }
        }
    }
}

@MainActor private final class AnchorView: UIView {
    var changed: (() -> Void)?
    override func didMoveToWindow() { super.didMoveToWindow(); changed?() }
}
@MainActor final class AnchorController: UIViewController {
    private let owner = UUID()
    private weak var ownedScene: UIWindowScene?
    var ads: SceneAds?
    var client: AdClient?
    var active = false
    var acquired: ((SceneAds?) -> Void)?
    override func loadView() {
        let anchor = AnchorView(); anchor.isUserInteractionEnabled = false
        anchor.changed = { [weak self] in self?.bind() }; view = anchor
    }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); bind() }
    func bind() {
        guard let scene = viewIfLoaded?.window?.windowScene else {
            ads?.anchor.clear(ifMatching: self)
            if let ads {
                if !active { ads.setActive(false) }
                SceneRegistry.restoreAnchor(for: ads)
            }
            return
        }
        if let client {
            if ads != nil, ownedScene !== scene {
                ads?.anchor.clear(ifMatching: self)
                SceneRegistry.release(owner: owner)
                ads = nil
            }
            let next = SceneRegistry.acquire(client, scene: scene, owner: owner, anchor: self)
            ownedScene = scene
            if ads !== next { ads?.anchor.clear(ifMatching: self); ads = next; acquired?(next) }
        }
        if ads?.registerAnchor(self) == true { ads?.setActive(active) }
    }
    func configure(client nextClient: AdClient?, ads nextAds: SceneAds?) {
        if client !== nextClient {
            ads?.anchor.clear(ifMatching: self)
            SceneRegistry.release(owner: owner)
            ads = nil; ownedScene = nil
        }
        client = nextClient
        if nextClient == nil && ads !== nextAds {
            ads?.anchor.clear(ifMatching: self); ads = nextAds
        }
    }
    func detach() {
        ads?.anchor.clear(ifMatching: self)
        SceneRegistry.release(owner: owner)
        acquired = nil; ads = nil; client = nil; ownedScene = nil
    }
    deinit {
        let owner = owner
        Task { @MainActor in SceneRegistry.release(owner: owner) }
    }
}
@MainActor private struct AnchorBridge: UIViewControllerRepresentable {
    let ads: SceneAds?
    let client: AdClient?
    let active: Bool
    var acquired: (SceneAds?) -> Void
    func makeUIViewController(context: Context) -> AnchorController { AnchorController() }
    func updateUIViewController(_ controller: AnchorController, context: Context) {
        controller.configure(client: client, ads: ads)
        controller.active = active
        controller.acquired = { value in Task { @MainActor in acquired(value) } }
        controller.bind()
    }
    static func dismantleUIViewController(_ controller: AnchorController, coordinator: ()) { controller.detach() }
}
@MainActor private struct AdHostModifier: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let provided: SceneAds?
    let client: AdClient?
    @State private var acquired: SceneAds?
    func body(content: Content) -> some View {
        content.environment(\.sceneAds, provided ?? acquired)
            .background(AnchorBridge(ads: provided, client: client, active: phase == .active) { acquired = $0 }.frame(width: 0, height: 0))
    }
}
public extension View {
    @MainActor func adHost(_ ads: SceneAds) -> some View { modifier(AdHostModifier(provided: ads, client: nil)) }
    @MainActor func adHost(client: AdClient) -> some View { modifier(AdHostModifier(provided: nil, client: client)) }
}
