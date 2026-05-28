import SwiftUI

struct HistoryView: View {
    @State private var history = SyncHistory.shared

    var body: some View {
        Group {
            if history.runs.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(history.runs) { run in
                        Section {
                            ForEach(run.entries) { entry in
                                HStack {
                                    Text(entry.metric.capitalized)
                                        .font(.subheadline)
                                    Spacer()
                                    if let err = entry.error {
                                        Text("error")
                                            .font(.subheadline)
                                            .foregroundStyle(.red)
                                            .accessibilityLabel("Error: \(err)")
                                    } else {
                                        Text("\(entry.written) new · \(entry.skipped) dup")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                        } header: {
                            HStack {
                                Text(run.startedAt.formatted(date: .abbreviated, time: .shortened))
                                Spacer()
                                Text(run.startedAt.formatted(.relative(presentation: .named)))
                                    .foregroundStyle(.secondary)
                            }
                            .font(.caption)
                            .textCase(nil)
                        }
                    }
                }
            }
        }
        .navigationTitle("Sync History")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("No sync runs yet")
                .font(.headline)
            Text("Run a sync from the main screen to see results here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    NavigationStack {
        HistoryView()
    }
}
