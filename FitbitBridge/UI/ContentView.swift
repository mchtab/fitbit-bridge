import SwiftUI

struct ContentView: View {
    @Environment(GoogleAuthManager.self) private var auth
    @Environment(HealthKitManager.self) private var health
    @State private var syncEngine = SyncEngine.shared

    @State private var showingSettings = false
    @State private var showingOnboarding = false
    @State private var inlineError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    statusCard
                    syncCard
                    if !syncEngine.lastSummary.isEmpty {
                        summaryCard
                    }
                    if let inlineError {
                        Text(inlineError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("Error: \(inlineError)")
                    }
                }
                .padding()
            }
            .navigationTitle("Fitbit Bridge")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .accessibilityLabel("Settings")
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
                    .environment(auth)
                    .environment(health)
            }
            .fullScreenCover(isPresented: $showingOnboarding) {
                OnboardingView()
                    .environment(auth)
                    .environment(health)
            }
            .task {
                health.refreshAuthorizationState()
                let completed = UserDefaults.standard.bool(forKey: "completedOnboarding")
                if !completed && (!auth.isSignedIn || !health.isAuthorized) {
                    showingOnboarding = true
                }
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connection")
                .font(.headline)

            HStack {
                Image(systemName: auth.isSignedIn ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(auth.isSignedIn ? .green : .secondary)
                    .accessibilityHidden(true)
                Text(auth.isSignedIn ? "Google connected" : "Google not connected")
                    .font(.body)
                Spacer()
                if !auth.isSignedIn {
                    Button("Sign in") {
                        Task { await signIn() }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Sign in with Google")
                }
            }
            .accessibilityElement(children: .combine)

            HStack {
                Image(systemName: health.isAuthorized ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(health.isAuthorized ? .green : .secondary)
                    .accessibilityHidden(true)
                Text(health.isAuthorized ? "HealthKit authorized" : "HealthKit not authorized")
                    .font(.body)
                Spacer()
                if !health.isAuthorized {
                    Button("Allow") {
                        Task { await authorizeHealth() }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Grant HealthKit access")
                }
            }
            .accessibilityElement(children: .combine)

            Divider()
                .accessibilityHidden(true)

            if let last = syncEngine.lastSyncDate {
                Label("Last sync \(last.formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Label("No sync yet", systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
    }

    private var syncCard: some View {
        Button {
            Task { await runSync() }
        } label: {
            HStack {
                if syncEngine.isSyncing {
                    ProgressView()
                        .padding(.trailing, 6)
                }
                Text(syncEngine.isSyncing ? "Syncing…" : "Sync now")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!auth.isSignedIn || !health.isAuthorized || syncEngine.isSyncing)
        .accessibilityLabel(syncEngine.isSyncing ? "Sync in progress" : "Sync now")
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Last run")
                .font(.headline)
            ForEach(syncEngine.lastSummary) { row in
                HStack {
                    Text(row.metric.displayName)
                        .font(.subheadline)
                    Spacer()
                    if let err = row.error {
                        Text("error")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityLabel("Error: \(err)")
                    } else {
                        Text("\(row.written) new · \(row.skipped) dup")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
    }

    // MARK: Actions

    private func signIn() async {
        inlineError = nil
        do {
            try await auth.signIn()
            if !health.isAuthorized {
                try? await health.requestAuthorization()
            }
        } catch {
            inlineError = error.localizedDescription
        }
    }

    private func authorizeHealth() async {
        inlineError = nil
        do {
            try await health.requestAuthorization()
        } catch {
            inlineError = error.localizedDescription
        }
    }

    private func runSync() async {
        inlineError = nil
        do {
            let summaries = try await syncEngine.runSync()
            if let firstError = summaries.compactMap(\.error).first {
                inlineError = firstError
            } else {
                BackgroundSync.schedule()
            }
        } catch {
            inlineError = error.localizedDescription
        }
    }
}

#Preview {
    ContentView()
        .environment(GoogleAuthManager.shared)
        .environment(HealthKitManager.shared)
}
