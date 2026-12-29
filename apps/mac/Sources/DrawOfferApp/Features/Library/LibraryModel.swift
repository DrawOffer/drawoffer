import Foundation
import DrawOfferCore
import SwiftUI

/// 资料库的数据和操作：资料、文件夹、岗位档案的读取，上传队列，移动、删除、关联。页面上的筛选也放在这里。
@MainActor @Observable
final class LibraryModel {
    enum Place: Equatable {
        case mine, jobs, files, folder(String), archive(String), dataset(String)
        var home: Bool { self == .mine || self == .jobs }
    }
    enum Phase { case loading, ready, failed }

    /// 打开着的弹窗，同时只有一个。
    enum Dialog: Identifiable {
        /// 编辑（nil 为新建）文件夹；从「移动到…」过来新建的，建好后接着移动
        case folder(LibraryFolder?, thenMove: [DatasetRecord])
        case archive(LibraryBoard.Archive?)
        case deleteFolder(LibraryFolder), deleteArchive(LibraryBoard.Archive)
        case upload(folder: String, files: [URL])
        case conflict(Upload.ID)
        case rename(DatasetRecord), move([DatasetRecord]), associate([DatasetRecord]), delete([DatasetRecord])
        var id: String {
            switch self {
            case .folder(let folder, _): "folder-" + (folder?.id ?? "new")
            case .archive(let archive): "archive-" + (archive?.id ?? "new")
            case .deleteFolder(let folder): "delete-folder-" + folder.id
            case .deleteArchive(let archive): "delete-archive-" + archive.id
            case .upload: "upload"
            case .conflict(let id): "conflict-\(id)"
            case .rename(let item): "rename-" + item.id
            case .move: "move"
            case .associate: "associate"
            case .delete: "delete"
            }
        }
    }

    /// 正在传、没传上去的一个文件，排在文件夹列表最前面。
    struct Upload: Identifiable {
        enum State { case waiting, sending, conflict, failed, unknown }
        let id = UUID()
        var file: DatasetUpload
        let size: Int64
        var state = State.waiting
        var percent: Int?
        var message: String?
    }

    @ObservationIgnored let api: any APIClient
    private(set) var place = Place.mine
    /// 从哪里打开的资料，返回时回到那里
    @ObservationIgnored private var origin: Place?
    var query = ""
    var filter = LibraryBoard.TypeFilter.all
    var dialog: Dialog?
    var notice: NoticeToastItem?
    private(set) var batch = false
    var selected = Set<String>()

    private(set) var phase = Phase.loading
    private(set) var jobsPhase = Phase.loading
    /// 新的在前
    private(set) var datasets: [DatasetRecord] = []
    private(set) var folders: [LibraryFolder] = []
    private(set) var byFolder: [String: [DatasetRecord]] = [:]
    /// 全部岗位；没有列出来的（没建档案、被移除）也在里面，新建档案时要选
    private(set) var projects: [JobProjects.Project] = []
    private(set) var archives: [LibraryBoard.Archive] = []
    private(set) var limits = LibraryBoard.Limits()
    private(set) var billing: BillingSummary?
    private(set) var uploads: [Upload] = []
    private(set) var uploading = false
    /// 正在往岗位档案的某一轮里传
    private(set) var roundUploading = false
    /// 正在重试的那一份
    private(set) var retrying: String?
    /// 资料预览页换一个值就重读
    private(set) var reload = UUID()

    @ObservationIgnored private var applications: [JSONValue] = []
    @ObservationIgnored private var sessions: [JSONValue] = []
    @ObservationIgnored private var saved: [JobArchive] = []
    @ObservationIgnored private var loadID = UUID()
    @ObservationIgnored private var jobsID = UUID()
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var closed = false

    init(api: any APIClient) { self.api = api }

    // MARK: 页面

    func go(_ next: Place) {
        guard next != place else { return }
        let keepsQuery = place.home && next == .files
        if case .dataset = next { origin = place } else {
            batch = false; selected = []; filter = .all
            if !keepsQuery { query = "" }
        }
        place = next
    }

