import Foundation
import UIKit
import AdCore
import AdRuntime

public enum FakeAdResult: Sendable {
    case ready(delay: Duration = .zero, lifetime: TimeInterval = 3600)
    case noFill(delay: Duration = .zero)
    case failure(AdFailure, delay: Duration = .zero)
    case hang
}

/// Network-free provider with FIFO scripts and independently controllable retained handles.
@MainActor public final class FakeAdProvider: BannerProviding, InterstitialProviding, RewardedProviding {
    public let id: ProviderID
    public let capabilities: ProviderCapabilities
    public let clock: any AdClock
    public var bannerResults: [FakeAdResult] = []
    public var interstitialResults: [FakeAdResult] = []
    public var rewardedResults: [FakeAdResult] = []
    /// When enabled, tests explicitly finish reward delivery independently of SDK UI dismissal.
    public var deferredRewardDelivery = false
    public var initializationResult: FakeAdResult = .ready()
    public private(set) var initializeCount = 0
    public private(set) var bannerLoadCount = 0
    public private(set) var interstitialLoadCount = 0
    public private(set) var rewardedLoadCount = 0
    public private(set) var rewardedCreationCount = 0
    public private(set) var rewardedDisposalCount = 0
    public private(set) var presentationCount = 0
    public private(set) var bannerCreationCount = 0
    public private(set) var bannerDisposalCount = 0
    public private(set) var interstitialCreationCount = 0
    public private(set) var interstitialDisposalCount = 0
    /// Active handles only. Disposed handles are removed synchronously.
    public private(set) var bannerSessions: [FakeBannerSession] = []
    public private(set) var interstitials: [FakeInterstitial] = []
    public private(set) var rewardedAds: [FakeRewarded] = []

    public init(id: ProviderID = ProviderID("fake"), clock: any AdClock = SystemAdClock(),
                capabilities: ProviderCapabilities = ProviderCapabilities(formats: Set(AdFormat.allCases))) {
        self.id = id; self.clock = clock; self.capabilities = capabilities
    }
    public func initialize() async throws {
        initializeCount += 1
        _ = try await resolve(initializationResult)
    }
    public func makeBanner(placement: AdPlacement) throws -> any ProviderBannerSession {
        guard capabilities.formats.contains(placement.format), (placement.format == .adaptiveBanner || placement.format == .standardBanner || placement.format == .mediumRectangle) else {
            throw AdFailure(kind: .invalidConfiguration, message: "Unsupported fake banner format", providerID: id)
        }
        let session = FakeBannerSession(provider: self, placement: placement)
        bannerCreationCount += 1
        bannerSessions.append(session)
        return session
    }
    public func loadInterstitial(placement: AdPlacement, requestID: RequestID) async throws -> any ProviderInterstitial {
        guard placement.format == .interstitial, capabilities.formats.contains(.interstitial) else {
            throw AdFailure(kind: .invalidConfiguration, message: "Unsupported fake interstitial format", providerID: id)
        }
        interstitialLoadCount += 1
        let result = interstitialResults.isEmpty ? .ready() : interstitialResults.removeFirst()
        let lifetime = try await resolve(result)
        try Task.checkCancellation()
        let handle = FakeInterstitial(provider: self, expiresAt: clock.now + lifetime) { [weak self] in self?.presentationCount += 1 }
        interstitialCreationCount += 1
        interstitials.append(handle)
        return handle
    }
    fileprivate func removeBanner(_ session: FakeBannerSession) {
        bannerSessions.removeAll { $0 === session }
        bannerDisposalCount += 1
    }
    fileprivate func removeInterstitial(_ handle: FakeInterstitial) {
        interstitials.removeAll { $0 === handle }
        interstitialDisposalCount += 1
    }
    public func loadRewarded(placement: AdPlacement, requestID: RequestID) async throws -> any ProviderRewarded {
        guard placement.format == .rewarded, capabilities.formats.contains(.rewarded) else {
            throw AdFailure(kind: .invalidConfiguration, message: "Unsupported fake rewarded format", providerID: id)
        }
        rewardedLoadCount += 1
        let result = rewardedResults.isEmpty ? .ready() : rewardedResults.removeFirst()
        let lifetime = try await resolve(result)
        try Task.checkCancellation()
        let handle = FakeRewarded(provider: self, expiresAt: clock.now + lifetime, deferredRewardDelivery: deferredRewardDelivery) { [weak self] in self?.presentationCount += 1 }
        rewardedCreationCount += 1
        rewardedAds.append(handle)
        return handle
    }
    fileprivate func removeRewarded(_ handle: FakeRewarded) {
        rewardedAds.removeAll { $0 === handle }
        rewardedDisposalCount += 1
    }
    fileprivate func nextBannerResult() -> FakeAdResult {
        bannerLoadCount += 1
        return bannerResults.isEmpty ? .ready() : bannerResults.removeFirst()
    }
    fileprivate func resolve(_ result: FakeAdResult) async throws -> TimeInterval {
        switch result {
        case let .ready(delay, lifetime):
            try await clock.sleep(for: delay)
            try Task.checkCancellation()
            return lifetime
        case let .noFill(delay):
            try await clock.sleep(for: delay)
            throw AdFailure(kind: .noFill, message: "Scripted no fill", providerID: id)
        case let .failure(failure, delay):
            try await clock.sleep(for: delay)
            throw failure
        case .hang:
            while true { try await clock.sleep(for: .seconds(86_400)) }
        }
    }
}

