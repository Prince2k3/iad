import Foundation
import AdCore

@MainActor
private final class WeakScene {
    weak var value: SceneAds?
    init(_ value: SceneAds) { self.value = value }
}

/// Application-owned configuration and provider registration. Retain one client per app.
@MainActor
public final class AdClient {
    public let clock: any AdClock
    public private(set) var isDisabled = false
    let placements: [PlacementID: AdPlacement]
    let providers: [ProviderID: any AdProvider]
    let frequency = FrequencyLedger()
    private let prepareProvider: @MainActor (ProviderID) async throws -> Void
    private let diagnostics: (@MainActor (AdEvent) -> Void)?
    private var eligibility: [ProviderID: AdEligibility] = [:]
    private var revisions: [ProviderID: Int] = [:]
    private var initialized: Set<ProviderID> = []
    private var startup: [ProviderID: Task<Void, any Error>] = [:]
    private var startupIDs: [ProviderID: UUID] = [:]
    private var scenes: [SceneID: WeakScene] = [:]
    // Deliberate temporary ownership: SDK dismissal must still clean up after a caller cancels
    // and the application drops its scene context. finish() breaks this retention.
    // Scene IDs may be reused while an older disposed context still owns visible SDK UI.
    private var presentingScenes: [ObjectIdentifier: SceneAds] = [:]
    private var providerReservations: Set<ProviderID> = []
    private var fullScreenLease: UUID?
    private var presentationExclusion: UUID?
    private var excludedActivities: [ObjectIdentifier: (activity: ActivityState, token: UUID)] = [:]

    public init(placements: [AdPlacement], providers: [any AdProvider],
                clock: any AdClock = SystemAdClock(),
                prepareProvider: @escaping @MainActor (ProviderID) async throws -> Void = { _ in },
                diagnostics: (@MainActor (AdEvent) -> Void)? = nil) throws {
        var providerMap: [ProviderID: any AdProvider] = [:]
        for provider in providers {
            guard !provider.id.rawValue.isEmpty, providerMap[provider.id] == nil else {
                throw AdFailure(kind: .invalidConfiguration, message: "Duplicate or empty provider ID")
            }
            providerMap[provider.id] = provider
        }
        var placementMap: [PlacementID: AdPlacement] = [:]
        for placement in placements {
            let policy = placement.policy
            guard !placement.id.rawValue.isEmpty, placementMap[placement.id] == nil,
                  !placement.route.providerIDs.isEmpty,
                  Set(placement.route.providerIDs).count == placement.route.providerIDs.count,
                  policy.cooldown.isFinite, policy.cooldown >= 0,
                  policy.maxPresentationsPerSession > 0,
                  policy.attemptTimeout.isFinite, policy.attemptTimeout > 0,
                  policy.routeTimeout.isFinite, policy.routeTimeout > 0,
                  policy.retryDelay.isFinite, policy.retryDelay > 0 else {
                throw AdFailure(kind: .invalidConfiguration, message: "Invalid placement, route or advertising policy")
            }
            for id in placement.route.providerIDs {
                guard let provider = providerMap[id], provider.capabilities.formats.contains(placement.format) else {
                    throw AdFailure(kind: .invalidConfiguration, message: "Provider does not support the placement format", providerID: id)
                }
                let supportsContract: Bool
                switch placement.format {
                case .interstitial: supportsContract = provider is any InterstitialProviding
                case .rewarded: supportsContract = provider is any RewardedProviding
                case .adaptiveBanner, .standardBanner, .mediumRectangle: supportsContract = provider is any BannerProviding
                }
                guard supportsContract else {
                    throw AdFailure(kind: .invalidConfiguration, message: "Provider does not support the placement format", providerID: id)
                }
                if let validator = provider as? any PlacementValidating { try validator.validate(placement: placement) }
            }
            placementMap[placement.id] = placement
        }
        self.placements = placementMap
        self.providers = providerMap
        self.clock = clock
        self.prepareProvider = prepareProvider
        self.diagnostics = diagnostics
    }

    /// Returns the live context for this ID, replacing a previously disposed context.
    /// Each context belongs to one actual UIWindowScene for its entire lifetime.
    /// An older context's invoked SDK presentation retains its independent terminal lifecycle.
    public func makeScene(id: SceneID = SceneID()) -> SceneAds {
        scenes = scenes.filter { $0.value.value != nil }
        if let existing = scenes[id]?.value, !existing.isDisposed { return existing }
        let scene = SceneAds(id: id, client: self)
        scenes[id] = WeakScene(scene)
        if let exclusion = presentationExclusion { interruptForPresentationExclusion(scene, owner: exclusion) }
        return scene
    }

    public func setEligibility(_ value: AdEligibility, for providerID: ProviderID) {
        guard providers[providerID] != nil, eligibility[providerID] != value else { return }
        eligibility[providerID] = value
        revisions[providerID, default: 0] += 1
        startup[providerID]?.cancel()
        startup.removeValue(forKey: providerID)
        startupIDs.removeValue(forKey: providerID)
        for scene in scenes.values.compactMap(\.value) { scene.invalidateInventory() }
    }

