import Foundation
import Observation

/// Applications may resume work only while the scene is active and all interruptions ended.
@MainActor @Observable
public final class ActivityState {
    public private(set) var isSceneActive = false
    private var tokens: Set<UUID> = []
    @ObservationIgnored private var listeners: [UUID: @MainActor () -> Void] = [:]

    public init() {}
    public var isInterrupted: Bool { !tokens.isEmpty }
    public var canResumeActivity: Bool { isSceneActive && tokens.isEmpty }

    @discardableResult public func beginInterruption() -> UUID {
        let token = UUID()
        tokens.insert(token)
        notify()
        return token
    }

    public func endInterruption(_ token: UUID) {
        if tokens.remove(token) != nil { notify() }
    }

    public func setSceneActive(_ active: Bool) {
        guard isSceneActive != active else { return }
        isSceneActive = active
        notify()
    }

    public func observe(_ receive: @escaping @MainActor () -> Void) -> AdSubscription {
        let id = UUID()
        listeners[id] = receive
        return AdSubscription { [weak self] in self?.listeners.removeValue(forKey: id) }
    }

    private func notify() { for callback in Array(listeners.values) { callback() } }
}
