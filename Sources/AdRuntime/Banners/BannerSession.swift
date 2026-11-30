import UIKit
import Observation
import AdCore

public enum BannerState: Equatable, Sendable {
    case idle, blocked, loading, ready(CGSize), failed(AdFailure), disposed
}

/// One retained host's advertising lifecycle. UI attachment and occupied content height are independent.
@MainActor @Observable
public final class BannerSession {
    public let hostID = HostID()
    public let placement: AdPlacement
    public private(set) var state: BannerState = .idle
    public private(set) var providerController: UIViewController?
    public private(set) var isVisible = false
    public var displaySize: CGSize {
        if case .ready(let size) = state { return size }
        return .zero
    }

    @ObservationIgnored private weak var scene: SceneAds?
    @ObservationIgnored private var providerSession: (any ProviderBannerSession)?
    @ObservationIgnored private var providerID: ProviderID?
    @ObservationIgnored private var subscription: AdSubscription?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var loadGate: CompletionGate<CGSize>?
    @ObservationIgnored private var routeID = UUID()
    @ObservationIgnored private var requestID: RequestID?
    @ObservationIgnored private var width: CGFloat = 0
    @ObservationIgnored private var loadedWidth: CGFloat = 0
    @ObservationIgnored private var listeners: [UUID: @MainActor () -> Void] = [:]
    @ObservationIgnored private var interruption: UUID?
    @ObservationIgnored private var interruptionIsBeginning = false
    @ObservationIgnored private var interactionEndedWhileBeginning = false
    @ObservationIgnored private var retryOwnedByRuntime = false
    @ObservationIgnored private var seenImpressions: Set<UUID> = []
    @ObservationIgnored private var nextRetryAt: TimeInterval?

    init(placement: AdPlacement, scene: SceneAds) { self.placement = placement; self.scene = scene }

    public func observeChanges(_ callback: @escaping @MainActor () -> Void) -> AdSubscription {
        let id = UUID()
        listeners[id] = callback
        return AdSubscription { [weak self] in self?.listeners.removeValue(forKey: id) }
    }

    public func update(width proposedWidth: CGFloat, visible: Bool) {
        guard state != .disposed else { return }
        let newWidth = proposedWidth.isFinite ? floor(max(0, proposedWidth)) : 0
        let becameVisible = !isVisible && visible
        isVisible = visible
        providerSession?.updateVisibility(visible)
        if becameVisible { emit(.init("visible")) }
        let previousWidth = width
        width = newWidth
        guard placement.format.fits(availableWidth: newWidth) else {
            if providerSession != nil || task != nil { invalidate(restart: false) }
            return
        }
        if let session = providerSession, newWidth != loadedWidth,
           session.requiresReload(previousWidth: loadedWidth, newWidth: newWidth) {
            invalidate(restart: false)
        } else if task != nil, previousWidth != newWidth, providerSession == nil {
            invalidate(restart: false)
        }
        if visible && task == nil && providerSession == nil && state == .idle { start() }
        else if visible && task == nil && nextRetryAt != nil {
            scheduleRetry(token: routeID)
        }
    }

    func invalidate(restart: Bool = true) {
        guard state != .disposed else { return }
        routeID = UUID()
        task?.cancel(); task = nil
        loadGate?.resolve(.failure(CancellationError())); loadGate = nil
        nextRetryAt = nil
        clearProvider()
        state = .idle
        notify()
        if restart && isVisible && placement.format.fits(availableWidth: width) { start() }
    }

    public func dispose() {
        guard state != .disposed else { return }
        invalidate(restart: false)
        state = .disposed
        notify()
        listeners.removeAll()
        scene?.removeBanner(hostID)
        scene = nil
    }

    private func start() {
        guard let scene, !scene.isDisposed else { return }
        let token = UUID()
        routeID = token
        let targetWidth = width
        state = .loading
        notify()
        task = Task { @MainActor [weak self] in
            await self?.loadRoute(width: targetWidth, token: token)
        }
    }

