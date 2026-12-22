import Foundation
import os

private final class RedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

protocol DesktopRequesting: Sendable {
    func uploadDataset(_ upload: DatasetUpload, access: String?) async throws -> JSONValue
    func uploadAgentAttachment(_ upload: AgentAttachmentUpload, access: String?) async throws -> JSONValue
    func startPieceUpload(_ start: PieceUploadStart, key: String, access: String?) async throws -> PieceUploadState
    func pieceUploadState(_ id: String, access: String?) async throws -> PieceUploadState
    func putPiece(_ id: String, index: Int, data: Data, access: String?, progress: @escaping @Sendable (Int64) -> Void) async throws
    func completePieceUpload(_ id: String, access: String?) async throws -> PieceUploadState
    func cancelPieceUpload(_ id: String, access: String?) async throws
    func downloadDataset(id: String, to: URL, limit: Int64, access: String?) async throws
    var origin: URL { get }
    func downloadImage(path: String, limit: Int, access: String?) async throws -> DesktopImage
    func downloadResumePDF(id: String, lockVersion: Int, limit: Int, access: String?) async throws -> Data
    func streamAgent(path: String, method: String, body: JSONValue?, access: String?, onEvent: @MainActor @Sendable (AgentEvent) async -> Void) async throws
    func importResume(_ upload: ResumeImportUpload, access: String?) async throws -> JSONValue
    func mockAudio(path: String, method: String, body: JSONValue?, access: String?) async throws -> Data
    func speechSocket(path: String, query: [String: String], access: String?) throws -> URLSessionWebSocketTask
    func career(path: String, method: String, query: [String: String], body: JSONValue?, access: String?) async throws -> JSONValue
    /// 带 `If-None-Match` 的 GET：服务端回 304 时 `value` 为 nil，调用方用自己留着的那份。
    func validated(path: String, query: [String: String], etag: String?, access: String?) async throws -> (value: JSONValue?, etag: String?)
    func send<T: Decodable & Sendable>(_ type: T.Type, path: String, body: [String: String]?, access: String?) async throws -> T
    func events(access: String?, onEvent: @escaping @Sendable (UserEvent) async -> Void) async throws
}

extension DesktopRequesting {
    func uploadDataset(_ upload: DatasetUpload, access: String?) async throws -> JSONValue { throw APIError.invalidResponse }
    func uploadAgentAttachment(_ upload: AgentAttachmentUpload, access: String?) async throws -> JSONValue { throw APIError.invalidResponse }
    func startPieceUpload(_ start: PieceUploadStart, key: String, access: String?) async throws -> PieceUploadState { throw APIError.invalidResponse }
    func pieceUploadState(_ id: String, access: String?) async throws -> PieceUploadState { throw APIError.invalidResponse }
    func putPiece(_ id: String, index: Int, data: Data, access: String?, progress: @escaping @Sendable (Int64) -> Void) async throws { throw APIError.invalidResponse }
    func completePieceUpload(_ id: String, access: String?) async throws -> PieceUploadState { throw APIError.invalidResponse }
    func cancelPieceUpload(_ id: String, access: String?) async throws { throw APIError.invalidResponse }
    func downloadDataset(id: String, to: URL, limit: Int64, access: String?) async throws { throw APIError.invalidResponse }
    func career(path: String, method: String, query: [String: String], body: JSONValue?, access: String?) async throws -> JSONValue { throw APIError.invalidResponse }
    func downloadImage(path: String, limit: Int, access: String?) async throws -> DesktopImage { throw APIError.invalidResponse }
    func downloadResumePDF(id: String, lockVersion: Int, limit: Int, access: String?) async throws -> Data { throw APIError.invalidResponse }
    func streamAgent(path: String, method: String, body: JSONValue?, access: String?, onEvent: @MainActor @Sendable (AgentEvent) async -> Void) async throws { throw APIError.invalidResponse }
    func importResume(_ upload: ResumeImportUpload, access: String?) async throws -> JSONValue { throw APIError.invalidResponse }
    func mockAudio(path: String, method: String, body: JSONValue?, access: String?) async throws -> Data { throw APIError.invalidResponse }
    func speechSocket(path: String, query: [String: String], access: String?) throws -> URLSessionWebSocketTask { throw APIError.invalidResponse }
    func events(access: String?, onEvent: @escaping @Sendable (UserEvent) async -> Void) async throws { throw APIError.server(status: 404, code: "NOT_FOUND") }
    func validated(path: String, query: [String: String], etag: String?, access: String?) async throws -> (value: JSONValue?, etag: String?) {
        (try await career(path: path, method: "GET", query: query, body: nil, access: access), nil)
    }
    func send<T: Decodable & Sendable>(_ type: T.Type, path: String, body: [String: String]? = nil) async throws -> T {
        try await send(type, path: path, body: body, access: nil)
    }
}

