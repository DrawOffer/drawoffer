import Foundation

/// 面经（`/api/interview-notes`，Web `features/interview-notes/interviewNotesApi.ts`）。
public enum InterviewNotesAPI {
    private static let base = "/api/interview-notes"

    /// 后端默认 `relevant`：按这位用户的面试、投递和求职方向排。
    public enum Sort: String, Sendable { case relevant, latest, likes }
    public enum Source: String, Sendable { case interview, mock }
    public enum MineTab: String, Sendable, CaseIterable { case all, published, pending, rejected }

    public static func feed(_ filters: NoteFilters = .init(), sort: Sort = .relevant, cursor: String? = nil) -> Endpoint<NoteFeed> {
        var query = filters.query
        if sort != .relevant { query["sort"] = sort.rawValue }
        query["cursor"] = cursor
        return .init("GET", base, query: query)
    }

    /// 筛选面板的公司候选：其余条件照用，公司本身不参与筛选。
    public static func companies(_ filters: NoteFilters = .init()) -> Endpoint<[NoteCompany]> {
        var query = filters.query
        query["company"] = .some(nil)
        return .init("GET", base + "/companies", query: query) { try ($0["companies"] ?? .null).decoded([NoteCompany].self) }
    }

    public static func detail(_ id: String) -> Endpoint<NoteDetail> { .init("GET", "/api/interview-notes/\(id)") }

    public static func like(_ id: String, on: Bool) -> Endpoint<NoteLike> { .init(on ? "PUT" : "DELETE", "/api/interview-notes/\(id)/like") }

    public static func favorite(_ id: String, on: Bool) -> Endpoint<NoteFavorite> { .init(on ? "PUT" : "DELETE", "/api/interview-notes/\(id)/favorite") }

    public static func favorites(cursor: String? = nil) -> Endpoint<NotePage> { .init("GET", base + "/favorites", query: ["cursor": cursor]) }

    public static func mine(_ tab: MineTab = .all, cursor: String? = nil) -> Endpoint<MyNotePage> {
        .init("GET", base + "/mine", query: ["status": tab.rawValue, "cursor": cursor])
    }

    /// 投稿前看一眼会公开几道题；来源是一场面试或模拟面试。
    public static func draft(_ source: Source, id: String) -> Endpoint<NoteDraft> {
        .init("GET", base + "/draft", query: ["source_type": source.rawValue, "source_id": id])
    }

    /// 投稿。`agreed` 由用户在投稿弹窗里勾选公开协议后才为真，后端拒绝未同意的投稿。
    public static func submit(_ source: Source, id: String, agreed: Bool) -> Endpoint<NoteCard> {
        .init("POST", base, body: ["source_type": .string(source.rawValue), "source_id": .string(id), "agreed": .bool(agreed)])
    }

    /// 撤回自己的投稿：只有审核中的能撤回，撤回即删除；发布后不能撤下（后端 409）。
    public static func withdraw(_ id: String) -> Endpoint<NoteWithdrawal> { .init("POST", "/api/interview-notes/\(id)/withdraw") }

    public static func errorMessage(_ error: any Error, fallback: String) -> String {
        guard case APIError.server(_, let code) = error else { return fallback }
        return [
            "INTERVIEW_NOTE_NOT_FOUND": "这份面经已不可用，可能已被下架。",
            "INTERVIEW_NOTE_OWN_LIKE": "不能给自己的投稿点赞。",
            "INTERVIEW_NOTE_STATE_CONFLICT": "这份投稿的状态已经变了，刷新后再试。",
            "INTERVIEW_NOTE_EXISTS": "这场面试已经投稿过了。",
            "INTERVIEW_NOTE_SOURCE_NOT_FOUND": "没找到这场面试，可能已被删除。",
            "INTERVIEW_NOTE_SOURCE_NOT_READY": "这场面试还没有生成完整的记录，暂时不能投稿。",
            "INTERVIEW_NOTE_EMPTY": "这场面试没有可以投稿的问题。",
        ][code] ?? fallback
    }
}

public struct NoteFilters: Sendable, Equatable {
    public enum Round: String, Sendable, CaseIterable {
        case first = "round_1", second = "round_2", third = "round_3", later = "round_4_plus", hr, technical, comprehensive
        public var label: String {
            switch self {
            case .first: "一面"
            case .second: "二面"
            case .third: "三面"
            case .later: "四面及以上"
            case .hr: "HR 面"
            case .technical: "技术面"
            case .comprehensive: "综合面"
            }
        }
    }
    public enum Employment: String, Sendable, CaseIterable {
        case campus, internship, experienced
        public var label: String { switch self { case .campus: "校招"; case .internship: "实习"; case .experienced: "社招" } }
    }
    public enum Since: String, Sendable, CaseIterable {
        case month = "1m", quarter = "3m", halfYear = "6m"
        public var label: String { switch self { case .month: "近 1 个月"; case .quarter: "近 3 个月"; case .halfYear: "近半年" } }
    }

    public var direction: String?
    public var company: String?
    public var rounds: Set<Round> = []
    public var employment: Set<Employment> = []
    public var since: Since?
    public var source: InterviewNotesAPI.Source?
    public var hasFollowUp = false
    public var keyword = ""
    public init() {}

