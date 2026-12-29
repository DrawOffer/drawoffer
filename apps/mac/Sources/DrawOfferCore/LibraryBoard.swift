import Foundation

/// 资料库页面上的文字、筛选和校验（Web `features/datasets`）：文件夹与档案前板上的一行字、资料行的状态和信息、上传前的检查。
public enum LibraryBoard {
    public enum TypeFilter: String, Sendable, CaseIterable {
        case all, doc, media
        public var label: String { switch self { case .all: "全部"; case .doc: "文档"; case .media: "音视频" } }
        public func includes(_ item: DatasetRecord) -> Bool { self == .all || (self == .media) == item.media }
    }

    // MARK: 日期

    /// 「12-18」，不是今年的带年份。
    public static func shortDay(_ value: String?, now: Date = Date()) -> String {
        guard let date = value.flatMap(CareerApplication.date) else { return "" }
        let sameYear = Beijing.calendar.component(.year, from: date) == Beijing.calendar.component(.year, from: now)
        return Beijing.text(date, sameYear ? "MM-dd" : "yyyy-MM-dd", locale: Beijing.posix)
    }

    /// 「8 份资料 · 今天更新」「8 份资料 · 昨天」；没有资料写「还没有资料」。
    public static func folderMeta(_ count: Int, latest: String?, now: Date = Date()) -> String {
        guard count > 0 else { return "还没有资料" }
        guard let date = latest.flatMap(CareerApplication.date) else { return "\(count) 份资料" }
        let calendar = Beijing.calendar
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return "\(count) 份资料 · " + (days == 0 ? "今天更新" : days == 1 ? "昨天" : shortDay(latest, now: now))
    }

    // MARK: 岗位档案

    /// 资料库里的一只档案：投递聚合出来的内容，加上用户自己起的名字和颜色。
    public struct Archive: Identifiable, Sendable {
        public let project: JobProjects.Project
        public let name: String
        public let color: LibraryColor
        public var id: String { project.id }
        public var ended: Bool { LibraryBoard.ended(project.application) }
        /// 档案里的全部资料，新的在前
        public var datasets: [DatasetRecord] { LibraryBoard.recent(project.nodes.flatMap(\.datasets)) }
        /// 能往里传资料的几轮
        public var rounds: [JobProjects.Node] { project.nodes.filter { $0.sessionID != nil } }
        var next: JobProjects.Node? { project.nodes.first { $0.state == .current } }

        /// 前板上的第二行：「一面 12-18 · 3 份资料」。
        public func meta(now: Date = Date()) -> String {
            let count = "\(project.datasetCount) 份资料"
            if ended { return "已结束 · " + count }
            if project.offer { return "已收到 Offer · " + count }
            guard let next else { return project.statusLabel + " · " + count }
            return ([next.label, LibraryBoard.shortDay(next.date, now: now)].filter { !$0.isEmpty }.joined(separator: " ")) + " · " + count
        }

        /// 详情页标题右边的一行：「下一场 一面 12-18 · 3 份资料」。
        public func summary(now: Date = Date()) -> String {
            let state = ended ? "已结束" : next.map { ["下一场", $0.label, LibraryBoard.shortDay($0.date, now: now)].filter { !$0.isEmpty }.joined(separator: " ") } ?? project.statusLabel
            return state + " · \(project.datasetCount) 份资料"
        }
    }

    public static func ended(_ application: JSONValue) -> Bool {
        application.text("lifecycle_status") == "terminated" || !["", "active"].contains(application.text("status"))
    }

    /// 列出来的档案：建过档案、有资料或有面试记录，并且没有被移除；进行中的在前，各自按最近活动排（`projects` 已经排好）。
    public static func archives(_ projects: [JobProjects.Project], saved: [JobArchive]) -> [Archive] {
        let byID = Dictionary(saved.map { ($0.applicationId, $0) }, uniquingKeysWith: { first, _ in first })
        let listed = projects.filter { project in
            guard let archive = byID[project.id] else { return project.datasetCount > 0 || project.recordCount > 0 }
            return !archive.hidden
        }.map { archive($0, saved: byID[$0.id]) }
        return listed.filter { !$0.ended } + listed.filter(\.ended)
    }

