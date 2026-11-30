import UIKit
import AdCore

/// Retains SDK UI through dismissal, even when the caller stops awaiting its result.
@MainActor
final class PresentationAttempt {
    let handle: any ProviderInterstitial
    let providerID: ProviderID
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

    init(handle: any ProviderInterstitial, providerID: ProviderID, reservation: UUID,
         opportunity: OpportunityID, session: InterstitialSession,
         presenter: UIViewController) {
        self.handle = handle; self.providerID = providerID; self.reservation = reservation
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
