import Foundation

public struct AdFailure: Error, Equatable, Sendable {
    public enum Kind: String, Sendable { case noFill, network, invalidConfiguration, timeout, presentation, provider, cancelled }
    public let kind: Kind
    public let message: String
    public let providerID: ProviderID?
    public let code: String?
    public init(kind: Kind, message: String, providerID: ProviderID? = nil, code: String? = nil) {
        self.kind = kind; self.message = message; self.providerID = providerID; self.code = code
    }
}

public enum AdSkipReason: String, Equatable, Sendable {
    case ineligible, sceneInactive, hostUnavailable, busy, cooldown, sessionLimit
    case notReady, expired, duplicateOpportunity, disposed, unsupportedFormat
}

public enum PresentationOutcome: Equatable, Sendable {
    case dismissed
    case skipped(AdSkipReason)
    case failed(AdFailure)
    case cancelled
}

public struct AdEvent: Equatable, Sendable {
    public struct Kind: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public init(_ value: String) { self.rawValue = value }
        public static let initialized = Self("initialized")
        public static let loadStarted = Self("loadStarted")
        public static let loaded = Self("loaded")
        public static let visible = Self("visible")
        public static let blocked = Self("blocked")
        public static let disposed = Self("disposed")
        public static let failed = Self("failed")
        public static let impression = Self("impression")
        public static let clicked = Self("clicked")
        public static let presentationStarted = Self("presentationStarted")
        public static let rewardEarned = Self("rewardEarned")
        public static let dismissed = Self("dismissed")
        public static let skipped = Self("skipped")
        public static let cancelled = Self("cancelled")
        public static let contentInvalidated = Self("contentInvalidated")
    }
    public let kind: Kind
    public let timestamp: TimeInterval
    public let placementID: PlacementID?
    public let providerID: ProviderID?
    public let sceneID: SceneID?
    public let hostID: HostID?
    public let requestID: RequestID?
    public let opportunityID: OpportunityID?
    public let cycleID: UUID?
    public let failure: AdFailure?
    public let metadata: [String: String]
    public init(kind: Kind, timestamp: TimeInterval, placementID: PlacementID? = nil,
                providerID: ProviderID? = nil, sceneID: SceneID? = nil, hostID: HostID? = nil,
                requestID: RequestID? = nil, opportunityID: OpportunityID? = nil,
                cycleID: UUID? = nil, failure: AdFailure? = nil, metadata: [String: String] = [:]) {
        self.kind = kind; self.timestamp = timestamp; self.placementID = placementID
        self.providerID = providerID; self.sceneID = sceneID; self.hostID = hostID
        self.requestID = requestID; self.opportunityID = opportunityID; self.cycleID = cycleID
        self.failure = failure; self.metadata = metadata
    }
}
