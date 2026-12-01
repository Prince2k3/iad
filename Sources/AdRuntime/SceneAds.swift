import UIKit
import Observation
import AdCore

/// One scene's advertising resources. Bind the context to its actual UIWindowScene through registerAnchor.
@MainActor @Observable
public final class SceneAds {
    public let id: SceneID
    public let activity = ActivityState()
    public let anchor = PresentationAnchor()
    public private(set) var isDisposed = false
    @ObservationIgnored public let client: AdClient
    @ObservationIgnored private var banners: [HostID: BannerSession] = [:]
    @ObservationIgnored private var interstitials: [PlacementID: InterstitialSession] = [:]
    @ObservationIgnored private var activePresentation: PresentationAttempt?
    @ObservationIgnored private var opportunities: [OpportunityID] = []
    @ObservationIgnored private var listeners: [UUID: @MainActor (AdEvent) -> Void] = [:]
    @ObservationIgnored private var memoryObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var disconnectionObserver: (any NSObjectProtocol)?

    init(id: SceneID, client: AdClient) {
        self.id = id; self.client = client
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.evictUnpresentedInventory() } }
        disconnectionObserver = NotificationCenter.default.addObserver(
            forName: UIScene.didDisconnectNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let windowScene = notification.object as? UIWindowScene else { return }
            Task { @MainActor in self?.sceneDisconnected(windowScene) }
        }
    }

    @discardableResult public func registerAnchor(_ controller: UIViewController) -> Bool {
        guard !isDisposed else { return false }
        return anchor.register(controller)
    }

    public func setActive(_ active: Bool) {
        guard !isDisposed else { return }
        activity.setSceneActive(active)
        if !active {
            for session in interstitials.values where session.state == .loading { session.invalidate() }
        } else {
            for session in interstitials.values where session.state == .ready {
                if let handle = session.handle, handle.expiresAt <= client.clock.now { session.invalidate() }
            }
        }
    }

    public func makeBanner(_ placementID: PlacementID) throws -> BannerSession {
        guard !isDisposed, let placement = client.placements[placementID], (placement.format == .adaptiveBanner || placement.format == .standardBanner || placement.format == .mediumRectangle) else {
            throw AdFailure(kind: .invalidConfiguration, message: "Banner placement is missing or has the wrong format")
        }
        let session = BannerSession(placement: placement, scene: self)
        banners[session.hostID] = session
        return session
    }

    public func observe(_ callback: @escaping @MainActor (AdEvent) -> Void) -> AdSubscription {
        let token = UUID()
        listeners[token] = callback
        return AdSubscription { [weak self] in self?.listeners.removeValue(forKey: token) }
    }

    public func state(for placementID: PlacementID) -> InterstitialState {
        guard let session = interstitials[placementID] else { return .idle }
        if session.state == .ready, let handle = session.handle, handle.expiresAt <= client.clock.now {
            session.invalidate()
        }
        return session.state
    }

    /// Preloads without presenting. A false result is normal for blocked/no-fill/expired inventory.
    @discardableResult public func prepare(_ placementID: PlacementID) async -> Bool {
        guard !isDisposed, activity.isSceneActive,
              let placement = client.placements[placementID], (placement.format == .interstitial || placement.format == .rewarded) else { return false }
        let session = interstitials[placementID] ?? InterstitialSession(placement: placement)
        interstitials[placementID] = session
        if session.state == .presenting { return false }
        if let handle = session.handle, handle.expiresAt > client.clock.now { return true }
        session.handle?.dispose(); session.handle = nil
        if let task = session.preparation { return await task.value }
        let token = UUID()
        session.generation = token
        session.state = .loading
        let task = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await self.loadInterstitial(session, token: token)
        }
        session.preparation = task
        return await withTaskCancellationHandler {
            let result = await task.value
            if session.generation == token { session.preparation = nil }
            return result
        } onCancel: {
            Task { @MainActor in if session.generation == token { session.invalidate() } }
        }
    }

    private func loadInterstitial(_ session: InterstitialSession, token: UUID) async -> Bool {
        let deadline = client.clock.now + session.placement.policy.routeTimeout
        var failure = AdFailure(kind: .noFill, message: "No advertising inventory available")
        var attempted = false
        for id in session.placement.route.providerIDs {
            guard !Task.isCancelled, session.generation == token, !isDisposed else { return false }
            guard client.allowed(id), let provider = client.providers[id] else { continue }
            attempted = true
            let generation = client.generation(id)
            let request = RequestID()
            session.requestID = request
            emit(AdEvent(kind: .loadStarted, timestamp: client.clock.now, placementID: session.placement.id,
                         providerID: id, sceneID: self.id, requestID: request))
            do {
                let handle = try await withAdTimeout(
                    clock: client.clock,
                    seconds: min(session.placement.policy.attemptTimeout, deadline - client.clock.now),
                    discard: { $0.dispose() }
                ) { [client] in
                    try await client.startProvider(provider)
                    try Task.checkCancellation()
                    guard client.allowed(id), client.generation(id) == generation else { throw CancellationError() }
                    if session.placement.format == .rewarded, let provider = provider as? any RewardedProviding {
                        return FullScreenHandle.rewarded(try await provider.loadRewarded(placement: session.placement, requestID: request))
                    }
                    guard let provider = provider as? any InterstitialProviding else {
                        throw AdFailure(kind: .invalidConfiguration, message: "Unsupported full-screen provider")
                    }
                    return FullScreenHandle.interstitial(try await provider.loadInterstitial(placement: session.placement, requestID: request))
                }
                guard session.generation == token, !Task.isCancelled, !isDisposed,
                      client.allowed(id), client.generation(id) == generation else { handle.dispose(); return false }
                guard handle.expiresAt > client.clock.now else { handle.dispose(); throw AdFailure(kind: .timeout, message: "Loaded ad already expired") }
                session.handle = handle; session.providerID = id; session.state = .ready
                emit(AdEvent(kind: .loaded, timestamp: client.clock.now, placementID: session.placement.id,
                             providerID: id, sceneID: self.id, requestID: request))
                return session.state == .ready && client.allowed(id) && session.generation == token
            } catch {
                guard session.generation == token, !Task.isCancelled else { return false }
                failure = normalizedAdFailure(error, providerID: id)
                if client.clock.now >= deadline { break }
            }
        }
        guard session.generation == token else { return false }
        session.state = attempted ? .failed(failure) : .blocked
        emit(AdEvent(kind: attempted ? .failed : .init("blocked"), timestamp: client.clock.now,
                     placementID: session.placement.id, sceneID: id, failure: attempted ? failure : nil))
        return false
    }

    public func presentIfReady(_ placementID: PlacementID, opportunity: OpportunityID,
                               from presenter: UIViewController? = nil) async -> PresentationOutcome {
        await presentFullScreen(placementID, format: .interstitial, opportunity: opportunity, from: presenter, onReward: nil)
    }

    /// Presents prepared rewarded inventory and delivers a receipt only when the provider earns a reward.
    /// Cancelling the awaiting task returns `.cancelled`; once SDK presentation starts,
    /// its presentation reservation remains until the terminal provider event. Deferred
    /// reward callbacks remain alive independently until reward delivery finishes.
    /// Dismissal alone never earns a reward. Reward diagnostics are informational.
    /// Delivery completion fires exactly once: immediately for skips, at SDK terminal for legacy
    /// handles, or when a deferred provider's independent reward channel explicitly finishes.
    public func presentRewardedIfReady(_ placementID: PlacementID, opportunity: OpportunityID,
                                      from presenter: UIViewController? = nil,
                                      onRewardDeliveryFinished: @escaping @MainActor @Sendable () -> Void = {},
                                      onReward: @escaping @MainActor @Sendable (AdRewardReceipt) -> Void) async -> PresentationOutcome {
        await presentFullScreen(placementID, format: .rewarded, opportunity: opportunity, from: presenter,
                                onReward: onReward, onRewardDeliveryFinished: onRewardDeliveryFinished)
    }

    private func presentFullScreen(_ placementID: PlacementID, format: AdFormat, opportunity: OpportunityID,
                                   from presenter: UIViewController?,
                                   onReward: (@MainActor @Sendable (AdRewardReceipt) -> Void)?,
                                   onRewardDeliveryFinished: (@MainActor @Sendable () -> Void)? = nil) async -> PresentationOutcome {
        var ownsCompletion = true
        defer { if ownsCompletion { onRewardDeliveryFinished?() } }
        guard !isDisposed else { return .skipped(.disposed) }
        guard !Task.isCancelled else { return .cancelled }
        guard client.placements[placementID]?.format == format else { return .skipped(.unsupportedFormat) }
        guard !opportunities.contains(opportunity) else { return .skipped(.duplicateOpportunity) }
        opportunities.append(opportunity)
        if opportunities.count > 256 { opportunities.removeFirst() }
        guard activity.isSceneActive else { return .skipped(.sceneInactive) }
        guard activePresentation == nil else { return .skipped(.busy) }
        guard let session = interstitials[placementID], let handle = session.handle,
              let providerID = session.providerID, session.state == .ready else { return .skipped(.notReady) }
        guard client.allowed(providerID) else { return .skipped(.ineligible) }
        guard handle.expiresAt > client.clock.now else { session.invalidate(); return .skipped(.expired) }
        if let presenter, anchor.windowScene == nil { _ = anchor.register(presenter) }
        guard let controller = anchor.presenter(explicit: presenter) else { return .skipped(.hostUnavailable) }
        guard handle.canPresent(from: controller) else { session.invalidate(); return .skipped(.notReady) }
        if let reason = client.frequency.reason(policy: session.placement.policy, now: client.clock.now) { return .skipped(reason) }
        let globalProvider = client.providers[providerID]?.capabilities.presentationConcurrency == .application
        guard !globalProvider || client.canReserveProvider(providerID) else { return .skipped(.busy) }
        guard let lease = client.acquireFullScreenLease() else { return .skipped(.busy) }
        let reservation = client.frequency.reserve()
        let expectedGeneration = client.generation(providerID)
        if globalProvider { client.reserveProvider(providerID) }
        let attempt = PresentationAttempt(handle: handle, providerID: providerID, reservation: reservation, lease: lease,
                                          opportunity: opportunity,
                                          session: session, presenter: controller)
        if let onRewardDeliveryFinished {
            attempt.rewardDelivery = RewardDeliveryRecord(opportunity: opportunity, placement: placementID,
                provider: providerID, scene: id, onReward: onReward, onFinished: onRewardDeliveryFinished)
            ownsCompletion = false
        }
        activePresentation = attempt
        client.retainPresentationScene(self)
        session.state = .presenting
        // Public activity observers can synchronously disable ads or tear down this scene.
        // Own the attempt first, then revalidate after delivering that notification.
        let interruption = activity.beginInterruption()
        attempt.interruption = interruption
        if attempt.isFinished {
            activity.endInterruption(interruption)
            return attempt.result ?? .cancelled
        }
        guard !isDisposed, activity.isSceneActive, client.allowed(providerID),
              client.generation(providerID) == expectedGeneration, !Task.isCancelled else {
            let outcome: PresentationOutcome = Task.isCancelled ? .cancelled : .skipped(.ineligible)
            finish(attempt, outcome: outcome, rollback: true)
            return outcome
        }
        attempt.subscription = handle.observe { [weak self, weak attempt] event in
            guard let self, let attempt, !attempt.isFinished, !attempt.terminalReceived, attempt.invoked else { return }
            self.receive(event, attempt: attempt)
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    finish(attempt, outcome: .cancelled, rollback: true)
                    continuation.resume(returning: .cancelled)
                    return
                }
                guard !attempt.isFinished, !isDisposed, activity.isSceneActive, client.allowed(providerID),
                      client.generation(providerID) == expectedGeneration else {
                    finish(attempt, outcome: .skipped(.ineligible), rollback: true)
                    continuation.resume(returning: attempt.result ?? .skipped(.ineligible))
                    return
                }
                if let channel = handle.rewardDelivery {
                    guard !channel.isFinished, !channel.hasEarnedReward else {
                        finish(attempt, outcome: .skipped(.notReady), rollback: true)
                        continuation.resume(returning: .skipped(.notReady))
                        return
                    }
                    attempt.usesDeferredRewards = true
                    attempt.rewardDelivery?.attach(channel)
                }
                attempt.waiter = continuation
                attempt.invoked = true
                attempt.rewardDelivery?.arm()
                handle.present(from: controller)
            }
        } onCancel: {
            Task { @MainActor in attempt.detachWaiter() }
        }
    }

    private func receive(_ event: ProviderRewardedEvent, attempt: PresentationAttempt) {
        switch event {
        case .presentationStarted:
            guard !attempt.started else { return }
            attempt.started = true
            client.frequency.commit(attempt.reservation, now: client.clock.now)
            emitPresentation(.presentationStarted, attempt: attempt)
        case .failedToPresent(let failure):
            attempt.terminalReceived = true
            emitPresentation(.failed, attempt: attempt, failure: failure)
            finish(attempt, outcome: .failed(failure), rollback: true)
        case .dismissed:
            attempt.terminalReceived = true
            emitPresentation(.dismissed, attempt: attempt)
            finish(attempt, outcome: .dismissed, rollback: !attempt.started)
        case .rewardEarned(let reward):
            guard !attempt.usesDeferredRewards, !attempt.rewardRecorded else { return }
            attempt.rewardRecorded = true
            attempt.rewardDelivery?.earn(reward) { emitPresentation(.rewardEarned, attempt: attempt) }
        case .clicked: emitPresentation(.clicked, attempt: attempt)
        case .impression:
            if !attempt.impressionRecorded {
                attempt.impressionRecorded = true
                emitPresentation(.impression, attempt: attempt)
            }
        }
    }

    private func finish(_ attempt: PresentationAttempt, outcome: PresentationOutcome, rollback: Bool) {
        guard !attempt.isFinished else { return }
        attempt.isFinished = true
        // Deferred receipt ownership outlives this UI attempt only after SDK invocation.
        if !attempt.usesDeferredRewards || !attempt.invoked { attempt.rewardDelivery?.finish() }
        attempt.rewardDelivery = nil
        attempt.subscription?.cancel(); attempt.subscription = nil
        attempt.handle.dispose()
        attempt.session.handle = nil
        attempt.session.state = .consumed
        if rollback { client.frequency.rollback(attempt.reservation) }
        client.releaseProvider(attempt.providerID)
        client.releaseFullScreenLease(attempt.lease)
        if activePresentation === attempt { activePresentation = nil }
        client.releasePresentationScene(self)
        // Activity observers can synchronously start a new attempt; finish all old ownership first.
        if let interruption = attempt.interruption { activity.endInterruption(interruption) }
        attempt.complete(outcome)
        if isDisposed { removeDisconnectionObserver() }
    }

    public func evictUnpresentedInventory() {
        for session in interstitials.values where session.state != .presenting { session.invalidate() }
    }

    func invalidateInventory() {
        for session in Array(banners.values) { session.invalidate() }
        for session in interstitials.values { session.invalidate() }
    }

    /// Call when the scene disconnects. A visible SDK presentation keeps its lifetime until dismissal.
    public func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        activity.setSceneActive(false)
        for banner in Array(banners.values) { banner.dispose() }
        for session in interstitials.values { session.invalidate() }
        // A full-screen presentation can remove the presenter's view from its window.
        // That is not proof that SDK UI ended. Only a disconnected scene is authoritative.
        if let attempt = activePresentation, anchor.windowScene?.activationState == .unattached {
            finish(attempt, outcome: .cancelled, rollback: !attempt.started)
        }
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
        memoryObserver = nil
        if activePresentation == nil { removeDisconnectionObserver() }
        listeners.removeAll()
    }

    private func sceneDisconnected(_ windowScene: UIWindowScene) {
        guard anchor.windowScene === windowScene else { return }
        dispose()
        if let attempt = activePresentation { finish(attempt, outcome: .cancelled, rollback: !attempt.started) }
        removeDisconnectionObserver()
    }

    private func removeDisconnectionObserver() {
        if let disconnectionObserver { NotificationCenter.default.removeObserver(disconnectionObserver) }
        disconnectionObserver = nil
    }

    func removeBanner(_ host: HostID) { banners.removeValue(forKey: host) }
    func emit(_ event: AdEvent) {
        client.emit(event)
        for callback in Array(listeners.values) { callback(event) }
    }

    private func emitPresentation(_ kind: AdEvent.Kind, attempt: PresentationAttempt, failure: AdFailure? = nil) {
        emit(AdEvent(kind: kind, timestamp: client.clock.now, placementID: attempt.session.placement.id,
                     providerID: attempt.providerID, sceneID: id, requestID: attempt.session.requestID,
                     opportunityID: attempt.opportunity, failure: failure))
    }
}
