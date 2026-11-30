import SwiftUI
import AdCore
import AdRuntime
import AdUIKit

private struct SceneAdsKey: EnvironmentKey { static let defaultValue: SceneAds? = nil }
public extension EnvironmentValues {
    var sceneAds: SceneAds? {
        get { self[SceneAdsKey.self] }
        set { self[SceneAdsKey.self] = newValue }
    }
}

@MainActor public struct AdBanner: View {
    @Environment(\.sceneAds) private var ads
    private let placement: PlacementID
    private let policy: AdBannerSpacePolicy
    @State private var height: CGFloat = 0
    public init(_ placement: PlacementID, spacePolicy: AdBannerSpacePolicy = .collapse) {
        self.placement = placement; policy = spacePolicy
    }
    public var body: some View {
        Group {
            if let ads {
                BannerBridge(placement: placement, ads: ads, policy: policy, height: $height)
                    .frame(height: height)
            }
        }
    }
}

@MainActor private struct BannerBridge: UIViewControllerRepresentable {
    let placement: PlacementID
    let ads: SceneAds
    let policy: AdBannerSpacePolicy
    @Binding var height: CGFloat
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }
    func updateUIViewController(_ controller: UIViewController, context: Context) {
        let coordinator = context.coordinator
        if coordinator.placement != placement || coordinator.ads !== ads {
            coordinator.remove()
            coordinator.placement = placement; coordinator.ads = ads
            let host = AdBannerViewController(placement: placement, ads: ads, spacePolicy: policy)
            coordinator.host = host
            let binding = $height
            host.onHeightChange = { [weak coordinator, weak host] value in
                Task { @MainActor in
                    guard let host, coordinator?.host === host else { return }
                    binding.wrappedValue = value
                }
            }
            controller.addChild(host); controller.view.addSubview(host.view)
            host.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
                host.view.topAnchor.constraint(equalTo: controller.view.topAnchor), host.view.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor)
            ])
            host.didMove(toParent: controller)
            let value = host.occupiedHeight
            Task { @MainActor [weak coordinator] in if coordinator?.host === host { binding.wrappedValue = value } }
        }
        coordinator.host?.spacePolicy = policy
    }
    static func dismantleUIViewController(_ controller: UIViewController, coordinator: Coordinator) { coordinator.remove() }
    @MainActor final class Coordinator {
        var placement: PlacementID?
        weak var ads: SceneAds?
        var host: AdBannerViewController?
        func remove() {
            host?.onHeightChange = nil; host?.dispose(); host?.willMove(toParent: nil)
            host?.view.removeFromSuperview(); host?.removeFromParent(); host = nil
        }
    }
}

public extension View {
    /// Insets screen content with zero spacing. For a persistent banner beside a native
    /// root TabView, compose VStack(spacing: 0) { TabView { … }; AdBanner(…) }:
    /// native tab bars can ignore an ancestor's safe-area inset on some OS versions.
    @MainActor func adBanner(_ placement: PlacementID, edge: AdBannerEdge = .bottom,
                             spacePolicy: AdBannerSpacePolicy = .collapse) -> some View {
        safeAreaInset(edge: edge == .top ? .top : .bottom, spacing: 0) { AdBanner(placement, spacePolicy: spacePolicy) }
    }
}
