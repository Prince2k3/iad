/// A cancellable observation or scoped registration. Retain the token while it is needed.
/// Cancellation is explicit and idempotent, including during callback delivery.
/// Deallocation does not cancel the registration; call cancel() on every completion path.
@MainActor public final class AdSubscription {
    private var cancellation: (@MainActor () -> Void)?
    public init(_ cancellation: @escaping @MainActor () -> Void) { self.cancellation = cancellation }
    public func cancel() {
        let action = cancellation
        cancellation = nil
        action?()
    }
}