@MainActor public final class FakeBannerSession: ProviderBannerSession {
    private weak var provider: FakeAdProvider?
    public let placement: AdPlacement
    public let viewController: UIViewController
    public private(set) var isVisible = false
    public private(set) var isDisposed = false
    public private(set) var loadCount = 0
    public private(set) var lastRequestID: RequestID?
    public private(set) var lastWidth: CGFloat?
    public private(set) var currentCycle: UUID?
    public var observerCount: Int { observers.count }
    private var observers: [UUID: @MainActor (ProviderBannerEvent) -> Void] = [:]
    private var task: Task<Void, Never>?
    private var generation = UUID()

    fileprivate init(provider: FakeAdProvider, placement: AdPlacement) {
        self.provider = provider; self.placement = placement
        let controller = FakeAdViewController(text: "Test Advertisement", accessibilityID: "iad.fake.banner")
        viewController = controller
        controller.onInteraction = { [weak self] expanded in
            self?.emit(expanded ? .interactionBegan : .interactionEnded)
        }
    }
    public func observe(_ callback: @escaping @MainActor (ProviderBannerEvent) -> Void) -> AdSubscription {
        guard !isDisposed else { return AdSubscription {} }
        let id = UUID(); observers[id] = callback
        return AdSubscription { [weak self] in self?.observers[id] = nil }
    }
    public func load(width: CGFloat, requestID: RequestID) {
        guard !isDisposed, let provider else { return }
        task?.cancel(); generation = UUID()
        let expectedGeneration = generation
        loadCount += 1; lastRequestID = requestID; lastWidth = width
        let result = provider.nextBannerResult()
        task = Task { [weak self, weak provider] in
            guard let provider else { return }
            do {
                _ = try await provider.resolve(result)
                guard let self, !self.isDisposed, self.generation == expectedGeneration else { return }
                let cycle = UUID(); self.currentCycle = cycle
                let size: CGSize
                switch self.placement.format {
                case .standardBanner: size = CGSize(width: 320, height: 50)
                case .mediumRectangle: size = CGSize(width: 300, height: 250)
                default: size = CGSize(width: width, height: 50)
                }
                self.emit(.ready(size: size, cycle: cycle))
            } catch is CancellationError {
            } catch {
                guard let self, !self.isDisposed, self.generation == expectedGeneration else { return }
                self.emit(.failed(error as? AdFailure ?? AdFailure(kind: .provider, message: "Fake load failed"), contentStillValid: self.currentCycle != nil))
            }
        }
    }
    public func updateVisibility(_ isVisible: Bool) { guard !isDisposed else { return }; self.isVisible = isVisible }
    public func requiresReload(previousWidth: CGFloat, newWidth: CGFloat) -> Bool {
        placement.format == .adaptiveBanner && abs(previousWidth - newWidth) >= 1
    }
    /// Allows refreshes, invalidation, duplicate and out-of-order delegate callbacks.
    public func emit(_ event: ProviderBannerEvent) {
        guard !isDisposed else { return }
        if case let .ready(_, cycle) = event { currentCycle = cycle }
        if case .contentInvalidated = event { currentCycle = nil }
        let snapshot = observers
        for (id, callback) in snapshot where observers[id] != nil { callback(event) }
    }
    public func dispose() {
        guard !isDisposed else { return }
        isDisposed = true; isVisible = false; task?.cancel(); task = nil
        observers.removeAll(); currentCycle = nil
        provider?.removeBanner(self)
    }
}

