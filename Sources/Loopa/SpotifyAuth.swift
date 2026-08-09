import AppKit
import CryptoKit
import Foundation
import Network
import Security

struct SpotifyTokens: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}

/// Spotify's token endpoint rejected the grant itself (4xx): a revoked
/// refresh token or a misconfigured client. Distinct from network trouble so
/// callers know when the stored authorization is genuinely dead.
struct SpotifyTokenExchangeRejected: LocalizedError {
    var errorDescription: String? {
        "Spotify rejected the authorization — reconnect Spotify. (If this is a development build, also check the Client ID and callback registration.)"
    }
}

enum SpotifyTokenStore {
    private static let service = "dev.loopa.spotify"
    private static let account = "oauth-tokens"

    static func load() -> SpotifyTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(SpotifyTokens.self, from: data)
    }

    static func save(_ tokens: SpotifyTokens) throws {
        let data = try JSONEncoder().encode(tokens)
        let key: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = key
            attributes.forEach { add[$0.key] = $0.value }
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else {
                throw SpotifyAPIError.message("Could not save Spotify authorization in Keychain.")
            }
        } else if status != errSecSuccess {
            throw SpotifyAPIError.message("Could not update Spotify authorization in Keychain.")
        }
    }

    static func delete() {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ] as CFDictionary)
    }
}

@MainActor
final class SpotifyAuthManager: NSObject, ObservableObject {
    static let shared = SpotifyAuthManager()
    static let scopes = [
        "user-read-playback-state",
        "user-modify-playback-state",
        "user-read-currently-playing",
    ]

    @Published private(set) var connected = SpotifyTokenStore.load() != nil
    @Published private(set) var connecting = false
    @Published private(set) var accountName: String?
    @Published private(set) var product: String?
    @Published var statusMessage: String?
    @Published var developmentClientID: String {
        didSet { UserDefaults.standard.set(developmentClientID, forKey: "spotify.developmentClientID") }
    }

    private var tokens = SpotifyTokenStore.load()
    /// Single in-flight refresh. Spotify rotates refresh tokens, so two
    /// concurrent refreshes (playback + the 1s poll, say) could invalidate
    /// each other — every caller awaits the same exchange instead.
    private var refreshTask: Task<SpotifyTokens, Error>?

    override private init() {
        developmentClientID = UserDefaults.standard.string(forKey: "spotify.developmentClientID") ?? ""
        super.init()
    }

