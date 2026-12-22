import CryptoKit
import Foundation
import Security

public struct RefreshJournal: Codable, Sendable {
    public let requestID: String
    public let refreshToken: String
    public let startedAt: Date
}

public struct DesktopCredentialRecord: Codable, Sendable {
    public let accountID: String
    public let refreshToken: String
    public let generation: UUID
    public let pending: RefreshJournal?

    public init(accountID: String, refreshToken: String, generation: UUID, pending: RefreshJournal? = nil) {
        self.accountID = accountID
        self.refreshToken = refreshToken
        self.generation = generation
        self.pending = pending
    }
}

// Implementations must atomically replace the record in a system credential store, scoped by origin/channel/app.
public protocol TokenStore: Sendable {
    func load(scope: String) throws -> DesktopCredentialRecord?
    func save(_ record: DesktopCredentialRecord, scope: String) throws
    func clear(scope: String) throws
}

public struct DesktopLoginChallenge: Sendable {
    public let qrcode: DesktopQRCode
    fileprivate let verifier: String
    fileprivate let requestID: String
    fileprivate let generation: UUID
}

/// 浏览器登录的一次挑战：verifier 只留在本进程内存，浏览器只拿到 S256 challenge 与随机 state。
public struct BrowserLoginChallenge: Sendable {
    public let authorizeURL: URL
    public let state: String
    fileprivate let verifier: String
    fileprivate let requestID: String
    fileprivate let generation: UUID
}

