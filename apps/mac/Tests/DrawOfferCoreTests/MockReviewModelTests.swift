import Foundation
import Testing
@testable import DrawOfferCore

private func json(_ text: String) -> JSONValue { try! JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }

/// 虚构数据：一道带追问的原理题，差一步没达标。
private let detail = json(#"""
{"difficulty": "medium", "interview_type": "technical", "company_name": "示例科技", "job_title": "后端工程师",
 "questions": [
  {"id": "q1", "kind": "main", "sequence_no": 1, "topic": "缓存一致性", "question_style": "principle", "content": "好，我们换个方向。缓存和数据库怎么保持一致？", "answer_status": "answered", "answer_text": "先更新数据库再删缓存。"},
  {"id": "q2", "kind": "follow_up", "parent_id": "q1", "sequence_no": 2, "content": "删缓存失败怎么办？", "answer_status": "skipped"}],
 "report": {"questions": [{"sequence_no": 1, "score": 58, "target_depth": 3, "achieved_depth": 2, "outcome": "one_short", "conclusion": "顺序说对了",
   "good_points": [{"text": "顺序正确", "quote": "先更新数据库再删缓存", "follow_up": null}],
   "improvements": [{"kind": "fact", "title": "没说重试", "quote": "", "fix": "用消息队列重试"}]}]}}
"""#)

@Test func mockReviewItemsReadTheReport() throws {
    let items = MockReviewModel.items(detail, context: json(#"{"questions": [{"ref": "1", "previous_score": 40}]}"#))
    let item = try #require(items.first)
    #expect(item.question == "缓存和数据库怎么保持一致？")
    #expect(item.score == 58 && item.previousScore == 40)
    #expect(item.outcome == .oneShort && item.level == 2 && item.target == 3)
    #expect(item.good.first?.quote == "“先更新数据库再删缓存”")
    #expect(item.fixes.first?.fact == true && item.fixes.first?.tag == "事实错误" && item.fixes.first?.quote == nil)
    #expect(MockReviewModel.layout(detail, items) == .single)
    #expect(MockReviewModel.firstOpen(items, "none")?.id == item.id)
}

@Test func mockReviewTextHelpers() {
    #expect(MockReviewModel.headline("思路清楚，缺少数据支撑。") == ("思路清楚，", "缺少数据支撑"))
    #expect(MockReviewModel.headline("思路清楚。") == ("思路清楚", nil))
    #expect(MockReviewModel.askOnly("好的。介绍一下你自己。") == "好的。介绍一下你自己。")
    #expect(MockReviewModel.duration(125_400) == "2:05")
    #expect(MockReviewModel.items(json("{}"), context: nil).isEmpty)
}