    var clientID: String? {
        let bundled = Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String
        let value = (bundled?.isEmpty == false ? bundled! : developmentClientID).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var hasBundledClientID: Bool {
        ((Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    func connect() async {
        guard !connecting else { return }
        guard let clientID else {
            statusMessage = "This development build needs a Spotify Client ID below. No client secret is required."
            return
        }
        connecting = true
        statusMessage = nil
        defer { connecting = false }
        do {
            let callbackServer = try await SpotifyLoopbackServer.start()
            defer { callbackServer.cancel() }
            let callbackURL = "http://127.0.0.1:\(callbackServer.port)/callback"
            let verifier = Self.randomURLSafeString(byteCount: 64)
            let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
            let state = Self.randomURLSafeString(byteCount: 24)
            var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
            parts.queryItems = [
                .init(name: "client_id", value: clientID),
                .init(name: "response_type", value: "code"),
                .init(name: "redirect_uri", value: callbackURL),
                .init(name: "code_challenge_method", value: "S256"),
                .init(name: "code_challenge", value: challenge),
                .init(name: "state", value: state),
                .init(name: "scope", value: Self.scopes.joined(separator: " ")),
            ]
            guard NSWorkspace.shared.open(parts.url!) else {
                throw SpotifyAPIError.message("Could not open Spotify authorization in your browser.")
            }
            let callback = try await callbackServer.waitForCallback()
            let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard query.first(where: { $0.name == "state" })?.value == state else {
                throw SpotifyAPIError.message("Spotify returned an invalid authorization state. Please retry.")
            }
            if let error = query.first(where: { $0.name == "error" })?.value {
                throw SpotifyAPIError.message(error == "access_denied" ? "Spotify connection was cancelled." : "Spotify authorization failed: \(error)")
            }
            guard let code = query.first(where: { $0.name == "code" })?.value else {
                throw SpotifyAPIError.message("Spotify did not return an authorization code.")
            }
            tokens = try await exchangeToken(parameters: [
                "grant_type": "authorization_code", "code": code, "redirect_uri": callbackURL,
                "client_id": clientID, "code_verifier": verifier,
            ], existingRefreshToken: nil)
            try SpotifyTokenStore.save(tokens!)
            connected = true
            statusMessage = "Spotify connected."
            try await refreshProfile()
        } catch {
            statusMessage = error.localizedDescription
            if tokens == nil { connected = false }
        }
    }

    func disconnect() {
        tokens = nil
        refreshTask?.cancel()
        refreshTask = nil
        SpotifyTokenStore.delete()
        connected = false
        accountName = nil
        product = nil
        statusMessage = "Spotify disconnected. Stored tokens were removed from Keychain."
    }

    func validAccessToken() async throws -> String {
        guard let token = tokens else { throw SpotifyAPIError.reconnect }
        if token.expiresAt.timeIntervalSinceNow >= 60 {
            return token.accessToken
        }
        guard let clientID, !token.refreshToken.isEmpty else { throw SpotifyAPIError.reconnect }
        let task: Task<SpotifyTokens, Error>
        if let existing = refreshTask {
            task = existing
        } else {
            task = Task { [refreshToken = token.refreshToken] in
                try await self.exchangeToken(parameters: [
                    "grant_type": "refresh_token", "refresh_token": refreshToken, "client_id": clientID,
                ], existingRefreshToken: refreshToken)
            }
            refreshTask = task
        }
        defer { if refreshTask == task { refreshTask = nil } }
        do {
            let refreshed = try await task.value
            // Disconnect may have raced the refresh — a finished exchange must
            // not resurrect a connection the user just tore down.
            guard tokens != nil else { throw SpotifyAPIError.reconnect }
            tokens = refreshed
            try SpotifyTokenStore.save(refreshed)
            connected = true
            return refreshed.accessToken
        } catch let error as SpotifyTokenExchangeRejected {
            // Spotify explicitly rejected the refresh token (revoked/expired).
            // Keeping it would retry forever; drop to a clean reconnect state.
            _ = error
            tokens = nil
            SpotifyTokenStore.delete()
            markReconnectNeeded()
            throw SpotifyAPIError.reconnect
        }
    }

    func markReconnectNeeded() {
        connected = false
        statusMessage = "Spotify authorization expired. Reconnect Spotify."
    }

    /// One safe line for diagnostics and the picker: authorization state and
    /// playback capability. Never tokens.
    var readinessSummary: String {
        if connecting { return "Connecting" }
        if !connected {
            return SpotifyDesktop.isInstalled
                ? "Not connected · desktop app installed"
                : "Not connected"
        }
        var parts = ["Authorized"]
        if let product {
            parts.append(product.lowercased() == "premium" ? "Premium" : "\(product.capitalized) — Web playback needs Premium")
        }
        parts.append(SpotifyDesktop.isInstalled ? "desktop app installed" : "desktop app not installed")
        return parts.joined(separator: " · ")
    }

    func refreshProfile() async throws {
        let profile = try await SpotifyWebAPI.shared.profile()
        accountName = profile.displayName
        product = profile.product
    }

    private func exchangeToken(parameters: [String: String], existingRefreshToken: String?) async throws -> SpotifyTokens {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            // 4xx = Spotify rejected the grant itself (revoked refresh token,
            // bad client ID); a transient 5xx/network error is different and
            // must not cost the user their stored authorization.
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if 400..<500 ~= status {
                throw SpotifyTokenExchangeRejected()
            }
            throw SpotifyAPIError.message("Spotify token exchange failed. Check the Client ID and callback URL registration.")
        }
        struct Response: Decodable { let access_token: String; let refresh_token: String?; let expires_in: Int }
        let value = try JSONDecoder().decode(Response.self, from: data)
        return SpotifyTokens(accessToken: value.access_token, refreshToken: value.refresh_token ?? existingRefreshToken ?? "", expiresAt: Date().addingTimeInterval(Double(value.expires_in)))
    }

    private static func randomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

private final class SpotifyLoopbackServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "dev.loopa.spotify-callback")
    private var callbackContinuation: CheckedContinuation<URL, Error>?
    private var bufferedCallback: Result<URL, Error>?
    let port: UInt16

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        self.port = port
        listener.newConnectionHandler = { [weak self] connection in self?.receive(connection) }
    }

    static func start() async throws -> SpotifyLoopbackServer {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        return try await withCheckedThrowingContinuation { continuation in
            let gate = OneShotGate()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard gate.claim() else { return }
                    guard let port = listener.port?.rawValue else {
                        continuation.resume(throwing: SpotifyAPIError.message("Could not determine the Spotify callback port."))
                        return
                    }
                    continuation.resume(returning: SpotifyLoopbackServer(listener: listener, port: port))
                case .failed(let error):
                    guard gate.claim() else { return }
                    continuation.resume(throwing: SpotifyAPIError.message("Could not start the local Spotify callback: \(error.localizedDescription)"))
                default: break
                }
            }
            listener.start(queue: DispatchQueue(label: "dev.loopa.spotify-listener-start"))
        }
    }

    func waitForCallback() async throws -> URL {
        if let bufferedCallback { return try bufferedCallback.get() }
        return try await withCheckedThrowingContinuation { callbackContinuation = $0 }
    }

    func cancel() { listener.cancel() }

    private func receive(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, error in
            guard let self else { return }
            let result: Result<URL, Error>
            if let data, let request = String(data: data, encoding: .utf8),
               let firstLine = request.components(separatedBy: "\r\n").first,
               let target = firstLine.split(separator: " ").dropFirst().first,
               let url = URL(string: "http://127.0.0.1:\(self.port)\(target)") {
                result = .success(url)
            } else {
                result = .failure(error ?? SpotifyAPIError.message("Spotify returned an invalid local callback."))
            }
            let html = "<html><body style='font-family:-apple-system;padding:40px'><h2>Spotify connected to Loopa.</h2><p>You can close this tab and return to the menu bar.</p></body></html>"
            let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
            connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in connection.cancel() })
            if let continuation = self.callbackContinuation {
                self.callbackContinuation = nil
                continuation.resume(with: result)
            } else {
                self.bufferedCallback = result
            }
        }
    }
}

private final class OneShotGate: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true
        return true
    }
}