    public static func archive(_ project: JobProjects.Project, saved: JobArchive?) -> Archive {
        let color = saved?.color ?? .blue
        return Archive(project: project, name: saved?.name.nonEmptyValue ?? project.name, color: color == .unknown ? .blue : color)
    }

    /// 档案详情里的分组标题后面：「12-18 14:00 · 下一场」「12-08 已完成」「11-20」。
    public static func groupNote(_ node: JobProjects.Node, now: Date = Date()) -> String {
        let day = shortDay(node.date, now: now)
        if node.state == .current {
            // 只有日期、没有几点的，不编一个时间出来
            let time = node.date.flatMap { $0.contains("T") ? CareerApplication.date($0) : nil }.map { " " + Beijing.text($0, "HH:mm", locale: Beijing.posix) } ?? ""
            return [day.isEmpty ? "" : day + time, "下一场"].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        if node.state == .done, node.sessionID != nil { return day.isEmpty ? "已完成" : day + " 已完成" }
        return day
    }

    // MARK: 资料行

    public static func recent(_ items: [DatasetRecord]) -> [DatasetRecord] {
        items.map { ($0, JobProjects.time($0.raw.text("created_at"))) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    public static func matches(_ item: DatasetRecord, _ keyword: String) -> Bool { keyword.isEmpty || item.name.localizedCaseInsensitiveContains(keyword) }

    /// 「08:05」「1:02:03」。
    public static func duration(_ milliseconds: Double?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "" }
        let total = Int((milliseconds / 1000).rounded()), hours = total / 3600
        let tail = String(format: "%02d:%02d", total % 3600 / 60, total % 60)
        return hours > 0 ? "\(hours):" + tail : tail
    }

    public struct Status: Equatable, Sendable { public let text: String, busy: Bool, retry: Bool }

    /// 文件名后的状态：进行中蓝色，失败橙色；读取、转文字失败可以重试。
    public static func status(_ item: DatasetRecord) -> Status? {
        switch item.raw.text("upload_status") {
        case "uploading": return Status(text: "上传中", busy: true, retry: false)
        case "failed": return Status(text: "上传失败", busy: false, retry: false)
        default: break
        }
        switch item.raw.text("parse_status") {
        case "queued", "processing": return Status(text: item.media ? "转文字中" : "AI 读取中", busy: true, retry: false)
        case "failed": return Status(text: item.media ? "转文字失败" : "AI 读取失败", busy: false, retry: true)
        default: return nil
        }
    }

    /// 灰字信息：格式 | 时长 | 大小 | 已转文字 | 日期。
    public static func meta(_ item: DatasetRecord, now: Date = Date()) -> [String] {
        let format = item.raw.text("file_format").lowercased(), created = item.raw.text("created_at"), changed = item.raw.text("content_updated_at")
        let edited = !changed.isEmpty && !item.media && changed != created
        return [
            ["md": "Markdown", "pdf": "PDF", "docx": "DOCX", "txt": "TXT"][format] ?? format.uppercased(),
            item.media ? duration(item.raw["duration_ms"]?.numberValue) : "",
            JobProjects.size(item.raw["file_size"]?.numberValue ?? 0),
            item.media && item.raw["has_transcript"]?.bool == true ? "已转文字" : "",
            shortDay(edited ? changed : created, now: now) + (edited ? " 修改" : " 上传"),
        ].filter { !$0.isEmpty }
    }

    /// 传完了才能打开、下载、关联面试。
    public static func openable(_ item: DatasetRecord) -> Bool { !["uploading", "failed"].contains(item.raw.text("upload_status")) }
    public static func reading(_ item: DatasetRecord) -> Bool { ["queued", "processing"].contains(item.raw.text("parse_status")) }

    public static func deleted(_ count: Int, failures: [(name: String, reason: String)]) -> String {
        let marks = CharacterSet(charactersIn: "。；，、").union(.whitespaces)
        let details = failures.map { $0.name + "：" + $0.reason.trimmingCharacters(in: marks) }.joined(separator: "；")
        if failures.isEmpty { return "已删除 \(count) 份资料。" }
        return count == 0 ? "所选 \(failures.count) 份资料删除失败：" + details : "已删除 \(count) 份资料，\(failures.count) 份删除失败：" + details
    }

    /// 关联面试弹窗里一场的说明：「三面 · 09-27 周日 16:00 · 飞书视频」；已完成、已取消的写状态。
    public static func sessionMeta(_ item: JSONValue) -> String {
        let when = CareerApplication.date(item.text("start_at")).map { Beijing.text($0, "MM-dd EEE HH:mm", locale: Beijing.chinese) } ?? ""
        let place = item.text("location").nonEmptyValue ?? ["video": "视频面试", "onsite": "现场", "phone": "电话", "other": "其他"][item.text("mode")] ?? ""
        return [item.text("stage_label"), when, ["completed": "已完成", "cancelled": "已取消"][item.text("status")] ?? place].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: 上传前的检查

    public static func folderNameError(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "文件夹名称不能为空" }
        if name.contains("/") || name.contains("\\") { return "文件夹名称不能包含斜杠" }
        return name.count > 64 ? "文件夹名称不能超过 64 个字符" : nil
    }

    /// 服务端给的上传限制；没给的用和 Web 一样的默认值。
    public struct Limits: Sendable, Equatable {
        public var fileBytes = 10.0 * 1024 * 1024, mediaBytes = 500.0 * 1024 * 1024
        public var batch = 10, pdfPages = 20
        public var documents = ["pdf", "docx", "md", "txt"], media = ["webm", "m4a", "mp3", "wav", "ogg", "mp4", "mov"]
        /// 本月还剩几页免费、之后每页几积分；没给就不算钱
        public var freePages = 0, pointsPerPage: Double?

        public init(_ raw: JSONValue = .null) {
            func positive(_ key: String) -> Double? { raw[key]?.numberValue.flatMap { $0 > 0 ? $0 : nil } }
            func extensions(_ key: String) -> [String]? {
                let list = (raw[key]?.items ?? []).compactMap(\.stringValue).map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                return list.isEmpty ? nil : list
            }
            fileBytes = positive("max_file_bytes") ?? fileBytes; mediaBytes = positive("max_media_file_bytes") ?? mediaBytes
            batch = positive("max_files_per_batch").map(Int.init) ?? batch; pdfPages = positive("pdf_max_pages").map(Int.init) ?? pdfPages
            documents = extensions("allowed_extensions") ?? documents; media = extensions("media_allowed_extensions") ?? media
            if let pricing = raw["pdf_pricing"], let price = Double(pricing.display("points_per_page")), price >= 0 {
                pointsPerPage = price; freePages = max(0, Int(pricing["free_pages_left"]?.numberValue ?? 0))
            }
        }

        public func isMedia(_ name: String) -> Bool { media.contains(Self.ext(name)) }
        /// 这个文件最多能有多大；快照本身不收超过 512 MB 的。
        public func bytes(_ name: String) -> Int64 { Int64(min(isMedia(name) ? mediaBytes : fileBytes, 512 * 1024 * 1024)) }

        public func error(_ name: String, size: Int64) -> String? {
            if size <= 0 { return "文件为空，请重新选择。" }
            guard isMedia(name) || documents.contains(Self.ext(name)) else { return "仅支持 DOCX、PDF、Markdown、TXT 和常见音视频文件。" }
            guard size > bytes(name) else { return nil }
            return (isMedia(name) ? "音视频文件过大" : "文件过大") + "，最大支持 \(JobProjects.size(Double(bytes(name))))。"
        }
        static func ext(_ name: String) -> String { name.contains(".") ? (name.split(separator: ".", omittingEmptySubsequences: false).last ?? "").lowercased() : "" }
    }

    /// 这批 PDF 一共几页、要扣几积分；超页的不上传、不计入，读不出页数的交给服务端查。
    public struct PdfPlan: Equatable, Sendable {
        public let pages: Int, points: Double
        public init(pageCounts: [Int?], limits: Limits) {
            pages = pageCounts.compactMap { $0 }.filter { $0 <= limits.pdfPages }.reduce(0, +)
            points = Double(pages - min(pages, limits.freePages)) * (limits.pointsPerPage ?? 0)
        }
    }

    // MARK: 出错文案

    /// 服务器明确没收下：换一个标识再试。其余的结果不明，沿用原标识，免得传出两份（Web `datasetUploadFailureUsesNewKey`）。
    public static func uploadRejected(status: Int, code: String) -> Bool {
        (400..<500).contains(status) || ["DATASET_UPLOAD_FAILED", "DATASET_STORAGE_UNAVAILABLE", "DATASET_ADMISSION_UNAVAILABLE"].contains(code)
    }

    public static func uploadError(_ error: any Error, limits: Limits) -> String {
        if case APIError.unauthorized = error { return "登录状态已失效，请重新登录。" }
        guard case APIError.server(let status, let code) = error else { return "上传失败，请稍后重试。" }
        switch code {
        case "DATASET_FOLDER_REQUIRED": return "请先进入文件夹再上传资料。"
        case "FOLDER_NOT_FOUND": return "目标文件夹已不存在或不可访问，请重新选择文件夹。"
        case "INVALID_DATASET_FILENAME": return "文件名无效，请重命名后再上传。"
        case "UNSUPPORTED_DATASET_FILE", "UNSUPPORTED_DATASET_FORMAT": return "仅支持 DOCX、PDF、Markdown、TXT 和常见音视频文件。"
        case "DATASET_FILE_EXTENSION_MISMATCH": return "文件内容与扩展名不匹配，请检查后重试。"
        case "EMPTY_DATASET_FILE": return "文件为空，请重新选择。"
        case "PDF_TOO_MANY_PAGES": return "PDF 最多支持 \(limits.pdfPages) 页，请拆分后再上传。"
        case "CREDIT_INSUFFICIENT": return "积分不足，请购买积分后再上传。"
        case "DATASET_FILE_TOO_LARGE", "DATASET_TOO_LARGE": return "文件过大，最大支持 \(JobProjects.size(limits.fileBytes))，请缩小文件后重试。"
        case "DATASET_STORAGE_UNAVAILABLE": return "文件存储暂不可用，请稍后重试。"
        case "DATASET_RECORD_FAILED": return "资料保存失败，请稍后重试。"
        case "DATASET_STORAGE_LIMIT_REACHED": return "资料空间已满，删除不用的资料后再上传。"
        case "DATASET_MEDIA_STORAGE_LIMIT_REACHED": return "音视频空间已满，删除不用的录音录像后再上传。"
        case "DATASET_UPLOAD_RATE_LIMITED": return "上传过于频繁，请稍后重试。"
        case "DATASET_ADMISSION_UNAVAILABLE": return "上传准入暂不可用，请稍后重试。"
        case "DATASET_UPLOAD_PREVIOUSLY_FAILED": return "上次上传已明确失败，请重新发起上传。"
        default: return status == 401 ? "登录状态已失效，请重新登录。" : status >= 500 ? "服务暂时不可用，请稍后重试。" : "上传失败，请稍后重试。"
        }
    }

    public static func folderError(_ error: any Error, fallback: String) -> String {
        guard case APIError.server(_, let code) = error else { return fallback }
        return ["FOLDER_NAME_DUPLICATE": "已存在同名文件夹，请换一个名称", "FOLDER_LIMIT_EXCEEDED": "最多创建 50 个文件夹", "INVALID_ARCHIVE_NAME": "档案名称不能超过 64 个字符"][code] ?? fallback
    }

    public static func associationError(_ error: any Error) -> String {
        if let error = error as? RoundOnlyFile { return error.errorDescription ?? "" }
        guard case APIError.server(let status, let code) = error else { return "关联没有保存，请稍后重试。" }
        switch code {
        case "DATASET_ALREADY_LINKED": return "这份资料已关联其他面试，请刷新后重试。"
        case "INTERVIEW_ASSET_NOT_FOUND": return "关联已被解除，请刷新后重试。"
        case "INVALID_INTERVIEW_REQUEST": return "资料还没有上传完成，暂时不能关联。"
        default: return status == 404 ? "面试或资料不存在，请刷新后重试。" : "关联没有保存，请稍后重试。"
        }
    }
}
