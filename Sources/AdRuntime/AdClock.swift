import Foundation

@MainActor public protocol AdClock: AnyObject {
    var now: TimeInterval { get }
    func sleep(for duration: Duration) async throws
}

/// Monotonic time; wall-clock adjustments never change route deadlines or cooldowns.
@MainActor public final class SystemAdClock: AdClock {
    public init() {}
    public var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    public func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}
