import Foundation

/// 界面使用的全部接口能力。App 注入 `SessionCoordinator`；Mock 仅用于离线测试。
/// 普通 JSON 接口不在这里加方法：在 `API/Endpoints/` 写成 `Endpoint`，用 `send(_:)` 调用；这里只放上传、下载、流式与登录。
public protocol APIClient: Sendable {
    /// 站点地址；离线 Mock 没有。
    var origin: URL? { get }
    /// 登录已失效的通知，见 `SessionStore`；`sessionEnded` 用来确认收到通知时确实没有可用会话。
    func authenticationFailures() -> AsyncStream<Void>
    func sessionEnded() async -> Bool
    /// 登录页与新手引导读的公开开关，不需要登录。
    func capabilities() async throws -> DesktopCapabilities
    func authCapabilities() async throws -> JSONValue
    /// 未登录也能用的接口（匿名反馈、交流群链接）。
    func anonymousRequest(path: String, method: String, body: JSONValue?) async throws -> JSONValue
    func beginLogin(clientVersion: String) async throws -> DesktopLoginChallenge
    func loginStatus(_ challenge: DesktopLoginChallenge) async throws -> String
    func completeLogin(_ challenge: DesktopLoginChallenge) async throws -> User
    func beginBrowserLogin(clientVersion: String) async throws -> BrowserLoginChallenge
    func completeBrowserLogin(callback: URL) async throws -> User
    /// 上传资料，进度是已发送字节与总字节；超过 4 MiB 走分片通道。
    func uploadDataset(_ upload: DatasetUpload, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> JSONValue
    /// 公共上传通道 `/api/uploads`：开始、查询、传一片、完成、取消（后台录音上传用）。
    func startPieceUpload(_ start: PieceUploadStart, key: String) async throws -> PieceUploadState
    func pieceUploadState(_ id: String) async throws -> PieceUploadState
    func putPiece(_ id: String, index: Int, data: Data, progress: @escaping @Sendable (Int64) -> Void) async throws
    func completePieceUpload(_ id: String) async throws -> PieceUploadState
    func cancelPieceUpload(_ id: String) async throws
    func downloadDataset(id: String, limit: Int64) async throws -> DatasetFile
    func careerRequest(path: String, method: String, query: [String: String], body: JSONValue?) async throws -> JSONValue
    func currentUser() async throws -> User?
    func signIn(email: String, password: String) async throws -> User
    func signOut() async throws
    func preparePaper(_ request: ResumeRenderRequest) async throws -> PaperPreparation
    func listResumeTemplates() async throws -> [ResumeTemplate]
    func listResumes() async throws -> [ResumeSummary]
    /// 简历列表与默认简历（`default_resume_id`）。
    func listResumePage() async throws -> (resumes: [ResumeSummary], defaultID: String?)
    func uploadAgentAttachment(_ upload: AgentAttachmentUpload) async throws -> JSONValue
    func inviteMiniProgramCode() async throws -> Data
    func downloadResumePDF(id: String, lockVersion: Int) async throws -> Data
    func streamAgent(path: String, method: String, body: JSONValue?, onEvent: @MainActor @Sendable (AgentEvent) async -> Void) async throws
    func importResume(_ upload: ResumeImportUpload) async throws -> JSONValue
    func accountAvatar(path: String) async throws -> Data
    func resumeImage(path: String) async throws -> (data: Data, contentType: String)
    func mockAudio(path: String, method: String, body: JSONValue?) async throws -> Data
    func speechSocket(interviewID: String, questionID: String, purpose: String, local: Bool) async throws -> URLSessionWebSocketTask
    /// 作废可变读缓存：窗口回到前台、轮询刷新前调用，确保读到服务端最新状态。
    func purgeCache() async
    /// 实时事件流；服务端没有启用时抛 404。
    func streamEvents(onEvent: @escaping @Sendable (UserEvent) async -> Void) async throws
}

public enum APIError: Error, Equatable {
    case unauthorized
    case server(status: Int, code: String)
    case invalidResponse
}

/// 离线 mock：客户端不携带模板，登录后模板列表为空，真实目录只来自 `GET /api/resume-templates`。
/// 需后端：登录目前不校验密码，任意邮箱都能进。
public actor MockAPIClient: APIClient {
    private var user: User?

    public init(signedIn: Bool = false) {
        user = signedIn ? MockAPIClient.previewUser : nil
    }

    public static let previewUser = User(id: "1", email: "v3-preview@example.com", nickname: "预览用户", isAdmin: false)

    public func currentUser() async throws -> User? { user }

    public func signIn(email: String, password: String) async throws -> User {
        guard !email.isEmpty, !password.isEmpty else { throw APIError.server(status: 400, code: "INVALID_CREDENTIALS") }
        let signedIn = User(id: "1", email: email, nickname: email.split(separator: "@").first.map(String.init) ?? "用户", isAdmin: false)
        user = signedIn
        return signedIn
    }

    public func signOut() async throws { user = nil }

    public func listResumeTemplates() async throws -> [ResumeTemplate] {
        guard user != nil else { throw APIError.unauthorized }
        return []
    }
}


extension APIClient {
    public var origin: URL? { nil }
    public func authenticationFailures() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    public func sessionEnded() async -> Bool { true }
    public func capabilities() async throws -> DesktopCapabilities { throw APIError.invalidResponse }
    public func authCapabilities() async throws -> JSONValue { throw APIError.invalidResponse }
    public func anonymousRequest(path: String, method: String, body: JSONValue?) async throws -> JSONValue { throw APIError.invalidResponse }
    public func beginLogin(clientVersion: String) async throws -> DesktopLoginChallenge { throw APIError.invalidResponse }
    public func loginStatus(_ challenge: DesktopLoginChallenge) async throws -> String { throw APIError.invalidResponse }
    public func completeLogin(_ challenge: DesktopLoginChallenge) async throws -> User { throw APIError.invalidResponse }
    public func beginBrowserLogin(clientVersion: String) async throws -> BrowserLoginChallenge { throw APIError.invalidResponse }
    public func completeBrowserLogin(callback: URL) async throws -> User { throw APIError.invalidResponse }
    public func listResumePage() async throws -> (resumes: [ResumeSummary], defaultID: String?) { throw APIError.unauthorized }
    public func uploadAgentAttachment(_ upload: AgentAttachmentUpload) async throws -> JSONValue { throw APIError.unauthorized }
    public func inviteMiniProgramCode() async throws -> Data { throw APIError.unauthorized }
    public func purgeCache() async {}
    public func streamEvents(onEvent: @escaping @Sendable (UserEvent) async -> Void) async throws { throw APIError.server(status: 404, code: "NOT_FOUND") }
    public func uploadDataset(_ upload: DatasetUpload) async throws -> JSONValue { try await uploadDataset(upload, progress: { _, _ in }) }
    public func uploadDataset(_ upload: DatasetUpload, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> JSONValue { throw APIError.unauthorized }
    public func startPieceUpload(_ start: PieceUploadStart, key: String) async throws -> PieceUploadState { throw APIError.unauthorized }
    public func pieceUploadState(_ id: String) async throws -> PieceUploadState { throw APIError.unauthorized }
    public func putPiece(_ id: String, index: Int, data: Data, progress: @escaping @Sendable (Int64) -> Void) async throws { throw APIError.unauthorized }
    public func completePieceUpload(_ id: String) async throws -> PieceUploadState { throw APIError.unauthorized }
    public func cancelPieceUpload(_ id: String) async throws { throw APIError.unauthorized }
    public func downloadDataset(id: String, limit: Int64) async throws -> DatasetFile { throw APIError.unauthorized }
    public func careerRequest(path: String, method: String = "GET", query: [String: String] = [:], body: JSONValue? = nil) async throws -> JSONValue { throw APIError.unauthorized }
    public func listResumes() async throws -> [ResumeSummary] { throw APIError.unauthorized }
    public func downloadResumePDF(id: String, lockVersion: Int) async throws -> Data { throw APIError.unauthorized }
    public func streamAgent(path: String, method: String, body: JSONValue?, onEvent: @MainActor @Sendable (AgentEvent) async -> Void) async throws { throw APIError.unauthorized }
    public func importResume(_ upload: ResumeImportUpload) async throws -> JSONValue { throw APIError.unauthorized }
    public func accountAvatar(path: String) async throws -> Data { throw APIError.unauthorized }
    public func resumeImage(path: String) async throws -> (data: Data, contentType: String) { throw APIError.unauthorized }
    public func mockAudio(path: String, method: String, body: JSONValue?) async throws -> Data { throw APIError.unauthorized }
    public func speechSocket(interviewID: String, questionID: String, purpose: String, local: Bool) async throws -> URLSessionWebSocketTask { throw APIError.unauthorized }
    public func preparePaper(_ request: ResumeRenderRequest) async throws -> PaperPreparation {
        try await PaperAssets.prepare(request, account: "") { _, _ in throw APIError.invalidResponse }
    }
}

/// `GET /api/events` 的一条事件：`ready` 表示刚连上或期间可能丢了事件（全部重读），`change` 是某个后台任务状态变了。
public enum UserEvent: Sendable, Equatable {
    case ready
    case change(topic: String, ref: String?)
}

/// 把分片发送接到带登录态的客户端上：每个请求各自走一遍刷新与重试登录。
public struct APIPieceTransport: PieceTransport {
    public let api: any APIClient
    public init(api: any APIClient) { self.api = api }
    public func state(_ id: String) async throws -> PieceUploadState { try await api.pieceUploadState(id) }
    public func put(_ id: String, index: Int, data: Data, progress: @escaping @Sendable (Int64) -> Void) async throws {
        try await api.putPiece(id, index: index, data: data, progress: progress)
    }
    public func complete(_ id: String) async throws -> PieceUploadState { try await api.completePieceUpload(id) }
}
