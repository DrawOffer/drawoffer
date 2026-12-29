import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ text: String) throws -> JSONValue { try JSONValue(data: Data(text.utf8)) }

/// 六道主问题、两次追问、一段反问；第 3 题带逐题文字，第 6 题只有要点。
private func session(notes: String = "[]", questions: String? = nil, basis: String = #"{"transcript_source":"transcription","resume_title":"后端","has_job":true,"material_snippets":2}"#) throws -> JSONValue {
    let all = #"""
    {"index":1,"key":"q1","kind":"main","title":"自我介绍","question":"介绍一下自己","intro":true,"answer":"你好","answer_status":"answered"},
    {"index":2,"key":"q2","kind":"main","title":"订单拆分","question":"怎么拆分？","category":"project","answer":"按领域拆","answer_status":"answered","achieved_depth":3,"target_depth":3,"unit_score":81.5,"strength":"边界清楚","signals":[{"label":"领域边界","verdict":"hit","quote":"按领域拆"}]},
    {"index":3,"key":"q3","kind":"main","title":"缓存一致性","question":"好的，我们继续。缓存怎么保持一致？","category":"technical","answer":"  先写库，再删缓存。这样是强一致","answer_status":"answered","achieved_depth":1,"target_depth":3,"unit_outcome":"missed","unit_score":41,"improvement":"补上双删",
     "conclusion":"把它当成了强一致","good_points":[],"fixes":[{"title":"不是强一致","quote":"先写库再删缓存这样是强一致","fix":"只能最终一致","kind":"fact","follow_up":null},{"title":"答得太短","quote":"“不会失败”","fix":null,"kind":"expression","follow_up":1}],
     "probes":[{"label":"删除失败","result":"miss"},{"label":"并发","result":"partial"}],"signals":[{"label":"双删","verdict":"miss"},{"label":"重试","verdict":"not_probed"}],"factual_errors":[{"evidence":"强一致","description":"不是强一致","correction":"最终一致","severity":"major"}],"resume_conflict":"简历写强一致"},
    {"index":4,"key":"q4","kind":"follow_up","parent":3,"title":"删除失败","question":"删除失败呢？","answer":"不会失败","answer_status":"answered","outcome":"missed","achieved_depth":1,"suggested_answer":"重试"},
    {"index":5,"key":"q5","kind":"follow_up","parent":3,"title":"并发","question":"并发呢？","answer":null,"answer_status":"missing"},
    {"index":6,"key":"q6","kind":"main","title":"限流","question":"怎么限流？","category":"technical","answer":"用令牌桶，超过就拒绝","answer_status":"answered","achieved_depth":2,"target_depth":3,"score":62,"improvement":"说清参数",
     "signals":[{"name":"令牌桶","label":"桶","verdict":"hit","quote":"用令牌桶"},{"name":"参数","label":"参","verdict":"partial","quote":"超过就拒绝","gap":"没说容量"},{"name":"隔离","label":"离","verdict":"miss","core":true,"explain":"单独限流"}],
     "factual_errors":["桶是按请求建的"],"expression":{"verdict":"partial","evidence":"超过就拒绝","note":"没有展开"}},
    {"index":7,"key":"q7","kind":"main","title":"换方向","question":"为什么换？","category":"hr","answer":null,"answer_status":"missing"},
    {"index":8,"key":"q8","kind":"main","title":"慢查询","question":"怎么排查？","answer":"看执行计划","answer_status":"answered","achieved_depth":3,"target_depth":3},
    {"index":9,"key":"q9","kind":"reverse","title":"反问","question":"有什么想问的？"}
    """#
    return try json(#"""
    {"id":"9","stage_label":"一面","start_at":"2026-12-28T06:00:00Z","transcript_source":"transcription","transcriptions":[{"status":"succeeded","result_duration_ms":2520000},{"status":"failed","result_duration_ms":900000}],
     "review_question_notes":\#(notes),
     "review_report":{"schema_version":2,"generated_at":"2026-12-28T16:20:00+08:00","headline":"基础扎实，设计差一层","total_score":68,"verdict":{"level":"promising","risk_flags":[{"question_index":3},{"question_index":4}]},
      "questions":[\#(questions ?? all)],"improvements":[{"title":"补双删","detail":"练追问","question_indexes":[4]},{"title":"讲参数","detail":"按峰值算","question_indexes":[6]}],
      "competencies":[{"key":"knowledge","assessed":true,"level":"solid","comment":"到概念","question_refs":[3,5,6]},{"key":"job_fit","assessed":false}],"basis":\#(basis)}}
    """#)
}

private let application = JSONValue.object(["company_name_snapshot": .string("晨星科技"), "job_title_snapshot": .string("后端工程师")])

@Test func realReviewCountsMainQuestionsWithTheirFollowUps() throws {
    let items = RealReviewModel.items(try session(), context: try json(#"{"questions":[{"ref":"3","previous_score":35}],"previous":{"score":61}}"#))
    #expect(items.map(\.id) == ["2", "3", "6", "7", "8"] && items.map(\.no) == [1, 2, 3, 4, 5])
    #expect(items.map(\.outcome) == [.reached, .missed, .oneShort, .unrecorded, .reached])
    let cache = items[1]
    #expect(cache.question == "缓存怎么保持一致？" && cache.score == 41 && cache.previousScore == 35 && cache.follows == 2 && cache.refs == [3, 4, 5])
    #expect(cache.probes == "共 2 次：第 1 次（删除失败）未答出；第 2 次（并发）答到一部分。")
    #expect(cache.signalsAsked == 1 && cache.signalsHit == 0 && cache.errorCount == 1)
    // 主问题没有参考回答时取追问里第一份；没记下的回答为空
    #expect(cache.reference == "重试" && cache.turns.map(\.answer) == ["先写库，再删缓存。这样是强一致", "不会失败", nil])
    #expect(items[0].style == "项目经历" && items[3].style == "HR")
    #expect(MockReviewModel.firstOpen(items, nil)?.id == "3")
}

@Test func realReviewFindsQuotesDespitePunctuation() throws {
    let items = RealReviewModel.items(try session(), context: nil), fixes = items[1].fixes
    #expect(fixes.map(\.tag) == ["事实错误", "表达"])
    #expect(fixes[0].raw == "先写库，再删缓存。这样是强一致" && fixes[0].followUp == nil)
    #expect(fixes[1].quote == "“不会失败”" && fixes[1].followUp == 1)
    // 两处原话都能在完整问答记录里标出来
    #expect(MockReviewRecord.blocks(items)[1].turns.map { $0.notes.count } == [1, 1, 0])
    #expect(RealReviewModel.quote("没说过的话", in: "先写库") == nil)
    #expect(RealReviewModel.quote("写，库", in: "先写库") == nil)
}

@Test func realReviewBuildsOlderQuestionsFromSignals() throws {
    let limit = RealReviewModel.items(try session(), context: nil)[2]
    #expect(limit.good.map(\.text) == ["令牌桶"] && limit.good[0].raw == "用令牌桶")
    #expect(limit.fixes.map(\.title) == ["桶是按请求建的", "没有讲到隔离", "参数只答到一部分", "没有展开"])
    #expect(limit.fixes.map(\.fix) == [nil, "单独限流", "没说容量", nil] && limit.fixes[0].fact)
    #expect(limit.conclusion == "说清参数" && limit.conclusionDetail == "按峰值算")
}

@Test func realReviewFactsMatchWeb() throws {
    let value = try session(), context = try json(#"{"previous":{"score":61}}"#), items = RealReviewModel.items(value, context: context)
    let facts = RealReviewModel.facts(value, application: application, items, context: context)
    #expect(facts.layout == .full && facts.title == "晨星科技 · 后端工程师")
    #expect(facts.meta == "真实面试 · 一面 · 2026 年 12 月 28 日 14:00 · 录音 42 分钟 · 5 题 · 追问 2 次")
    #expect(facts.metrics.map(\.value) == ["2 / 4", "2（第 2 题）", "3 / 5", "+7 分"])
    #expect(facts.plan.map(\.ref) == ["第 2 题", "第 3 题"] && !facts.planToggle)
    #expect(facts.abilities.map(\.refs) == [["第 2 题", "第 3 题"]] && facts.missing == ["岗位匹配"])
    #expect(facts.check == .init(status: "completed", items: [.init(claim: "缓存一致性", verdict: "conflict", note: "第 2 题 · 简历写强一致")]))
    #expect(facts.memory == .init(key: "interview_session_id", id: "9", revision: "2026-12-28T16:20:00+08:00", first: false))
    #expect(RealReviewModel.basis(value["review_report"]!) == "录音转写 · 投递简历《后端》 · 岗位要求 · 2 段资料 · 12.28 16:20")
}

@Test func realReviewSingleQuestionAndMissingResume() throws {
    let one = try session(questions: #"{"index":1,"key":"a","kind":"main","title":"限流","question":"怎么限流？","answer":"令牌桶","answer_status":"answered","achieved_depth":2,"target_depth":3}"#, basis: "{}")
    let facts = RealReviewModel.facts(one, application: application, RealReviewModel.items(one, context: nil), context: nil)
    #expect(facts.layout == .single && facts.title == "怎么限流？" && facts.check.status == "not_requested")
    #expect(facts.metrics.map(\.value) == ["L2 / 要求 L3", "无"])
}

@Test func realReviewJudgementKeepsTheNote() throws {
    let value = try session(notes: #"[{"question_key":"q3","user_depth":3,"verdict":"good","note":"我的笔记","lock_version":4}]"#)
    #expect(RealReviewModel.items(value, context: nil)[1].outcome == .reached)
    let question = try #require(RealReviewModel.question(value, "3"))
    let body = InterviewSessionAPI.judge(value, question: question, depth: 2, reason: "讲到了").body
    #expect(body?["note"]?.stringValue == "我的笔记" && body?["verdict"]?.stringValue == "good" && body?["lock_version"]?.integer == 4)
    #expect(body?["user_depth"]?.integer == 2 && body?["user_reason"]?.stringValue == "讲到了")
    // 改回 AI 判的：两项都要明确传空
    let reset = InterviewSessionAPI.judge(value, question: question, depth: nil, reason: "讲到了").body
    #expect(reset?["user_depth"] == .null && reset?["user_reason"] == .null)
    #expect(RealReviewModel.items(RealReviewModel.replacing(value, note: nil, key: "q3"), context: nil)[1].outcome == .missed)
}
