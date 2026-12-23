import Foundation
import Testing
@testable import DrawOfferCore

private final class CredentialStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: DesktopCredentialRecord? = DesktopCredentialRecord(accountID: "1", refreshToken: "fixture-session.old-secret", generation: UUID())
    private var failCommit = false
    private var failClear = false
    private var cleared = false

    func load(scope: String) throws -> DesktopCredentialRecord? { lock.withLock { saved } }
    func save(_ record: DesktopCredentialRecord, scope: String) throws {
        try lock.withLock {
            if failCommit && record.pending == nil { throw APIError.invalidResponse }
            saved = record
        }
    }
    private var clearWaiters: [CheckedContinuation<Void, Never>] = []
    func clear(scope: String) throws {
        let waiters = try lock.withLock {
            if failClear { throw APIError.invalidResponse }
            saved = nil
            cleared = true
            let waiters = clearWaiters
            clearWaiters = []
            return waiters
        }
        for waiter in waiters { waiter.resume() }
    }
    func waitForClear() async {
        await withCheckedContinuation { continuation in
            lock.withLock {
                if cleared { continuation.resume() }
                else { clearWaiters.append(continuation) }
            }
        }
    }
    func setFailCommit(_ value: Bool) { lock.withLock { failCommit = value } }
    func setFailClear(_ value: Bool) { lock.withLock { failClear = value } }
    func seed(_ record: DesktopCredentialRecord) { lock.withLock { saved = record } }
    func prepareForClear() { lock.withLock { cleared = false } }
}

private func callback(for challenge: BrowserLoginChallenge) -> URL {
    URL(string: "drawoffer://auth/callback?code=desktop:0123456789abcdef.fixture&state=\(challenge.state)")!
}

private actor SessionTransport: DesktopRequesting {
    nonisolated let origin = URL(string: "https://api.example.test/")!
    struct Call: Sendable {
        let path: String
        let body: [String: String]?
        let access: String?
    }
    private(set) var calls: [Call] = []
    private var failure: APIError?
    private var hold = false
    private var heldPath = "/api/auth/desktop/refresh"
    private var failNextRefresh = false
    private var rejectBusiness = false
    private var imageFailures = 0
    private var release: CheckedContinuation<Void, Never>?
    private var entered: CheckedContinuation<Void, Never>?

    func setImageFailures(_ count: Int) { imageFailures = count }
    func setFailure(_ error: APIError?) { failure = error }
    func holdRefresh() { holdRequest(path: "/api/auth/desktop/refresh") }
    func holdRequest(path: String) { hold = true; heldPath = path }
    func failOneRefresh() { failNextRefresh = true }
    func setRejectBusiness() { rejectBusiness = true }
    func waitForRequest() async {
        if release != nil { return }
        await withCheckedContinuation { entered = $0 }
    }
    func releaseRequest() { hold = false; release?.resume(); release = nil }

    private(set) var datasetTarget: URL?
    func downloadDataset(id: String, to target: URL, limit: Int64, access: String?) async throws {
        datasetTarget = target; calls.append(Call(path:"/api/datasets/" + id + "/source",body:nil,access:access))
        if hold { await withCheckedContinuation { release = $0; entered?.resume(); entered = nil } }
        try Data("fictional private file".utf8).write(to:target)
    }
    func downloadImage(path: String, limit: Int, access: String?) async throws -> DesktopImage {
        calls.append(Call(path: path, body: nil, access: access))
        if path == heldPath, hold {
            await withCheckedContinuation { release = $0; entered?.resume(); entered = nil }
        }
        if imageFailures > 0 { imageFailures -= 1; throw APIError.unauthorized }
        return DesktopImage(data: Data(base64Encoded: String(PaperAssets.placeholder.split(separator: ",")[1]))!, contentType: "image/png")
    }

    func send<T: Decodable & Sendable>(_ type: T.Type, path: String, body: [String: String]?, access: String?) async throws -> T {
        calls.append(Call(path: path, body: body, access: access))
        if path == heldPath, hold {
            await withCheckedContinuation {
                release = $0
                entered?.resume()
                entered = nil
            }
        }
        if path == "/api/auth/desktop/refresh", failNextRefresh {
            failNextRefresh = false
            throw APIError.server(status: 503, code: "FIXTURE_LOST_RESPONSE")
        }
        if let failure { throw failure }
        if rejectBusiness && path == "/api/resume-templates" { throw APIError.unauthorized }
        let json: String
        if path == "/api/auth/desktop/refresh" || path == "/api/auth/desktop/browser/exchange" {
            json = """
            {"user":{"id":"1","email":null,"nickname":"张三","is_admin":false},
             "access_token":"fixture-access","refresh_token":"fixture-session.new-secret","expires_in":600,"session_protocol":1}
            """
        } else if path == "/api/auth/desktop/logout" {
            json = "{\"ok\":true}"
        } else if path == "/api/auth/desktop/me" {
            json = "{\"user\":{\"id\":\"1\",\"email\":null,\"nickname\":\"张三\",\"is_admin\":false}}"
        } else {
            json = "{\"templates\":[]}"
        }
        return try JSONDecoder().decode(type, from: Data(json.utf8))
    }
}

