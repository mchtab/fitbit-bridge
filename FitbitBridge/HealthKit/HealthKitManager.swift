import Foundation
import HealthKit
import os

@MainActor
@Observable
final class HealthKitManager {
    static let shared = HealthKitManager()

    private let logger = Logger(subsystem: Config.loggerSubsystem, category: "HealthKit")
    let store = HKHealthStore()

    private(set) var isAuthorized: Bool = false
    private(set) var lastError: String?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    nonisolated static var writeTypes: Set<HKSampleType> {
        var types = Set<HKSampleType>()
        if let t = HKObjectType.quantityType(forIdentifier: .stepCount) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .heartRate) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .bodyMass) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .bodyFatPercentage) { types.insert(t) }
        if let t = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(t) }
        return types
    }

    nonisolated static var readTypes: Set<HKObjectType> {
        var set = Set<HKObjectType>()
        for type in writeTypes { set.insert(type) }
        return set
    }

    private init() {}

    func requestAuthorization() async throws {
        guard isAvailable else {
            lastError = SyncError.healthKitUnavailable.localizedDescription
            throw SyncError.healthKitUnavailable
        }
        do {
            try await store.requestAuthorization(toShare: Self.writeTypes, read: Self.readTypes)
            refreshAuthorizationState()
            lastError = nil
            logger.info("HealthKit authorization requested; authorized=\(self.isAuthorized, privacy: .public)")
        } catch {
            lastError = error.localizedDescription
            logger.error("HealthKit authorization failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    func refreshAuthorizationState() {
        guard isAvailable else {
            isAuthorized = false
            return
        }
        isAuthorized = Self.writeTypes.allSatisfy {
            store.authorizationStatus(for: $0) == .sharingAuthorized
        }
    }
}
