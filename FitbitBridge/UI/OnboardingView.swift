import SwiftUI

struct OnboardingView: View {
    @Environment(GoogleAuthManager.self) private var auth
    @Environment(HealthKitManager.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var syncing = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                header

                VStack(spacing: 16) {
                    OnboardingStepRow(
                        number: 1,
                        title: "Sign in to Google",
                        description: "We'll read your Fitbit data through the Google Health API.",
                        state: stepState(stepIndex: 0),
                        actionLabel: "Sign in"
                    ) {
                        Task { await signIn() }
                    }

                    OnboardingStepRow(
                        number: 2,
                        title: "Allow HealthKit",
                        description: "We need write access to add steps, heart rate, and sleep to Apple Health.",
                        state: stepState(stepIndex: 1),
                        actionLabel: "Allow"
                    ) {
                        Task { await authorize() }
                    }

                    OnboardingStepRow(
                        number: 3,
                        title: "Run your first sync",
                        description: "We'll pull the last 7 days of Fitbit data into Apple Health.",
                        state: stepState(stepIndex: 2),
                        actionLabel: syncing ? "Syncing…" : "Sync now"
                    ) {
                        Task { await firstSync() }
                    }
                }

                if let error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .accessibilityLabel("Error: \(error)")
                }

                Spacer()
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Skip") { finish() }
                        .frame(minHeight: 44)
                        .accessibilityLabel("Skip onboarding")
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "heart.text.square.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Welcome to Fitbit Bridge")
                .font(.title2)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
            Text("Three quick steps to start syncing.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    fileprivate func stepState(stepIndex: Int) -> OnboardingStepState {
        switch stepIndex {
        case 0:
            return auth.isSignedIn ? .completed : .current
        case 1:
            if !auth.isSignedIn { return .pending }
            return health.isAuthorized ? .completed : .current
        case 2:
            if !auth.isSignedIn || !health.isAuthorized { return .pending }
            return .current
        default:
            return .pending
        }
    }

    // MARK: Actions

    private func signIn() async {
        error = nil
        do {
            try await auth.signIn()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func authorize() async {
        error = nil
        do {
            try await health.requestAuthorization()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func firstSync() async {
        error = nil
        syncing = true
        defer { syncing = false }
        do {
            let summaries = try await SyncEngine.shared.runSync()
            if let firstError = summaries.compactMap(\.error).first {
                self.error = firstError
            } else {
                BackgroundSync.schedule()
                finish()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: "completedOnboarding")
        dismiss()
    }
}

fileprivate enum OnboardingStepState {
    case completed
    case current
    case pending
}

private struct OnboardingStepRow: View {
    let number: Int
    let title: String
    let description: String
    let state: OnboardingStepState
    let actionLabel: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            badge
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(state == .pending ? .secondary : .primary)
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if state == .current {
                    Button(actionLabel, action: action)
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                        .padding(.top, 6)
                        .accessibilityLabel(actionLabel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding()
        .background(Color(.systemGray6), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number): \(title). \(accessibilitySuffix)")
    }

    private var accessibilitySuffix: String {
        switch state {
        case .completed: return "Completed."
        case .current: return "Current step."
        case .pending: return "Locked."
        }
    }

    private var badge: some View {
        ZStack {
            Circle()
                .fill(fill)
                .frame(width: 32, height: 32)
            switch state {
            case .completed:
                Image(systemName: "checkmark")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
            case .current:
                Text("\(number)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
            case .pending:
                Text("\(number)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var fill: Color {
        switch state {
        case .completed: return .green
        case .current: return .accentColor
        case .pending: return Color(.systemGray5)
        }
    }
}

#Preview {
    OnboardingView()
        .environment(GoogleAuthManager.shared)
        .environment(HealthKitManager.shared)
}