@Test func desktopConcurrentRequestsShareRefresh() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.holdRefresh()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let api = coordinator
    let requests = (0..<10).map { _ in Task { try await api.listResumeTemplates() } }
    await transport.waitForRequest()
    await transport.releaseRequest()
    for request in requests { _ = try await request.value }
    let calls = await transport.calls
    #expect(calls.filter { $0.path == "/api/auth/desktop/refresh" }.count == 1)
    #expect(calls.filter { $0.path == "/api/resume-templates" }.allSatisfy { $0.access == "fixture-access" })
    let saved = try #require(try store.load(scope: "fixture"))
    #expect(saved.refreshToken == "fixture-session.new-secret")
    #expect(saved.pending == nil)
}

@Test func desktopNetworkFailurePreservesFixedJournal() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.setFailure(.server(status: 503, code: "FIXTURE_OFFLINE"))
    let api = SessionCoordinator(transport: transport, tokens: store)
    await #expect(throws: APIError.server(status: 503, code: "FIXTURE_OFFLINE")) { try await api.listResumeTemplates() }
    let journal = try #require(try store.load(scope: "fixture")?.pending)
    await transport.setFailure(nil)
    _ = try await api.listResumeTemplates()
    let calls = await transport.calls
    #expect(calls.filter { $0.path == "/api/auth/desktop/refresh" }.allSatisfy { $0.body?["request_id"] == journal.requestID })
}

@Test func desktopSaveFailureCannotExposeAccess() async throws {
    let store = CredentialStore()
    store.setFailCommit(true)
    let transport = SessionTransport()
    let api = SessionCoordinator(transport: transport, tokens: store)
    await #expect(throws: APIError.invalidResponse) { try await api.listResumeTemplates() }
    let journal = try #require(try store.load(scope: "fixture")?.pending)
    #expect(await transport.calls.allSatisfy { $0.path != "/api/resume-templates" })
    store.setFailCommit(false)
    _ = try await api.listResumeTemplates()
    #expect(await transport.calls.filter { $0.path == "/api/auth/desktop/refresh" }.allSatisfy { $0.body?["request_id"] == journal.requestID })
}

@Test func desktopUnauthorizedClearsCredentials() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.setFailure(.unauthorized)
    let api = SessionCoordinator(transport: transport, tokens: store)
    await #expect(throws: APIError.unauthorized) { try await api.listResumeTemplates() }
    #expect(try store.load(scope: "fixture") == nil)
    #expect(try await api.currentUser() == nil)
}