    /// 从资料预览页返回：从档案、全部资料里打开的回原处，其余回它所在的文件夹。
    func leaveDataset(_ item: DatasetRecord?) { go(home(of: item).place) }
    func home(of item: DatasetRecord?) -> (label: String, place: Place) {
        if case .archive(let id) = origin, let archive = archives.first(where: { $0.id == id }) { return (archive.name, .archive(id)) }
        if origin == .files { return ("全部资料", .files) }
        guard let folder = item?.folder, !folder.isEmpty else { return ("资料库", .mine) }
        return (folders.first { $0.id == folder }?.name ?? item?.raw.text("folder_name").nonEmptyValue ?? "文件夹", .folder(folder))
    }

    func setBatch(_ on: Bool) { batch = on; selected = [] }
    func archive(_ id: String) -> LibraryBoard.Archive? { archives.first { $0.id == id } }
    func folder(_ id: String) -> LibraryFolder? { folders.first { $0.id == id } }
    var busy: Bool { datasets.contains(where: \.busy) }
    /// 资料数和总大小；变了就重读空间用量
    var bytes: String { "\(datasets.count):\(datasets.reduce(0) { $0 + ($1.raw["file_size"]?.numberValue ?? 0) })" }

    // MARK: 读取

    func open() async {
        closed = false
        async let files: Void = load()
        async let jobs: Void = loadJobs()
        _ = await (files, jobs)
    }

    /// 离开资料库：没传完的停下，本地副本删掉。
    func close() {
        closed = true; loadID = UUID(); jobsID = UUID(); sending?.cancel(); sending = nil; uploading = false
        uploads.forEach { $0.file.discard() }; uploads = []
    }

    func load() async {
        if phase == .failed { phase = .loading }
        await read()
    }

    @discardableResult private func read() async -> Bool {
        let id = UUID(); loadID = id
        do {
            async let files = api.send(LibraryAPI.datasets())
            async let groups = api.send(LibraryAPI.folders())
            let (snapshot, list) = try await (files, groups)
            guard loadID == id else { return false }
            datasets = LibraryBoard.recent(snapshot.datasets); limits = snapshot.limits; folders = list; phase = .ready
            byFolder = Dictionary(grouping: datasets, by: \.folder)
            selected.formIntersection(datasets.map(\.id))
            rebuild()
            // 文件夹没了，要传进去的也不再留着
            let gone = uploads.filter { row in row.state != .sending && !folders.contains { $0.id == row.file.folder } }
            gone.forEach { $0.file.discard() }; uploads.removeAll { row in gone.contains { $0.id == row.id } }
            if case .folder(let current) = place, folder(current) == nil { go(.mine) }
            return true
        } catch {
            guard loadID == id, !(error is CancellationError), !Task.isCancelled else { return false }
            if phase != .ready { phase = .failed } else { notice = .failed("资料列表同步失败，请稍后重试。") }
            return false
        }
    }

    /// 有资料在读取、转文字时一直看着：3 秒起逐步放慢到 20 秒，App 不在前台时暂停。
    func poll() async {
        var attempt = 0
        while !Task.isCancelled, busy {
            guard await Polling.wait(attempt, first: 3, cap: 20, topic: "parse_task") else { return }
            attempt += 1
            let before = Set(datasets.filter(\.busy).map(\.id)), id = loadID
            guard let snapshot = try? await api.send(LibraryAPI.datasets()), id == loadID, !Task.isCancelled else { continue }
            datasets = LibraryBoard.recent(snapshot.datasets); byFolder = Dictionary(grouping: datasets, by: \.folder); rebuild()
            // 另起一个任务：全部读完时 `busy` 变了，页面会取消这一轮轮询
            if !before.isSubset(of: datasets.filter(\.busy).map(\.id)) { Task { await api.purgeCache(); await read() } }
        }
    }

    func loadJobs() async {
        let id = UUID(); jobsID = id
        if jobsPhase == .failed { jobsPhase = .loading }
        do {
            async let apps = pages("/api/job-applications", limit: 200)
            async let rounds = pages("/api/interview-sessions", limit: 500)
            async let named = try? api.send(LibraryAPI.jobArchives())
            let (a, r, n) = try await (apps, rounds, named)
            guard jobsID == id else { return }
            applications = a; sessions = r; saved = n ?? saved; jobsPhase = .ready; rebuild()
        } catch {
            guard jobsID == id, !(error is CancellationError), !Task.isCancelled else { return }
            if jobsPhase != .ready { jobsPhase = .failed }
        }
    }

    private func rebuild() {
        projects = JobProjects.build(applications, sessions, datasets)
        archives = LibraryBoard.archives(projects, saved: saved)
    }

