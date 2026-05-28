import Foundation
import HealthKit
import CryptoKit
import os

actor HealthKitWriter {
    static let shared = HealthKitWriter()

    private let logger = Logger(subsystem: Config.loggerSubsystem, category: "HealthKitWriter")
    private let store = HKHealthStore()

    // MARK: - Steps

    func writeSteps(_ points: [StepDataPoint]) async throws -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return 0 }
        var samples: [HKQuantitySample] = []
        for point in points where point.count > 0 && point.end > point.start {
            let uuid = stableExternalUUID(parts: ["steps", iso(point.start), iso(point.end), "\(point.count)"])
            let quantity = HKQuantity(unit: .count(), doubleValue: Double(point.count))
            let metadata = baseMetadata(uuid: uuid, device: point.device)
            samples.append(HKQuantitySample(
                type: type,
                quantity: quantity,
                start: point.start,
                end: point.end,
                metadata: metadata
            ))
        }
        return try await save(samples: samples, type: type)
    }

    // MARK: - Heart rate

    func writeHeartRate(_ points: [HeartRatePoint]) async throws -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return 0 }
        let unit = HKUnit.count().unitDivided(by: .minute())
        var samples: [HKQuantitySample] = []
        for point in points where point.bpm > 0 {
            let uuid = stableExternalUUID(parts: ["heartRate", iso(point.time), "\(point.bpm)"])
            let metadata = baseMetadata(uuid: uuid, device: point.device)
            let quantity = HKQuantity(unit: unit, doubleValue: point.bpm)
            samples.append(HKQuantitySample(
                type: type,
                quantity: quantity,
                start: point.time,
                end: point.time,
                metadata: metadata
            ))
        }
        return try await save(samples: samples, type: type)
    }

    // MARK: - Sleep

    func writeSleep(_ sessions: [SleepSession]) async throws -> Int {
        guard let type = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return 0 }
        var samples: [HKCategorySample] = []
        for session in sessions {
            for stage in session.stages where stage.end > stage.start {
                let value: HKCategoryValueSleepAnalysis
                switch stage.kind {
                case .awake: value = .awake
                case .light: value = .asleepCore
                case .deep: value = .asleepDeep
                case .rem: value = .asleepREM
                case .unknown: value = .asleepUnspecified
                }
                let uuid = stableExternalUUID(parts: ["sleep", iso(stage.start), iso(stage.end), stage.kind.rawValue])
                let metadata = baseMetadata(uuid: uuid, device: session.device)
                samples.append(HKCategorySample(
                    type: type,
                    value: value.rawValue,
                    start: stage.start,
                    end: stage.end,
                    metadata: metadata
                ))
            }
        }
        return try await save(samples: samples, type: type)
    }

    // MARK: - Delete all data written by this app

    func deleteAllWritten() async throws -> Int {
        let source = HKSource.default()
        let predicate = HKQuery.predicateForObjects(from: [source])
        var total = 0
        for type in HealthKitManager.writeTypes {
            let samples = try await query(type: type, predicate: predicate)
            guard !samples.isEmpty else { continue }
            try await store.delete(samples)
            total += samples.count
            logger.info("Deleted \(samples.count) samples of \(type.identifier, privacy: .public)")
        }
        return total
    }

    // MARK: - Save with dedup

    private func save<T: HKSample>(samples: [T], type: HKSampleType) async throws -> Int {
        guard !samples.isEmpty else { return 0 }
        let existing = try await existingExternalUUIDs(for: type, samples: samples)
        let toWrite = samples.filter {
            guard let uuid = $0.metadata?[HKMetadataKeyExternalUUID] as? String else { return true }
            return !existing.contains(uuid)
        }
        guard !toWrite.isEmpty else {
            logger.info("All \(samples.count) samples for \(type.identifier, privacy: .public) already in HealthKit")
            return 0
        }
        try await store.save(toWrite)
        logger.info("Wrote \(toWrite.count) samples for \(type.identifier, privacy: .public); skipped \(samples.count - toWrite.count) duplicates")
        return toWrite.count
    }

    private func existingExternalUUIDs<T: HKSample>(for type: HKSampleType, samples: [T]) async throws -> Set<String> {
        let starts = samples.map(\.startDate)
        let ends = samples.map(\.endDate)
        guard let minStart = starts.min(), let maxEnd = ends.max() else { return [] }

        let datePredicate = HKQuery.predicateForSamples(withStart: minStart, end: maxEnd, options: [])
        let metaPredicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [datePredicate, metaPredicate])
        let samples = try await query(type: type, predicate: predicate)
        var ids = Set<String>()
        for sample in samples {
            if let uuid = sample.metadata?[HKMetadataKeyExternalUUID] as? String {
                ids.insert(uuid)
            }
        }
        return ids
    }

    private func query(type: HKSampleType, predicate: NSPredicate) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HKSample], Error>) in
            let q = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, results, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: results ?? [])
                }
            }
            store.execute(q)
        }
    }

    // MARK: - Helpers

    private func baseMetadata(uuid: String, device: String?) -> [String: Any] {
        var meta: [String: Any] = [
            HKMetadataKeyExternalUUID: uuid,
            HKMetadataKeyWasUserEntered: false
        ]
        if let device, !device.isEmpty {
            meta["FitbitBridgeSource"] = device
        }
        return meta
    }

    private func stableExternalUUID(parts: [String]) -> String {
        let joined = parts.joined(separator: "-")
        let hash = SHA256.hash(data: Data(joined.utf8))
        let bytes = Array(hash.prefix(16))
        let uuid: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: uuid).uuidString
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
