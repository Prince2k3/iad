import UIKit
import AdCore
import AdRuntime

/// Inject an actual adapter handle and its SDK test controls; this driver has no SDK dependency.
@MainActor public struct ProviderRewardedScenario {
    public enum Step: Sendable { case earn, dismiss, finishDelivery }
    public let handle: any ProviderRewarded
    public let earn: @MainActor () async -> Void
    public let dismiss: @MainActor () async -> Void
    public let finishDelivery: (@MainActor () async -> Void)?
    public init(handle: any ProviderRewarded, earn: @escaping @MainActor () async -> Void,
                dismiss: @escaping @MainActor () async -> Void,
                finishDelivery: (@MainActor () async -> Void)? = nil) {
        self.handle = handle; self.earn = earn; self.dismiss = dismiss; self.finishDelivery = finishDelivery
    }
    /// Presents the actual injected handle, then drives the specified SDK callback order.
    /// For authoritative late callbacks use [.dismiss, .earn, .earn, .finishDelivery].
    /// Each SDK control must await its callback forwarding before returning.
    public func run(from presenter: UIViewController,
                    steps: [Step] = [.earn, .earn, .dismiss, .finishDelivery]) async -> ProviderRewardedContractResult {
        let result = ProviderRewardedContractResult()
        let lifecycle = handle.observe { result.events.append($0) }
        let channel = handle.rewardDelivery
        result.usesRewardDeliveryChannel = channel != nil
        let delivery = channel?.observe { result.deliveryEvents.append($0) }
        if handle.canPresent(from: presenter) {
            handle.present(from: presenter)
            for step in steps {
                switch step {
                case .earn: await earn()
                case .dismiss: await dismiss()
                case .finishDelivery: await finishDelivery?()
                }
            }
        }
        lifecycle.cancel(); delivery?.cancel()
        return result
    }
}

@MainActor public final class ProviderRewardedContractResult {
    public fileprivate(set) var events: [ProviderRewardedEvent] = []
    public fileprivate(set) var deliveryEvents: [ProviderRewardDelivery.Event] = []
    public fileprivate(set) var usesRewardDeliveryChannel = false
    public var earnedRewards: [AdReward] {
        if usesRewardDeliveryChannel {
            return deliveryEvents.compactMap { if case .earned(let reward) = $0 { reward } else { nil } }
        }
        return events.compactMap { if case .rewardEarned(let reward) = $0 { reward } else { nil } }
    }
    public var dismissalCount: Int { events.filter { $0 == .dismissed }.count }
}