@Test func desktopSignOutRejectsLateRefresh() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.holdRefresh()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let api = coordinator
    let request = Task { try await api.listResumeTemplates() }
    await transport.waitForRequest()
    let logout = Task { try await api.signOut() }
    await store.waitForClear()
    await transport.releaseRequest()
    try await logout.value
    await #expect(throws: APIError.unauthorized) { try await request.value }
    #expect(try store.load(scope: "fixture") == nil)
    let calls = await transport.calls
    #expect(calls.first { $0.path == "/api/auth/desktop/logout" }?.body?["refresh_token"] == "fixture-session.new-secret")
}

@Test func desktopSignOutRecoversFailedRefreshWithFixedJournal() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.holdRefresh()
    await transport.failOneRefresh()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let api = coordinator
    let request = Task { try await api.listResumeTemplates() }
    await transport.waitForRequest()
    let journal = try #require(try store.load(scope: "fixture")?.pending)
    let logout = Task { try await api.signOut() }
    await store.waitForClear()
    await transport.releaseRequest()
    try await logout.value
    await #expect(throws: APIError.server(status: 503, code: "FIXTURE_LOST_RESPONSE")) { try await request.value }
    let calls = await transport.calls
    let refreshes = calls.filter { $0.path == "/api/auth/desktop/refresh" }
    #expect(refreshes.count == 2)
    #expect(refreshes.allSatisfy { $0.body?["request_id"] == journal.requestID && $0.body?["refresh_token"] == journal.refreshToken })
    #expect(calls.first { $0.path == "/api/auth/desktop/logout" }?.body?["refresh_token"] == "fixture-session.new-secret")
    #expect(try store.load(scope: "fixture") == nil)
    #expect(try await api.currentUser() == nil)
}

@Test func desktopBeginLoginCannotUndoNewerSignOut() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.holdRequest(path: "/api/auth/desktop/logout")
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let login = Task { try await coordinator.beginBrowserLogin(clientVersion: "1.0.0") }
    await transport.waitForRequest()
    store.prepareForClear()
    let logout = Task { try await coordinator.signOut() }
    await store.waitForClear()
    await transport.releaseRequest()
    try await logout.value
    await #expect(throws: APIError.unauthorized) { try await login.value }
    #expect(try await coordinator.restore() == nil)
    #expect(await transport.calls.filter { $0.path == "/api/auth/desktop/logout" }.count == 1)
}

@Test func desktopRejectsUntrustedOrigins() {
    for value in ["http://api.example.test", "http://localhost:8000", "https://user:secret@api.example.test", "https://api.example.test/untrusted"] {
        #expect(throws: APIError.invalidResponse) { try DesktopTransport(origin: URL(string: value)!) }
    }
}

@Test func desktopLoginSaveFailureRetriesSameExchangeWithoutExposingAccess() async throws {
    let store = CredentialStore()
    try store.clear(scope: "fixture")
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let challenge = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
    store.setFailCommit(true)
    await #expect(throws: APIError.invalidResponse) { try await coordinator.completeBrowserLogin(callback: callback(for: challenge)) }
    #expect(try store.load(scope: "fixture") == nil)
    await #expect(throws: APIError.unauthorized) { try await coordinator.request([String: JSONValue].self, path: "/api/resume-templates") }
    store.setFailCommit(false)
    let user = try await coordinator.completeBrowserLogin(callback: callback(for: challenge))
    #expect(user.id == "1")
    #expect(await transport.calls.filter { $0.path == "/api/auth/desktop/browser/exchange" }.count == 1)
    #expect(try store.load(scope: "fixture")?.refreshToken == "fixture-session.new-secret")
}

@Test func desktopCancelledLoginWaiterCanRetrySharedExchange() async throws {
    let store = CredentialStore()
    try store.clear(scope: "fixture")
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let challenge = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
    await transport.holdRequest(path: "/api/auth/desktop/browser/exchange")
    let waiter = Task { try await coordinator.completeBrowserLogin(callback: callback(for: challenge)) }
    await transport.waitForRequest()
    waiter.cancel()
    await #expect(throws: CancellationError.self) { try await waiter.value }
    #expect(try store.load(scope: "fixture") == nil)
    await transport.releaseRequest()
    #expect(try await coordinator.completeBrowserLogin(callback: callback(for: challenge)).id == "1")
    #expect(await transport.calls.filter { $0.path == "/api/auth/desktop/browser/exchange" }.count == 1)
}

