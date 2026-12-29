import Foundation

/// 笔试复盘、录题、判题和投稿（Web `api/client.ts` 里的 `writtenQuestions`、`written-papers`）。
public enum WrittenAPI {
    public static func session(_ id: String) -> Endpoint<JSONValue> {
        .init("GET", "/api/interview-sessions/\(id)", decode: { $0 })
    }

    /// 只新增和修改；要删的题放进 `deleted`，其余已有的题不动。
    public static func save(_ sessionID: String, questions: [JSONValue], baseLockVersion: Int, deleted: [String]) -> Endpoint<Void> {
        .init("PUT", "/api/interview-sessions/\(sessionID)/written-questions",
              body: ["questions": .array(questions), "deleted_ids": .array(deleted.map(JSONValue.string)), "base_lock_version": .number(Double(baseLockVersion))])
    }

    /// 改一道题的对错；返回改过的题。
    public static func mark(_ sessionID: String, question: String, answer: JSONValue, correctness: String, lockVersion: JSONValue) -> Endpoint<JSONValue> {
        .init("PATCH", "/api/interview-sessions/\(sessionID)/written-questions/\(question)",
              body: ["answer": answer, "correctness": .string(correctness), "lock_version": lockVersion], decode: { $0["question"] ?? .null })
    }

    /// 识别题目照片；`images` 每项是 `{base64, content_type}`，传输层转成 multipart。
    public static func extract(_ sessionID: String, images: [JSONValue]) -> Endpoint<JSONValue> {
        .init("POST", "/api/interview-sessions/\(sessionID)/written-questions:extract",
              body: ["source": .string("images"), "images": .array(images)], decode: { $0 })
    }

    /// 只判还没判过和改过的题，后台进行。
    public static func judge(_ sessionID: String, requestID: String) -> Endpoint<Void> {
        .init("POST", "/api/interview-sessions/\(sessionID)/written-questions:judge", body: ["request_id": .string(requestID)])
    }

    public static func paper(_ sessionID: String) -> Endpoint<WrittenPaperState> { .init("GET", "/api/written-papers/sessions/\(sessionID)") }

    public static func submitPaper(_ sessionID: String) -> Endpoint<WrittenPaperState> {
        .init("POST", "/api/written-papers", body: ["session_id": .string(sessionID), "agreed": .bool(true)])
    }

    public static func withdrawPaper(_ sessionID: String) -> Endpoint<Void> { .init("POST", "/api/written-papers/sessions/\(sessionID)/withdraw") }

    /// 后台定价里的一项；没有这一项时为 nil。
    public static func featurePrice(_ code: String) -> Endpoint<FeaturePrice?> {
        .init("GET", "/api/billing/feature-prices") { value in
            (value["items"]?.items ?? []).first { $0.text("featureCode") == code }
                .map { FeaturePrice(mode: $0.text("priceMode"), unitPoints: $0.display("unitPoints")) }
        }
    }
}

public struct FeaturePrice: Sendable, Equatable {
    public let mode, unitPoints: String
    /// 按钮提示里的一行（Web `featureCostLabel`）。
    public var label: String {
        if let points = Double(unitPoints) {
            if mode == "fixed" { return "消耗 \(BillingSummary.credits(String(points))) 积分" }
            if mode == "per_minute" { return "每分钟 \(BillingSummary.credits(String(points))) 积分" }
        }
        return mode == "free" ? "本次免费" : "按实际用量消耗积分"
    }
}

public struct WrittenPaperState: Decodable, Sendable, Equatable {
    public struct Paper: Decodable, Sendable, Equatable {
        /// pending / published / rejected / withdrawn / taken_down
        public let status: String
        /// 已通过且过了笔试截止时间
        public let open: Bool
        public let resultText: String?
    }
    public let paper: Paper?
    public let questionCount, answerCount, unreadableCount: Int
    public let ready: Bool
}
