import Foundation

struct SyncRun: Codable, Identifiable {
    let id: UUID
    let startedAt: Date
    let endedAt: Date
    let entries: [Entry]

    struct Entry: Codable, Identifiable {
        let id: UUID
        let metric: String
        let fetched: Int
        let written: Int
        let skipped: Int
        let error: String?
    }
}

@MainActor
@Observable
final class SyncHistory {
    static let shared = SyncHistory()

    private let key = "syncHistory"
    private let limit = 10

    private(set) var runs: [SyncRun] = []

    private init() {
        load()
    }

    func record(startedAt: Date, summaries: [SyncSummary]) {
        let entries = summaries.map { summary in
            SyncRun.Entry(
                id: UUID(),
                metric: summary.metric.rawValue,
                fetched: summary.fetched,
                written: summary.written,
                skipped: summary.skipped,
                error: summary.error
            )
        }
        let run = SyncRun(id: UUID(), startedAt: startedAt, endedAt: Date(), entries: entries)
        var updated = [run] + runs
        if updated.count > limit { updated = Array(updated.prefix(limit)) }
        runs = updated
        save()
    }

    func clear() {
        runs = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(runs) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key) else { return }
        runs = (try? JSONDecoder().decode([SyncRun].self, from: data)) ?? []
    }
}
