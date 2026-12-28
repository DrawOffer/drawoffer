import Foundation

/// 模拟面试（`/api/mock-interviews`）里带类型的几个接口；其余接口沿用各页原来的写法。
public enum MockInterviewAPI {
    /// 首页白板上的“面经”和“简历经历”，各至多 5 条。
    public static func board() -> Endpoint<MockBoardData> { .init("GET", "/api/mock-interviews/board") }

    /// 练经历开始前：两个范围各会问几题，和建场、扣费同一个算法。
    public static func experienceQuestions(resumeID: String, ref: String, hook: String? = nil, short: Bool = false) -> Endpoint<MockExperienceQuestions> {
        .init("GET", "/api/mock-interviews/experience-questions", query: ["resume_id": resumeID, "ref": ref, "hook": hook, "short": flag(short)])
    }
}

public struct MockExperienceQuestions: Decodable, Sendable, Equatable {
    /// 0 表示这段没有延伸点，只能整段练
    public let packaged: Int
    public let all: Int
}

public struct MockBoardData: Decodable, Sendable, Equatable {
    public struct Practised: Decodable, Sendable, Equatable { public let id: String; public let date: String }
    public struct Note: Decodable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let company: String?
        public let jobTitle: String
        public let round: String
        public let logoUrl: String?
        /// 照它练会问几题；`question` 是第一题
        public let count: Int
        public let question: String
        /// 照它练完的最近一场
        public let practised: Practised?
    }
    public struct Session: Decodable, Sendable, Equatable {
        public let date: String
        public let title: String
        public let kind: String
        public let id: String
        public let applicationId: String?
    }
    public struct Experience: Decodable, Sendable, Equatable {
        public enum Status: String, OpenEnum { case untested, weak, held, unknown }
        /// 简历里的经历条目；`hook` 是其中的一处业务或做成的事，还没读出来时为空
        public let ref: String
        public let hook: String?
        public let resumeId: String
        public let name: String
        public let experience: String
        /// 简历原文那一行
        public let text: String
        public let status: Status
        public let latest: Session?
    }
    public let notes: [Note]
    public let experiences: [Experience]
    public init(notes: [Note] = [], experiences: [Experience] = []) { self.notes = notes; self.experiences = experiences }
}
