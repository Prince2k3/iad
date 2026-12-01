import UIKit
import AdCore

/// Retains SDK UI through dismissal, even when the caller stops awaiting its result.
@MainActor
final class PresentationAttempt {
    let handle: FullScreenHandle
    let providerID: ProviderID
    let lease: UUID
    let reservation: UUID
    var interruption: UUID?
    let opportunity: OpportunityID
    let session: InterstitialSession
    weak var presenter: UIViewController?
    var subscription: AdSubscription?
    var waiter: CheckedContinuation<PresentationOutcome, Never>?
    var result: PresentationOutcome?
    var started = false
    var impressionRecorded = false
    var isFinished = false
    var invoked = false
    var rewardRecorded = false
    var terminalReceived = false
    var rewardDelivery: RewardDeliveryRecord?
    var usesDeferredRewards = false

    init(handle: FullScreenHandle, providerID: ProviderID, reservation: UUID, lease: UUID,
         opportunity: OpportunityID, session: InterstitialSession,
         presenter: UIViewController) {
        self.handle = handle; self.providerID = providerID; self.reservation = reservation
        self.lease = lease
        self.opportunity = opportunity; self.session = session
        self.presenter = presenter
    }

    func detachWaiter() {
        guard result == nil else { return }
        result = .cancelled
        waiter?.resume(returning: .cancelled)
        waiter = nil
    }

    func complete(_ outcome: PresentationOutcome) {
        if result == nil { result = outcome; waiter?.resume(returning: outcome); waiter = nil }
    }
}

/// Unifies provider handles without exposing rewarded callbacks through interstitial contracts.
@MainActor enum FullScreenHandle {
    case interstitial(any ProviderInterstitial)
    case rewarded(any ProviderRewarded)
    var expiresAt: TimeInterval {
        switch self { case .interstitial(let ad): ad.expiresAt; case .rewarded(let ad): ad.expiresAt }
    }
    var rewardDelivery: ProviderRewardDelivery? {
        switch self { case .interstitial: nil; case .rewarded(let ad): ad.rewardDelivery }
    }
    func canPresent(from presenter: UIViewController) -> Bool {
        switch self { case .interstitial(let ad): ad.canPresent(from: presenter); case .rewarded(let ad): ad.canPresent(from: presenter) }
    }
    func present(from presenter: UIViewController) {
        switch self { case .interstitial(let ad): ad.present(from: presenter); case .rewarded(let ad): ad.present(from: presenter) }
    }
    func dispose() {
        switch self { case .interstitial(let ad): ad.dispose(); case .rewarded(let ad): ad.dispose() }
    }
    func observe(_ callback: @escaping @MainActor (ProviderRewardedEvent) -> Void) -> AdSubscription {
        switch self {
        case .rewarded(let ad): return ad.observe(callback)
        case .interstitial(let ad): return ad.observe { event in
            switch event {
            case .presentationStarted: callback(.presentationStarted)
            case .failedToPresent(let failure): callback(.failedToPresent(failure))
            case .clicked: callback(.clicked)
            case .impression: callback(.impression)
            case .dismissed: callback(.dismissed)
            }
        }
        }
    }
}
