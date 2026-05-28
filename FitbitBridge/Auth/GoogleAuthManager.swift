import Foundation
import AuthenticationServices
import CryptoKit
import UIKit
import os

@MainActor
@Observable
final class GoogleAuthManager: NSObject {
    static let shared = GoogleAuthManager()

    private let logger = Logger(subsystem: Config.loggerSubsystem, category: "Auth")
    private let presentationProvider = AuthPresentationProvider()
    private let tokenStore = TokenStore.shared

    private(set) var isSignedIn: Bool = false
    private(set) var legacyUserId: String?
    private(set) var healthUserId: String?
    private(set) var lastError: String?

    override init() {
        super.init()
        if let tokens = tokenStore.load() {
            self.isSignedIn = true
            self.legacyUserId = tokens.legacyUserId
            self.healthUserId = tokens.healthUserId
        }
    }

    // MARK: - Sign in / out

    func signIn() async throws {
        let codeVerifier = Self.generateCodeVerifier()
        let codeChallenge = Self.codeChallenge(for: codeVerifier)

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: Config.googleClientID),
            URLQueryItem(name: "redirect_uri", value: Config.oauthRedirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Config.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]

        guard let authURL = components.url else { throw SyncError.invalidURL }

        let callbackURL = try await authorize(authURL: authURL)
        guard let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "code" })?
            .value
        else {
            throw SyncError.oauthMissingCode
        }

        let tokens = try await exchangeAuthCode(code: code, codeVerifier: codeVerifier)
        let identity = try await fetchIdentity(accessToken: tokens.accessToken)

        let stored = StoredTokens(
            accessToken: tokens.accessToken,
            refreshToken: tokens.refreshToken,
            expiresAt: Date().addingTimeInterval(tokens.expiresIn),
            legacyUserId: identity.legacyUserId,
            healthUserId: identity.healthUserId
        )
        try tokenStore.save(stored)

        self.legacyUserId = identity.legacyUserId
        self.healthUserId = identity.healthUserId
        self.isSignedIn = true
        self.lastError = nil

        logger.info("Sign-in succeeded. legacyId=\(identity.legacyUserId ?? "-", privacy: .public), healthId=\(identity.healthUserId ?? "-", privacy: .public)")
    }

    func signOut() async {
        tokenStore.clear()
        isSignedIn = false
        legacyUserId = nil
        healthUserId = nil
    }

    // MARK: - Token access

    func validAccessToken() async throws -> String {
        guard var tokens = tokenStore.load() else { throw SyncError.notSignedIn }
        if !tokens.isExpired { return tokens.accessToken }
        guard let refreshToken = tokens.refreshToken else { throw SyncError.refreshTokenMissing }

        let refreshed = try await refresh(refreshToken: refreshToken)
        tokens.accessToken = refreshed.accessToken
        tokens.expiresAt = Date().addingTimeInterval(refreshed.expiresIn)
        if let newRefresh = refreshed.refreshToken { tokens.refreshToken = newRefresh }
        try tokenStore.save(tokens)
        return tokens.accessToken
    }

    func forceRefreshAccessToken() async throws -> String {
        guard var tokens = tokenStore.load() else { throw SyncError.notSignedIn }
        guard let refreshToken = tokens.refreshToken else { throw SyncError.refreshTokenMissing }
        let refreshed = try await refresh(refreshToken: refreshToken)
        tokens.accessToken = refreshed.accessToken
        tokens.expiresAt = Date().addingTimeInterval(refreshed.expiresIn)
        if let newRefresh = refreshed.refreshToken { tokens.refreshToken = newRefresh }
        try tokenStore.save(tokens)
        return tokens.accessToken
    }

    // MARK: - Web auth session

    private func authorize(authURL: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: Config.oauthRedirectScheme
            ) { callbackURL, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let callbackURL else {
                    continuation.resume(throwing: SyncError.oauthFailed("no callback URL"))
                    return
                }
                continuation.resume(returning: callbackURL)
            }
            session.presentationContextProvider = self.presentationProvider
            session.prefersEphemeralWebBrowserSession = false
            if !session.start() {
                continuation.resume(throwing: SyncError.oauthFailed("could not start auth session"))
            }
        }
    }

    // MARK: - Token endpoint

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?
        let expiresIn: TimeInterval
        let tokenType: String?
        let scope: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
            case tokenType = "token_type"
            case scope
        }
    }

    private func exchangeAuthCode(code: String, codeVerifier: String) async throws -> TokenResponse {
        var body = URLComponents()
        body.queryItems = [
            URLQueryItem(name: "client_id", value: Config.googleClientID),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "code_verifier", value: codeVerifier),
            URLQueryItem(name: "redirect_uri", value: Config.oauthRedirectURI),
            URLQueryItem(name: "grant_type", value: "authorization_code")
        ]
        return try await postToken(body: body)
    }

    private func refresh(refreshToken: String) async throws -> TokenResponse {
        var body = URLComponents()
        body.queryItems = [
            URLQueryItem(name: "client_id", value: Config.googleClientID),
            URLQueryItem(name: "refresh_token", value: refreshToken),
            URLQueryItem(name: "grant_type", value: "refresh_token")
        ]
        return try await postToken(body: body)
    }

    private func postToken(body: URLComponents) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let raw = String(data: data, encoding: .utf8) ?? "<binary>"
            logger.error("Token endpoint failed: \(raw, privacy: .public)")
            throw SyncError.tokenExchangeFailed(raw)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    // MARK: - Identity

    private struct IdentityResponse: Decodable {
        let legacyUserId: String?
        let healthUserId: String?
    }

    private func fetchIdentity(accessToken: String) async throws -> IdentityResponse {
        var request = URLRequest(url: URL(string: "https://health.googleapis.com/v4/users/me/identity")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let raw = String(data: data, encoding: .utf8) ?? "<binary>"
            throw SyncError.requestFailed("identity", raw)
        }
        return try JSONDecoder().decode(IdentityResponse.self, from: data)
    }

    // MARK: - PKCE helpers

    private static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    private static func codeChallenge(for verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return Data(hash).base64URLEncodedString()
    }
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private final class AuthPresentationProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes
            if let scene = scenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
               let window = scene.windows.first {
                return window
            }
            if let scene = scenes.first as? UIWindowScene, let window = scene.windows.first {
                return window
            }
            return ASPresentationAnchor()
        }
    }
}
