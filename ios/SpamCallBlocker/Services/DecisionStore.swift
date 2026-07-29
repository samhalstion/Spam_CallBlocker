import Foundation

/// Persists the decision log as JSON in the app group container and exposes
/// it to SwiftUI. Corrections update the shared lists and trigger a Call
/// Directory reload so the change takes effect on the next call.
@MainActor
final class DecisionStore: ObservableObject {
    @Published private(set) var decisions: [CallDecision] = []

    private let fileURL: URL

    init() {
        let container = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: SharedStore.appGroupID)!
        fileURL = container.appendingPathComponent("decisions.json")
        load()
    }

    func add(_ decision: CallDecision) {
        decisions.insert(decision, at: 0)
        save()
    }

    /// Owner correction from the log: moves the number to the matching list
    /// and reloads the extension so future calls honor it.
    func correct(_ decision: CallDecision, to corrected: Decision) {
        guard let index = decisions.firstIndex(of: decision) else { return }
        decisions[index].correctedTo = corrected

        switch corrected {
        case .allow:
            var allow = SharedStore.allowList
            if !allow.contains(decision.number) { allow.append(decision.number) }
            SharedStore.allowList = allow
            SharedStore.blockList.removeValue(forKey: decision.number)
            SharedStore.labelList.removeValue(forKey: decision.number)
        case .block:
            SharedStore.blockList[decision.number] = "Blocked by owner"
            SharedStore.allowList.removeAll { $0 == decision.number }
        case .label:
            SharedStore.labelList[decision.number] = "Likely Spam"
            SharedStore.allowList.removeAll { $0 == decision.number }
        }

        save()
        BlockListManager.reloadExtension()
    }

    // MARK: Stats

    struct WeeklyStats {
        var allowed = 0
        var labeled = 0
        var blocked = 0
    }

    func statsForCurrentWeek() -> WeeklyStats {
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: .now)!
        var stats = WeeklyStats()
        for d in decisions where d.timestamp >= weekAgo {
            switch d.correctedTo ?? d.decision {
            case .allow: stats.allowed += 1
            case .label: stats.labeled += 1
            case .block: stats.blocked += 1
            }
        }
        return stats
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decisions = (try? decoder.decode([CallDecision].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(decisions) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
