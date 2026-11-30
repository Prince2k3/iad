import AdCore
import AdRuntime

/// Each recorder owns an independent event history and optional observation.
@MainActor public final class AdEventRecorder {
    public private(set) var events: [AdEvent] = []
    private var subscription: AdSubscription?
    public init() {}
    public func record(_ event: AdEvent) { events.append(event) }
    public func attach(_ observe: (@escaping @MainActor (AdEvent) -> Void) -> AdSubscription) {
        subscription?.cancel()
        subscription = observe { [weak self] event in self?.record(event) }
    }
    public func reset() { events.removeAll() }
    public func cancel() { subscription?.cancel(); subscription = nil }
}
