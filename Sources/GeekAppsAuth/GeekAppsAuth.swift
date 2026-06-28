import Foundation
import AuthenticationServices

// ─── Configuration ────────────────────────────────────────────────────────────

public struct GeekAppsAuthConfig {
    public let issuer: URL
    public let clientId: String
    public let redirectUri: URL
    public let scopes: [String]
    public let prompt: PromptMode?

    public enum PromptMode: String {
        case login = "login"
        case selectAccount = "select_account"
    }

    public init(
        issuer: URL,
        clientId: String,
        redirectUri: URL,
        scopes: [String] = ["openid", "profile", "email"],
        prompt: PromptMode? = nil
    ) {
        self.issuer = issuer
        self.clientId = clientId
        self.redirectUri = redirectUri
        self.scopes = scopes
        self.prompt = prompt
    }
}

// ─── Token Response ───────────────────────────────────────────────────────────

public struct TokenResponse: Codable, Sendable {
    public let accessToken: String
    public let idToken: String?
    public let refreshToken: String?
    public let tokenType: String
    public let expiresIn: Int
    public let scope: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case idToken = "id_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case scope
    }
}

// ─── Device Authorization Response ───────────────────────────────────────────

public struct DeviceAuthorizationResponse: Codable, Sendable {
    public let deviceCode: String
    public let userCode: String
    public let verificationUri: String
    public let verificationUriComplete: String?
    public let expiresIn: Int
    public let interval: Int

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationUri = "verification_uri"
        case verificationUriComplete = "verification_uri_complete"
        case expiresIn = "expires_in"
        case interval
    }
}

// ─── Errors ───────────────────────────────────────────────────────────────────

public enum GeekAppsAuthError: Error, LocalizedError {
    case authorizationPending
    case slowDown
    case accessDenied
    case expiredToken
    case invalidGrant
    case networkError(Error)
    case serverError(String)
    case invalidResponse
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .authorizationPending: return "Aguardando autorização do usuário."
        case .slowDown: return "Muitas requisições. Reduza a frequência de polling."
        case .accessDenied: return "O usuário negou o acesso ao dispositivo."
        case .expiredToken: return "O código do dispositivo expirou."
        case .invalidGrant: return "Grant inválido."
        case .networkError(let err): return "Erro de rede: \(err.localizedDescription)"
        case .serverError(let msg): return "Erro do servidor: \(msg)"
        case .invalidResponse: return "Resposta inválida do servidor."
        case .cancelled: return "Autenticação cancelada."
        }
    }
}

// ─── PKCE Helpers ─────────────────────────────────────────────────────────────

import CryptoKit

