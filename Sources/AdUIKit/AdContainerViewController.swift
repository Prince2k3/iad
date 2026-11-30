import UIKit
import AdCore
import AdRuntime

/// Places a persistent banner beside content without covering the content's safe area.
@MainActor
public final class AdContainerViewController: UIViewController {
    public let content: UIViewController
    public let banner: AdBannerViewController
    public let edge: AdBannerEdge
    private var height: NSLayoutConstraint?
    private var originalInsets: UIEdgeInsets = .zero
    public init(content: UIViewController, banner: PlacementID, ads: SceneAds,
                edge: AdBannerEdge = .bottom, spacePolicy: AdBannerSpacePolicy = .collapse) {
        self.content = content; self.edge = edge
        self.banner = AdBannerViewController(placement: banner, ads: ads, spacePolicy: spacePolicy)
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    public override func viewDidLoad() {
        super.viewDidLoad()
        originalInsets = content.additionalSafeAreaInsets
        for child in [content, banner] {
            addChild(child); view.addSubview(child.view); child.view.translatesAutoresizingMaskIntoConstraints = false
            child.didMove(toParent: self)
        }
        let safe = view.safeAreaLayoutGuide
        height = banner.view.heightAnchor.constraint(equalToConstant: banner.occupiedHeight)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), content.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.view.topAnchor.constraint(equalTo: view.topAnchor), content.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            banner.view.leadingAnchor.constraint(equalTo: safe.leadingAnchor), banner.view.trailingAnchor.constraint(equalTo: safe.trailingAnchor), height!
        ])
        switch edge {
        case .top: banner.view.topAnchor.constraint(equalTo: safe.topAnchor).isActive = true
        case .bottom: banner.view.bottomAnchor.constraint(equalTo: safe.bottomAnchor).isActive = true
        }
        banner.onHeightChange = { [weak self] value in self?.applyHeight(value) }
        applyHeight(banner.occupiedHeight)
    }
    private func applyHeight(_ value: CGFloat) {
        height?.constant = value
        var insets = originalInsets
        switch edge { case .top: insets.top += value; case .bottom: insets.bottom += value }
        content.additionalSafeAreaInsets = insets
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) { self.view.layoutIfNeeded() }
    }
    public func dispose() { banner.dispose() }
}