/// 登录会话：登录、续期、退出，以及给每个请求带上有效的访问令牌。
/// 读写接口、缓存、上传与图片在 `SessionCoordinator+Requests.swift`；界面只通过 `APIClient` 使用它。
public actor SessionCoordinator {
    /// 站点地址；分享链接 `{origin}/share/{token}`、公开图片等使用。
    public nonisolated var origin: URL? { transport.origin }
    let transport: any DesktopRequesting
    let tokens: any TokenStore
    let scope: String
    var generation = UUID()
    var disabled = false
    private var browserChallenge: BrowserLoginChallenge?
    var access: String?
    var accessDeadline = Date.distantPast
    private var flight: (id: UUID, task: Task<DesktopTokens, Error>)?
    private var exchange: (requestID: String, task: Task<DesktopTokens, Error>)?
    private typealias LogoutRecovery = (id: UUID, saved: DesktopCredentialRecord?, refresh: Task<DesktopTokens, Error>?, exchange: Task<DesktopTokens, Error>?)
    private var logoutRecovery: LogoutRecovery?
    private var logoutFlight: (id: UUID, task: Task<Void, Error>)?
    /// 读缓存（规则见 `ReadCache`）：键 → 结果与过期时间；同一请求正在路上时后来的调用共用它。
    /// `cacheEpoch` 在作废时加一，作废前发出、作废后才回来的读结果不再写回缓存。
    var readCache: [String: (value: any Sendable, expires: Date)] = [:]
    var readFlights: [String: (epoch: Int, task: Task<any Sendable, Error>)] = [:]
    var cacheEpoch = 0
    var images = ImageMemoryCache()
    let imageDisk: ImageDiskCache?
    /// 简历列表与详情最近一次的 ETag 和正文（只在内存，换账号即清空）；作废缓存后再读时用它发条件请求。
    var validators: [String: (etag: String, value: JSONValue)] = [:]
    var textImportUnsupported = false

    /// 会话失效的通知：续期被拒绝、登录凭据已不在时发一次，由 `SessionStore` 收下并回到登录状态。
    nonisolated let invalidations: AsyncStream<Void>
    private let invalidated: AsyncStream<Void>.Continuation

    public init(baseURL: URL, tokens: any TokenStore, allowLocalHTTP: Bool = false) throws {
        self.init(transport: try DesktopTransport(origin: baseURL, allowLocalHTTP: allowLocalHTTP), tokens: tokens, imageDisk: ImageDiskCache.standard())
    }

    init(transport: any DesktopRequesting, tokens: any TokenStore, imageDisk: ImageDiskCache? = nil) {
        (invalidations, invalidated) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        self.transport = transport
        self.tokens = tokens
        self.imageDisk = imageDisk
        // Stored credential key from before the DrawOffer rename; keep it so users stay signed in.
        scope = "LinkResume:macos:desktop:\(transport.origin.absoluteString)"
    }

    public func capabilities() async throws -> DesktopCapabilities {
        let result = try await transport.send(DesktopCapabilities.self, path: "/api/auth/desktop/capabilities")
        guard result.session_protocol == 1 else { throw APIError.invalidResponse }
        return result
    }

    /// 公开的 `GET /api/auth/capabilities`（新手引导开关等）：不带凭据，但和其他请求共用同一个连接池，不再单独握手。
    public func authCapabilities() async throws -> JSONValue {
        try await transport.send(JSONValue.self, path: "/api/auth/capabilities")
    }

    public func beginLogin(clientVersion: String) async throws -> DesktopLoginChallenge {
        let current = UUID()
        try await signOut(generation: current)
        guard generation == current else { throw APIError.unauthorized }
        disabled = false
        var random = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else { throw APIError.invalidResponse }
        let verifier = base64url(Data(random))
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let qr = try await transport.send(DesktopQRCode.self, path: "/api/auth/desktop/wechat/qrcode", body: [
            "platform": "macos", "client_version": clientVersion,
            "code_challenge": challenge, "code_challenge_method": "S256",
        ])
        guard current == generation, !disabled else { throw APIError.unauthorized }
        return DesktopLoginChallenge(qrcode: qr, verifier: verifier, requestID: UUID().uuidString, generation: current)
    }

    public func loginStatus(_ challenge: DesktopLoginChallenge) async throws -> String {
        guard challenge.generation == generation, !disabled else { throw APIError.unauthorized }
        struct Status: Decodable, Sendable { let status: String }
        let result = try await transport.send(Status.self, path: "/api/auth/desktop/wechat/status", body: [
            "scene": challenge.qrcode.scene, "poll_token": challenge.qrcode.poll_token,
        ])
        guard challenge.generation == generation, !disabled else { throw APIError.unauthorized }
        return result.status
    }

    public func completeLogin(_ challenge: DesktopLoginChallenge) async throws -> User {
        guard challenge.generation == generation, !disabled else { throw APIError.unauthorized }
        guard exchange == nil || exchange?.requestID == challenge.requestID else { throw APIError.unauthorized }
        if exchange == nil {
            exchange = (challenge.requestID, Task {
                try await transport.send(DesktopTokens.self, path: "/api/auth/desktop/wechat/exchange", body: [
                    "scene": challenge.qrcode.scene, "poll_token": challenge.qrcode.poll_token,
                    "code_verifier": challenge.verifier, "request_id": challenge.requestID,
                ])
            })
        }
        let shared = exchange!
        let result: DesktopTokens
        do { result = try await sharedTaskValue(shared.task) }
        catch is CancellationError { throw CancellationError() }
        catch {
            if exchange?.requestID == shared.requestID { exchange = nil }
            throw error
        }
        try Task.checkCancellation()
        guard challenge.generation == generation, !disabled else { throw APIError.unauthorized }
        if exchange?.requestID == shared.requestID {
            try persist(result, expectedAccount: nil)
            exchange = nil
        }
        return result.user
    }

    /// 生成浏览器授权地址；新的挑战会先退出旧会话，并使之前的挑战失效。
    public func beginBrowserLogin(clientVersion: String) async throws -> BrowserLoginChallenge {
        let current = UUID()
        try await signOut(generation: current)
        guard generation == current else { throw APIError.unauthorized }
        disabled = false
        let verifier = try randomToken(32)
        let state = try randomToken(24)
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var components = URLComponents(url: transport.origin.appendingPathComponent("desktop-login"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "challenge", value: challenge), URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "platform", value: "macos"), URLQueryItem(name: "client_version", value: clientVersion),
        ]
        guard let url = components.url else { throw APIError.invalidResponse }
        browserChallenge = BrowserLoginChallenge(authorizeURL: url, state: state, verifier: verifier,
                                                 requestID: UUID().uuidString, generation: current)
        return browserChallenge!
    }

    /// 处理 `drawoffer://auth/callback?code&state`：state 必须与当前挑战一致，授权码只换取一次。
    public func completeBrowserLogin(callback: URL) async throws -> User {
        guard let challenge = browserChallenge, challenge.generation == generation, !disabled else { throw APIError.unauthorized }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard callback.scheme == "drawoffer", callback.host == "auth", callback.path == "/callback",
              let state = items.first(where: { $0.name == "state" })?.value, state == challenge.state,
              let code = items.first(where: { $0.name == "code" })?.value, code.count <= 128 else {
            throw APIError.server(status: 400, code: "LOGIN_CALLBACK_INVALID")
        }
        let result = try await transport.send(DesktopTokens.self, path: "/api/auth/desktop/browser/exchange", body: [
            "code": code, "code_verifier": challenge.verifier, "request_id": challenge.requestID,
        ])
        try Task.checkCancellation()
        guard challenge.generation == generation, !disabled, browserChallenge?.state == challenge.state else { throw APIError.unauthorized }
        try persist(result, expectedAccount: nil)
        browserChallenge = nil
        return result.user
    }

    /// 开发/本地环境的邮箱密码登录：服务端校验后返回一次性授权码，再用本地 PKCE verifier 走 browser/exchange 换会话。
    public func passwordLogin(email: String, password: String, clientVersion: String) async throws -> User {
        let current = UUID()
        try await signOut(generation: current)
        guard generation == current else { throw APIError.unauthorized }
        disabled = false
        let verifier = try randomToken(32)
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        struct Code: Decodable, Sendable { let code: String }
        let code = try await transport.send(Code.self, path: "/api/auth/desktop/password", body: [
            "platform": "macos", "client_version": clientVersion, "code_challenge": challenge,
            "code_challenge_method": "S256", "email": email, "password": password,
        ])
        guard generation == current, !disabled else { throw APIError.unauthorized }
        let result = try await transport.send(DesktopTokens.self, path: "/api/auth/desktop/browser/exchange", body: [
            "code": code.code, "code_verifier": verifier, "request_id": UUID().uuidString.lowercased(),
        ])
        try Task.checkCancellation()
        guard generation == current, !disabled else { throw APIError.unauthorized }
        try persist(result, expectedAccount: nil)
        return result.user
    }

    private func randomToken(_ count: Int) throws -> String {
        var random = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, random.count, &random) == errSecSuccess else { throw APIError.invalidResponse }
        return base64url(Data(random))
    }

    public func restore() async throws -> User? {
        guard !disabled, try tokens.load(scope: scope) != nil else { return nil }
        let current = generation
        _ = try await refresh()
        guard generation == current, !disabled else { throw APIError.unauthorized }
        struct Envelope: Decodable, Sendable { let user: User }
        let result = try await request(Envelope.self, path: "/api/auth/desktop/me")
        guard generation == current, !disabled else { throw APIError.unauthorized }
        return result.user
    }

    func authorized<T: Sendable>(_ send: @Sendable (String?) async throws -> T) async throws -> T {
        guard !disabled else { throw APIError.unauthorized }
        let current = generation
        if access == nil || accessDeadline <= Date() { _ = try await refresh() }
        guard generation == current, !disabled else { throw APIError.unauthorized }
        let sentAccess = access
        do {
            let result = try await send(sentAccess)
            guard generation == current, !disabled else { throw APIError.unauthorized }
            return result
        } catch APIError.unauthorized {
            guard generation == current, !disabled else { throw APIError.unauthorized }
            if access == sentAccess { _ = try await refresh() }
            guard generation == current, !disabled else { throw APIError.unauthorized }
            do {
                let result = try await send(access)
                guard generation == current, !disabled else { throw APIError.unauthorized }
                return result
            } catch APIError.unauthorized {
                if generation == current { try invalidate() }
                throw APIError.unauthorized
            }
        }
    }

    func refresh() async throws -> DesktopTokens {
        guard !disabled else { throw APIError.unauthorized }
        guard let saved = try tokens.load(scope: scope) else { access = nil; invalidated.yield(); throw APIError.unauthorized }
        let current = generation
        if flight == nil {
            let journal = saved.pending ?? RefreshJournal(requestID: UUID().uuidString, refreshToken: saved.refreshToken, startedAt: Date())
            // 上次续期没等到结果就原样重发，不按本机时间判断过期：旧令牌没被用过时后端照常续期，用过又超时才回 401。
            try tokens.save(DesktopCredentialRecord(accountID: saved.accountID, refreshToken: saved.refreshToken,
                                                   generation: saved.generation, pending: journal), scope: scope)
            let id = UUID()
            flight = (id, Task {
                do {
                    let result = try await transport.send(DesktopTokens.self, path: "/api/auth/desktop/refresh", body: [
                        "refresh_token": journal.refreshToken, "request_id": journal.requestID,
                    ])
                    if generation == current, !disabled {
                        access = nil
                        try persist(result, expectedAccount: saved.accountID)
                    }
                    if flight?.id == id { flight = nil }
                    return result
                } catch {
                    if flight?.id == id { flight = nil }
                    if generation == current, case APIError.unauthorized = error { try invalidate() }
                    throw error
                }
            })
        }
        let shared = flight!
        let result = try await sharedTaskValue(shared.task)
        try Task.checkCancellation()
        guard generation == current, !disabled else { throw APIError.unauthorized }
        return result
    }

    private func persist(_ result: DesktopTokens, expectedAccount: String?) throws {
        guard result.session_protocol == 1, result.expires_in >= 0,
              !result.access_token.isEmpty, !result.refresh_token.isEmpty,
              expectedAccount == nil || expectedAccount == result.user.id else { throw APIError.invalidResponse }
        // 新登录（不是续期）：上一个账号留下的读缓存一律不用。
        if expectedAccount == nil { dropAccountCaches() }
        try tokens.save(DesktopCredentialRecord(accountID: result.user.id, refreshToken: result.refresh_token,
                                               generation: generation), scope: scope)
        access = result.access_token
        accessDeadline = Date().addingTimeInterval(TimeInterval(result.expires_in))
    }

    private func invalidate() throws {
        disabled = true
        generation = UUID()
        access = nil
        dropAccountCaches()
        flight = nil
        invalidated.yield()
        try tokens.clear(scope: scope)
    }

    /// 当前没有可用的会话。收到失效通知时用它确认：通知送到之前用户可能已经重新登录。
    public func sessionEnded() -> Bool { disabled || access == nil }

    public func signOut() async throws {
        try await signOut(generation: UUID())
    }

    private func signOut(generation nextGeneration: UUID) async throws {
        disabled = true
        generation = nextGeneration
        access = nil
        dropAccountCaches()
        let shared = flight
        flight = nil
        let pendingExchange = exchange
        exchange = nil
        let currentSaved = try tokens.load(scope: scope)
        if logoutRecovery == nil, currentSaved != nil || pendingExchange != nil {
            logoutRecovery = (UUID(), currentSaved, shared?.task, pendingExchange?.task)
        }
        var clearError: (any Error)?
        do { try tokens.clear(scope: scope) } catch { clearError = error }
        guard let recovery = logoutRecovery else {
            if let clearError { throw clearError }
            return
        }
        if logoutFlight == nil {
            logoutFlight = (UUID(), Task { try await revoke(recovery) })
        }
        let remote = logoutFlight!
        do { try await remote.task.value }
        catch {
            if logoutFlight?.id == remote.id { logoutFlight = nil }
            throw APIError.server(status: 503, code: "REMOTE_LOGOUT_UNCONFIRMED")
        }
        if logoutFlight?.id == remote.id { logoutFlight = nil }
        if let clearError { throw clearError }
        if logoutRecovery?.id == recovery.id { logoutRecovery = nil }
    }

    private func revoke(_ recovery: LogoutRecovery) async throws {
        let saved = recovery.saved
        var refresh = saved?.refreshToken ?? ""
        do {
            if let pendingExchange = recovery.exchange { refresh = try await pendingExchange.value.refresh_token }
            else if let shared = recovery.refresh {
                do { refresh = try await shared.value.refresh_token }
                catch {
                    guard let journal = saved?.pending else { throw error }
                    let recovered = try await transport.send(DesktopTokens.self, path: "/api/auth/desktop/refresh", body: [
                        "refresh_token": journal.refreshToken, "request_id": journal.requestID,
                    ])
                    refresh = recovered.refresh_token
                }
            }
            else if let journal = saved?.pending {
                let recovered = try await transport.send(DesktopTokens.self, path: "/api/auth/desktop/refresh", body: [
                    "refresh_token": journal.refreshToken, "request_id": journal.requestID,
                ])
                refresh = recovered.refresh_token
            }
            struct Result: Decodable, Sendable { let ok: Bool }
            let result = try await transport.send(Result.self, path: "/api/auth/desktop/logout", body: ["refresh_token": refresh])
            guard result.ok else { throw APIError.invalidResponse }
        } catch {
            throw APIError.server(status: 503, code: "REMOTE_LOGOUT_UNCONFIRMED")
        }
    }

    private func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
