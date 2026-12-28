import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ text: String) -> JSONValue { try! JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }

/// 虚构数据：示例科技一面（真实）和一面准备（模拟）挂在同一条投递下，另有一场通用练习和一场放弃的。
private let overview = json(#"""
{"records": [
  {"kind": "real", "id": "s1", "application_id": "a1", "at": "2026-10-28T10:00:00+08:00", "title": "示例科技一面", "round": "一面", "status": "completed", "score": 71, "question_count": 6,
   "stuck": {"topic": "缓存一致性", "detail": "删缓存的时机"}, "topics": [{"name": "缓存一致性", "outcome": "one_short"}]},
  {"kind": "mock", "id": "m1", "application_id": "a1", "at": "2026-10-25T10:00:00+08:00", "title": "一面准备", "type_label": "综合面", "status": "completed", "score": 58, "question_count": 8,
   "stuck": {"topic": "分库分表", "detail": ""}, "topics": []},
  {"kind": "mock", "id": "m2", "application_id": null, "at": "2026-11-20T10:00:00+08:00", "title": "通用练习", "type_label": "综合面", "status": "reviewing", "score": null, "question_count": 5, "stuck": null, "answered": true},
  {"kind": "mock", "id": "m3", "at": "2026-11-18T10:00:00+08:00", "title": "通用练习", "type_label": "综合面", "status": "abandoned", "score": null, "stuck": null}],
 "groups": [{"application_id": "a1", "title": "示例科技 · 后端工程师", "next": {"label": "二面", "at": "2026-11-29T14:00:00+08:00"}}]}
"""#)

@Test func mockRecordsLinesAndCells() {
    let lines = MockRecords.lines(MockRecords.rows(overview, filter: "all"), overview)
    #expect(lines.map(\.title) == ["后端工程师 · 一面", "后端工程师 · 综合面", "通用练习"])
    #expect(lines.map(\.sub) == ["示例科技 · 真实面试", "示例科技 · 模拟练习", "模拟练习 · 综合面"])
    #expect(lines.map(\.company) == ["示例科技", "示例科技", nil] && lines[2].reviewing)
    #expect(MockRecords.rows(overview, filter: "real").count == 1)
    #expect(MockRecords.counts(overview) == ["all": 3, "real": 1, "mock": 2])
    #expect(MockRecords.abandoned(overview, filter: "mock").count == 1 && MockRecords.abandoned(overview, filter: "real").isEmpty)
    #expect(MockRecords.stuck(lines[0].record)! == ("缓存一致性", "待追问"))
    #expect(MockRecords.stuck(lines[1].record)! == ("分库分表", "待补齐"))
    #expect(MockRecords.stuck(lines[2].record) == nil)
    #expect(MockRecords.splitTitle("示例科技 · 后端工程师") == ("示例科技", "后端工程师"))
}

@Test func mockRecordsNoteAndAbandonedLabel() {
    #expect(MockRecords.note(json(#"{"note": {"state": "available"}}"#)) == .submit)
    #expect(MockRecords.note(json(#"{"note": {"state": "pending"}}"#)) == .status("审核中"))
    #expect(MockRecords.note(json(#"{"note": {"state": "published"}}"#)) == .status("已投稿"))
    #expect(MockRecords.note(json(#"{"note": {"state": "closed"}}"#)) == nil)
    #expect(MockRecords.note(json(#"{"note": {"state": "available"}, "answered": false}"#)) == nil)
    #expect(MockRecords.note(json(#"{"note": null}"#)) == nil)
    #expect(MockRecords.offLabel(json(#"{"subtitle": "综合面 · 未完成 3/8 题 · 未生成复盘"}"#)) == "未完成 3/8 题 · 未生成复盘")
    #expect(MockRecords.offLabel(json("{}")) == "中途放弃")
}

@Test func mockImportTargetsAndBody() throws {
    let targets = json(#"""
    {"sessions": [{"session_id": "11", "application_id": "a1", "title": "示例科技一面", "job_title": "后端", "at": "2026-11-20T10:00:00+08:00", "has_record": true},
                  {"session_id": "12", "application_id": "a1", "title": "示例科技二面", "job_title": "后端", "at": "2026-11-24T10:00:00+08:00", "has_record": false}],
     "applications": [{"application_id": "21", "company_name": "示例数据", "job_title": "数据开发", "stage_hint": "已面到二面", "next_round": 4}]}
    """#)
    let picked = try #require(MockRecords.defaultTarget(targets, sessionID: "12"))
    #expect(picked.label == "示例科技二面 · 11-24 · 已结束")
    #expect(MockRecords.defaultTarget(targets, sessionID: nil)?.company == "示例科技一面")
    #expect(MockRecords.importBody(picked, replace: true, round: "1", day: "2026-11-26") == json(#"{"session_id": "12", "replace": true}"#))
    let application = targets["applications"]!.items[0]
    #expect(MockRecords.defaultRound(application) == "3")
    #expect(MockRecords.importBody(.application(application), replace: false, round: "2", day: "2026-11-25") == json(#"{"application_id": "21", "stage_type": "interview", "round_no": 2, "occurred_on": "2026-11-25"}"#))
    #expect(MockRecords.importBody(.application(application), replace: false, round: "hr", day: "2026-11-25")["stage_type"] == .string("hr"))
    #expect(MockRecords.defaultTarget(json(#"{"sessions": [], "applications": []}"#), sessionID: nil) == nil)
}