    /// 投递和场次按游标一页一页读完。
    private func pages(_ path: String, limit: Int) async throws -> [JSONValue] {
        var values: [JSONValue] = [], cursor = "", seen = Set<String>()
        repeat {
            var query = ["limit": "\(limit)"]
            if !cursor.isEmpty { query["cursor"] = cursor }
            let page = try await api.careerRequest(path: path, method: "GET", query: query, body: nil)
            values += page["items"]?.items ?? []; cursor = page.text("next_cursor")
            if !cursor.isEmpty, !seen.insert(cursor).inserted { throw APIError.invalidResponse }
        } while !cursor.isEmpty
        return values
    }

    func allSessions() async throws -> [JSONValue] { try await pages("/api/interview-sessions", limit: 500) }

    /// 空间用量和剩余积分。
    func loadBilling() async { if let summary = try? await api.send(BillingAPI.summary()) { billing = summary } }

    // MARK: 文件夹与档案（返回空是成功，否则是要显示的原因）

    func saveFolder(_ folder: LibraryFolder?, name: String, color: LibraryColor) async -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let error = LibraryBoard.folderNameError(name) { return error }
        do {
            if let folder {
                let renamed = name == folder.name ? nil : name, repainted = color == folder.tint ? nil : color
                if renamed != nil || repainted != nil { try await api.send(LibraryAPI.updateFolder(folder.id, name: renamed, color: repainted)) }
            } else {
                try await api.send(LibraryAPI.createFolder(name: name, color: color)); notice = .done("文件夹「\(name)」已创建。")
            }
            await read(); return nil
        } catch { return LibraryBoard.folderError(error, fallback: folder == nil ? "创建失败，请检查名称后重试" : "保存失败，请重试") }
    }

    func deleteFolder(_ folder: LibraryFolder) async {
        do {
            try await api.send(LibraryAPI.deleteFolder(folder.id))
            await read(); notice = .done("文件夹及其中的资料已删除。")
        } catch { notice = .failed(DatasetViewer.actionError(error, fallback: "删除失败，请稍后重试。")) }
    }

    func saveArchive(_ id: String, name: String, color: LibraryColor, new: Bool) async -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let archive = try await api.send(LibraryAPI.updateJobArchive(id, name: name, color: color, hidden: false))
            saved = saved.filter { $0.applicationId != id } + [archive]; rebuild()
            if new { notice = .done("岗位档案「\(name.nonEmptyValue ?? self.archive(id)?.name ?? "")」已创建。") }
            return nil
        } catch { return LibraryBoard.folderError(error, fallback: new ? "创建失败，请检查名称后重试" : "保存失败，请重试") }
    }

    func deleteArchive(_ archive: LibraryBoard.Archive) async {
        do {
            let hidden = try await api.send(LibraryAPI.updateJobArchive(archive.id, hidden: true))
            saved = saved.filter { $0.applicationId != archive.id } + [hidden]
            if place == .archive(archive.id) { go(.jobs) }
            rebuild(); notice = .done("岗位档案已删除。")
        } catch { notice = .failed(DatasetViewer.actionError(error, fallback: "删除失败，请稍后重试。")) }
    }

    // MARK: 资料

    func rename(_ item: DatasetRecord, to name: String) async -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "请输入资料名称。" }
        do { _ = try await api.send(LibraryAPI.rename(item.id, name: name)); await changed(); return nil }
        catch { return DatasetViewer.actionError(error, fallback: "重命名失败，请稍后重试。") }
    }

    func move(_ items: [DatasetRecord], to folder: LibraryFolder) async -> String? {
        do {
            try await api.send(LibraryAPI.move(items.map(\.id), to: folder.id))
            if batch { setBatch(false) }
            await changed(); notice = .done(items.count == 1 ? "已移到「\(folder.name)」。" : "已移动 \(items.count) 份资料。"); return nil
        } catch { return DatasetViewer.actionError(error, fallback: items.count == 1 ? "移动失败，请稍后重试。" : "批量移动失败，请稍后重试。") }
    }

    func delete(_ items: [DatasetRecord]) async {
        var failures: [(name: String, reason: String)] = [], removed = Set<String>()
        for item in items {
            do { try await api.send(LibraryAPI.delete(item.id)); removed.insert(item.id) }
            catch { failures.append((item.displayName, DatasetViewer.actionError(error, fallback: "删除失败，请稍后重试。"))) }
        }
        if case .dataset(let id) = place, removed.contains(id) { leaveDataset(items.first { $0.id == id }) }
        if batch, failures.isEmpty { setBatch(false) }
        await changed()
        let text = items.count == 1 && failures.isEmpty ? "已删除「\(items[0].displayName)」。" : LibraryBoard.deleted(removed.count, failures: failures)
        notice = failures.isEmpty ? .done(text) : removed.isEmpty ? .failed(text) : .partial(text)
    }

    func retry(_ item: DatasetRecord) async {
        guard retrying == nil else { return }
        retrying = item.id; defer { retrying = nil }
        do { try await api.send(LibraryAPI.retry(item)) }
        catch { notice = .failed(DatasetViewer.actionError(error, fallback: item.media ? "转文字没有开始，请稍后重试。" : "AI 读取没有开始，请稍后重试。")) }
        await read()
    }

    /// 关联到一场面试；`session` 为空是取消关联。原来挂在别的场次上的先解除。
    func associate(_ items: [DatasetRecord], session: JSONValue?) async -> String? {
        let target = session?.display("id") ?? ""
        do {
            for item in items {
                // 上一次可能只做到一半，以现在读到的为准
                let current = datasets.first { $0.id == item.id } ?? item
                let old = current.raw.display("interview_session_id")
                if old == target { continue }
                if !old.isEmpty { try await api.detachKeepingFile(item.id, from: old) }
                if !target.isEmpty { try await api.send(LibraryAPI.attach(item.id, to: target)) }
            }
        } catch { await changed(); return LibraryBoard.associationError(error) }
        if batch { setBatch(false) }
        await changed()
        let label = [session?.text("company_name") ?? "", session?.text("stage_label") ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        notice = .done(target.isEmpty ? "已取消关联。" : "已关联到「\(label)」。"); return nil
    }

    private func changed() async {
        await read(); await loadJobs(); reload = UUID()
    }

    func download(_ item: DatasetRecord, to destination: URL) async {
        do {
            let file = try await api.downloadDataset(id: item.id, limit: 512 * 1024 * 1024); defer { file.discard() }
            let files = FileManager.default
            if files.fileExists(atPath: destination.path) {
                // 先拷完整再换掉原来的：中途失败时用户原来的文件还在
                let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
                defer { try? files.removeItem(at: folder) }
                let copy = folder.appendingPathComponent(destination.lastPathComponent)
                try files.copyItem(at: file.url, to: copy); _ = try files.replaceItemAt(destination, withItemAt: copy)
            } else { try files.copyItem(at: file.url, to: destination) }
            notice = .done("已保存「\(destination.lastPathComponent)」")
        } catch { notice = .failed("下载失败，请稍后重试。") }
    }

    // MARK: 上传到文件夹

    func upload(_ files: [URL], into folder: String) async {
        var unread: [String] = []
        for url in files {
            do {
                let file = try await Self.snapshot(url, limit: limits.bytes(url.lastPathComponent)) { try DatasetUpload.snapshot($0, folder: folder, limit: $1) }
                guard !closed else { file.discard(); return }
                uploads.append(Upload(file: file, size: Self.size(file.file)))
            } catch { unread.append(url.lastPathComponent) }
        }
        if !unread.isEmpty { notice = .failed("有 \(unread.count) 个文件读不出来", unread.joined(separator: "、")) }
        send()
    }

    private nonisolated static func snapshot(_ url: URL, limit: Int64, _ make: @escaping @Sendable (URL, Int64) throws -> DatasetUpload) async throws -> DatasetUpload {
        try await Task.detached {
            let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try make(url, limit)
        }.value
    }
    nonisolated static func size(_ url: URL) -> Int64 { Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }

    /// 从头到尾把等着的都传完；传的过程中重试、新加的也会接着传。
    private func send() {
        guard !uploading, !closed, uploads.contains(where: { $0.state == .waiting }) else { return }
        uploading = true
        sending = Task {
            var sent = 0
            while let next = uploads.first(where: { $0.state == .waiting }), !Task.isCancelled {
                if await send(next) { sent += 1 }
            }
            guard !Task.isCancelled, !closed else { return }
            uploading = false
            if sent > 0 || uploads.contains(where: { $0.state == .conflict }) { await read() }
            let failed = uploads.filter { $0.state == .failed || $0.state == .unknown }.count
            if failed > 0 { notice = .failed("\(failed) 个文件没有上传成功", "原因写在列表里，可以重试。") }
            askConflict()
        }
    }

    private func send(_ item: Upload) async -> Bool {
        update(item.id) { $0.state = .sending; $0.message = nil; $0.percent = nil }
        do {
            let result = try await api.uploadDataset(item.file) { sent, total in
                guard total > 0 else { return }
                let percent = min(99, Int(Double(sent) / Double(total) * 100))
                Task { @MainActor [weak self] in self?.update(item.id) { if $0.state == .sending { $0.percent = percent } } }
            }
            guard !closed else { return false }
            let status = (result["dataset"] ?? result).text("upload_status")
            if !status.isEmpty, status != "succeeded" {
                update(item.id) { $0.state = .unknown; $0.message = "服务端仍在确认上传结果，请稍后重试。" }
                return false
            }
            uploads.removeAll { $0.id == item.id }; item.file.discard()
            return true
        } catch {
            guard !closed, !Task.isCancelled else { return false }
            update(item.id) { row in
                if case APIError.server(let status, let code) = error, LibraryBoard.uploadRejected(status: status, code: code) {
                    row.file = row.file.rekey()
                    row.state = code.contains("CONFLICT") || status == 412 ? .conflict : .failed
                    row.message = status == 412 || code == "DATASET_CONTENT_CONFLICT" ? "原文件刚刚更新过，请确认后再替换。" : row.state == .conflict ? nil : LibraryBoard.uploadError(error, limits: limits)
                } else { row.state = .unknown; row.message = "暂时无法确认上传结果，重试会查询同一次上传。" }
            }
            return false
        }
    }

    private func update(_ id: Upload.ID, _ change: (inout Upload) -> Void) {
        if let index = uploads.firstIndex(where: { $0.id == id }) { change(&uploads[index]) }
    }

    func retryUpload(_ id: Upload.ID) {
        if uploads.first(where: { $0.id == id })?.state == .conflict { dialog = .conflict(id); return }
        update(id) { $0.state = .waiting; $0.message = nil }; send()
    }

    func removeUpload(_ id: Upload.ID) {
        guard let item = uploads.first(where: { $0.id == id }), item.state != .sending else { return }
        uploads.removeAll { $0.id == id }; item.file.discard()
    }

    /// 文件夹里和它同名的那一份。
    func existing(_ item: Upload) -> DatasetRecord? {
        // 大录音会压成 m4a 再传，服务器比的是压缩后的名字
        let sent = AudioCompression.compressible(name: item.file.name, size: item.size) ? AudioCompression.renamed(item.file.name, extension: "m4a") : item.file.name
        let names = [sent, item.file.name].map(\.precomposedStringWithCanonicalMapping)
        return (byFolder[item.file.folder] ?? []).first { names.contains($0.name.precomposedStringWithCanonicalMapping) }
    }

    /// 同名文件怎么处理：替换掉原来的，或者换个名字两份都留。
    func resolve(_ id: Upload.ID, replacing: DatasetRecord?, name: String) {
        update(id) { row in
            row.file.replacing = replacing?.id; row.file.revision = replacing?.raw.text("content_revision"); row.file.name = replacing?.name ?? name
            row.file = row.file.rekey(); row.state = .waiting; row.message = nil
        }
        dialog = nil; send(); askConflict()
    }

    func askConflict() {
        guard dialog == nil, let next = uploads.first(where: { $0.state == .conflict }) else { return }
        dialog = .conflict(next.id)
    }

    // MARK: 上传到岗位档案的一轮

    func upload(_ files: [URL], round session: String) async {
        guard !roundUploading, !files.isEmpty else { return }
        roundUploading = true
        var failed = 0
        for url in files where !closed {
            do {
                let file = try await Self.snapshot(url, limit: limits.bytes(url.lastPathComponent)) { try DatasetUpload.snapshot($0, session: session, limit: $1) }
                defer { file.discard() }
                _ = try await api.uploadDataset(file) { _, _ in }
            } catch { failed += 1 }
        }
        roundUploading = false
        guard !closed else { return }
        await read(); await loadJobs()
        if failed > 0 { notice = .failed("\(failed) 个文件没有上传成功，请重试。") }
    }
}