    private func loadRoute(width: CGFloat, token: UUID) async {
        guard let scene else { return }
        let client = scene.client
        let deadline = client.clock.now + placement.policy.routeTimeout
        var lastFailure = AdFailure(kind: .noFill, message: "No provider has advertising inventory")
        var attempted = false
        for id in placement.route.providerIDs {
            guard routeID == token, !Task.isCancelled else { return }
            guard client.allowed(id), let provider = client.providers[id] as? any BannerProviding else { continue }
            attempted = true
            let generation = client.generation(id)
            let gate = CompletionGate<CGSize>()
            let request = RequestID()
            self.requestID = request
            self.loadGate = gate
            self.providerID = id
            self.retryOwnedByRuntime = provider.capabilities.bannerRefreshOwnership == .runtime
            emit(.loadStarted)
            do {
                _ = try await withAdTimeout(clock: client.clock,
                                            seconds: min(placement.policy.attemptTimeout, deadline - client.clock.now)) { [self] in
                    try await client.startProvider(provider)
                    try Task.checkCancellation()
                    guard routeID == token, client.allowed(id), client.generation(id) == generation else { throw CancellationError() }
                    let session = try provider.makeBanner(placement: placement)
                    providerSession = session
                    subscription = session.observe { [weak self] event in
                        guard let self, self.routeID == token,
                              client.allowed(id), client.generation(id) == generation else { return }
                        self.receive(event, gate: gate)
                    }
                    providerController = session.viewController
                    loadedWidth = width
                    notify() // lets the UI mount the child before load()
                    session.updateVisibility(isVisible)
                    session.load(width: width, requestID: request)
                    return try await gate.wait()
                }
                guard routeID == token, client.allowed(id), client.generation(id) == generation else { return }
                loadGate = nil
                task = nil
                return
            } catch {
                guard routeID == token, !Task.isCancelled else { return }
                lastFailure = normalizedAdFailure(error, providerID: id)
                clearProvider()
                if client.clock.now >= deadline { break }
            }
        }
        guard routeID == token else { return }
        loadGate = nil
        state = attempted ? .failed(lastFailure) : .blocked
        emit(attempted ? .failed : .init("blocked"), failure: attempted ? lastFailure : nil)
        notify()
        task = nil
        // Every failed route disposed its SDK views, so there is no provider refresh timer
        // left to compete with this bounded acquisition retry. Mounted creative refresh
        // continues to follow the declared provider ownership above.
        if attempted { scheduleRetry(token: token) }
    }

    private func receive(_ event: ProviderBannerEvent, gate: CompletionGate<CGSize>) {
        switch event {
        case .ready(let size, let cycle):
            guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
                  size.width <= width + 1 else {
                gate.resolve(.failure(AdFailure(kind: .provider, message: "Provider returned an invalid banner size")))
                return
            }
            if nextRetryAt != nil { task?.cancel(); task = nil; nextRetryAt = nil }
            state = .ready(size)
            gate.resolve(.success(size))
            emit(.loaded, cycle: cycle)
        case .failed(let failure, let contentStillValid):
            if !contentStillValid { state = .failed(failure) }
            gate.resolve(.failure(failure))
            emit(.failed, failure: failure)
            if !contentStillValid, task == nil, retryOwnedByRuntime { scheduleRetry(token: routeID) }
        case .contentInvalidated:
            state = .idle
            emit(.contentInvalidated)
            if retryOwnedByRuntime && task == nil { scheduleRetry(token: routeID) }
        case .clicked: emit(.clicked)
        case .impression(let cycle):
            if seenImpressions.insert(cycle).inserted { emit(.impression, cycle: cycle) }
        case .interactionBegan:
            if interruption == nil, !interruptionIsBeginning, let activity = scene?.activity {
                let token = routeID
                interruptionIsBeginning = true
                interactionEndedWhileBeginning = false
                let interruption = activity.beginInterruption()
                interruptionIsBeginning = false
                // Activity observers may dispose/disable this banner, or end the interaction,
                // before beginInterruption returns. Never orphan the newly acquired token.
                if routeID != token || state == .disposed || interactionEndedWhileBeginning {
                    activity.endInterruption(interruption)
                } else { self.interruption = interruption }
                interactionEndedWhileBeginning = false
            }
        case .interactionEnded:
            endInterruption()
        case .externalNavigation: emit(.init("externalNavigation"))
        }
        notify()
    }

    private func scheduleRetry(token: UUID) {
        guard task == nil, let scene else { return }
        let deadline = nextRetryAt ?? (scene.client.clock.now + placement.policy.retryDelay)
        nextRetryAt = deadline
        guard isVisible else { return }
        task = Task { @MainActor [weak self] in
            do { try await scene.client.clock.sleep(for: .seconds(max(0, deadline - scene.client.clock.now))) }
            catch { return }
            guard let self, self.routeID == token else { return }
            self.task = nil
            guard self.isVisible else { return }
            self.invalidate()
        }
    }

    private func clearProvider() {
        subscription?.cancel(); subscription = nil
        providerSession?.dispose(); providerSession = nil
        providerController = nil
        providerID = nil
        seenImpressions.removeAll()
        endInterruption()
    }

    private func endInterruption() {
        if interruptionIsBeginning { interactionEndedWhileBeginning = true }
        let token = interruption
        interruption = nil
        if let token { scene?.activity.endInterruption(token) }
    }

    private func notify() { for callback in Array(listeners.values) { callback() } }

    private func emit(_ kind: AdEvent.Kind, cycle: UUID? = nil, failure: AdFailure? = nil) {
        guard let scene else { return }
        scene.emit(AdEvent(kind: kind, timestamp: scene.client.clock.now, placementID: placement.id,
                           providerID: providerID, sceneID: scene.id, hostID: hostID,
                           requestID: requestID, cycleID: cycle, failure: failure))
    }
}