    var query: [String: String?] {
        ["direction": direction, "company": company, "round": JobPool.multi(rounds.map(\.rawValue)), "employment": JobPool.multi(employment.map(\.rawValue)),
         "since": since?.rawValue, "source": source?.rawValue, "has_follow_up": flag(hasFollowUp), "q": keyword.trimmingCharacters(in: .whitespacesAndNewlines)]
    }
}

/// 列表里的一张面经卡。
public struct NoteCard: Decodable, Sendable, Equatable, Identifiable {
    /// system 是平台整理发布的，用户投稿只有 interview / mock。
    public enum Source: String, OpenEnum {
        case interview, mock, system, unknown
        public var label: String { switch self { case .interview: "真实面试"; case .mock: "模拟面试"; case .system: "平台整理"; case .unknown: "面经" } }
    }
    public let id: String
    public let title: String
    public let companyName: String?
    public let logoUrl: String?
    /// "brand"：没填公司的模拟面试用 DrawOffer 标志，其余用公司名首字。
    public let logoFallback: String?
    public let jobTitle: String
    public let roundLabel: String
    public let sourceType: Source
    public let questionCount: Int
    public let followUpCount: Int
    public let interviewDate: String
    public var likeCount: Int
}

public enum NoteStatus: String, OpenEnum { case pending, published, rejected, withdrawn, takenDown = "taken_down", unknown }

public struct NoteFeed: Decodable, Sendable, Equatable {
    public struct Direction: Decodable, Sendable, Equatable { public let name: String; public let count: Int }
    public var items: [NoteCard]
    public var nextCursor: String?
    public let directions: [Direction]
    public let total: Int
    public var favoriteCount: Int
    public let mineCount: Int
}

public struct NotePage: Decodable, Sendable, Equatable { public var items: [NoteCard]; public var nextCursor: String? }

public struct NoteCompany: Decodable, Sendable, Equatable {
    public let name: String
    public let count: Int
    public let logoUrl: String?
    public let directions: [String]
}

public struct NoteQuestion: Decodable, Sendable, Equatable {
    /// answer 是参考答案；approach 是回答思路（题目问的是候选人自己的经历）。
    public enum AnswerKind: String, OpenEnum { case answer, approach, unknown }
    public let text: String
    public let followUps: [String]
    public let answer: String?
    /// 与 `followUps` 按位置对应，没有答案的为空。
    public let followUpAnswers: [String?]?
    public let answerKind: AnswerKind?
    public let followUpAnswerKinds: [AnswerKind?]?
}

public struct NoteContent: Decodable, Sendable, Equatable { public let version: Int; public let questions: [NoteQuestion] }

public struct NoteJob: Decodable, Sendable, Equatable {
    public let location: String?
    public let tags: [String]
    public let responsibilities: [String]
    public let requirements: [String]
    /// 岗位来自岗位广场且仍在时的广场编号，「岗位详情」据此跳转。
    public let poolJobId: String?
}

public struct NoteDetail: Decodable, Sendable, Equatable {
    public var card: NoteCard
    public let content: NoteContent
    public let job: NoteJob?
    public var liked: Bool
    public var favorited: Bool
    public let isMine: Bool
    public let status: NoteStatus
    public let resultText: String?

    private enum CodingKeys: String, CodingKey { case content, job, liked, favorited, isMine, status, resultText }
    public init(from decoder: any Decoder) throws {
        card = try NoteCard(from: decoder)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        content = try fields.decode(NoteContent.self, forKey: .content)
        job = try fields.decodeIfPresent(NoteJob.self, forKey: .job)
        liked = try fields.decode(Bool.self, forKey: .liked)
        favorited = try fields.decode(Bool.self, forKey: .favorited)
        isMine = try fields.decode(Bool.self, forKey: .isMine)
        status = try fields.decode(NoteStatus.self, forKey: .status)
        resultText = try fields.decodeIfPresent(String.self, forKey: .resultText)
    }
}

public struct MyNote: Decodable, Sendable, Equatable, Identifiable {
    public let card: NoteCard
    public let status: NoteStatus
    public let submittedAt: String
    public let resultText: String?
    public var id: String { card.id }

    private enum CodingKeys: String, CodingKey { case status, submittedAt, resultText }
    public init(from decoder: any Decoder) throws {
        card = try NoteCard(from: decoder)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        status = try fields.decode(NoteStatus.self, forKey: .status)
        submittedAt = try fields.decode(String.self, forKey: .submittedAt)
        resultText = try fields.decodeIfPresent(String.self, forKey: .resultText)
    }
}

public struct MyNotePage: Decodable, Sendable, Equatable {
    public var items: [MyNote]
    public var nextCursor: String?
    private let counts: [String: Int]
    public func count(_ tab: InterviewNotesAPI.MineTab) -> Int { counts[tab.rawValue] ?? 0 }
}

public struct NoteDraft: Decodable, Sendable, Equatable {
    public let title: String
    public let questionCount: Int
    public let followUpCount: Int
    public let questionsWithFollowUps: Int
}

public struct NoteLike: Decodable, Sendable, Equatable { public let liked: Bool; public let likeCount: Int }
public struct NoteFavorite: Decodable, Sendable, Equatable { public let favorited: Bool }
public struct NoteWithdrawal: Decodable, Sendable, Equatable {
    public enum Result: String, OpenEnum { case deleted, withdrawn, unknown }
    public let result: Result
}