@MainActor public final class FakeInterstitial: ProviderInterstitial {
    private weak var provider: FakeAdProvider?
    public let expiresAt: TimeInterval
    public private(set) var isDisposed = false
    public private(set) var isPresented = false
    public private(set) var presentationCount = 0
    public var allowsPresentation = true
    public var presentationFailure: AdFailure?
    public var automaticallyEmitsImpression = true
    public var observerCount: Int { observers.count }
    public let viewController: UIViewController
    private var observers: [UUID: @MainActor (ProviderInterstitialEvent) -> Void] = [:]
    private let onPresent: @MainActor () -> Void
    fileprivate init(provider: FakeAdProvider, expiresAt: TimeInterval, onPresent: @escaping @MainActor () -> Void) {
        self.provider = provider; self.expiresAt = expiresAt; self.onPresent = onPresent
        let controller = FakeAdViewController(text: "Test Fullscreen Advertisement", accessibilityID: "iad.fake.interstitial")
        viewController = controller
        controller.onDismiss = { [weak self] in self?.dismiss() }
    }
    public func canPresent(from presenter: UIViewController) -> Bool {
        !isDisposed && !isPresented && allowsPresentation && presenter.viewIfLoaded?.window != nil && presenter.presentedViewController == nil
    }
    public func observe(_ callback: @escaping @MainActor (ProviderInterstitialEvent) -> Void) -> AdSubscription {
        guard !isDisposed else { return AdSubscription {} }
        let id = UUID(); observers[id] = callback
        return AdSubscription { [weak self] in self?.observers[id] = nil }
    }
    public func present(from presenter: UIViewController) {
        guard canPresent(from: presenter) else {
            emit(.failedToPresent(AdFailure(kind: .presentation, message: "Fake presenter is unavailable"))); return
        }
        if let presentationFailure { emit(.failedToPresent(presentationFailure)); return }
        isPresented = true; presentationCount += 1; onPresent()
        viewController.modalPresentationStyle = .fullScreen
        presenter.present(viewController, animated: false)
        emit(.presentationStarted)
        if automaticallyEmitsImpression && isPresented && !isDisposed { emit(.impression) }
    }
    public func emit(_ event: ProviderInterstitialEvent) {
        guard !isDisposed else { return }
        let snapshot = observers
        for (id, callback) in snapshot where observers[id] != nil { callback(event) }
    }
    public func dismiss() {
        guard !isDisposed, isPresented else { return }
        isPresented = false
        viewController.dismiss(animated: false)
        emit(.dismissed)
    }
    public func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        if isPresented { viewController.dismiss(animated: false) }
        isPresented = false; observers.removeAll()
        provider?.removeInterstitial(self)
    }
}

