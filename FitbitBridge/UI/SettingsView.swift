import SwiftUI

struct SettingsView: View {
    @Environment(GoogleAuthManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var syncEngine = SyncEngine.shared
    @State private var enabled: Set<SyncEngine.Metric> = []
    @State private var showingSignOutConfirm = false
    @State private var showingDeleteConfirm = false
    @State private var debugRunning = false
    @State private var debugMessage: String?
    @State private var deleteRunning = false
    @State private var deleteMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Metrics") {
                    ForEach(SyncEngine.Metric.allCases) { metric in
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(metric.displayName, isOn: binding(for: metric))
                                .frame(minHeight: 44)
                                .accessibilityLabel("Sync \(metric.displayName)")
                            if let last = syncEngine.lastSyncDate(for: metric) {
                                Text("Last synced \(last.formatted(.relative(presentation: .named)))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Not synced yet")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Account") {
                    if let legacy = auth.legacyUserId {
                        LabeledContent("Legacy user ID") {
                            Text(legacy)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    if let healthId = auth.healthUserId {
                        LabeledContent("Health user ID") {
                            Text(healthId)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    Button(role: .destructive) {
                        showingSignOutConfirm = true
                    } label: {
                        Text("Sign out")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityLabel("Sign out of Google")
                }

                Section("History") {
                    NavigationLink {
                        HistoryView()
                    } label: {
                        Label("Sync history", systemImage: "clock.arrow.circlepath")
                            .frame(minHeight: 44)
                    }
                    .accessibilityLabel("Open sync history")
                }

                Section("Data") {
                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        HStack {
                            Text("Delete all data written by this app")
                            if deleteRunning {
                                Spacer()
                                ProgressView()
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .disabled(deleteRunning)
                    .accessibilityLabel("Delete all FitbitBridge data from HealthKit")
                    if let deleteMessage {
                        Text(deleteMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Debug") {
                    Button {
                        Task { await runDebug() }
                    } label: {
                        HStack {
                            Text("Simulate background sync")
                            if debugRunning {
                                Spacer()
                                ProgressView()
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .disabled(debugRunning)
                    .accessibilityLabel("Run a background-style sync now")
                    if let debugMessage {
                        Text(debugMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .confirmationDialog(
                "Sign out of Google?",
                isPresented: $showingSignOutConfirm,
                titleVisibility: .visible
            ) {
                Button("Sign out", role: .destructive) {
                    Task {
                        await auth.signOut()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You'll need to sign in again to resume syncing.")
            }
            .confirmationDialog(
                "Delete all FitbitBridge data from HealthKit?",
                isPresented: $showingDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    Task { await runDelete() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes every HealthKit sample this app wrote and clears the last-sync timestamps. Data from other sources is untouched.")
            }
            .onAppear {
                enabled = syncEngine.enabledMetrics
            }
        }
    }

    private func binding(for metric: SyncEngine.Metric) -> Binding<Bool> {
        Binding(
            get: { enabled.contains(metric) },
            set: { isOn in
                if isOn { enabled.insert(metric) } else { enabled.remove(metric) }
                syncEngine.enabledMetrics = enabled
            }
        )
    }

    private func runDebug() async {
        debugRunning = true
        defer { debugRunning = false }
        do {
            let summaries = try await syncEngine.runSync()
            let total = summaries.reduce(0) { $0 + $1.written }
            debugMessage = "Wrote \(total) new samples across \(summaries.count) metrics."
        } catch {
            debugMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func runDelete() async {
        deleteRunning = true
        defer { deleteRunning = false }
        do {
            let deleted = try await HealthKitWriter.shared.deleteAllWritten()
            syncEngine.resetAllLastSyncDates()
            SyncHistory.shared.clear()
            deleteMessage = "Deleted \(deleted) samples. Last-sync state reset."
        } catch {
            deleteMessage = "Error: \(error.localizedDescription)"
        }
    }
}

#Preview {
    SettingsView()
        .environment(GoogleAuthManager.shared)
}