final class DesktopTransport: DesktopRequesting {
    let origin: URL
    let session: URLSession
    static let log = Logger(subsystem: "com.linkresume.desktop", category: "api")

    init(origin: URL, allowLocalHTTP: Bool = false, protocolClasses: [AnyClass]? = nil) throws {
        guard let host = origin.host, !host.isEmpty,
              origin.user == nil, origin.password == nil, origin.query == nil, origin.fragment == nil,
              origin.path.isEmpty || origin.path == "/",
              origin.scheme == "https" || (allowLocalHTTP && origin.scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(origin.host ?? "")) else {
            throw APIError.invalidResponse
        }
        self.origin = origin.appendingPathComponent("")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        // 不交给系统缓存：304 只在 `validated` 里由我们自己带 If-None-Match、自己留缓存体时处理。
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.protocolClasses = protocolClasses
        session = URLSession(configuration: configuration, delegate: RedirectBlocker(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    // MARK: 公共部分：拼请求、读响应、解错误码

    /// 所有请求从这里出：带 Bearer 与请求号，不带 Cookie、不走系统缓存、不跟随重定向（会话的 `RedirectBlocker`）。
    func makeRequest(_ path: String, method: String = "GET", query: [URLQueryItem] = [], accept: String? = nil, timeout: TimeInterval = 180, access: String?) throws -> URLRequest {
        guard path.hasPrefix("/api/"), !path.contains(".."), !path.contains("?"), !path.contains("#"),
              var url = URLComponents(url: origin.appending(path: path), resolvingAgainstBaseURL: false) else { throw APIError.invalidResponse }
        if !query.isEmpty {
            url.queryItems = query
            // URLComponents 不转义「+」，后端按表单规则会把它读成空格（搜「C++」变成「C  」）。
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = url.url else { throw APIError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Request-ID")
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        if let access { request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization") }
        return request
    }

    /// 错误响应统一成 `APIError`：401 是登录失效，其余带后端的 `error` 码。
    static func failure(_ status: Int, body: Data) -> any Error {
        if status == 401 { return APIError.unauthorized }
        let value = try? JSONValue(data: body)
        // 排期撞上本人另一场安排：带回被占用的那一场，界面据此说清是哪家哪一轮（Web `scheduleOverlapMessage`）。
        if let overlap = ScheduleOverlapError(status: status, body: value) { return overlap }
        return APIError.server(status: status, code: value?["error"]?.stringValue ?? "HTTP_\(status)")
    }

    /// 一次性读完的响应：2xx 返回正文，其余抛错。
    func load(_ request: URLRequest, upload: Upload? = nil, limit: Int = .max) async throws -> (data: Data, http: HTTPURLResponse) {
        let (data, response) = switch upload {
        case .none: try await session.data(for: request)
        case .data(let body, let progress): try await session.upload(for: request, from: body, delegate: progress.map(PieceProgressDelegate.init))
        case .file(let file): try await session.upload(for: request, fromFile: file)
        }
        guard let http = response as? HTTPURLResponse, data.count <= limit else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw Self.failure(http.statusCode, body: data) }
        return (data, http)
    }
    enum Upload { case data(Data, progress: (@Sendable (Int64) -> Void)? = nil), file(URL) }

    static func json(_ data: Data, _ http: HTTPURLResponse) throws -> JSONValue {
        http.statusCode == 204 || data.isEmpty ? .null : try JSONValue(data: data)
    }

    /// 边收边读的响应（SSE、文件）：只接受 200，错误体最多读 16 KiB 取错误码。调用方负责取消 `bytes.task`。
    func open(_ request: URLRequest) async throws -> (bytes: URLSession.AsyncBytes, http: HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        do {
            guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            guard http.statusCode == 200 else {
                var body = Data()
                if http.statusCode != 401 { for try await byte in bytes { guard body.count < 16 * 1024 else { break }; body.append(byte) } }
                throw Self.failure(http.statusCode, body: body)
            }
            return (bytes, http)
        } catch { bytes.task.cancel(); throw error }
    }

    /// 有大小上限的二进制内容：类型、声明大小与实际大小都要符合，只留在内存。
    func file(_ request: URLRequest, types: Set<String>, limit: Int) async throws -> (data: Data, type: String) {
        let (bytes, http) = try await open(request)
        defer { bytes.task.cancel() }
        guard let type = http.mimeType?.lowercased(), types.contains(type) else { throw APIError.invalidResponse }
        return (try await Self.collect(bytes, http, limit: limit), type)
    }

    static func collect(_ bytes: URLSession.AsyncBytes, _ http: HTTPURLResponse, limit: Int) async throws -> Data {
        guard http.expectedContentLength <= Int64(limit) else { throw APIError.invalidResponse }
        var data = Data(), chunk: [UInt8] = []
        data.reserveCapacity(Int(max(0, http.expectedContentLength)))
        chunk.reserveCapacity(16 * 1024)
        for try await byte in bytes {
            chunk.append(byte)
            guard chunk.count == 16 * 1024 else { continue }
            try Task.checkCancellation()
            data.append(contentsOf: chunk); chunk.removeAll(keepingCapacity: true)
            guard data.count <= limit else { throw APIError.invalidResponse }
        }
        try Task.checkCancellation()
        data.append(contentsOf: chunk)
        guard data.count <= limit else { throw APIError.invalidResponse }
        return data
    }

    // MARK: JSON 接口

    func send<T: Decodable & Sendable>(_ type: T.Type, path: String, body: [String: String]? = nil, access: String? = nil) async throws -> T {
        var request = try makeRequest(path, method: body == nil ? "GET" : "POST", timeout: 60, access: access)
        if let body { try request.setJSON(body) }
        return try JSONDecoder().decode(T.self, from: try await load(request).data)
    }

    func career(path: String, method: String, query: [String: String], body: JSONValue?, access: String?) async throws -> JSONValue {
        guard let route = DesktopRoutes.match(path: path, method: method), DesktopRoutes.allowed(path: path, method: method) else { throw APIError.invalidResponse }
        let unknown = DesktopRoutes.unknownQuery(path: path, method: method, query: query.keys)
        if !unknown.isEmpty { Self.log.error("\(route.template, privacy: .public) 不认识查询参数 \(unknown.joined(separator: ","), privacy: .public)") }
        var request = try makeRequest(path, method: method, query: JobPool.queryItems(query), access: access)
        if route.template == "/api/job-descriptions/{id}/logo" { return try await logo(request, revision: query["v"]) }

        let turn = MockInterviewRequest.turn(route.template)
        var payload = body
        if let key = body?[Endpoint<Void>.idempotencyField] {
            guard case .object(var fields) = body, let key = key.stringValue, UUID(uuidString: key)?.uuidString.lowercased() == key else { throw APIError.invalidResponse }
            fields.removeValue(forKey: Endpoint<Void>.idempotencyField); payload = .object(fields)
            request.setValue(key, forHTTPHeaderField: "Idempotency-Key")
        } else if turn, !path.hasSuffix("/reply:retry") { throw APIError.invalidResponse }

        switch (route.template, payload) {
        case (_, nil): break
        case ("/api/datasets/{id}/text", _):
            // MD / TXT 原地保存带当前版本（`If-Match`），别处改过时服务端回 412。
            guard let (tag, fields) = DatasetViewer.textSave(path: path, body: payload) else { throw APIError.invalidResponse }
            request.setValue(tag, forHTTPHeaderField: "If-Match")
            try request.setJSON(fields)
        case ("/api/job-descriptions/parse-draft", let body?): request.setForm(try Self.jobDraftForm(body))
        case ("/api/interview-sessions/{id}/written-questions:extract", let body?):
            let (data, type) = try CareerUpload.writtenImport(body)
            request.httpBody = data; request.setValue(type, forHTTPHeaderField: "Content-Type")
        case (_, let body?): try request.setJSON(body)
        }

        if turn {
            // 回合以 SSE 返回：整条读完再交给界面，语音面试带 base64 音频，单独设上限。
            let (bytes, http) = try await open(request)
            defer { bytes.task.cancel() }
            let data = try await Self.collect(bytes, http, limit: MockInterviewRequest.maximumTurnBytes)
            return http.mimeType == "text/event-stream" ? try MockInterviewRequest.decodeEvents(data) : try Self.json(data, http)
        }
        let (data, http) = try await load(request)
        return try Self.json(data, http)
    }

    /// 条件读（简历列表与详情、岗位广场筛选项）：服务端算 ETag，没变时回 304 不带正文。
    func validated(path: String, query: [String: String], etag: String?, access: String?) async throws -> (value: JSONValue?, etag: String?) {
        guard ReadCache.validates(path: path, query: query) else {
            return (try await career(path: path, method: "GET", query: query, body: nil, access: access), nil)
        }
        var request = try makeRequest(path, access: access)
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 304 {
            guard etag != nil else { throw APIError.invalidResponse }
            return (nil, http.value(forHTTPHeaderField: "ETag") ?? etag)
        }
        guard (200..<300).contains(http.statusCode) else { throw Self.failure(http.statusCode, body: data) }
        return (try JSONValue(data: data), http.value(forHTTPHeaderField: "ETag"))
    }

    // MARK: 图片、PDF 与音频

    func downloadImage(path: String, limit: Int, access: String?) async throws -> DesktopImage {
        guard limit > 0 else { throw APIError.invalidResponse }
        let request = try makeRequest(path, accept: "image/png, image/jpeg", timeout: 60, access: access)
        do {
            let (data, type) = try await file(request, types: ["image/png", "image/jpeg"], limit: limit)
            return DesktopImage(data: data, contentType: type)
        } catch APIError.server(let status, _) { throw APIError.server(status: status, code: "IMAGE_READ_FAILED") }
    }

    /// 公司 logo（WebP，按内容哈希取，最多 256 KiB）：以 base64 放进 JSON 值，和其他读一起走缓存。
    private func logo(_ request: URLRequest, revision: String?) async throws -> JSONValue {
        guard let revision, revision.count == 64, revision.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else { throw APIError.invalidResponse }
        var request = request
        request.setValue("image/webp", forHTTPHeaderField: "Accept")
        let data: Data
        do { data = try await file(request, types: ["image/webp"], limit: 256 * 1024).data }
        catch APIError.server { throw APIError.invalidResponse }
        guard data.count >= 12, String(decoding: data.prefix(4), as: UTF8.self) == "RIFF",
              String(decoding: data[8..<12], as: UTF8.self) == "WEBP" else { throw APIError.invalidResponse }
        return .object(["image_base64": .string(data.base64EncodedString())])
    }

    /// `GET /api/resumes/{id}/pdf?lock_version=`：服务端按当前版本生成 PDF，版本过期返回 409；不落盘。
    func downloadResumePDF(id: String, lockVersion: Int, limit: Int, access: String?) async throws -> Data {
        let path = "/api/resumes/\(id)/pdf"
        guard DesktopRoutes.allowed(path: path, method: "GET"), lockVersion > 0, limit > 0 else { throw APIError.invalidResponse }
        let request = try makeRequest(path, query: [URLQueryItem(name: "lock_version", value: String(lockVersion))], accept: "application/pdf", access: access)
        let data = try await file(request, types: ["application/pdf"], limit: limit).data
        guard data.count >= 5, String(decoding: data.prefix(5), as: UTF8.self) == "%PDF-" else { throw APIError.invalidResponse }
        return data
    }

    /// 模拟面试的二进制音频：试听 mp3 与录音 wav，最多 16 MiB，只在内存中交给播放器。
    func mockAudio(path: String, method: String, body: JSONValue?, access: String?) async throws -> Data {
        guard MockInterviewRequest.audio(path: path, method: method) else { throw APIError.invalidResponse }
        var request = try makeRequest(path, method: method, accept: "audio/mpeg, audio/wav", timeout: 120, access: access)
        if let body { try request.setJSON(body) }
        return try await file(request, types: ["audio/mpeg", "audio/wav", "audio/x-wav", "audio/wave"], limit: 16 * 1024 * 1024).data
    }

    // MARK: 长连接

    /// 实时语音识别 WebSocket：`/api/mock-interviews/{id}/speech?question_id=&purpose=`，握手携带 desktop Bearer。
    /// 作答与输入框语音带题号；设备检测试读一句不带题号（结果不保存、不能用来提交回答）。
    /// 可选 `recognizer=local`：本机识别，服务端只保存录音并接收 `stop` 里的文字与词时间。
    static func speechQueryAllowed(_ query: [String: String]) -> Bool {
        var query = query
        if let recognizer = query.removeValue(forKey: "recognizer"), recognizer != "local" { return false }
        let question = query["question_id"] ?? ""
        let numeric = !question.isEmpty && question.allSatisfy { $0.isASCII && $0.isNumber }
        switch query["purpose"] {
        case "voice_input", "voice_answer": return numeric && query.count == 2
        case "device_check": return query.count == 1
        default: return false
        }
    }

    func speechSocket(path: String, query: [String: String], access: String?) throws -> URLSessionWebSocketTask {
        guard DesktopRoutes.match(path: path, method: "WEBSOCKET") != nil, Self.speechQueryAllowed(query) else { throw APIError.invalidResponse }
        var request = try makeRequest(path, query: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }, timeout: 15, access: access)
        var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        request.url = components.url!
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = 1024 * 1024
        return task
    }

    /// AI 助手的 SSE 流：逐帧解析并按顺序回调；收到终止事件即结束，未收到即视为中断。
    /// 单帧最多 1 MiB、整条流最多 16 MiB；空闲超过 5 分钟由 URLSession 超时中断。
    func streamAgent(path: String, method: String, body: JSONValue?, access: String?, onEvent: @MainActor @Sendable (AgentEvent) async -> Void) async throws {
        guard AgentRequest.streams(path: path, method: method) else { throw APIError.invalidResponse }
        var request = try makeRequest(path, method: method, accept: "text/event-stream", timeout: 300, access: access)
        if let body { try request.setJSON(body) }
        let (bytes, http) = try await open(request)
        defer { bytes.task.cancel() }
        guard http.mimeType == "text/event-stream" else { throw APIError.invalidResponse }
        var frame = Data(), total = 0, previous: UInt8 = 0
        for try await byte in bytes {
            try Task.checkCancellation()
            total += 1
            guard total <= 16 * 1024 * 1024, frame.count <= 1024 * 1024 else { throw APIError.invalidResponse }
            if byte == 0x0A && previous == 0x0A {
                if let event = AgentEvent.parse(frame: String(decoding: frame, as: UTF8.self)) {
                    await onEvent(event)
                    if event.isTerminal { return }
                }
                frame.removeAll(keepingCapacity: true); previous = 0; continue
            }
            if byte != 0x0D { frame.append(byte); previous = byte }
        }
        throw APIError.server(status: 502, code: "AGENT_STREAM_INCOMPLETE")
    }

    /// `GET /api/events` SSE：`event: ready`（连上或服务端重连 MQ，期间事件可能丢）、`event: change` + `data: {"topic","ref"}`、`: ping` 心跳。
    /// 系统的按行读取会跳过空行，所以 `ready` 在读到事件名时就回调，`change` 在读到 data 行时回调。心跳 25 秒，70 秒没有数据算断线。
    func events(access: String?, onEvent: @escaping @Sendable (UserEvent) async -> Void) async throws {
        let (bytes, http) = try await open(try makeRequest("/api/events", accept: "text/event-stream", timeout: 70, access: access))
        defer { bytes.task.cancel() }
        guard http.mimeType?.lowercased() == "text/event-stream" else { throw APIError.invalidResponse }
        var name = ""
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.count <= 16 * 1024, !line.hasPrefix(":") else { continue }
            if line.hasPrefix("event:") {
                name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                if name == "ready" { await onEvent(.ready); name = "" }
            } else if line.hasPrefix("data:"), name == "change" {
                name = ""
                guard let value = try? JSONValue(data: Data(line.dropFirst(5).utf8)),
                      let topic = value["topic"]?.stringValue, !topic.isEmpty, topic.count <= 64 else { continue }
                let ref = value["ref"]?.stringValue ?? value["ref"]?.numberValue.map { String(Int($0)) }
                await onEvent(.change(topic: topic, ref: ref))
            }
        }
    }
}

extension URLRequest {
    mutating func setJSON(_ body: some Encodable) throws {
        httpBody = try JSONEncoder().encode(body)
        setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    mutating func setForm(_ form: MultipartForm) {
        httpBody = form.finished()
        setValue(form.contentType, forHTTPHeaderField: "Content-Type")
    }
}

/// 放在内存里的 multipart 表单（单个文件不超过十几 MB 的上传）；更大的文件由 `uploadDataset` 落盘拼装。
struct MultipartForm {
    let boundary = "DrawOffer-" + UUID().uuidString
    private var body = Data()
    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func field(_ name: String, _ value: String) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }
    mutating func file(_ name: String, fileName: String, type: String = "application/octet-stream", _ content: Data) {
        let safe = fileName.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(safe)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(content); body.append(Data("\r\n".utf8))
    }
    func finished() -> Data { body + Data("--\(boundary)--\r\n".utf8) }
}

public struct DesktopCapabilities: Decodable, Sendable {
    public let wechat_login_enabled: Bool
    public let browser_login_enabled: Bool?
    public let password_login_enabled: Bool?
    public let session_protocol: Int
}

public struct DesktopQRCode: Decodable, Sendable {
    public let scene: String
    public let poll_token: String
    public let qr_base64: String
    public let expires_in: Int
    public let poll_interval_seconds: Int
}

struct DesktopTokens: Decodable, Sendable {
    let user: User
    let access_token: String
    let refresh_token: String
    let expires_in: Int
    let session_protocol: Int
}
