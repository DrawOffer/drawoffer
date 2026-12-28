import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ text: String) -> JSONValue { try! JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }

/// 虚构数据：示例科技二面在 3 天后，上一轮一面停在「缓存一致性」。
private let overview = json(#"""
{"counts": {"mock": 3, "real": 1},
 "stuck": {"topic": "缓存一致性", "times": 2, "detail": "删缓存的时机", "question": "你提到先删缓存。删完到写库之间来了读请求，怎么办？", "signals": ["延迟双删"],
           "records": [{"date": "2026-11-20T10:00:00+08:00", "title": "示例科技一面", "kind": "real", "quote": "先删缓存再写库。"}]},
 "tallies": {"cleared": {"count": 2}},
 "open_topics": [{"topic": "缓存一致性", "stops": 2, "detail": "删缓存的时机", "note": null, "question": "删完到写库之间来了读请求？", "signals": ["延迟双删"], "source": "real:s1:2", "quote": null, "latest": {"date": "2026-11-20T10:00:00+08:00", "title": "示例科技一面", "kind": "real"}, "level": 2, "target": 3},
                 {"topic": "线程池", "stops": 1, "detail": null, "note": "拒绝策略没讲。", "question": null, "quote": null, "latest": {"date": "2026-11-10T10:00:00+08:00", "title": "通用模拟", "kind": "mock"}, "level": null, "target": null}],
 "mastered": ["索引", "TCP 握手"],
 "records": [{"id": "s1", "kind": "real", "application_id": "a1", "title": "示例科技一面", "at": "2026-11-20T10:00:00+08:00", "status": "completed", "score": 71, "question_count": 4,
              "topics": [{"name": "缓存一致性", "outcome": "missed", "detail": "删缓存的时机", "note": null, "level": 2, "target": 3, "ref": "2", "question": "删完到写库之间来了读请求？", "signals": ["延迟双删"]},
                         {"name": "索引", "outcome": "one_short", "detail": null, "note": null, "level": 2, "target": 3, "ref": "3", "question": null, "signals": []},
                         {"name": "自我介绍", "outcome": "reached", "detail": null, "note": null, "level": 3, "target": 3, "ref": "1", "question": null, "signals": []}]},
             {"id": "m1", "kind": "mock", "title": "通用模拟", "at": "2026-11-10T10:00:00+08:00", "status": "completed", "score": 64,
              "topics": [{"name": "TCP 握手", "outcome": "reached", "detail": null, "note": null, "level": 3, "target": 3, "ref": "1", "question": null, "signals": []}]}]}
"""#)

private let now = CareerApplication.date("2026-11-23T09:00:00+08:00")!
private let applications = [json(#"{"id": "a1", "status": "active", "lifecycle_status": "active", "offer_status": "none", "current_stage_type": "interview", "resume_id": "r1"}"#),
                            json(#"{"id": "a2", "status": "active", "offer_status": "verbal", "current_stage_type": "offer"}"#)]
private let sessions = [json(#"{"id": "n2", "application_id": "a1", "status": "scheduled", "stage_type": "interview", "company_name": "示例科技", "stage_label": "二面", "job_title": "后端工程师", "start_at": "2026-11-26T14:00:00+08:00", "end_at": "2026-11-26T15:00:00+08:00"}"#),
                        json(#"{"id": "x", "application_id": "a2", "status": "scheduled", "stage_type": "interview", "company_name": "别家", "stage_label": "三面", "start_at": "2026-11-24T14:00:00+08:00", "end_at": "2026-11-24T15:00:00+08:00"}"#)]

@Test func mockHomeUpcomingSkipsOfferApplications() {
    let upcoming = MockHome.upcomingSessions(sessions, applications: applications, now: now)
    #expect(upcoming.map { $0.display("id") } == ["n2"])
    #expect(MockHome.sessionLine(upcoming[0], records: overview["records"]?.items ?? [], now: now) == "3 天后 · 上一轮 71 分")
}

@Test func mockBoardMissedRows() throws {
    let board = MockBoard(overview: overview, data: MockBoardData())
    #expect(board.missed.map(\.name) == ["缓存一致性", "线程池"])
    let first = board.missed[0]
    #expect(first.note == "示例科技一面" && first.mark == .status(.partial) && first.from == "示例科技一面问过，还没有答好")
    #expect(first.said.text == "上次没有答到位。" && first.said.foot == "全场 3 题答出 1 题" && first.said.link == .real("s1", application: "a1") || first.said.link == .real("", application: nil))
    #expect(board.missed[1].note == "11 月 10 日模拟" && board.missed[1].ask == "请讲一讲线程池。" && board.missed[1].mark == .status(.weak))
    #expect(board.together?.count == 2 && board.opening(first: false) == .missed && board.opening(first: true) == .experiences)
}

@Test func mockBoardNotesAndExperiences() throws {
    let data = MockBoardData(
        notes: [.init(id: "n1", title: "示例科技后端一面", company: "示例科技", jobTitle: "后端", round: "一面", logoUrl: nil, count: 6, question: "怎么设计短链？", practised: nil)],
        experiences: [.init(ref: "e1", hook: "h1", resumeId: "r1", name: "订单中台", experience: "示例科技", text: "负责订单中台", status: .untested, latest: nil)])
    let board = MockBoard(overview: json("{}"), data: data)
    #expect(board.notes[0].name == "示例科技一面" && board.notes[0].start.hint == "6 题，约 30 分钟，按原来的顺序提问" && board.notes[0].said.link == .note("n1"))
    #expect(board.experiences[0].from == "简历上的经历，还没有被问过" && board.experiences[0].said.title == "简历原文" && board.experiences[0].resumeID == "r1")
}

@Test func sketchTextWrapsBetweenWords() {
    let short = SketchText.asked("请讲一讲线程池。")
    #expect(short.lines == ["请讲一讲线程池。"] && short.size == 36)
    let long = SketchText.asked("你提到先删缓存再写库，那么删完缓存到写库之间来了一个读请求，把旧值又写回缓存，这时候应该怎么办？")
    #expect(long.lines.count <= 3 && long.lines.joined() == "你提到先删缓存再写库，那么删完缓存到写库之间来了一个读请求，把旧值又写回缓存，这时候应该怎么办？")
    #expect(!long.lines.contains { "，。？".contains($0.first!) })
}

@Test func resumeReadingFindsCompaniesAndProjects() {
    let text = """
    教育经历
    示例大学  计算机科学  2020.09 - 2024.06
    实习经历
    示例科技有限公司  后端开发实习生  2023.06 - 2023.12
    • 负责订单接口的开发
    项目经历
    校园二手平台  负责人  2022.03 - 2022.09
    技能
    Java、MySQL
    """
    #expect(ResumeReading.experiences(text) == ["示例科技有限公司", "校园二手平台"])
}

@Test func mockStartPlanWording() {
    let item = MockStart.Item(label: "缓存一致性", question: "删完到写库之间来了读请求？", signals: ["延迟双删"], source: "real:s1:2")
    #expect(MockStart.title(.full(count: nil, title: nil), hasSession: false) == "通用练习")
    #expect(MockStart.title(.set([item], title: "接着练"), hasSession: true) == "接着练")
    #expect(MockStart.subtitle(.set([item, item, item], title: nil), count: 3) == "3 题 · 约 15 分钟")
    #expect(MockStart.subtitle(.single(item, ref: nil, focusKind: nil, origin: nil), count: 1) == "单题练习 · 约 5 分钟")
    let experience = MockStart.Experience(ref: "e1", label: "订单中台")
    #expect(MockStart.subtitle(.experience(experience), count: 6) == "订单中台 · 共 6 题" && MockStart.subtitle(.experience(experience), count: 0, counted: false) == "订单中台")
    #expect(MockStart.practiceFocus(.experience(experience), scope: "all")?.text("scope") == "all")
    let focus = MockStart.practiceFocus(.set([item], title: nil), scope: "packaged")
    #expect(focus?.text("ref") == "free:缓存一致性" && focus?.text("mode") == "single" && focus?["items"]?.items.first?.text("source") == "real:s1:2")
    #expect(MockStart.practiceFocus(.full(count: 3, title: nil), scope: "packaged") == nil)
    let note = MockStart.Plan.note(ref: "n1", label: "示例科技后端一面", count: 6)
    #expect(MockStart.practiceFocus(note, scope: "packaged")?.text("mode") == "note" && MockStart.subtitle(note, count: 6) == "6 题 · 约 30 分钟 · 按原来的顺序提问")
    let text = json(#"{"priceMode": "fixed", "unitPoints": "2.5"}"#), voice = json(#"{"priceMode": "fixed", "unitPoints": "4"}"#)
    #expect(MockStart.cost(text: text, voice: voice, count: 3) == MockStart.Cost(label: "消耗 12 积分", points: 12))
    #expect(MockStart.cost(text: text, voice: nil, count: 3)?.label == "消耗 7.5 积分")
    #expect(MockStart.cost(text: json(#"{"priceMode": "free"}"#), voice: nil, count: 3)?.label == "本次免费")
}