@Test func desktopSignOutRejectsLateExchangeAndRevokesIssuedToken() async throws {
    let store = CredentialStore()
    try store.clear(scope: "fixture")
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let challenge = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
    await transport.holdRequest(path: "/api/auth/desktop/browser/exchange")
    let waiter = Task { try await coordinator.completeBrowserLogin(callback: callback(for: challenge)) }
    await transport.waitForRequest()
    store.prepareForClear()
    let logout = Task { try await coordinator.signOut() }
    await store.waitForClear()
    await transport.releaseRequest()
    try await logout.value
    await #expect(throws: APIError.unauthorized) { try await waiter.value }
    #expect(try store.load(scope: "fixture") == nil)
    #expect(await transport.calls.first { $0.path == "/api/auth/desktop/logout" }?.body?["refresh_token"] == "fixture-session.new-secret")
}

@Test func desktopSecondBusinessUnauthorizedInvalidatesWithoutInfiniteRetry() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.setRejectBusiness()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    await #expect(throws: APIError.unauthorized) { try await coordinator.request([String: JSONValue].self, path: "/api/resume-templates") }
    let calls = await transport.calls
    #expect(calls.filter { $0.path == "/api/resume-templates" }.count == 2)
    #expect(calls.filter { $0.path == "/api/auth/desktop/refresh" }.count == 2)
    #expect(try store.load(scope: "fixture") == nil)
    #expect(try await coordinator.restore() == nil)
}

@Test func desktopOldRefreshJournalIsResentAndOnlyTheServerCanEndTheSession() async throws {
    // 续期没等到结果就离线了很久：原样重发，后端接受就继续登录
    let journal = RefreshJournal(requestID: UUID().uuidString, refreshToken: "fixture-token", startedAt: Date().addingTimeInterval(-86_400))
    let record = DesktopCredentialRecord(accountID: "1", refreshToken: "fixture-token", generation: UUID(), pending: journal)
    let store = CredentialStore()
    store.seed(record)
    let transport = SessionTransport()
    _ = try await SessionCoordinator(transport: transport, tokens: store).refresh()
    let sent = await transport.calls.filter { $0.path == "/api/auth/desktop/refresh" }
    #expect(sent.count == 1 && sent[0].body?["request_id"] == journal.requestID && sent[0].body?["refresh_token"] == "fixture-token")
    #expect(try store.load(scope: "fixture")?.pending == nil)
    #expect(try store.load(scope: "fixture")?.refreshToken == "fixture-session.new-secret")

    // 后端说旧令牌已经用过且超时（401）：这时才清掉登录
    let rejectedStore = CredentialStore()
    rejectedStore.seed(record)
    let rejecting = SessionTransport()
    await rejecting.setFailure(.unauthorized)
    let rejected = SessionCoordinator(transport: rejecting, tokens: rejectedStore)
    await #expect(throws: APIError.unauthorized) { try await rejected.restore() }
    #expect(try rejectedStore.load(scope: "fixture") == nil)
}

@Test func desktopStorageClearFailureRemainsDisabledAndCanRetryCleanup() async throws {
    let store = CredentialStore()
    store.setFailClear(true)
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    await #expect(throws: APIError.invalidResponse) { try await coordinator.signOut() }
    #expect(await transport.calls.filter { $0.path == "/api/auth/desktop/logout" }.count == 1)
    #expect(try store.load(scope: "fixture") != nil)
    #expect(try await coordinator.restore() == nil)
    await #expect(throws: APIError.unauthorized) { try await coordinator.request([String: JSONValue].self, path: "/api/resume-templates") }
    store.setFailClear(false)
    try await coordinator.signOut()
    #expect(try store.load(scope: "fixture") == nil)
}

