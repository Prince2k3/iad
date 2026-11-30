import Foundation
import AdRuntime

/// Deterministic monotonic clock. Equal deadlines resume in insertion order.
@MainActor public final class ManualAdClock: AdClock {
    private struct Sleeper {
        let id: UUID
        let deadline: TimeInterval
        let sequence: UInt64
        let continuation: CheckedContinuation<Void, any Error>
    }
    public private(set) var now: TimeInterval
    private var sleepers: [Sleeper] = []
    private var sequence: UInt64 = 0
    public var pendingSleeperCount: Int { sleepers.count }
    public init(now: TimeInterval = 0) {
        precondition(now.isFinite, "Manual clock requires finite initial time")
        self.now = now
    }

    public func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        let seconds = Self.seconds(duration)
        guard seconds > 0 else { return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()); return }
                sequence &+= 1
                sleepers.append(Sleeper(id: id, deadline: now + seconds, sequence: sequence, continuation: continuation))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel(id) }
        }
        try Task.checkCancellation()
    }

    public func advance(by duration: Duration) {
        let seconds = Self.seconds(duration)
        precondition(seconds.isFinite && seconds >= 0, "Manual time must advance by a finite nonnegative duration")
        now += seconds
        let ready = sleepers.filter { $0.deadline <= now }.sorted {
            $0.deadline == $1.deadline ? $0.sequence < $1.sequence : $0.deadline < $1.deadline
        }
        let ids = Set(ready.map(\.id))
        sleepers.removeAll { ids.contains($0.id) }
        for sleeper in ready { sleeper.continuation.resume() }
    }

    private func cancel(_ id: UUID) {
        guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return }
        sleepers.remove(at: index).continuation.resume(throwing: CancellationError())
    }
    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
