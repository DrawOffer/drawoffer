import AppKit
import DrawOfferCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// 模拟面试首页导入第一份简历的过程（Web `useResumeIntake`）：选文件、拖文件、上传、等解析。
/// 只选一次文件：选好或拖进来就开始导入，名称用文件名、版式用默认版式；名称不合规或版式读不到时才退回导入窗口。
@MainActor @Observable
final class ResumeIntake {
    private(set) var uploading = false
    /// 正在解析的导入任务
    private(set) var taskID: String?
    /// 解析好了，等画面收尾
    private(set) var parsed = false
    /// 从用户刚选的文件里读到的公司和项目名；nil 是还没读好
    private(set) var names: [String]?
    private(set) var fileName: String?
    /// 用户刚选的原文件，去别处再回来还在；重开 App 后没有了
    private(set) var file: URL?
    /// 离开又回来时，之前已经读过一遍
    private(set) var seen = false
    /// 解析出来的简历
    private(set) var resultID: String?
    private struct Picked { let task: String; let file: URL; var seen = false }
    private static var picked: Picked?
    var fallback: PickedFile?
    var problem: String?

    struct PickedFile: Identifiable { let id = UUID(); let url: URL }

    var active: Bool { uploading || taskID != nil || parsed }

    func pick() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf] + ["md", "docx"].compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.url : nil
    }

    func upload(_ url: URL, api: any APIClient) async {
        guard !active else { return }
        guard ResumeImportUpload.types[url.pathExtension.lowercased()] != nil else { problem = "只支持 Markdown、DOCX 和 PDF 文件。"; return }
        let title = url.deletingPathExtension().lastPathComponent
        if ResumeImportUpload.titleError(title) != nil { fallback = PickedFile(url: url); return }
        uploading = true; fileName = url.lastPathComponent; names = nil; file = url; seen = false
        defer { uploading = false }
        do {
            guard let template = try await api.listResumeTemplates().first else { fallback = PickedFile(url: url); release(); return }
            let upload = try await Task.detached { try ResumeImportUpload(file: url, templateID: template.id, title: title) }.value
            _ = try await api.importResume(upload)
            names = await Self.read(url)
            await refresh(api)
            if let taskID { Self.picked = Picked(task: taskID, file: url) }
        } catch {
            release()
            if case APIError.unauthorized = error { return }
            problem = ResumeImportUpload.errorMessage(error)
        }
    }

    /// 查一次导入状态：刷新、换页回来后也要知道还有一份在读。
    func refresh(_ api: any APIClient) async {
        guard !parsed, let result = try? await api.careerRequest(path: "/api/resume-overview", method: "GET", query: [:], body: nil) else { return }
        let reading = (result["active_imports"]?.items ?? []).first { $0.text("upload_status") != "failed" && !["failed", "succeeded"].contains($0.text("parse_status")) }
        if let reading {
            taskID = reading.display("id")
            if file == nil, let picked = Self.picked, picked.task == taskID { file = picked.file; seen = picked.seen }
            if fileName == nil { fileName = reading.text("source_filename").nonEmptyValue }
            if names == nil, !uploading { names = [] }
            return
        }
        guard taskID != nil else { return }
        await api.purgeCache()
        resultID = result["resumes"]?.items.first?.display("id").nonEmptyValue
        if resultID == nil { problem = "这份简历没有读取成功，请换一份文件重试。"; release() } else { parsed = true; taskID = nil; Self.picked = nil }
    }

    /// 每 3 秒查一次；实时事件连着时只在导入任务有变化或每 30 秒查。
    func watch(_ api: any APIClient) async {
        var tick = 0, mark = EventHub.shared.mark("parse_task", nil)
        while !Task.isCancelled, taskID != nil {
            try? await Task.sleep(for: .seconds(1))
            tick += 1
            let next = EventHub.shared.mark("parse_task", nil)
            guard NSApp.isActive, EventHub.shared.live ? next != mark || tick % 30 == 0 : tick % 3 == 0 else { continue }
            mark = next
            await refresh(api)
        }
    }

    func release() { taskID = nil; parsed = false; names = nil; fileName = nil; file = nil; seen = false; resultID = nil; Self.picked = nil }
    func markSeen() { seen = true; Self.picked?.seen = true }

    struct CreateFailure: Error { let message: String }
    /// 「新建一份」：用默认模板新建（固定名字，重名加序号），返回新简历的 id（Web `startGuidedResume`）。
    static func create(_ api: any APIClient) async throws(CreateFailure) -> String? {
        for title in ["我的第一份简历", "我的第一份简历 2", "我的第一份简历 3"] {
            do {
                let result = try await api.careerRequest(path: "/api/resumes", method: "POST", query: [:], body: .object(["title": .string(title), "guide": .bool(true)]))
                return (result["resume"] ?? result).display("id").nonEmptyValue
            } catch APIError.server(_, "RESUME_TITLE_CONFLICT") {
                continue
            } catch APIError.server(_, "RESUME_LIMIT_REACHED") {
                throw CreateFailure(message: "简历数量已到上限，删掉一份再新建。")
            } catch { break }
        }
        throw CreateFailure(message: "没能新建简历，请重试。")
    }

    /// 只在本机打开文件读字，不另外发往任何地方；读不出来时没有名字，面试官照样一行行看。
    private static func read(_ url: URL) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            let text: String? = switch url.pathExtension.lowercased() {
            case "pdf": PDFDocument(url: url)?.string
            case "docx": try? NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil).string
            default: try? String(contentsOf: url, encoding: .utf8)
            }
            return ResumeReading.experiences(text ?? "", most: RoomFigures.readLines)
        }.value
    }
}
