import Foundation
import AdCore

public enum InterstitialState: Equatable, Sendable {
    case idle, blocked, loading, ready, presenting, consumed, failed(AdFailure), disposed
}

@MainActor
final class InterstitialSession {
    let placement: AdPlacement
    var state: InterstitialState = .idle
    var handle: (any ProviderInterstitial)?
    var providerID: ProviderID?
    var requestID: RequestID?
    var generation = UUID()
    var preparation: Task<Bool, Never>?

    init(placement: AdPlacement) { self.placement = placement }

    func invalidate() {
        generation = UUID()
        preparation?.cancel(); preparation = nil
        if state != .presenting {
            handle?.dispose(); handle = nil; providerID = nil
            state = .idle
        }
    }
}