@Test func desktopRemoteLogoutFailureCanRetryAfterLocalCredentialsWereCleared() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    await transport.setFailure(.server(status: 503, code: "FIXTURE_OFFLINE"))
    await #expect(throws: APIError.server(status: 503, code: "REMOTE_LOGOUT_UNCONFIRMED")) { try await coordinator.signOut() }
    #expect(try store.load(scope: "fixture") == nil)
    await transport.setFailure(nil)
    try await coordinator.signOut()
    let logouts = await transport.calls.filter { $0.path == "/api/auth/desktop/logout" }
    #expect(logouts.count == 2)
    #expect(logouts.allSatisfy { $0.body?["refresh_token"] == "fixture-session.old-secret" })
    #expect(try await coordinator.restore() == nil)
}

@Test func desktopCancelledRefreshWaiterReturnsBeforeNetworkAndRetrySharesFlight() async throws {
    let store = CredentialStore()
    let transport = SessionTransport()
    await transport.holdRefresh()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let waiter = Task { try await coordinator.request([String: JSONValue].self, path: "/api/resume-templates") }
    await transport.waitForRequest()
    waiter.cancel()
    await #expect(throws: CancellationError.self) { try await waiter.value }
    #expect(try store.load(scope: "fixture")?.pending != nil)
    let retry = Task { try await coordinator.request([String: JSONValue].self, path: "/api/resume-templates") }
    await transport.releaseRequest()
    _ = try await retry.value
    #expect(await transport.calls.filter { $0.path == "/api/auth/desktop/refresh" }.count == 1)
    #expect(await transport.calls.filter { $0.path == "/api/resume-templates" }.count == 1)
    #expect(try store.load(scope: "fixture")?.pending == nil)
}


private func imagePaper(_ file: String = "a.png") -> ResumeRenderRequest {
    ResumeRenderRequest(title: "虚构头像", data: .object(["media_kind": .string("avatar"), "src": .string("/api/resumes/42/assets/" + file)]), style: .null, layoutPlan: .null)
}

@Test func desktopPrivateImageUsesAccessAndRejectsLateResultAfterLogout() async throws {
    let store = CredentialStore(), transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    await transport.holdRequest(path: "/api/resumes/42/assets/a.png")
    let task = Task { try await coordinator.preparePaper(imagePaper()) }
    await transport.waitForRequest()
    try await coordinator.signOut()
    await transport.releaseRequest()
    await #expect(throws: APIError.unauthorized) { try await task.value }
    #expect(await transport.calls.first { $0.path.hasSuffix("a.png") }?.access == "fixture-access")
    #expect(try store.load(scope: "fixture") == nil)
}

@Test func desktopPrivateImageUnauthorizedRefreshesOnceThenInvalidates() async throws {
    let store = CredentialStore(), transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    await transport.setImageFailures(1)
    let prepared = try await coordinator.preparePaper(imagePaper())
    #expect(prepared.missingImageCount == 0)
    #expect(await transport.calls.filter { $0.path.hasSuffix("a.png") }.count == 2)
    // 同一路径的图片已在内存缓存里；换一张没读过的图验证连续 401 时失效登录
    _ = try await coordinator.preparePaper(imagePaper())
    #expect(await transport.calls.filter { $0.path.hasSuffix("a.png") }.count == 2)
    await transport.setImageFailures(2)
    await #expect(throws: APIError.unauthorized) { try await coordinator.preparePaper(imagePaper("b.png")) }
    #expect(try store.load(scope: "fixture") == nil)
}

