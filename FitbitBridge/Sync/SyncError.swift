import Foundation

enum SyncError: LocalizedError {
    case notSignedIn
    case refreshTokenMissing
    case invalidURL
    case oauthFailed(String)
    case oauthMissingCode
    case tokenExchangeFailed(String)
    case requestFailed(String, String)
    case decodingFailed(String)
    case healthKitUnavailable
    case healthKitAuthorizationDenied
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Not signed in to Google."
        case .refreshTokenMissing: return "Refresh token missing — please sign in again."
        case .invalidURL: return "Invalid URL."
        case .oauthFailed(let m): return "OAuth failed: \(m)"
        case .oauthMissingCode: return "OAuth callback did not include an authorization code."
        case .tokenExchangeFailed(let m): return "Token exchange failed: \(m)"
        case .requestFailed(let endpoint, let m): return "Request \(endpoint) failed: \(m)"
        case .decodingFailed(let m): return "Failed to decode response: \(m)"
        case .healthKitUnavailable: return "HealthKit is unavailable on this device."
        case .healthKitAuthorizationDenied: return "HealthKit authorization was denied."
        case .unknown(let m): return m
        }
    }
}
