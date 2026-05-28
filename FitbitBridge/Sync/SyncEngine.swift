import Foundation
import os

struct SyncSummary: Identifiable {
    let id = UUID()
    let metric: SyncEngine.Metric
    let fetched: Int
    let written: Int
    let skipped: Int
    let error: String?
}

@MainActor
@Observable
final class SyncEngine {
    static let shared = SyncEngine()

    enum Metric: String, CaseIterable, Identifiable, Codable {
        case steps
        case heartRate
        case sleep

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .steps: return "Steps"
            case .heartRate: return "Heart Rate"
            case .sleep: return "Sleep"
            }
        }
    }

    private let logger = Logger(subsystem: Config.loggerSubsystem, category: "Sync")
    private let healthClient = GoogleHealthClient.shared
    private let writer = HealthKitWriter.shared

    private(set) var isSyncing: Bool = false
    private(set) var lastSummary: [SyncSummary] = []
    private(set) var lastError: String?

    private init() {}

    // MARK: - Per-metric last sync timestamps

    func lastSyncDate(for metric: Metric) -> Date? {
        UserDefaults.standard.object(forKey: "lastSyncDate.\(metric.rawValue)") as? Date
    }

    private func setLastSyncDate(_ date: Date, for metric: Metric) {
        UserDefaults.standard.set(date, forKey: "lastSyncDate.\(metric.rawValue)")
    }

    /// The most recent successful per-metric sync (used as the global "last synced" indicator).
    var lastSyncDate: Date? {
        Metric.allCases.compactMap { lastSyncDate(for: $0) }.max()
    }

    func resetAllLastSyncDates() {
        for metric in Metric.allCases {
            UserDefaults.standard.removeObject(forKey: "lastSyncDate.\(metric.rawValue)")
        }
        lastSummary = []
        lastError = nil
    }

    // MARK: - Enabled metrics

    var enabledMetrics: Set<Metric> {
        get {
            if let data = UserDefaults.standard.data(forKey: "enabledMetrics"),
               let raw = try? JSONDecoder().decode([String].self, from: data) {
                return Set(raw.compactMap(Metric.init(rawValue:)))
            }
            return Set(Metric.allCases)
        }
        set {
            let raw = newValue.map(\.rawValue)
            if let data = try? JSONEncoder().encode(raw) {
                UserDefaults.standard.set(data, forKey: "enabledMetrics")
            }
        }
    }

    // MARK: - Sync

    @discardableResult
    func runSync() async throws -> [SyncSummary] {
        guard !isSyncing else { return lastSummary }
        isSyncing = true
        defer { isSyncing = false }

        let startedAt = Date()
        let until = Date()
        let enabled = enabledMetrics
        let defaultStart = until.addingTimeInterval(-7 * 24 * 3600)

        logger.info("Sync starting; metrics=\(enabled.map(\.rawValue).joined(separator: ","), privacy: .public)")

        var summaries: [SyncSummary] = []
        for metric in Metric.allCases where enabled.contains(metric) {
            let since = lastSyncDate(for: metric) ?? defaultStart
            let summary = await runMetric(metric, since: since, until: until)
            summaries.append(summary)
            if summary.error == nil {
                setLastSyncDate(until, for: metric)
            }
        }

        lastSummary = summaries
        lastError = summaries.compactMap(\.error).first
        SyncHistory.shared.record(startedAt: startedAt, summaries: summaries)
        return summaries
    }

    private func runMetric(_ metric: Metric, since: Date, until: Date) async -> SyncSummary {
        do {
            let fetched: Int
            let written: Int
            switch metric {
            case .steps:
                let points = try await healthClient.fetchSteps(since: since, until: until)
                fetched = points.count
                written = try await writer.writeSteps(points)
            case .heartRate:
                let points = try await healthClient.fetchHeartRate(since: since, until: until)
                fetched = points.count
                written = try await writer.writeHeartRate(points)
            case .sleep:
                let sessions = try await healthClient.fetchSleep(since: since, until: until)
                fetched = sessions.count
                written = try await writer.writeSleep(sessions)
            }
            return SyncSummary(metric: metric, fetched: fetched, written: written, skipped: max(0, fetched - written), error: nil)
        } catch {
            logger.error("Metric \(metric.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return SyncSummary(metric: metric, fetched: 0, written: 0, skipped: 0, error: error.localizedDescription)
        }
    }
}