@Test func libraryDownloadAfterLogoutRejectsAndCleansPrivateTemporaryFile() async throws {
    let store = CredentialStore(), transport = SessionTransport()
    let coordinator = SessionCoordinator(transport:transport,tokens:store)
    _ = try await coordinator.request([String:JSONValue].self,path:"/api/resume-templates")
    await transport.holdRequest(path:"/api/datasets/1/source")
    let pending = Task { try await coordinator.downloadDataset(id:"1",limit:1024) }
    await transport.waitForRequest(); let target = try #require(await transport.datasetTarget)
    try await coordinator.signOut(); await transport.releaseRequest()
    await #expect(throws: APIError.unauthorized) { try await pending.value }
    #expect(!FileManager.default.fileExists(atPath:target.deletingLastPathComponent().path))
}


@Test func desktopBrowserLoginRequiresMatchingStateAndKeepsVerifierPrivate() async throws {
    let store = CredentialStore()
    try store.clear(scope: "fixture")
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let challenge = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
    let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: challenge.authorizeURL, resolvingAgainstBaseURL: false)?.queryItems ?? [])
        .map { ($0.name, $0.value ?? "") })
    #expect(challenge.authorizeURL.path == "/desktop-login")
    #expect(query["challenge"]?.count == 43)
    #expect(query["state"] == challenge.state)
    #expect(query["platform"] == "macos")

    let forged = URL(string: "drawoffer://auth/callback?code=desktop:0123456789abcdef.fixture&state=forged")!
    await #expect(throws: APIError.server(status: 400, code: "LOGIN_CALLBACK_INVALID")) { try await coordinator.completeBrowserLogin(callback: forged) }
    #expect(await transport.calls.contains { $0.path == "/api/auth/desktop/browser/exchange" } == false)

    let callback = URL(string: "drawoffer://auth/callback?code=desktop:0123456789abcdef.fixture&state=\(challenge.state)")!
    let user = try await coordinator.completeBrowserLogin(callback: callback)
    #expect(user.id == "1")
    let exchange = await transport.calls.first { $0.path == "/api/auth/desktop/browser/exchange" }
    #expect(exchange?.body?["code"] == "desktop:0123456789abcdef.fixture")
    #expect(exchange?.body?["code_verifier"]?.count == 43)
    #expect(exchange?.body?["code_verifier"] != query["challenge"])
    #expect(try store.load(scope: "fixture")?.refreshToken == "fixture-session.new-secret")
    // The challenge is single use.
    await #expect(throws: APIError.unauthorized) { try await coordinator.completeBrowserLogin(callback: callback) }
}

@Test func desktopBrowserLoginRejectsCallbackAfterSignOut() async throws {
    let store = CredentialStore()
    try store.clear(scope: "fixture")
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let challenge = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
    try await coordinator.signOut()
    let callback = URL(string: "drawoffer://auth/callback?code=desktop:0123456789abcdef.fixture&state=\(challenge.state)")!
    await #expect(throws: APIError.unauthorized) { try await coordinator.completeBrowserLogin(callback: callback) }
    #expect(await transport.calls.contains { $0.path == "/api/auth/desktop/browser/exchange" } == false)
}

/// 网页自动跳转的同时用户又点了“打开 DrawOffer”：两次回调共用一次领取，都算成功。
@Test func desktopBrowserLoginSharesOneExchangeBetweenRepeatedCallbacks() async throws {
    let store = CredentialStore()
    try store.clear(scope: "fixture")
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: store)
    let challenge = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
    await transport.holdRequest(path: "/api/auth/desktop/browser/exchange")
    let first = Task { try await coordinator.completeBrowserLogin(callback: callback(for: challenge)) }
    await transport.waitForRequest()
    let second = Task { try await coordinator.completeBrowserLogin(callback: callback(for: challenge)) }
    try await Task.sleep(for: .milliseconds(50))
    await transport.releaseRequest()
    #expect(try await first.value.id == "1")
    #expect(try await second.value.id == "1")
    #expect(await transport.calls.filter { $0.path == "/api/auth/desktop/browser/exchange" }.count == 1)
}

