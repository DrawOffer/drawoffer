import Foundation

/// 界面用到的全部接口。登录与续期在 `SessionCoordinator.swift`。
extension SessionCoordinator: APIClient {
    public func currentUser() async throws -> User? { try await restore() }

    public func signIn(email: String, password: String) async throws -> User {
        try await passwordLogin(email: email, password: password, clientVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")
    }

    public nonisolated func authenticationFailures() -> AsyncStream<Void> { invalidations }

    public func listResumeTemplates() async throws -> [ResumeTemplate] {
        struct Envelope: Decodable, Sendable { let templates: [ResumeTemplate] }
        return try await request(Envelope.self, path: "/api/resume-templates").templates
            .filter { !ResumeRequest.retiredTemplateKeys.contains($0.key) }
    }

    /// 自己邀请码的小程序码（PNG），好友扫码打开登录页并带上邀请码。
    public func inviteMiniProgramCode() async throws -> Data {
        let transport = self.transport
        return try await authorized { access in
            try await transport.downloadImage(path: "/api/billing/invite-code/miniprogram-code", limit: 2 * 1024 * 1024, access: access)
        }.data
    }

    func request<T: Decodable & Sendable>(_ type: T.Type, path: String) async throws -> T {
        let transport = self.transport
        guard let lifetime = ReadCache.lifetime(path: path, query: [:]) else {
            return try await authorized { access in try await transport.send(type, path: path, body: nil, access: access) }
        }
        return try await cachedRead(key: "send:" + path, lifetime: lifetime) {
            try await self.authorized { access in try await transport.send(type, path: path, body: nil, access: access) }
        }
    }

    /// 未登录时的公开接口（匿名反馈、交流群链接）：不带凭据直接发，不刷新会话。
    public func anonymousRequest(path: String, method: String, body: JSONValue?) async throws -> JSONValue {
        guard ["POST /api/feedback", "GET /api/community-groups"].contains(method + " " + path) else { throw APIError.invalidResponse }
        return try await transport.career(path: path, method: method, query: [:], body: body, access: nil)
    }

    public func careerRequest(path: String, method: String, query: [String: String], body: JSONValue?) async throws -> JSONValue {
        guard DesktopRoutes.allowed(path: path, method: method) else { throw APIError.invalidResponse }
        let transport = self.transport
        guard method == "GET" else {
            // 写请求前后都作废受影响的读（规则见 `ReadCache.affected`）：之前读到的可能已经过时，路上的读也不再写回。
            dropReads(afterWriteTo: path)
            defer { dropReads(afterWriteTo: path) }
            return try await authorized { access in try await transport.career(path: path, method: method, query: query, body: body, access: access) }
        }
        let key = ReadCache.key(path: path, query: query)
        let validates = ReadCache.validates(path: path, query: query)
        guard let lifetime = ReadCache.lifetime(path: path, query: query) else {
            if validates { return try await validatedRead(key: key, path: path) }
            return try await authorized { access in try await transport.career(path: path, method: method, query: query, body: body, access: access) }
        }
        if lifetime == ReadCache.forever, readCache[key] == nil, let saved = ReadCache.readDisk(key) {
            readCache[key] = (saved, .distantFuture)
        }
        let value: JSONValue = try await cachedRead(key: key, lifetime: lifetime) {
            if validates { return try await self.validatedRead(key: key, path: path) }
            return try await self.authorized { access in try await transport.career(path: path, method: method, query: query, body: body, access: access) }
        }
        if lifetime == ReadCache.forever { ReadCache.writeDisk(key, value) }
        return value
    }

    /// 带 ETag 的读：手里有上一份时带 `If-None-Match`，304 就复用上一份。
    private func validatedRead(key: String, path: String) async throws -> JSONValue {
        let transport = self.transport, current = generation
        let saved = validators[key]
        let result = try await authorized { access in try await transport.validated(path: path, query: [:], etag: saved?.etag, access: access) }
        guard current == generation else { throw APIError.unauthorized }
        guard let value = result.value else {
            guard let saved else { throw APIError.invalidResponse }
            return saved.value
        }
        validators[key] = result.etag.map { ($0, value) }
        return value
    }

    /// 作废用户数据的读缓存（长期缓存的 logo 和配置类不受影响）。窗口回到前台、后台任务落定、上传与 AI 对话时调用。
    public func purgeCache() async { dropReads() }

    /// 同步版本：写请求开始前和结束后都要在同一个 actor 步骤里作废，中间不能让出。
    func dropReads() {
        cacheEpoch += 1
        readCache = readCache.filter { $0.value.expires == .distantFuture || ReadCache.configPaths.contains(Self.readPath($0.key)) }
        readFlights = [:]
    }

    /// 只作废某个写请求影响到的读。
    func dropReads(afterWriteTo path: String) {
        cacheEpoch += 1
        readCache = readCache.filter { !ReadCache.affected(byWriteTo: path, key: $0.key) }
        readFlights = readFlights.filter { !ReadCache.affected(byWriteTo: path, key: $0.key) }
    }

    private static func readPath(_ key: String) -> String {
        key.hasPrefix("send:") ? String(key.dropFirst(5)) : String(key.split(separator: "?", maxSplits: 1).first ?? "")
    }

    private func cachedRead<T: Sendable>(key: String, lifetime: TimeInterval, _ load: @escaping @Sendable () async throws -> T) async throws -> T {
        if let hit = readCache[key], hit.expires > Date(), let value = hit.value as? T { return value }
        let epoch = cacheEpoch
        let task: Task<any Sendable, Error>
        if let flight = readFlights[key], flight.epoch == epoch { task = flight.task }
        else { task = Task { () async throws -> any Sendable in try await load() }; readFlights[key] = (epoch, task) }
        do {
            let value = try await SharedRead.value(of: task)
            if readFlights[key]?.task == task { readFlights[key] = nil }
            guard let typed = value as? T else { throw APIError.invalidResponse }
            if epoch == cacheEpoch {
                readCache[key] = (typed, lifetime == ReadCache.forever ? .distantFuture : Date().addingTimeInterval(lifetime))
            }
            return typed
        } catch {
            // 只有请求本身失败才丢掉这次合并；调用方自己被取消时，请求照常跑完留给其他人。
            if !(error is CancellationError), readFlights[key]?.task == task { readFlights[key] = nil }
            throw error
        }
    }

    func dropAccountCaches() {
        cacheEpoch += 1
        readCache = [:]
        readFlights = [:]
        validators = [:]
        images.removeAll()
        imageDisk?.removeAll()
    }

    public func uploadAgentAttachment(_ upload: AgentAttachmentUpload) async throws -> JSONValue {
        let transport = self.transport
        dropReads(); defer { dropReads() }
        return try await authorized { access in try await transport.uploadAgentAttachment(upload, access: access) }
    }

    private func uploadWhole(_ upload: DatasetUpload) async throws -> JSONValue {
        let transport = self.transport
        dropReads(afterWriteTo: "/api/datasets"); defer { dropReads(afterWriteTo: "/api/datasets") }
        return try await authorized { access in try await transport.uploadDataset(upload, access: access) }
    }

    /// 资料库、替换与场次素材上传都从这里走。录音先按 Web 的规则压成 m4a（压不了或压不小就传原文件），压缩在会话 actor 外面做；
    /// 传完（成功或失败）删掉压缩出来的文件，快照本身仍由调用方 `discard`。
    public nonisolated func uploadDataset(_ upload: DatasetUpload, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> JSONValue {
        let prepared = try await upload.compressingAudio()
        defer { prepared.dropCompressed(from: upload) }
        return try await uploadPrepared(prepared, progress: progress)
    }

    /// 带进度的资料上传（Web `uploadDataset` / `replaceDataset` / `uploadInterviewAsset`）：超过 4 MiB 走公共上传通道，
    /// 同时发 3 片、断了按服务端记录补缺片；小文件仍是一次 multipart。取消或遇到重试也不会好的错误时通知服务端丢掉已传的分片。
    func uploadPrepared(_ upload: DatasetUpload, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> JSONValue {
        let size = Int64(try upload.file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        guard PieceUpload.chunked(size: size) else {
            let result = try await uploadWhole(upload); progress(size, size); return result
        }
        guard size <= upload.limit else { throw APIError.invalidResponse }
        dropReads(afterWriteTo: "/api/datasets"); defer { dropReads(afterWriteTo: "/api/datasets") }
        let started = try await startPieceUpload(try PieceUploadStart.from(upload, size: size), key: upload.id)
        do {
            let state = try await PieceSender.send(APIPieceTransport(api: self), id: started.id, file: upload.file, size: size,
                                                   events: PieceEvents(progress: progress))
            guard let result = state.result else { throw APIError.invalidResponse }
            return result
        } catch {
            if PieceUpload.cancelled(error) || PieceUpload.isFinal(error) {
                Task { try? await self.cancelPieceUpload(started.id) }
            }
            throw error
        }
    }
    public func startPieceUpload(_ start: PieceUploadStart, key: String) async throws -> PieceUploadState {
        let transport = self.transport
        return try await authorized { access in try await transport.startPieceUpload(start, key: key, access: access) }
    }
    public func pieceUploadState(_ id: String) async throws -> PieceUploadState {
        let transport = self.transport
        return try await authorized { access in try await transport.pieceUploadState(id, access: access) }
    }
    public func putPiece(_ id: String, index: Int, data: Data, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let transport = self.transport
        try await authorized { access in try await transport.putPiece(id, index: index, data: data, access: access, progress: progress) }
    }
    public func completePieceUpload(_ id: String) async throws -> PieceUploadState {
        let transport = self.transport
        dropReads(afterWriteTo: "/api/datasets"); defer { dropReads(afterWriteTo: "/api/datasets") }
        return try await authorized { access in try await transport.completePieceUpload(id, access: access) }
    }
    public func cancelPieceUpload(_ id: String) async throws {
        let transport = self.transport
        try await authorized { access in try await transport.cancelPieceUpload(id, access: access) }
    }
    public func downloadDataset(id: String, limit: Int64) async throws -> DatasetFile {
        let directory = try DatasetUpload.privateDirectory(), target = directory.appendingPathComponent("source")
        let transport = self.transport
        do { try await authorized { access in try await transport.downloadDataset(id:id, to:target, limit:limit, access:access) }; return DatasetFile(url:target,directory:directory) }
        catch { try? FileManager.default.removeItem(at:directory); throw error }
    }

    /// 本人简历列表；generation 拒绝退出或切换账号后的迟到结果。
    public func listResumes() async throws -> [ResumeSummary] { try await listResumePage().resumes }

    /// 简历列表与默认简历（`default_resume_id`，旧接口没有时为 nil）。
    public func listResumePage() async throws -> (resumes: [ResumeSummary], defaultID: String?) {
        let current = generation
        // 与其他页面共用 `/api/resumes` 的读缓存和 ETag。
        let value = try await careerRequest(path: "/api/resumes", method: "GET", query: [:], body: nil)
        guard current == generation, !disabled else { throw APIError.unauthorized }
        return (try ResumeSummary.list(value["resumes"]), value["default_resume_id"]?.stringValue)
    }

    /// 单份 PDF 最多 20 MiB，只保存在内存，由界面写到用户选择的位置。
    public func downloadResumePDF(id: String, lockVersion: Int) async throws -> Data {
        let transport = self.transport, current = generation
        let data = try await authorized { access in try await transport.downloadResumePDF(id: id, lockVersion: lockVersion, limit: 20 * 1024 * 1024, access: access) }
        guard current == generation, !disabled else { throw APIError.unauthorized }
        return data
    }

    /// 本人头像（`/api/assets/users/{本人}/assets/avatar/...`），只接受当前账号路径与 PNG/JPEG，最多 4 MiB，同一路径在内存里复用。
    public func accountAvatar(path: String) async throws -> Data {
        guard !disabled, let account = try tokens.load(scope: scope)?.accountID else { throw APIError.unauthorized }
        let checked = try PaperAssets.path(path, account: account)
        guard checked.hasPrefix("/api/assets/users/\(account)/assets/") else { throw APIError.invalidResponse }
        let current = generation
        let image = try await self.image(path: checked, limit: 4 * 1024 * 1024)
        guard current == generation, !disabled else { throw APIError.unauthorized }
        return image.data
    }

    /// 可编辑纸面里的简历图片（`/api/resumes/{id}/assets/...` 与本人 `/api/assets/users/{本人}/...`）：
    /// 与纸面预览同一路径白名单，只接受 PNG/JPEG，单张最多 10 MiB，同一路径在内存里复用。
    public func resumeImage(path: String) async throws -> (data: Data, contentType: String) {
        guard !disabled, let account = try tokens.load(scope: scope)?.accountID else { throw APIError.unauthorized }
        let checked = try PaperAssets.path(path, account: account)
        let current = generation
        let image = try await self.image(path: checked, limit: PaperAssets.maximumBytes)
        guard current == generation, !disabled else { throw APIError.unauthorized }
        _ = try PaperAssets.dataURL(image, limit: PaperAssets.maximumBytes)
        return (image.data, image.contentType)
    }

    public func mockAudio(path: String, method: String, body: JSONValue?) async throws -> Data {
        let transport = self.transport
        return try await authorized { access in try await transport.mockAudio(path: path, method: method, body: body, access: access) }
    }

    /// 打开识别 WebSocket 前先确保 access 有效；握手失败（4401）由界面按登录失效处理。
    public func speechSocket(interviewID: String, questionID: String, purpose: String, local: Bool) async throws -> URLSessionWebSocketTask {
        let transport = self.transport
        var query = questionID.isEmpty ? ["purpose": purpose] : ["question_id": questionID, "purpose": purpose]
        if local { query["recognizer"] = "local" }
        return try await authorized { [query] access in
            try transport.speechSocket(path: "/api/mock-interviews/\(interviewID)/speech", query: query, access: access)
        }
    }

    /// 单栏、有文字层的 PDF 先在本机取出文字只传 `.txt`，服务端省掉文件转换与 OCR；
    /// 服务端还不认 `.txt`（415 `UNSUPPORTED_IMPORT_FORMAT`）时本次退回原文件，本进程之后都直接传原文件。
    public func importResume(_ upload: ResumeImportUpload) async throws -> JSONValue {
        let transport = self.transport
        dropReads(); defer { dropReads() }
        if !textImportUnsupported, let text = upload.textVariant() {
            do { return try await authorized { access in try await transport.importResume(text, access: access) } }
            catch APIError.server(415, _) { textImportUnsupported = true }
            let original = upload.withIdempotencyKey(ResumeText.fallbackKey(upload.idempotencyKey))
            return try await authorized { access in try await transport.importResume(original, access: access) }
        }
        return try await authorized { access in try await transport.importResume(upload, access: access) }
    }

    /// 实时事件流（`GET /api/events`）：连着时逐个回调事件，正常结束（令牌到期、服务端重启）时返回，由调用方重连。
    /// 401 不按登录失效处理（服务端可能还没对桌面开放这个接口），只抛给调用方退避；其他接口的登录状态不受影响。
    public func streamEvents(onEvent: @escaping @Sendable (UserEvent) async -> Void) async throws {
        guard !disabled else { throw APIError.unauthorized }
        let current = generation
        if access == nil || accessDeadline <= Date() { _ = try await refresh() }
        guard generation == current, !disabled else { throw APIError.unauthorized }
        let transport = self.transport, sent = access
        do { try await transport.events(access: sent, onEvent: onEvent) }
        catch APIError.unauthorized { throw APIError.server(status: 401, code: "EVENTS_UNAUTHORIZED") }
        guard generation == current, !disabled else { throw APIError.unauthorized }
    }

    /// AI 助手 SSE。只在开始响应前处理 401 续期；已开始的流不重放，避免重复提交消息（消息自带幂等键）。
    public func streamAgent(path: String, method: String, body: JSONValue?, onEvent: @MainActor @Sendable (AgentEvent) async -> Void) async throws {
        let transport = self.transport, current = generation
        // AI 对话可能经工具改简历、投递或面试：开始和结束都作废读缓存。
        dropReads(); defer { dropReads() }
        try await authorized { access in
            try await transport.streamAgent(path: path, method: method, body: body, access: access, onEvent: onEvent)
        }
        guard current == generation, !disabled else { throw APIError.unauthorized }
    }

    public func preparePaper(_ request: ResumeRenderRequest) async throws -> PaperPreparation {
        guard !disabled, let account = try tokens.load(scope: scope)?.accountID else { throw APIError.unauthorized }
        let current = generation
        let result = try await PaperAssets.prepare(request, account: account) { path, limit in
            try await self.image(path: path, limit: limit)
        }
        guard current == generation, !disabled else { throw APIError.unauthorized }
        return result
    }

    /// 图片路径带上传时间与随机串，同一路径内容不变：先查内存，再查本账号的磁盘缓存，都没有才下载；退出或换账号即清空。
    private func image(path: String, limit: Int) async throws -> DesktopImage {
        if let hit = images.get(path), hit.data.count <= limit { return hit }
        let account = (try? tokens.load(scope: scope))?.accountID
        if let account, let saved = imageDisk?.get(account: account, path: path), saved.data.count <= limit {
            images.put(path, saved)
            return saved
        }
        let transport = self.transport, current = generation
        let image = try await authorized { access in try await transport.downloadImage(path: path, limit: limit, access: access) }
        if current == generation {
            images.put(path, image)
            if let account, (try? tokens.load(scope: scope))?.accountID == account { imageDisk?.put(account: account, path: path, image: image) }
        }
        return image
    }
}

/// 等合并的读请求：调用方被取消时立即返回 `CancellationError`，共享的请求不受影响、继续给其他等待者。
private enum SharedRead {
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<any Sendable, Error>?
        private var finished = false
        func set(_ next: CheckedContinuation<any Sendable, Error>) -> Bool {
            lock.withLock { if finished { return false }; continuation = next; return true }
        }
        func finish(_ result: Result<any Sendable, Error>) {
            let waiting: CheckedContinuation<any Sendable, Error>? = lock.withLock {
                guard !finished else { return nil }
                finished = true
                defer { continuation = nil }
                return continuation
            }
            waiting?.resume(with: result)
        }
    }

    static func value(of task: Task<any Sendable, Error>) async throws -> any Sendable {
        let once = Once()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard once.set(continuation) else { continuation.resume(throwing: CancellationError()); return }
                Task { do { once.finish(.success(try await task.value)) } catch { once.finish(.failure(error)) } }
            }
        } onCancel: { once.finish(.failure(CancellationError())) }
    }
}
