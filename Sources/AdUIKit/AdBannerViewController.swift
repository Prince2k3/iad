import UIKit
import AdCore
import AdRuntime

public enum AdBannerSpacePolicy: Equatable, Sendable {
    case collapse
    case reserve(height: CGFloat)
}
public enum AdBannerEdge: Equatable, Sendable { case top, bottom }

@MainActor
private final class AttachmentView: UIView {
    var attachmentChanged: (() -> Void)?
    override func didMoveToWindow() { super.didMoveToWindow(); attachmentChanged?() }
}

/// A retained banner host. A collapsed host remains mounted and can still load.
@MainActor
public final class AdBannerViewController: UIViewController {
    public private(set) var session: BannerSession?
    public private(set) var occupiedHeight: CGFloat = 0
    public var onHeightChange: (@MainActor (CGFloat) -> Void)?
    public var spacePolicy: AdBannerSpacePolicy { didSet { synchronize() } }
    private let placement: PlacementID
    private let ads: SceneAds
    private var subscription: AdSubscription?
    private var activitySubscription: AdSubscription?
    private weak var mounted: UIViewController?
    private var disposed = false

    public init(placement: PlacementID, ads: SceneAds, spacePolicy: AdBannerSpacePolicy = .collapse) {
        self.placement = placement; self.ads = ads; self.spacePolicy = spacePolicy
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    public override func loadView() {
        let host = AttachmentView()
        host.clipsToBounds = true
        host.attachmentChanged = { [weak self] in self?.updateVisibility() }
        view = host
    }
    public override func viewDidLoad() {
        super.viewDidLoad()
        activitySubscription = ads.activity.observe { [weak self] in self?.updateVisibility() }
        createSession()
    }
    private func createSession() {
        guard !disposed else { return }
        session = try? ads.makeBanner(placement)
        subscription = session?.observeChanges { [weak self] in self?.synchronize() }
        synchronize()
    }
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateVisibility()
        layoutProvider()
    }
    public override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); updateVisibility() }
    public override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); session?.update(width: view.bounds.width, visible: false) }
    private func updateVisibility() {
        guard isViewLoaded, !disposed else { return }
        session?.update(width: view.bounds.width, visible: view.window != nil && ads.activity.isSceneActive)
    }
    private func synchronize() {
        guard isViewLoaded else { return }
        let next = session?.providerController
        if mounted !== next {
            mounted?.willMove(toParent: nil); mounted?.view.removeFromSuperview(); mounted?.removeFromParent()
            mounted = next
            if let next { addChild(next); view.addSubview(next.view); next.didMove(toParent: self) }
        }
        layoutProvider()
        let ready = session?.displaySize.height ?? 0
        let height: CGFloat
        if ready > 0 { height = ready }
        else if case .reserve(let reserved) = spacePolicy { height = reserved.isFinite ? max(0, reserved) : 0 }
        else { height = 0 }
        if occupiedHeight != height { occupiedHeight = height; onHeightChange?(height) }
    }
    private func layoutProvider() {
        guard let mounted else { return }
        let size = session?.displaySize ?? .zero
        let width = size.width > 0 ? min(size.width, view.bounds.width) : view.bounds.width
        mounted.view.frame = CGRect(x: (view.bounds.width - width) / 2, y: 0, width: width, height: size.height)
    }
    public func reload() {
        guard !disposed, isViewLoaded else { return }
        subscription?.cancel(); subscription = nil; session?.dispose(); session = nil
        createSession(); updateVisibility()
    }
    public func dispose() {
        guard !disposed else { return }
        disposed = true
        subscription?.cancel(); subscription = nil
        activitySubscription?.cancel(); activitySubscription = nil
        session?.dispose(); session = nil
        synchronize()
    }
    deinit {
        // UI owners call dispose on removal. Subscriptions hold only weak host references.
        let session = session, subscription = subscription, activity = activitySubscription
        Task { @MainActor in subscription?.cancel(); activity?.cancel(); session?.dispose() }
    }
}
