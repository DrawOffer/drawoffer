import Foundation

/// 首页（`/api/xiaohui/home`、`/api/agent/suggestions`、`/api/mock-interviews/home-hook`）。
public enum HomeAPI {
    /// 小绘主动说的一句话；没有可说的事时为空。首页图里 `nudge_pending` 为真时再读一次。
    public static func nudge() -> Endpoint<HomeNudge?> {
        .init("GET", "/api/xiaohui/home/nudge") { value in
            guard let nudge = value["nudge"], nudge != .null else { return nil }
            return try nudge.decoded(HomeNudge.self)
        }
    }

    /// 点开那句话：登记已打开，返回开场的一段，随后新对话的第一条消息带上 `nudge_id`。
    public static func openNudge(_ id: String) -> Endpoint<HomeNudge> { .init("POST", "/api/xiaohui/home/nudges/\(id)/open") }

    /// 首页上点开某一摞方块、又点了小绘对它说的那句话：登记成已点开的一句，用法同 `openNudge`。
    public static func openStack(_ key: String) -> Endpoint<HomeNudge> { .init("POST", "/api/xiaohui/home/stacks/open", body: ["key": .string(key)]) }

    /// 助手首屏的问候与三条建议。`wait` 为假立即返回已有的或按规则写的一份（`pending` 为真说明还在写），再带 `wait` 取写好的。
    public static func suggestions(wait: Bool = false) -> Endpoint<AssistantSuggestions> {
        .init("GET", "/api/agent/suggestions", query: ["wait": flag(wait)])
    }

    /// 模拟面试首页中间那句话；`topic` 是「接着练」先问的那道题。
    public static func mockHook(topic: String) -> Endpoint<MockHomeHook> {
        .init("GET", "/api/mock-interviews/home-hook", query: ["topic": topic])
    }
}

public struct HomeNudge: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let topic: String
    public let sentence: String
    public let opening: String
    /// 说的是首页上点开的哪一摞；这时 `id` 还是空的，进对话后由 `HomeAPI.openStack` 登记
    public var stack: String?

    /// 首页上点开的那一摞要说的话
    public init(stack: HomeBoard.Stack) { id = ""; topic = "point.review"; sentence = stack.say.sentence; opening = stack.say.opening; self.stack = stack.key }

    /// 对话记录里用户第一条消息上的 `nudge`：只有她说的两段。
    public struct Spoken: Decodable, Sendable, Equatable {
        public let sentence: String
        public let opening: String
    }
}

public struct AssistantSuggestions: Decodable, Sendable, Equatable {
    public enum Source: String, OpenEnum { case ai, fallback, standard = "default", unknown }
    public struct Item: Decodable, Sendable, Equatable { public let icon: String; public let text: String }
    public let source: Source
    public let pending: Bool
    public let greeting: String
    public let suggestions: [Item]
}

public struct MockHomeHook: Decodable, Sendable, Equatable {
    public enum Case: String, OpenEnum { case interview, oneShort = "one_short", repeated, stuck, unasked, unknown }
    public enum Source: String, OpenEnum { case ai, previous, template, unknown }
    public let lines: [String]
    public let label: String
    public let `case`: Case
    public let source: Source
    public let pending: Bool
}

/// 知识点掌握到哪一步（首页图的 `map` 与 `digest` 共用）。
public enum HomeMastery: String, OpenEnum { case held, partial, weak, none, unknown }
public enum HomeAnswerResult: String, OpenEnum { case reached, oneShort = "one_short", missed, wrong, unknown }

/// 首页图里的求职地图（`/api/memory/home/graph` 的 `map`）：岗位、场次、知识点随日期的变化。
public struct HomeMap: Decodable, Sendable, Equatable {
    public struct Start: Decodable, Sendable, Equatable { public let date: String; public let kind: String }
    public struct Tech: Decodable, Sendable, Equatable { public let key: String; public let name: String; public let status: HomeMastery; public let onResume: Bool }
    public struct Named: Decodable, Sendable, Equatable { public let key: String; public let name: String }
    /// 某一天变成了什么状态；后端以 `[日期, 状态]` 两项数组给出。
    public struct Change: Decodable, Sendable, Equatable {
        public let date: String
        public let status: HomeMastery
        public init(from decoder: any Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            date = try pair.decode(String.self); status = try pair.decode(HomeMastery.self)
        }
    }
    public struct Topic: Decodable, Sendable, Equatable {
        public let key: String
        public let name: String
        public let tech: String?
        /// 没有所属技术时归在哪一块领域。
        public let area: Named?
        public let status: HomeMastery
        public let importance: Double
        public let points: [Named]
        public let history: [Change]
        public let requiredBy: [String]
    }
    public struct Experience: Decodable, Sendable, Equatable { public let key: String; public let name: String; public let techs: [String] }
    public struct Job: Decodable, Sendable, Equatable {
        public let key: String
        public let applicationId: String?
        public let jobId: String?
        public let company: String
        public let title: String
        public let logo: String?
        public let addedOn: String
        public let appliedOn: String?
        public let offerOn: String?
        public let ended: Bool
        public let techs: [String]
        public let topics: [String]
    }
    public struct Failure: Decodable, Sendable, Equatable { public let key: String; public let phrase: String }
    public struct Answer: Decodable, Sendable, Equatable {
        public let topic: String?
        public let point: String?
        public let experience: String?
        public let result: HomeAnswerResult?
        public let question: String
        public let ref: String?
        /// 答到第几层、被追问到第几层、这道题要求到第几层（1～5）。
        public let depth: Int?
        public let probed: Int?
        public let target: Int?
        public let errors: [Failure]
    }
    public struct Session: Decodable, Sendable, Equatable {
        public let key: String
        public let kind: HomeSessionKind
        public let sourceId: String
        public let job: String?
        public let name: String
        public let written: Bool
        public let number: Int?
        public let date: String?
        public let held: Bool
        /// passed / rejected，还没有结果时为空。
        public let result: String?
        public let resultOn: String?
        public let reviewOn: String?
        public let answers: [Answer]
    }
    public struct Resume: Decodable, Sendable, Equatable { public let id: String; public let createdOn: String; public let updatedOn: String }
    public struct Prediction: Decodable, Sendable, Equatable { public let topic: String; public let probability: Double }