@MainActor private func guestStore(_ transport: SessionTransport) async throws -> SessionStore {
    let tokens = CredentialStore()
    try tokens.clear(scope: "fixture")
    let session = SessionStore(api: SessionCoordinator(transport: transport, tokens: tokens))
    await session.restore()
    return session
}

private func callback(for page: URL) -> URL {
    let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
    return URL(string: "drawoffer://auth/callback?code=desktop:0123456789abcdef.fixture&state=\(state)")!
}

@MainActor @Test func reopeningTheLoginPageKeepsEarlierTabsValid() async throws {
    let session = try await guestStore(SessionTransport())
    let first = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    let reopened = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    #expect(first == reopened && session.browserLoginPending)
    await session.completeBrowserLogin(callback: callback(for: first))
    guard case .signedIn = session.phase else { Issue.record("先打开的标签页应能完成登录"); return }
    #expect(!session.browserLoginPending && session.errorMessage == nil)
}

@MainActor @Test func strayCallbackDoesNotCancelTheLogin() async throws {
    let session = try await guestStore(SessionTransport())
    let page = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    await session.completeBrowserLogin(callback: URL(string: "drawoffer://auth/callback?code=stale&state=stale")!)
    #expect(session.browserLoginPending && session.errorMessage != nil && session.phase == .signedOut)
    await session.completeBrowserLogin(callback: callback(for: page))
    guard case .signedIn = session.phase else { Issue.record("正确的回调应能完成登录"); return }
    #expect(session.errorMessage == nil)
}

@MainActor @Test func failedOrAbandonedLoginStartsOverWithANewPage() async throws {
    let transport = SessionTransport()
    let session = try await guestStore(transport)
    let expired = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    await transport.setFailure(.server(status: 410, code: "LOGIN_CHALLENGE_EXPIRED"))
    await session.completeBrowserLogin(callback: callback(for: expired))
    #expect(!session.browserLoginPending && session.errorMessage != nil)
    await transport.setFailure(nil)
    let next = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    #expect(next != expired)
    await session.signOut()
    #expect(!session.browserLoginPending)
    #expect(try await session.beginBrowserLogin(clientVersion: "1.0.0") != next)
}

/// 等待页点“返回”：回到登录页，旧网页的回调不再起作用，再点登录是新地址。
@MainActor @Test func goingBackStopsWaitingAndTheNextLoginIsFresh() async throws {
    let session = try await guestStore(SessionTransport())
    let old = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    session.cancelBrowserLogin()
    #expect(!session.browserLoginPending && session.errorMessage == nil && session.phase == .signedOut)
    await session.completeBrowserLogin(callback: callback(for: old))
    #expect(session.phase == .signedOut && session.errorMessage == nil)
    let next = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    #expect(next != old)
    await session.completeBrowserLogin(callback: callback(for: next))
    guard case .signedIn = session.phase else { Issue.record("返回后重新登录应能完成"); return }
}

/// 授权码正在领取时点“返回”：领取成功就照常进入，不留下“界面没登录、本机有凭据”。
@MainActor @Test func goingBackWhileTheCodeIsExchangedStillSignsIn() async throws {
    let transport = SessionTransport()
    let session = try await guestStore(transport)
    let page = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    await transport.holdRequest(path: "/api/auth/desktop/browser/exchange")
    let finishing = Task { await session.completeBrowserLogin(callback: callback(for: page)) }
    await transport.waitForRequest()
    session.cancelBrowserLogin()
    await transport.releaseRequest()
    await finishing.value
    guard case .signedIn = session.phase else { Issue.record("已领取的登录应照常进入"); return }
}

/// 旧会话在服务端已经失效（401）时算撤销完成，不能一直挡住重新登录。
@MainActor @Test func deadSavedSessionDoesNotBlockSigningInAgain() async throws {
    let transport = SessionTransport(), tokens = CredentialStore()
    let session = SessionStore(api: SessionCoordinator(transport: transport, tokens: tokens))
    await transport.setFailure(.server(status: 503, code: "FIXTURE_OFFLINE"))
    await session.restore()
    #expect(session.phase == .restoring && session.errorMessage != nil)
    #expect(try tokens.load(scope: "fixture")?.pending != nil, "没连上时凭据还在")
    await transport.setFailure(.unauthorized)
    _ = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    #expect(session.browserLoginPending && session.phase == .signedOut)
}

