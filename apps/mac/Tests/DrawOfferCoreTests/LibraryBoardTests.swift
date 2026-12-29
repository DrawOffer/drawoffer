import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ text: String) -> JSONValue { try! JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }
private func file(_ fields: String) -> DatasetRecord { DatasetRecord(json("{" + fields + "}")) }
private let now = ISO8601DateFormatter().date(from: "2026-12-18T04:00:00Z")!

@Test func libraryFolderMeta() {
    #expect(LibraryBoard.folderMeta(0, latest: "2026-12-18T01:00:00Z", now: now) == "还没有资料")
    #expect(LibraryBoard.folderMeta(2, latest: nil, now: now) == "2 份资料")
    // 北京时间 12-18 00:30，UTC 还在前一天
    #expect(LibraryBoard.folderMeta(2, latest: "2026-12-17T16:30:00Z", now: now) == "2 份资料 · 今天更新")
    #expect(LibraryBoard.folderMeta(2, latest: "2026-12-17T01:00:00Z", now: now) == "2 份资料 · 昨天")
    #expect(LibraryBoard.folderMeta(2, latest: "2025-12-01T01:00:00Z", now: now) == "2 份资料 · 2025-12-01")
    #expect(LibraryBoard.folderNameError("  ") == "文件夹名称不能为空")
    #expect(LibraryBoard.folderNameError("a/b") == "文件夹名称不能包含斜杠")
    #expect(LibraryBoard.folderNameError(String(repeating: "字", count: 65)) == "文件夹名称不能超过 64 个字符")
    #expect(LibraryBoard.folderNameError("秋招笔记") == nil)
}

@Test func libraryRowText() {
    let audio = file(#""file_format":"mp3","asset_kind":"audio","file_size":1536,"duration_ms":3723000,"has_transcript":true,"created_at":"2026-12-08T02:00:00Z","upload_status":"succeeded","parse_status":"failed""#)
    #expect(LibraryBoard.meta(audio, now: now) == ["MP3", "1:02:03", "1.5 KB", "已转文字", "12-08 上传"])
    #expect(LibraryBoard.status(audio) == .init(text: "转文字失败", busy: false, retry: true))
    let note = file(#""file_format":"md","file_size":88,"created_at":"2026-12-08T02:00:00Z","content_updated_at":"2026-12-10T02:00:00Z","upload_status":"succeeded","parse_status":"queued""#)
    #expect(LibraryBoard.meta(note, now: now) == ["Markdown", "88 B", "12-10 修改"])
    #expect(LibraryBoard.status(note)?.text == "AI 读取中")
    #expect(!LibraryBoard.openable(file(#""upload_status":"uploading""#)))
    #expect(LibraryBoard.duration(65_000) == "01:05" && LibraryBoard.duration(nil) == "")
    #expect(LibraryBoard.TypeFilter.media.includes(audio) && !LibraryBoard.TypeFilter.doc.includes(audio) && LibraryBoard.TypeFilter.doc.includes(note))
    #expect(LibraryBoard.deleted(2, failures: [("笔记", "资料正在解析。")]) == "已删除 2 份资料，1 份删除失败：笔记：资料正在解析")
    #expect(LibraryBoard.sessionMeta(json(#"{"stage_label":"三面","start_at":"2026-09-27T08:00:00Z","status":"scheduled","mode":"video"}"#)) == "三面 · 09-27 周日 16:00 · 视频面试")
}

@Test func libraryArchives() {
    func app(_ id: String, status: String = "active") -> JSONValue {
        json(#"{"id":""# + id + #"","company_name_snapshot":"虚构公司","job_title_snapshot":"后端","phase":"interview","status":""# + status + #"","lifecycle_status":"active","updated_at":"2026-12-0"# + id + #"T00:00:00Z"}"#)
    }
    let sessions = [json(#"{"id":"s1","application_id":"1","stage_label":"一面","status":"scheduled","start_at":"2026-12-20T06:00:00Z"}"#),
                    json(#"{"id":"s2","application_id":"2","stage_label":"笔试","status":"completed","start_at":"2026-12-08T06:00:00Z"}"#)]
    let files = [file(#""id":"d1","interview_session_id":"s1","created_at":"2026-12-01T00:00:00Z""#), file(#""id":"d2","interview_session_id":"s2","created_at":"2026-12-01T00:00:00Z""#)]
    let projects = JobProjects.build([app("1"), app("2", status: "archived"), app("3"), app("4"), app("5")], sessions, files, now: now)
    let saved = [JobArchive(applicationId: "1", name: "我的一面", color: .green, hidden: false, updatedAt: ""),
                 JobArchive(applicationId: "4", name: "", color: .unknown, hidden: false, updatedAt: ""),
                 JobArchive(applicationId: "5", name: "", color: .red, hidden: true, updatedAt: "")]
    let listed = LibraryBoard.archives(projects, saved: saved)
    // 3 没建过也没有资料，5 被移除；结束的 2 排最后
    #expect(listed.map(\.id) == ["4", "1", "2"])
    #expect(listed[0].name == "虚构公司 · 后端" && listed[0].color == .blue)
    #expect(listed[1].name == "我的一面" && listed[1].meta(now: now) == "一面 12-20 · 1 份资料")
    #expect(listed[1].summary(now: now) == "下一场 一面 12-20 · 1 份资料")
    #expect(listed[2].meta(now: now) == "已结束 · 1 份资料")
    #expect(LibraryBoard.groupNote(listed[1].rounds[0], now: now) == "12-20 14:00 · 下一场")
    #expect(LibraryBoard.groupNote(listed[2].rounds[0], now: now) == "12-08 已完成")
}

@Test func libraryUploadChecks() {
    let limits = LibraryBoard.Limits(json(#"{"max_file_bytes":1024,"max_files_per_batch":3,"allowed_extensions":[".PDF","md"],"pdf_max_pages":20,"pdf_pricing":{"free_pages_per_month":20,"free_pages_left":5,"points_per_page":"2"}}"#))
    #expect(limits.batch == 3 && limits.documents == ["pdf", "md"] && limits.media.contains("mp3"))
    #expect(limits.error("a.md", size: 0) == "文件为空，请重新选择。")
    #expect(limits.error("a.exe", size: 9) == "仅支持 DOCX、PDF、Markdown、TXT 和常见音视频文件。")
    #expect(limits.error("a.PDF", size: 2048) == "文件过大，最大支持 1 KB。")
    #expect(limits.error("a.mp3", size: 2048) == nil)
    #expect(LibraryBoard.uploadRejected(status: 409, code: "X") && LibraryBoard.uploadRejected(status: 503, code: "DATASET_STORAGE_UNAVAILABLE"))
    #expect(!LibraryBoard.uploadRejected(status: 502, code: "BAD_GATEWAY"))
    #expect(LibraryBoard.associationError(RoundOnlyFile(name: "录音.mp3")).contains("录音.mp3"))
    // 超页的不算；读不出页数的不算
    let plan = LibraryBoard.PdfPlan(pageCounts: [8, 21, nil], limits: limits)
    #expect(plan.pages == 8 && plan.points == 6)
    #expect(LibraryBoard.PdfPlan(pageCounts: [8], limits: .init()).points == 0)
}
