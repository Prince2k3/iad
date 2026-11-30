import AdCore

/// Optional inert configuration preflight, called for routed placements before any SDK startup.
@MainActor
public protocol PlacementValidating: AdProvider {
    func validate(placement: AdPlacement) throws
}
