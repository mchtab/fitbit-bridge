# Fitbit Bridge

A native iOS app that syncs Fitbit data into Apple Health via the **Google Health API** (where Fitbit syncs your data as of the 2024 transition). No third-party SDKs — Swift, SwiftUI, HealthKit, `URLSession`, and `ASWebAuthenticationSession`.

![Fitbit Bridge icon](FitbitBridge/Assets.xcassets/AppIcon.appiconset/AppIcon.png)

## What it does

- Pulls **steps, heart rate, and sleep** from the Google Health API
- Writes them into **Apple Health** with stable, deterministic deduplication (`HKMetadataKeyExternalUUID` keyed on a SHA256 of source + interval + value)
- Per-metric "last synced" timestamps so a failure on one metric doesn't reset the others
- Background refresh every ~4 hours via `BGTaskScheduler`
- OAuth 2.0 + **PKCE** — no client secret in the app
- Sync history (last 10 runs) and a "delete all data this app wrote" button in Settings

## Requirements

- Xcode 16+
- An Apple Developer account (free works)
- A Google Cloud project with the Google Health API enabled
- A real iOS device — HealthKit doesn't fully work on the Simulator

## Setup

### 1. Google Cloud

1. Create a project at [console.cloud.google.com](https://console.cloud.google.com)
2. Enable the **Google Health API**
3. Configure the OAuth consent screen (User type: **External**, status: **Testing**)
4. Add yourself as a test user (the Google account that owns your Fitbit)
5. Add scopes:
   - `googlehealth.activity_and_fitness.readonly`
   - `googlehealth.sleep.readonly`
   - `googlehealth.health_metrics_and_measurements.readonly`
6. Create an **iOS OAuth Client ID** (no client secret — uses PKCE). The bundle ID you enter here must match the one you use in Xcode.

You'll get a Client ID like `1234567890-abc123.apps.googleusercontent.com`.

> While in Testing mode, refresh tokens expire after 7 days. Click **Publish app** on the consent screen for long-lived tokens (still gated to 100 users until you submit for review).

### 2. Generate the Xcode project

```bash
brew install xcodegen
xcodegen generate
open FitbitBridge.xcodeproj
```

The `.xcodeproj` is gitignored — `project.yml` is the source of truth.

### 3. Fill in your values

**`FitbitBridge/Config.swift`** — your Google client ID + redirect scheme:

```swift
static let googleClientID = "YOUR_CLIENT_ID.apps.googleusercontent.com"
static let oauthRedirectScheme = "com.googleusercontent.apps.YOUR_CLIENT_ID"
```

The redirect scheme is the reverse-DNS form of your client ID (without the trailing `.apps.googleusercontent.com`).

**`project.yml`** — bundle ID, OAuth URL scheme, and the background-task identifier. Search for `com.example.fitbitbridge` and `YOUR_CLIENT_ID` and replace. Then re-run `xcodegen generate`.

If you change the bundle ID, also update `Config.swift`'s `backgroundTaskIdentifier` and `loggerSubsystem` to match — these need to line up with `BGTaskSchedulerPermittedIdentifiers` in `project.yml`.

**Xcode → Signing & Capabilities** — select your Apple development team.

### 4. Run

Plug in your iPhone, hit ⌘R. The onboarding flow walks you through Google sign-in → HealthKit permissions → first sync.

## Avoid the sync loop

If the Fitbit iOS app also reads from Apple Health, you'll round-trip your own data: the bridge writes Fitbit → Apple Health, the Fitbit app reads Apple Health, sends it back to Fitbit, double-counts upstream. Apple Health is protected by the bridge's dedup keys but Fitbit isn't.

**Fix:** Settings → Privacy & Security → Health → Data Access & Devices → **Fitbit** → turn **off read access** for every metric the bridge writes (Steps, Heart Rate, Sleep). Turn off write access too if it's on, so Fitbit doesn't write to Apple Health under its own source bundle (the bridge can't dedup against that).

## Architecture

See [CLAUDE.md](CLAUDE.md) for the architecture notes. Quick map:

```
FitbitBridge/
  App/                  entry point + BGTaskScheduler registration
  Auth/                 GoogleAuthManager (PKCE) + Keychain TokenStore
  Networking/           GoogleHealthClient (actor) + Codable models
  HealthKit/            HealthKitManager (permissions) + HealthKitWriter (actor, dedup, delete)
  Sync/                 SyncEngine, SyncHistory, BackgroundSync, SyncError
  UI/                   ContentView, SettingsView, OnboardingView, HistoryView
  Assets.xcassets/      app icon + accent color
```

## License

MIT — see [LICENSE](LICENSE) if you add one. Free to fork, modify, and ship.
