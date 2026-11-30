import Foundation
import AdCore

/// A one-shot gate also used when an SDK cannot cancel its underlying callback.
@MainActor
final class CompletionGate<Value: Sendable> {
    private var result: Result<Value, any Error>?
    private var waiter: CheckedContinuation<Value, any Error>?

    @discardableResult
    func resolve(_ result: Result<Value, any Error>) -> Bool {
        guard self.result == nil else { return false }
        self.result = result
        waiter?.resume(with: result)
        waiter = nil
        return true
    }

    func wait() async throws -> Value {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if let result { continuation.resume(with: result) }
                else { waiter = continuation }
            }
        } onCancel: {
            Task { @MainActor in self.resolve(.failure(CancellationError())) }
        }
    }
}

/// Unlike a task group, this does not wait for a noncooperative SDK on timeout.
@MainActor
func withAdTimeout<Value: Sendable>(
    clock: any AdClock,
    seconds: TimeInterval,
    discard: @escaping @MainActor (Value) -> Void = { _ in },
    operation: @escaping @MainActor () async throws -> Value
) async throws -> Value {
    try Task.checkCancellation()
    guard seconds > 0 else {
        throw AdFailure(kind: .timeout, message: "Advertising request exceeded its time budget")
    }
    let gate = CompletionGate<Value>()
    let work = Task { @MainActor in
        do {
            let value = try await operation()
            if !gate.resolve(.success(value)) { discard(value) }
        } catch { gate.resolve(.failure(error)) }
    }
    let timer = Task { @MainActor in
        do {
            try await clock.sleep(for: .seconds(seconds))
            gate.resolve(.failure(AdFailure(kind: .timeout, message: "Advertising request timed out")))
        } catch { /* Cancellation means the request already finished. */ }
    }
    defer { work.cancel(); timer.cancel() }
    return try await gate.wait()
}

func normalizedAdFailure(_ error: any Error, providerID: ProviderID? = nil) -> AdFailure {
    if let failure = error as? AdFailure { return failure }
    if error is CancellationError {
        return AdFailure(kind: .cancelled, message: "Advertising request cancelled", providerID: providerID)
    }
    // SDK descriptions may contain targeting or request data. Preserve type/code, not their text.
    let nsError = error as NSError
    return AdFailure(kind: .provider, message: "Advertising provider request failed",
                     providerID: providerID, code: String(nsError.code))
}