func generateCodeVerifier() -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    return Data(bytes).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func generateCodeChallenge(from verifier: String) -> String {
    let data = Data(verifier.utf8)
    let hash = SHA256.hash(data: data)
    return Data(hash).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func generateState() -> String {
    var bytes = [UInt8](repeating: 0, count: 16)
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    return Data(bytes).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

// ─── Main Client ──────────────────────────────────────────────────────────────

@MainActor
public final class GeekAppsAuthClient: NSObject, ObservableObject {
    private let config: GeekAppsAuthConfig
    private let session: URLSession

    @Published public private(set) var tokens: TokenResponse?
    @Published public private(set) var isLoading: Bool = false
    @Published public private(set) var error: GeekAppsAuthError?

    public init(config: GeekAppsAuthConfig, urlSession: URLSession = .shared) {
        self.config = config
        self.session = urlSession
    }

    // ── Authorization Code + PKCE (mobile) ────────────────────────────────────

    #if canImport(AuthenticationServices)
    public func signInWithBrowser(
        presentingWindow: ASPresentationAnchor,
        prompt: GeekAppsAuthConfig.PromptMode? = nil
    ) async throws -> TokenResponse {
        isLoading = true
        error = nil
        defer { isLoading = false }

        let codeVerifier = generateCodeVerifier()
        let codeChallenge = generateCodeChallenge(from: codeVerifier)
        let state = generateState()

        var components = URLComponents(url: config.issuer.appendingPathComponent("/authorize"), resolvingAgainstBaseURL: true)!
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: config.clientId),
            URLQueryItem(name: "redirect_uri", value: config.redirectUri.absoluteString),
            URLQueryItem(name: "scope", value: config.scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        let resolvedPrompt = prompt ?? config.prompt
        if let resolvedPrompt {
            queryItems.append(URLQueryItem(name: "prompt", value: resolvedPrompt.rawValue))
        }
        components.queryItems = queryItems

        guard let authURL = components.url else {
            throw GeekAppsAuthError.invalidResponse
        }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: config.redirectUri.scheme
            ) { callbackURL, error in
                if let error = error {
                    if (error as NSError).code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        continuation.resume(throwing: GeekAppsAuthError.cancelled)
                    } else {
                        continuation.resume(throwing: GeekAppsAuthError.networkError(error))
                    }
                    return
                }
                guard let callbackURL else {
                    continuation.resume(throwing: GeekAppsAuthError.invalidResponse)
                    return
                }
                continuation.resume(returning: callbackURL)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            session.start()
        }

        let callbackComponents = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        let code = callbackComponents?.queryItems?.first(where: { $0.name == "code" })?.value
        let returnedState = callbackComponents?.queryItems?.first(where: { $0.name == "state" })?.value

        guard let code, returnedState == state else {
            let errorParam = callbackComponents?.queryItems?.first(where: { $0.name == "error" })?.value ?? "unknown"
            throw GeekAppsAuthError.serverError(errorParam)
        }

        let tokenResponse = try await exchangeCode(code: code, codeVerifier: codeVerifier)
        self.tokens = tokenResponse
        return tokenResponse
    }
    #endif

    // ── Device Authorization Grant (TV/IoT) ───────────────────────────────────

    public func startDeviceFlow() async throws -> DeviceAuthorizationResponse {
        var request = URLRequest(url: config.issuer.appendingPathComponent("/oauth/device/authorize"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = "client_id=\(config.clientId)&scope=\(config.scopes.joined(separator: "%20"))"
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try assertHTTPSuccess(response: response, data: data)

        return try JSONDecoder().decode(DeviceAuthorizationResponse.self, from: data)
    }

    public func pollDeviceToken(
        deviceCode: String,
        interval: TimeInterval = 5,
        timeout: TimeInterval = 300
    ) async throws -> TokenResponse {
        let started = Date()
        var currentInterval = interval

        while Date().timeIntervalSince(started) < timeout {
            try await Task.sleep(nanoseconds: UInt64(currentInterval * 1_000_000_000))

            do {
                let tokenResponse = try await requestDeviceToken(deviceCode: deviceCode)
                self.tokens = tokenResponse
                return tokenResponse
            } catch GeekAppsAuthError.authorizationPending {
                continue
            } catch GeekAppsAuthError.slowDown {
                currentInterval += 5
                continue
            }
        }

        throw GeekAppsAuthError.expiredToken
    }

    // ── Refresh ───────────────────────────────────────────────────────────────

    public func refreshTokens(refreshToken: String) async throws -> TokenResponse {
        var request = URLRequest(url: config.issuer.appendingPathComponent("/oauth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = "grant_type=refresh_token&refresh_token=\(refreshToken)&client_id=\(config.clientId)"
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try assertHTTPSuccess(response: response, data: data)

        let tokenResponse = try JSONDecoder().decode(TokenResponse.self, from: data)
        self.tokens = tokenResponse
        return tokenResponse
    }

    public func signOut() {
        tokens = nil
        error = nil
    }

    // ── Private ───────────────────────────────────────────────────────────────

    private func exchangeCode(code: String, codeVerifier: String) async throws -> TokenResponse {
        var request = URLRequest(url: config.issuer.appendingPathComponent("/oauth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let redirectUri = config.redirectUri.absoluteString
        let body = [
            "grant_type=authorization_code",
            "code=\(code)",
            "redirect_uri=\(redirectUri)",
            "client_id=\(config.clientId)",
            "code_verifier=\(codeVerifier)",
        ].joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try assertHTTPSuccess(response: response, data: data)
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func requestDeviceToken(deviceCode: String) async throws -> TokenResponse {
        var request = URLRequest(url: config.issuer.appendingPathComponent("/oauth/device/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let grantType = "urn:ietf:params:oauth:grant-type:device_code"
        let body = "grant_type=\(grantType)&client_id=\(config.clientId)&device_code=\(deviceCode)"
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await session.data(for: request)

        if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 400 {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                switch json["error"] {
                case "authorization_pending": throw GeekAppsAuthError.authorizationPending
                case "slow_down": throw GeekAppsAuthError.slowDown
                case "access_denied": throw GeekAppsAuthError.accessDenied
                case "expired_token": throw GeekAppsAuthError.expiredToken
                default: throw GeekAppsAuthError.invalidGrant
                }
            }
        }

        try assertHTTPSuccess(response: response, data: data)
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func assertHTTPSuccess(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw GeekAppsAuthError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: String])?["error_description"]
                ?? (try? JSONSerialization.jsonObject(with: data) as? [String: String])?["error"]
                ?? "HTTP \(http.statusCode)"
            throw GeekAppsAuthError.serverError(message)
        }
    }
}

#if canImport(AuthenticationServices)
extension GeekAppsAuthClient: ASWebAuthenticationPresentationContextProviding {
    nonisolated public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        ASPresentationAnchor()
    }
}
#endif
