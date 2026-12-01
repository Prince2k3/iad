import Foundation
import UIKit
import AdCore

@MainActor public protocol AdProvider: AnyObject, Sendable {
    var id: ProviderID { get }
    var capabilities: ProviderCapabilities { get }
    func initialize() async throws
}

@MainActor public protocol BannerProviding: AdProvider {
    func makeBanner(placement: AdPlacement) throws -> any ProviderBannerSession
}

@MainActor public protocol ProviderBannerSession: AnyObject, Sendable {
    var viewController: UIViewController { get }
    func observe(_ callback: @escaping @MainActor (ProviderBannerEvent) -> Void) -> AdSubscription
    func load(width: CGFloat, requestID: RequestID)
    func updateVisibility(_ isVisible: Bool)
    /// Queries layout validity even when width is unchanged, allowing scene orientation
    /// or other provider-specific geometry to require a new creative.
    func requiresReload(previousWidth: CGFloat, newWidth: CGFloat) -> Bool
    func dispose()
}

public enum ProviderBannerEvent: Equatable, Sendable {
    case ready(size: CGSize, cycle: UUID)
    case contentInvalidated
    case failed(AdFailure, contentStillValid: Bool)
    case clicked
    case impression(cycle: UUID)
    case interactionBegan
    case interactionEnded
    case externalNavigation
}

@MainActor public protocol InterstitialProviding: AdProvider {
    func loadInterstitial(placement: AdPlacement, requestID: RequestID) async throws -> any ProviderInterstitial
}

@MainActor public protocol ProviderInterstitial: AnyObject, Sendable {
    var expiresAt: TimeInterval { get }
    func canPresent(from presenter: UIViewController) -> Bool
    func observe(_ callback: @escaping @MainActor (ProviderInterstitialEvent) -> Void) -> AdSubscription
    func present(from presenter: UIViewController)
    func dispose()
}

public enum ProviderInterstitialEvent: Equatable, Sendable {
    case presentationStarted
    case failedToPresent(AdFailure)
    case clicked
    case impression
    case dismissed
}

/// Loads user-initiated rewarded inventory without presenting it.
@MainActor public protocol RewardedProviding: AdProvider {
    func loadRewarded(placement: AdPlacement, requestID: RequestID) async throws -> any ProviderRewarded
}

/// An expiring, single-use rewarded ad owned by the runtime through its terminal event.
/// Legacy handles report rewards before dismissal. Handles with later authoritative
/// callbacks provide rewardDelivery and explicitly finish that channel. Dismissal never earns a reward.
@MainActor public protocol ProviderRewarded: AnyObject, Sendable {
    var rewardDelivery: ProviderRewardDelivery? { get }
    var expiresAt: TimeInterval { get }
    func canPresent(from presenter: UIViewController) -> Bool
    func observe(_ callback: @escaping @MainActor (ProviderRewardedEvent) -> Void) -> AdSubscription
    func present(from presenter: UIViewController)
    func dispose()
}

public enum ProviderRewardedEvent: Equatable, Sendable {
    case presentationStarted
    case failedToPresent(AdFailure)
    case clicked
    case impression
    case dismissed
    case rewardEarned(AdReward)
}

public extension ProviderRewarded {
    var rewardDelivery: ProviderRewardDelivery? { nil }
}
