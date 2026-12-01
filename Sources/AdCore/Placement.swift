import Foundation

public enum AdFormat: String, CaseIterable, Hashable, Sendable, Codable {
    case adaptiveBanner, standardBanner, mediumRectangle, interstitial, rewarded
    public func fits(availableWidth: CGFloat) -> Bool {
        guard availableWidth.isFinite, availableWidth > 0 else { return false }
        switch self {
        case .standardBanner: return availableWidth >= 320
        case .mediumRectangle: return availableWidth >= 300
        case .adaptiveBanner, .interstitial, .rewarded: return true
        }
    }
}

public struct AdRoute: Hashable, Sendable {
    public let providerIDs: [ProviderID]
    public init(providerIDs: [ProviderID]) { self.providerIDs = providerIDs }
}

public struct AdPolicy: Hashable, Sendable {
    public var cooldown: TimeInterval
    public var maxPresentationsPerSession: Int
    public var attemptTimeout: TimeInterval
    public var routeTimeout: TimeInterval
    public var retryDelay: TimeInterval
    public init(cooldown: TimeInterval = 120, maxPresentationsPerSession: Int = 5,
                attemptTimeout: TimeInterval = 15, routeTimeout: TimeInterval = 30,
                retryDelay: TimeInterval = 30) {
        self.cooldown = cooldown
        self.maxPresentationsPerSession = maxPresentationsPerSession
        self.attemptTimeout = attemptTimeout
        self.routeTimeout = routeTimeout
        self.retryDelay = retryDelay
    }
}

public struct AdPlacement: Hashable, Sendable {
    public let id: PlacementID
    public let format: AdFormat
    public let route: AdRoute
    public let policy: AdPolicy
    public init(id: PlacementID, format: AdFormat, route: AdRoute, policy: AdPolicy = AdPolicy()) {
        self.id = id; self.format = format; self.route = route; self.policy = policy
    }
}

public enum AdEligibility: Equatable, Sendable {
    case unknown
    case blocked(String)
    case allowed(revision: Int)
}

public struct ProviderCapabilities: Equatable, Sendable {
    public enum BannerRefreshOwnership: Sendable { case provider, runtime }
    public enum PresentationConcurrency: Sendable { case scene, application }
    public let formats: Set<AdFormat>
    public let bannerRefreshOwnership: BannerRefreshOwnership
    public let presentationConcurrency: PresentationConcurrency
    public init(formats: Set<AdFormat>, bannerRefreshOwnership: BannerRefreshOwnership = .provider,
                presentationConcurrency: PresentationConcurrency = .application) {
        self.formats = formats; self.bannerRefreshOwnership = bannerRefreshOwnership
        self.presentationConcurrency = presentationConcurrency
    }
}
