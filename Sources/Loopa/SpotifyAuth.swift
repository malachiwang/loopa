import AppKit
import CryptoKit
import Foundation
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
    /// A stored authorization went stale (401 / rejected refresh). Distinct
    /// from "never connected" so the UI can say "Reconnect", not "Connect".
    @Published private(set) var needsReconnect = false
    @Published private(set) var accountName: String?
    @Published private(set) var product: String?
    @Published var statusMessage: String?
    /// Development-only override for the Spotify Client ID, edited solely in
    /// Settings → About → Developer (never in the normal Sounds flow). A
    /// production build bakes the ID into Info.plist and ignores this.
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

    /// Whether Connect Spotify can run at all: a Client ID is available from
    /// the build (production) or a development override.
    var isConfigured: Bool { clientID != nil }

    func connect() async {
        guard !connecting else { return }
        guard let clientID else {
            statusMessage = "Spotify connection isn't available in this build."
            return
        }
        connecting = true
        statusMessage = nil
        defer { connecting = false }
        do {
            // Synchronous: we are listening on 127.0.0.1:8888 before the
            // browser opens, so Spotify's redirect can't beat our listener.
            let callbackServer = try SpotifyLoopbackServer.start()
            defer { callbackServer.cancel() }
            // Exactly the URI registered in Spotify's dashboard — both the
            // authorization request and the token exchange below use it.
            let callbackURL = "http://127.0.0.1:\(SpotifyLoopbackServer.callbackPort)/callback"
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
            needsReconnect = false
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
        needsReconnect = false
        accountName = nil
        product = nil
        statusMessage = "Spotify disconnected."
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
        needsReconnect = true
        statusMessage = "Spotify needs to be reconnected."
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

/// A minimal loopback-only HTTP listener for the OAuth redirect, built on a
/// BSD socket bound explicitly to 127.0.0.1:8888.
///
/// Why not NWListener: a fixed listen port must be given via
/// `NWListener(using:on:)`; supplying it through `requiredLocalEndpoint`
/// (which pins an *outbound* connection's source) is rejected at start with
/// EINVAL — that was the "Network.NWError error 22" failure. `NWListener`'s
/// `on:` form also binds every interface, which would expose port 8888 to the
/// LAN during authorization. A socket bound to 127.0.0.1 is loopback-only at
/// the kernel level and is the same primitive the app's IPC already uses.
///
/// `start()` is synchronous: bind+listen complete before it returns, so the
/// browser is only opened once we are genuinely listening (no redirect race).
private final class SpotifyLoopbackServer: @unchecked Sendable {
    /// The fixed loopback port registered in Spotify's dashboard. The redirect
    /// URI is exactly http://127.0.0.1:8888/callback, so this port is not
    /// negotiable — if it's taken, we surface a clear error rather than
    /// falling back to a port Spotify won't accept.
    static let callbackPort: UInt16 = 8888
    let port: UInt16 = SpotifyLoopbackServer.callbackPort

    private let queue = DispatchQueue(label: "dev.loopa.spotify-callback")
    private let lock = NSLock()
    private var listenFD: Int32
    private var callbackContinuation: CheckedContinuation<URL, Error>?
    private var bufferedCallback: Result<URL, Error>?
    private var delivered = false

    private init(listenFD: Int32) {
        self.listenFD = listenFD
        queue.async { [weak self] in self?.acceptLoop() }
    }

    static func start() throws -> SpotifyLoopbackServer {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw SpotifyAPIError.message("Could not create the Spotify callback socket (errno \(errno)).")
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = callbackPort.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1") // loopback only — never 0.0.0.0
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            let err = errno
            close(fd)
            // A genuinely occupied port is the one actionable case; anything
            // else is reported as a distinct configuration failure.
            if err == EADDRINUSE {
                throw SpotifyAPIError.message("Port \(callbackPort) is already in use, so Spotify authorization can't start. Quit whatever is using 127.0.0.1:\(callbackPort) and try Connect Spotify again.")
            }
            throw SpotifyAPIError.message("Could not bind the Spotify callback on 127.0.0.1:\(callbackPort) (errno \(err): \(String(cString: strerror(err)))).")
        }
        guard listen(fd, 1) == 0 else {
            let err = errno
            close(fd)
            throw SpotifyAPIError.message("Could not listen for the Spotify callback on 127.0.0.1:\(callbackPort) (errno \(err)).")
        }
        return SpotifyLoopbackServer(listenFD: fd)
    }

    /// Resolves when Spotify redirects to /callback (or on timeout). Only the
    /// first callback ever completes — a stale hit can't finish a new attempt.
    func waitForCallback() async throws -> URL {
        let timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180 * 1_000_000_000)
            self?.deliver(.failure(SpotifyAPIError.message("Spotify authorization timed out. Try Connect Spotify again.")))
        }
        defer { timeout.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if let buffered = bufferedCallback {
                lock.unlock()
                continuation.resume(with: buffered)
            } else {
                callbackContinuation = continuation
                lock.unlock()
            }
        }
    }

    func cancel() {
        lock.lock()
        let fd = listenFD
        listenFD = -1
        lock.unlock()
        if fd >= 0 { close(fd) } // unblocks accept(); the loop then exits
    }

    // MARK: - Accept / parse

    private func acceptLoop() {
        while true {
            lock.lock(); let fd = listenFD; lock.unlock()
            guard fd >= 0 else { return }
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return // listener closed (cancel) or fatal accept error
            }
            // Bound to 127.0.0.1, so any accepted peer is already loopback.
            if handle(client: client) { return } // stop after the real /callback
        }
    }

    /// Reads one request, and if it's the OAuth /callback, replies and
    /// delivers the URL. Returns true when the callback was handled.
    private func handle(client: Int32) -> Bool {
        defer { close(client) }
        var request = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while request.count < 16_384 {
            let n = recv(client, &buf, buf.count, 0)
            if n <= 0 { break }
            request.append(contentsOf: buf[0..<n])
            if request.range(of: Data("\r\n".utf8)) != nil { break } // have the request line
        }
        let text = String(data: request, encoding: .utf8) ?? ""
        let firstLine = text.components(separatedBy: "\r\n").first ?? ""
        let target = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? ""

        // Browsers also fetch /favicon.ico etc.; only /callback completes auth.
        guard target.hasPrefix("/callback"),
              let url = URL(string: "http://127.0.0.1:\(port)\(target)") else {
            respond(to: client, ok: false)
            return false // keep listening for the real redirect
        }
        respond(to: client, ok: true)
        deliver(.success(url))
        return true
    }

    private func respond(to client: Int32, ok: Bool) {
        let body = ok
            ? "Loopa connected to Spotify. You can close this tab."
            : "Loopa is waiting for the Spotify redirect."
        let status = ok ? "200 OK" : "404 Not Found"
        let html = "<html><body style='font-family:-apple-system;padding:40px'><h2>\(body)</h2></body></html>"
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
        let bytes = Array(response.utf8)
        var offset = 0
        while offset < bytes.count {
            let n = bytes[offset...].withUnsafeBytes { send(client, $0.baseAddress, $0.count, 0) }
            if n <= 0 { break }
            offset += n
        }
    }

    /// Delivers the first result only — later hits (or the timeout after a
    /// success) are ignored, so a stale callback can't complete a new attempt.
    private func deliver(_ result: Result<URL, Error>) {
        lock.lock()
        guard !delivered else { lock.unlock(); return }
        delivered = true
        if let continuation = callbackContinuation {
            callbackContinuation = nil
            lock.unlock()
            continuation.resume(with: result)
        } else {
            bufferedCallback = result
            lock.unlock()
        }
    }
}