    public func eligibility(for providerID: ProviderID) -> AdEligibility { eligibility[providerID] ?? .unknown }

    public func setDisabled(_ disabled: Bool) {
        guard isDisabled != disabled else { return }
        isDisabled = disabled
        for id in providers.keys { revisions[id, default: 0] += 1 }
        if disabled { startup.values.forEach { $0.cancel() }; startup.removeAll(); startupIDs.removeAll() }
        for scene in scenes.values.compactMap(\.value) { scene.invalidateInventory() }
    }

    func allowed(_ providerID: ProviderID) -> Bool {
        guard !isDisabled else { return false }
        if case .allowed = eligibility(for: providerID) { return true }
        return false
    }

    func generation(_ providerID: ProviderID) -> Int { revisions[providerID, default: 0] }

    func emit(_ event: AdEvent) { diagnostics?(event) }

    func startProvider(_ provider: any AdProvider) async throws {
        let id = provider.id
        let generation = generation(id)
        guard allowed(id) else { throw AdFailure(kind: .cancelled, message: "Provider is not eligible", providerID: id) }
        if let task = startup[id] { try await task.value; return }
        let startupID = UUID()
        let task = Task { @MainActor [self] in
            let needsInitialization = !initialized.contains(id)
            try await withAdTimeout(clock: clock, seconds: 15) { [self] in
                try await prepareProvider(id)
                try Task.checkCancellation()
                guard allowed(id), self.generation(id) == generation else { throw CancellationError() }
                if needsInitialization { try await provider.initialize() }
            }
            try Task.checkCancellation()
            guard allowed(id), self.generation(id) == generation else { throw CancellationError() }
            if needsInitialization {
                initialized.insert(id)
                emit(AdEvent(kind: .initialized, timestamp: clock.now, providerID: id))
            }
        }
        startup[id] = task
        startupIDs[id] = startupID
        defer {
            if startupIDs[id] == startupID { startup[id] = nil; startupIDs[id] = nil }
        }
        try await task.value
        guard allowed(id), self.generation(id) == generation else { throw CancellationError() }
    }

    /// Reserves presentation across all providers while application-owned UI is opening or visible.
    /// Returns nil while another full-screen ad or exclusion owns the client lease.
    /// Explicitly cancel the returned token when the UI operation finishes, including failure paths
    /// (for example, with defer). Releasing the token itself does not end the exclusion.
    public func beginPresentationExclusion() -> AdSubscription? {
        guard let owner = acquireFullScreenLease() else { return nil }
        presentationExclusion = owner
        // Activity observers can synchronously create scenes; register the ownership first.
        for scene in scenes.values.compactMap(\.value) {
            interruptForPresentationExclusion(scene, owner: owner)
        }
        return AdSubscription { [weak self] in self?.endPresentationExclusion(owner) }
    }

    private func interruptForPresentationExclusion(_ scene: SceneAds, owner: UUID) {
        guard presentationExclusion == owner, !scene.isDisposed else { return }
        let activity = scene.activity
        let id = ObjectIdentifier(activity)
        guard excludedActivities[id] == nil else { return }
        let token = activity.beginInterruption()
        // beginInterruption delivers public observers before returning its token. If an
        // observer ended or replaced this exclusion, balance only the old interruption.
        guard presentationExclusion == owner else {
            activity.endInterruption(token)
            return
        }
        excludedActivities[id] = (activity, token)
    }

    private func endPresentationExclusion(_ owner: UUID) {
        guard presentationExclusion == owner else { return }
        let activities = Array(excludedActivities.values)
        excludedActivities.removeAll()
        presentationExclusion = nil
        releaseFullScreenLease(owner)
        // Ending activity can reenter and acquire a new SDK lease or exclusion. All old
        // ownership is cleared before notifications; each activity token remains isolated.
        for entry in activities { entry.activity.endInterruption(entry.token) }
    }

    /// One application-wide presentation, independently of the SDK's own concurrency limit.
    func acquireFullScreenLease() -> UUID? {
        guard fullScreenLease == nil else { return nil }
        let token = UUID()
        fullScreenLease = token
        return token
    }
    func releaseFullScreenLease(_ token: UUID) {
        guard fullScreenLease == token else { return }
        fullScreenLease = nil
    }

    func canReserveProvider(_ id: ProviderID) -> Bool { !providerReservations.contains(id) }
    func reserveProvider(_ id: ProviderID) { providerReservations.insert(id) }
    func releaseProvider(_ id: ProviderID) { providerReservations.remove(id) }
    func retainPresentationScene(_ scene: SceneAds) { presentingScenes[ObjectIdentifier(scene)] = scene }
    func releasePresentationScene(_ scene: SceneAds) { presentingScenes.removeValue(forKey: ObjectIdentifier(scene)) }
}
