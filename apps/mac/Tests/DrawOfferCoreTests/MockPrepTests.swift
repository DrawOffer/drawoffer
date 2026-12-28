import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ text: String) -> JSONValue { try! JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }

/// 虚构数据：示例科技二面还有 2 天，练过。
private func detail(focus: String = "null", days: String = "2") -> JSONValue {
    json(#"""
    {"status": "preparing", "answer_mode": "voice", "stage_label": "二面", "practice_focus": \#(focus),
     "prep_pool": [{"name": "幂等", "kind": "practice", "held": false}, {"name": "线程池", "kind": "practice", "held": true}, {"name": "链路追踪", "kind": "job", "held": false}],
     "prep": {"days_left": \#(days), "strategy": "near", "candidates": [],
              "picks": [{"topic": "消息 幂等", "tag": "retest", "kind": "practice", "why": "missed"}, {"topic": "链路追踪", "tag": "job"}, {"topic": "订单系统重构", "tag": "resume"}]}}
    """#)
}

@Test func mockPrepPlansEveryStep() throws {
    let plan = try #require(MockPrep.plan(detail()))
    #expect(plan.headings.map(\.title) == ["正在梳理考察范围", "正在分析历史练习", "正在结合面试时间", "已确定 3 个考点", "正在生成面试题", "正在审核题目", "面试题已准备完成"])
    #expect(plan.headings[2].desc == "距离二面 2 天，优先安排对结果影响较大的考点")
    #expect(plan.picks.map(\.why) == ["上次回答未达标", "岗位要求", "简历经历"])
    #expect(plan.kinds == [.practice, .job, .resume])
    #expect(abs(plan.list - 9) < 0.001 && abs(plan.write - 12.2) < 0.001)
    // 练习过的在分析历史练习时选出，岗位要求在结合面试时间时选出，其余在确定时补齐
    #expect(plan.hot[0] < plan.daysAt && plan.hot[1] > plan.daysAt && plan.hot[1] < plan.list && plan.hot[2] > plan.list)
}

@Test func mockPrepSkipsStepsThatDoNotApply() throws {
    // 指定练习：不说历史练习和面试时间
    let given = try #require(MockPrep.plan(detail(focus: #"{"mode": "single"}"#)))
    #expect(given.headings.count == 5 && given.days == nil)
    let today = try #require(MockPrep.plan(detail(days: "0")))
    #expect(today.days == nil && today.headings.count == 6)
    #expect(MockPrep.plan(json(#"{"prep": null}"#)) == nil)
    // 旧后端没有备选考点：用没选中的名字顶上
    #expect(MockPrep.words(json(#"{"prep": {"candidates": ["限流"], "picks": []}}"#)) == [.init(name: "限流", kind: .basics)])
    #expect(MockPrep.samePoint("Redis 持久化", "持久化") && !MockPrep.samePoint("Redis持久化", "持久化"))
}

@Test func mockPrepSceneWaitsForTheServer() throws {
    let detail = detail(), plan = try #require(MockPrep.plan(detail))
    let scene = MockPrepScene(voice: true) { text, size in SketchText.width(text) * size }
    func run(_ seconds: Double) { for _ in 0..<Int(seconds * 30) { scene.advance(1 / 30) } }
    // 选题结果没回来：停在考点云
    scene.update(words: MockPrep.words(detail), plan: nil, ready: false)
    run(20)
    #expect(abs(scene.t - 2.4) < 0.001 && scene.frame().leave?.contains("时间较长") == true)
    // 题目没写完：停在写题这一步，不往下说
    scene.update(words: [], plan: plan, ready: false)
    run(60)
    #expect(abs(scene.t - plan.gate) < 0.001 && !scene.finished)
    #expect(scene.frame().heads.map(\.title) == ["正在生成面试题"])
    scene.update(words: [], plan: plan, ready: true)
    run(12)
    let frame = scene.frame()
    #expect(scene.finished && scene.settled && frame.leave == nil && frame.chips.isEmpty && frame.heads.isEmpty && abs(frame.tile - 1) < 0.01)
}

@Test func mockPrepAnswers() {
    let answered = json(#"{"has_intro": true, "questions": [{"plan_index": 0, "answer_status": "answered"}, {"plan_index": 1, "answer_status": "pending"}], "report": null}"#)
    #expect(!MockPrep.hasAnswers(answered))
    #expect(MockPrep.hasAnswers(json(#"{"report": {"questions": [{"is_intro": false, "skipped": false}]}}"#)))
    #expect(!MockPrep.hasAnswers(json(#"{"report": {"questions": [{"is_intro": true}, {"is_intro": false, "skipped": true}]}}"#)))
}