@MainActor public final class FakeRewarded: ProviderRewarded {
    public let rewardDelivery: ProviderRewardDelivery?
    private weak var provider: FakeAdProvider?
    public let expiresAt: TimeInterval
    public private(set) var isDisposed = false
    public private(set) var isPresented = false
    public private(set) var presentationCount = 0
    public var allowsPresentation = true
    public var presentationFailure: AdFailure?
    public var automaticallyEmitsImpression = true
    public var observerCount: Int { observers.count }
    public let viewController: UIViewController
    private var observers: [UUID: @MainActor (ProviderRewardedEvent) -> Void] = [:]
    private let onPresent: @MainActor () -> Void
    fileprivate init(provider: FakeAdProvider, expiresAt: TimeInterval, deferredRewardDelivery: Bool, onPresent: @escaping @MainActor () -> Void) {
        rewardDelivery = deferredRewardDelivery ? ProviderRewardDelivery() : nil
        self.provider = provider; self.expiresAt = expiresAt; self.onPresent = onPresent
        let controller = FakeAdViewController(text: "Test Rewarded Advertisement", accessibilityID: "iad.fake.rewarded")
        viewController = controller
        controller.onReward = { [weak self] in self?.earnReward(AdReward(amount: 1, type: "reward")) }
        controller.onDismiss = { [weak self] in self?.dismiss() }
    }
    public func canPresent(from presenter: UIViewController) -> Bool {
        !isDisposed && !isPresented && allowsPresentation && presenter.viewIfLoaded?.window != nil && presenter.presentedViewController == nil
    }
    public func observe(_ callback: @escaping @MainActor (ProviderRewardedEvent) -> Void) -> AdSubscription {
        guard !isDisposed else { return AdSubscription {} }
        let id = UUID(); observers[id] = callback
        return AdSubscription { [weak self] in self?.observers[id] = nil }
    }
    public func present(from presenter: UIViewController) {
        guard canPresent(from: presenter) else {
            emit(.failedToPresent(AdFailure(kind: .presentation, message: "Fake presenter is unavailable"))); return
        }
        if let presentationFailure { emit(.failedToPresent(presentationFailure)); return }
        isPresented = true; presentationCount += 1; onPresent()
        viewController.modalPresentationStyle = .fullScreen
        presenter.present(viewController, animated: false)
        emit(.presentationStarted)
        if automaticallyEmitsImpression && isPresented && !isDisposed { emit(.impression) }
    }
    public func emit(_ event: ProviderRewardedEvent) {
        guard !isDisposed else { return }
        let snapshot = observers
        for (id, callback) in snapshot where observers[id] != nil { callback(event) }
    }
    public func earnReward(_ reward: AdReward) {
        if let rewardDelivery { rewardDelivery.earn(reward) }
        else { emit(.rewardEarned(reward)) }
    }
    public func fail(_ failure: AdFailure) { emit(.failedToPresent(failure)) }
    public func dismiss() {
        guard !isDisposed, isPresented else { return }
        isPresented = false
        viewController.dismiss(animated: false)
        emit(.dismissed)
    }
    public func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        if isPresented { viewController.dismiss(animated: false) }
        isPresented = false; observers.removeAll()
        provider?.removeRewarded(self)
    }
}

@MainActor final class FakeAdViewController: UIViewController {
    private let text: String
    private let accessibilityID: String
    var onDismiss: (@MainActor () -> Void)?
    var onReward: (@MainActor () -> Void)?
    var onInteraction: (@MainActor (Bool) -> Void)?
    private var isExpanded = false
    init(text: String, accessibilityID: String) {
        self.text = text; self.accessibilityID = accessibilityID
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground
        view.accessibilityIdentifier = accessibilityID
        let label = UILabel(); label.text = text; label.textAlignment = .center; label.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [label])
        stack.axis = onInteraction == nil ? .vertical : .horizontal
        stack.spacing = onInteraction == nil ? 24 : 8
        if onInteraction != nil {
            let button = UIButton(type: .system)
            button.setTitle("Expand Ad", for: .normal)
            button.accessibilityIdentifier = "iad.fake.expand"
            button.addTarget(self, action: #selector(toggleInteraction(_:)), for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
        if onReward != nil {
            let button = UIButton(type: .system)
            button.setTitle("Earn Reward", for: .normal)
            button.accessibilityIdentifier = "iad.fake.earnReward"
            button.addTarget(self, action: #selector(earnReward), for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
        if onDismiss != nil {
            let button = UIButton(type: .system)
            button.setTitle("Close Ad", for: .normal); button.accessibilityIdentifier = "iad.fake.close"
            button.addTarget(self, action: #selector(closeAd), for: .touchUpInside)
            stack.addArrangedSubview(button)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16)
        ])
    }
    @objc private func toggleInteraction(_ button: UIButton) {
        isExpanded.toggle()
        button.setTitle(isExpanded ? "Collapse Ad" : "Expand Ad", for: .normal)
        button.accessibilityValue = isExpanded ? "Expanded" : "Collapsed"
        view.backgroundColor = isExpanded ? .systemYellow : .secondarySystemBackground
        onInteraction?(isExpanded)
    }
    @objc private func earnReward() { onReward?() }
    @objc private func closeAd() { onDismiss?() }
}
