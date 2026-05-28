import Foundation
import BackgroundTasks
import os

enum BackgroundSync {
    private static let logger = Logger(subsystem: Config.loggerSubsystem, category: "BackgroundSync")

    static func register() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Config.backgroundTaskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(task: refreshTask)
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: Config.backgroundTaskIdentifier)
        request.earliestBeginDate = Date().addingTimeInterval(4 * 3600)
        do {
            try BGTaskScheduler.shared.submit(request)
            logger.info("Scheduled next background refresh after \(request.earliestBeginDate?.description ?? "?", privacy: .public)")
        } catch {
            logger.error("Failed to schedule background refresh: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func handle(task: BGAppRefreshTask) {
        let syncTask = Task { @MainActor in
            do {
                let summaries = try await SyncEngine.shared.runSync()
                let success = summaries.allSatisfy { $0.error == nil }
                schedule()
                task.setTaskCompleted(success: success)
            } catch {
                logger.error("Background sync failed: \(error.localizedDescription, privacy: .public)")
                schedule()
                task.setTaskCompleted(success: false)
            }
        }
        task.expirationHandler = {
            syncTask.cancel()
        }
    }
}