/// 撤销旧会话时断网：停在登录页，网络好了再点就能打开。
@MainActor @Test func openingTheLoginPageRecoversAfterANetworkFailure() async throws {
    let transport = SessionTransport()
    let session = SessionStore(api: SessionCoordinator(transport: transport, tokens: CredentialStore()))
    await transport.setFailure(.server(status: 503, code: "FIXTURE_OFFLINE"))
    await #expect(throws: APIError.server(status: 503, code: "REMOTE_LOGOUT_UNCONFIRMED")) { try await session.beginBrowserLogin(clientVersion: "1.0.0") }
    #expect(session.phase == .signedOut && !session.browserLoginPending)
    await transport.setFailure(nil)
    let page = try await session.beginBrowserLogin(clientVersion: "1.0.0")
    await session.completeBrowserLogin(callback: callback(for: page))
    guard case .signedIn = session.phase else { Issue.record("网络恢复后应能登录"); return }
}

/// 领取还没回来就退出、领取随后失败：没有凭据可撤销，下一次登录照常。
@Test func failedExchangeDuringSignOutDoesNotBlockTheNextLogin() async throws {
    let tokens = CredentialStore()
    try tokens.clear(scope: "fixture")
    let transport = SessionTransport()
    let coordinator = SessionCoordinator(transport: transport, tokens: tokens)
    let challenge = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
    await transport.holdRequest(path: "/api/auth/desktop/browser/exchange")
    let waiter = Task { try await coordinator.completeBrowserLogin(callback: callback(for: challenge)) }
    await transport.waitForRequest()
    tokens.prepareForClear()
    let logout = Task { try await coordinator.signOut() }
    await tokens.waitForClear()
    await transport.setFailure(.server(status: 503, code: "FIXTURE_OFFLINE"))
    await transport.releaseRequest()
    try await logout.value
    await #expect(throws: (any Error).self) { try await waiter.value }
    await transport.setFailure(nil)
    _ = try await coordinator.beginBrowserLogin(clientVersion: "1.0.0")
}

/// 通知走异步流，等状态变过来；最多等两秒。
@MainActor private func settles(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<200 { if condition() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
    return condition()
}

@MainActor private func signedInStore(_ transport: SessionTransport) async throws -> (SessionStore, SessionCoordinator) {
    let api = SessionCoordinator(transport: transport, tokens: CredentialStore())
    let session = SessionStore(api: api)
    await session.restore()
    guard case .signedIn = session.phase else { throw APIError.unauthorized }
    return (session, api)
}

/// 界面不再各自判断 401：任何请求续期失败，登录状态都由 `SessionStore` 统一改。
@MainActor @Test func expiredSessionSignsOutWithoutTheViewsHelp() async throws {
    let transport = SessionTransport()
    let (session, api) = try await signedInStore(transport)
    await transport.setFailure(.unauthorized)
    await #expect(throws: APIError.unauthorized) { try await api.listResumeTemplates() }
    #expect(await settles { session.phase == .signedOut })
    #expect(session.errorMessage != nil)
}

@MainActor @Test func serverErrorsKeepTheSession() async throws {
    let transport = SessionTransport()
    let (session, api) = try await signedInStore(transport)
    await transport.setFailure(.server(status: 503, code: "FIXTURE_OFFLINE"))
    await #expect(throws: APIError.server(status: 503, code: "FIXTURE_OFFLINE")) { try await api.listResumeTemplates() }
    try await Task.sleep(for: .milliseconds(100))
    guard case .signedIn = session.phase else { Issue.record("5xx 不该退出登录"); return }
}
