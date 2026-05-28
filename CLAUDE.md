# Fitbit Health Bridge

iOS app that syncs Fitbit data (via Google Health API) into Apple HealthKit.

## Architecture

- **Language**: Swift 5.10+, SwiftUI
- **Min iOS**: 17.0
- **No external dependencies** unless absolutely necessary. Prefer native frameworks.
- **Auth**: Google OAuth 2.0 via `ASWebAuthenticationSession` with PKCE (iOS OAuth client, no client secret)
- **Storage**: Keychain for tokens (`Security` framework), `UserDefaults` for non-secret state like `lastSyncDate`
- **Background sync**: `BGTaskScheduler` with `BGAppRefreshTask`
- **HealthKit writes**: `HKHealthStore.save()` with proper deduplication via `HKMetadataKeyExternalUUID`

## Google Health API essentials

- Base URL: `https://health.googleapis.com/v4`
- All requests need `Authorization: Bearer <access_token>` and `Accept: application/json`
- OAuth endpoints:
  - Auth: `https://accounts.google.com/o/oauth2/v2/auth`
  - Token: `https://oauth2.googleapis.com/token`
- Scopes used:
  - `https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly`
  - `https://www.googleapis.com/auth/googlehealth.sleep.readonly`
  - `https://www.googleapis.com/auth/googlehealth.health_metrics_and_measurements.readonly`

### Endpoints we use

**Identity** (call after first auth, store both IDs):
```
GET /users/me/identity
```

**List data points** (intraday/raw):
```
GET /users/me/dataTypes/{type}/dataPoints?filter=...
```

**Daily roll-up** (one number per day — best for daily totals):
```
POST /users/me/dataTypes/{type}/dataPoints:dailyRollUp
Body: { "range": { "start": {...civil time...}, "end": {...} }, "windowSizeDays": 1 }
```

**Reconcile** (deduplicated stream across devices — preferred for sleep):
```
GET /users/me/dataTypes/{type}/dataPoints:reconcile?dataSourceFamily=users/me/dataSourceFamilies/google-wearables
```

### Data type naming gotcha

- In URL path: kebab-case (`body-fat`, `heart-rate`)
- In filter strings: snake_case (`body_fat`, `heart_rate`)

### Response shape (steps example)

```json
{
  "dataPoints": [
    {
      "dataSource": {
        "recordingMethod": "PASSIVELY_MEASURED",
        "device": { "displayName": "Charge 6" },
        "platform": "FITBIT"
      },
      "steps": {
        "interval": {
          "startTime": "2026-03-04T07:05:00Z",
          "endTime": "2026-03-04T07:06:00Z"
        },
        "count": "40"
      }
    }
  ],
  "nextPageToken": "..."
}
```

Note: `count` is a **string**, not a number. Decode accordingly.

## HealthKit mapping

| Google Health type | HealthKit type |
|---|---|
| `steps` | `HKQuantityTypeIdentifier.stepCount` |
| `distance` | `.distanceWalkingRunning` |
| `calories` | `.activeEnergyBurned` |
| `heart-rate` | `.heartRate` |
| `sleep` | `HKCategoryTypeIdentifier.sleepAnalysis` (map stage types: AWAKE→.awake, LIGHT→.asleepCore, DEEP→.asleepDeep, REM→.asleepREM) |
| `weight` | `.bodyMass` |
| `body-fat` | `.bodyFatPercentage` |

## Deduplication

When writing to HealthKit, set `metadata[HKMetadataKeyExternalUUID]` to a stable hash of `dataSource + startTime + endTime`. Before writing a batch, query HealthKit for existing samples with matching external UUIDs and skip them.

## Conventions

- One Swift file per responsibility — don't bundle.
- All network calls via a single `GoogleHealthClient` actor.
- All HealthKit writes via a single `HealthKitWriter` actor.
- Errors: throw typed errors (`enum SyncError: Error`), no silent failures, log to console with `os.Logger`.
- UI is minimal: connection status, last sync time, "Sync now" button, per-metric toggles.

## Build/run

- `brew install xcodegen && xcodegen generate`
- Open `FitbitBridge.xcodeproj` in Xcode
- Set the team in Signing & Capabilities
- HealthKit + Background Modes (fetch, processing) capabilities are wired in by `project.yml`
- Run on a real device (HealthKit is limited on the Simulator)

## Setup placeholders

These need to be replaced before the app will work — see `README.md` for the full setup.

- `FitbitBridge/Config.swift`: `googleClientID`, `oauthRedirectScheme`
- `project.yml`: `PRODUCT_BUNDLE_IDENTIFIER`, the `CFBundleURLSchemes` entry, and `BGTaskSchedulerPermittedIdentifiers`
- Xcode → Signing & Capabilities → set your development team
