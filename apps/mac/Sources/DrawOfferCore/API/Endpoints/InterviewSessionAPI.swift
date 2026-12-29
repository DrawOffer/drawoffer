import Foundation

/// 一场笔试或面试上的操作（`/api/interview-sessions`）。
public enum InterviewSessionAPI {
    /// 一场的全部内容：`{session, application, assets}`。
    public static func detail(_ id: String) -> Endpoint<JSONValue> { .init("GET", "/api/interview-sessions/\(id)") { $0 } }

    /// 改这道题的评分；`depth` 为空是改回 AI 判的。笔记和旧的判断原样带回，免得被清掉。返回保存后的那条，没有内容时为空。
    public static func judge(_ session: JSONValue, question: JSONValue, depth: Int?, reason: String?) -> Endpoint<JSONValue?> {
        let note = (session["review_question_notes"]?.items ?? []).first { $0.text("question_key") == question.text("key") }
        return .init("PUT", "/api/interview-sessions/\(session.text("id"))/review-notes", body: [
            "question_text": question["question"] ?? .string(""), "verdict": note?["verdict"] ?? .null, "note": note?["note"] ?? .null,
            "lock_version": note?["lock_version"] ?? .null, "user_depth": depth.map { .number(Double($0)) } ?? .null,
            "user_reason": depth == nil ? .null : reason.map(JSONValue.string) ?? .null,
        ]) { value in value["note"].flatMap { $0 == .null ? nil : $0 } }
    }

    /// 这份复盘参考了几场以往的面试；长期记忆没开时为 0。
    public static func pastReviews(_ id: String) -> Endpoint<Int> {
        .init("GET", "/api/memory/review-links", query: ["interview_session_id": id]) { $0["enabled"]?.bool == true ? $0["sources"]?.items.count ?? 0 : 0 }
    }

    /// 和以往比的数据：上次的分、每道题上次多少分。
    public static func reviewContext(_ id: String) -> Endpoint<JSONValue> {
        .init("GET", "/api/mock-interviews/review-context", query: ["kind": "real", "id": id]) { $0 }
    }

    /// 标记这一场已经结束。
    public static func complete(_ session: JSONValue) -> Endpoint<Void> {
        .init("POST", "/api/interview-sessions/\(session.text("id"))/complete", body: ["base_lock_version": version(session)])
    }

    /// 后台生成复盘；同一次操作重试要用同一个 `requestID`，免得扣两次积分。
    public static func generateReview(_ session: JSONValue, requestID: String) -> Endpoint<Void> {
        .init("POST", "/api/interview-sessions/\(session.text("id"))/review:generate", body: ["request_id": .string(requestID), "base_lock_version": version(session)])
    }

    public static func retryTranscription(_ session: JSONValue, dataset: String) -> Endpoint<Void> {
        .init("POST", "/api/interview-sessions/\(session.text("id"))/transcriptions/\(dataset):retry")
    }

    private static func version(_ session: JSONValue) -> JSONValue { .number(Double(session["lock_version"]?.integer ?? 1)) }
}