    public let start: Start
    public let today: String
    public let techs: [Tech]
    public let topics: [Topic]
    public let experiences: [Experience]
    public let jobs: [Job]
    public let sessions: [Session]
    public let resume: Resume?
    public let predictions: [String: [Prediction]]
}

public enum HomeSessionKind: String, OpenEnum { case real, mock, unknown }

/// 日常首页要画的结论（`digest`），由后端从首页图算好，页面只负责画。
public struct HomeDigest: Decodable, Sendable, Equatable {
    public struct Session: Decodable, Sendable, Equatable {
        public let key: String
        public let kind: HomeSessionKind
        public let sourceId: String
        public let name: String
        public let date: String?
        public let company: String?
        public let title: String?
        /// 离今天还有几天，只有下一场面试带。
        public let days: Int?
    }
    public struct Point: Decodable, Sendable, Equatable {
        public let key: String
        public let name: String
        public let status: HomeMastery
        public let asked: Int
        public let reached: Int
        public let requiredBy: [String]
        /// 以下只在小图谱与「可能考察」里有。
        public let tech: String?
        public let probability: Double?
        public let fresh: Bool?
        public let adjacent: Bool?
    }
    public struct Deadline: Decodable, Sendable, Equatable { public let session: Session; public let days: Int }
    public struct Evidence: Decodable, Sendable, Equatable {
        public let question: String
        public let ref: String?
        public let result: HomeAnswerResult
        public let depth: Int?
        public let target: Int?
        public let errors: [String]
        public let session: Session
    }
    public struct Card: Decodable, Sendable, Equatable {
        public let key: String
        public let name: String
        public let status: HomeMastery
        public let asked: Int
        public let reached: Int
        public let requiredBy: [String]
        public let tech: String?
        public let deadline: Deadline?
        public let evidence: Evidence?
        /// 平台写好的一段总结，还没写好时为空。
        public let note: String?
        /// 主卡才有：short 差一点，unpractised 还没练过。
        public let reason: String?
    }
    public struct Row: Decodable, Sendable, Equatable {
        public let key: String
        /// tech 按技术一行，area 按领域一行。
        public let kind: String
        public let name: String
        public let points: [Point]
        public let hidden: Int
        public let total: Int
        public let answered: Int
        public let required: Int?
        public let next: Session?
    }
    public struct Mastery: Decodable, Sendable, Equatable { public let totals: [String: Int]; public let rows: [Row]; public let moreRows: Int }
    public struct Graph: Decodable, Sendable, Equatable {
        public struct Tech: Decodable, Sendable, Equatable { public let key: String; public let name: String; public let hidden: Int }
        public let techs: [Tech]
        public let points: [Point]
        public let hiddenTechs: Int
        public let hiddenPoints: Int
    }
    public struct Likely: Decodable, Sendable, Equatable {
        public struct Job: Decodable, Sendable, Equatable { public let key: String; public let company: String; public let title: String }
        public let job: Job
        public let session: Session?
        public let points: [Point]
    }
    public struct Job: Decodable, Sendable, Equatable {
        public struct Next: Decodable, Sendable, Equatable { public let name: String; public let date: String; public let days: Int? }
        public let key: String
        public let applicationId: String
        public let company: String
        public let title: String
        public let required: Int
        public let held: Int
        public let partial: Int
        public let weak: Int
        public let none: Int
        public let next: Next?
    }
    public struct Last: Decodable, Sendable, Equatable {
        public struct Answer: Decodable, Sendable, Equatable { public let result: HomeAnswerResult; public let question: String; public let ref: String?; public let topic: String? }
        public struct First: Decodable, Sendable, Equatable { public let name: String; public let result: HomeAnswerResult }
        public let key: String
        public let kind: HomeSessionKind
        public let sourceId: String
        public let name: String
        public let date: String?
        public let company: String?
        public let title: String?
        public let answers: [Answer]
        public let reached: Int
        public let oneShort: Int
        public let missed: Int
        public let hasPrevious: Bool
        public let gained: [String]
        public let first: [First]
    }
    public struct Followup: Decodable, Sendable, Equatable {
        public let key: String
        public let name: String
        public let asked: Int
        public let short: Int
        public let question: String
        public let ref: String?
        public let session: Session
    }
    public struct Basis: Decodable, Sendable, Equatable { public let interviews: Int; public let resumes: Int; public let jobs: Int }

    /// daily 日常首页，onboarding 还在新手阶段。
    public let stage: String
    public let today: String
    public let basis: Basis
    public let focus: Card?
    /// short / unpractised / all_held / no_data
    public let focusReason: String
    public let next: [Card]
    public let mastery: Mastery
    public let graph: Graph?
    public let likely: Likely?
    public let jobs: [Job]
    public let moreJobs: Int
    public let last: Last?
    public let followups: [Followup]
    /// 首页画面；还没有判过的场次时为空
    public let board: HomeBoard?
}
