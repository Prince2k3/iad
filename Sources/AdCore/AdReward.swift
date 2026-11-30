import Foundation

/// The provider-reported reward value. Apps decide how this maps to fulfillment.
public struct AdReward: Equatable, Sendable {
    public let amount: Decimal
    public let type: String
    public init(amount: Decimal, type: String) { self.amount = amount; self.type = type }
}

/// One earned reward tied to its presentation opportunity and runtime context.
/// Delivered at most once per presentation through the typed reward callback.
public struct AdRewardReceipt: Equatable, Sendable {
    public let opportunityID: OpportunityID
    public let placementID: PlacementID
    public let providerID: ProviderID
    public let sceneID: SceneID
    public let reward: AdReward
    public init(opportunityID: OpportunityID, placementID: PlacementID, providerID: ProviderID,
                sceneID: SceneID, reward: AdReward) {
        self.opportunityID = opportunityID; self.placementID = placementID
        self.providerID = providerID; self.sceneID = sceneID; self.reward = reward
    }
}
