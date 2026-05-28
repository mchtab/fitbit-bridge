import SwiftUI

@main
struct FitbitBridgeApp: App {
    @State private var authManager = GoogleAuthManager.shared
    @State private var healthManager = HealthKitManager.shared

    init() {
        BackgroundSync.register()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(authManager)
                .environment(healthManager)
        }
    }
}
