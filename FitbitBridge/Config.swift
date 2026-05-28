import Foundation

enum Config {
    /// OAuth Client ID from Google Cloud Console.
    /// https://console.developers.google.com/apis/credentials
    static let googleClientID = "YOUR_CLIENT_ID.apps.googleusercontent.com"

    /// Reverse-DNS form of the client ID (without ".apps.googleusercontent.com").
    /// Example: client ID "1234-abc.apps.googleusercontent.com"
    ///       → scheme "com.googleusercontent.apps.1234-abc".
    /// Must also be added to project.yml under CFBundleURLSchemes.
    static let oauthRedirectScheme = "com.googleusercontent.apps.YOUR_CLIENT_ID"

    static var oauthRedirectURI: String { "\(oauthRedirectScheme):/oauth2redirect" }

    static let scopes: [String] = [
        "https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly",
        "https://www.googleapis.com/auth/googlehealth.sleep.readonly",
        "https://www.googleapis.com/auth/googlehealth.health_metrics_and_measurements.readonly"
    ]

    /// Must match BGTaskSchedulerPermittedIdentifiers in project.yml. Conventionally `<bundleID>.refresh`.
    static let backgroundTaskIdentifier = "com.example.fitbitbridge.refresh"

    /// os.Logger subsystem. Conventionally your bundle ID.
    static let loggerSubsystem = "com.example.fitbitbridge"
}
