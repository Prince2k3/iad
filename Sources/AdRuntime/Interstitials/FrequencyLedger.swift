import Foundation
import AdCore

@MainActor
final class FrequencyLedger {
    private struct Entry { var startedAt: TimeInterval? }
    private var entries: [UUID: Entry] = [:]

    func reason(policy: AdPolicy, now: TimeInterval) -> AdSkipReason? {
        if entries.values.contains(where: { $0.startedAt == nil }) { return .busy }
        if entries.count >= policy.maxPresentationsPerSession { return .sessionLimit }
        if let last = entries.values.compactMap(\.startedAt).max(), now - last < policy.cooldown {
            return .cooldown
        }
        return nil
    }

    func reserve() -> UUID {
        let id = UUID()
        entries[id] = Entry()
        return id
    }

    func commit(_ id: UUID, now: TimeInterval) { entries[id]?.startedAt = now }
    func rollback(_ id: UUID) { entries.removeValue(forKey: id) }
}
