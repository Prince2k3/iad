/// A cancellable observation. Keep this token for as long as observation is needed.
/// Cancellation is explicit and idempotent, including during callback delivery.
@MainActor public final class AdSubscription {
    private var cancellation: (@MainActor () -> Void)?
    public init(_ cancellation: @escaping @MainActor () -> Void) { self.cancellation = cancellation }
    public func cancel() {
        let action = cancellation
        cancellation = nil
        action?()
    }
}
