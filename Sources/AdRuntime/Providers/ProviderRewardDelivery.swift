import AdCore
import Foundation

/// Receipt delivery independent of the SDK UI lifetime. One channel belongs to one ad.
/// Adapters with authoritative callbacks after dismissal retain this channel until their
/// callback source ends, then call finish(). No reward may be emitted after finish().
@MainActor public final class ProviderRewardDelivery {
    public enum Event: Equatable, Sendable { case earned(AdReward), finished }
    private var observers: [UUID: @MainActor (Event) -> Void] = [:]
    public private(set) var hasEarnedReward = false
    public private(set) var isFinished = false
    private var pending: [Event] = []
    private var delivering = false
    public init() {}

    public func observe(_ callback: @escaping @MainActor (Event) -> Void) -> AdSubscription {
        let id = UUID()
        if !isFinished { observers[id] = callback }
        if isFinished { callback(.finished) }
        return AdSubscription { [weak self] in self?.observers[id] = nil }
    }
    public func earn(_ reward: AdReward) {
        guard !isFinished, !hasEarnedReward else { return }
        hasEarnedReward = true
        enqueue(.earned(reward))
    }
    public func finish() {
        guard !isFinished else { return }
        isFinished = true
        enqueue(.finished)
    }
    private func enqueue(_ event: Event) {
        pending.append(event)
        guard !delivering else { return }
        delivering = true
        defer { delivering = false }
        while !pending.isEmpty {
            let next = pending.removeFirst()
            let snapshot = observers
            for (id, callback) in snapshot where observers[id] != nil { callback(next) }
            if next == .finished { observers.removeAll() }
        }
    }
}

/// Retains only receipt context and app callbacks; never a scene, client, SDK handle or UI.
@MainActor final class RewardDeliveryRecord {
    private let opportunity: OpportunityID
    private let placement: PlacementID
    private let provider: ProviderID
    private let scene: SceneID
    private var onReward: (@MainActor @Sendable (AdRewardReceipt) -> Void)?
    private var onFinished: (@MainActor @Sendable () -> Void)?
    private var subscription: AdSubscription?
    private var finished = false
    private var armed = false
    private var deliveringReward = false
    private var finishPending = false
    init(opportunity: OpportunityID, placement: PlacementID, provider: ProviderID, scene: SceneID,
         onReward: (@MainActor @Sendable (AdRewardReceipt) -> Void)?,
         onFinished: @escaping @MainActor @Sendable () -> Void) {
        self.opportunity = opportunity; self.placement = placement
        self.provider = provider; self.scene = scene
        self.onReward = onReward; self.onFinished = onFinished
    }
    func attach(_ channel: ProviderRewardDelivery) {
        let token = channel.observe { [self] event in
            switch event {
            case .earned(let reward): earn(reward)
            case .finished: finish()
            }
        }
        if finished { token.cancel() } else { subscription = token }
    }
    func arm() { armed = true }
    func earn(_ reward: AdReward, beforeDelivery: () -> Void = {}) {
        guard armed, !finished, let callback = onReward else { return }
        onReward = nil
        deliveringReward = true
        beforeDelivery()
        callback(AdRewardReceipt(opportunityID: opportunity, placementID: placement,
                                 providerID: provider, sceneID: scene, reward: reward))
        deliveringReward = false
        if finishPending { finish() }
    }
    func finish() {
        guard !finished else { return }
        if deliveringReward { finishPending = true; return }
        finished = true
        onReward = nil
        let callback = onFinished; onFinished = nil
        subscription?.cancel(); subscription = nil
        callback?()
    }
}
