import Foundation

/// 投递详情题单读的几份数据（Web `progress/sheetData.ts`）：面经和常考、公司笔试题、薄弱考点、相似岗位、简历匹配度。
public enum StudySheetAPI {
    /// 同岗位面经原题、面试常考、岗位要求考点。
    public static func study(_ applicationID: String, round: StudyRound) -> Endpoint<StudySheet> {
        .init("GET", "/api/job-applications/\(applicationID)/study-sheet", query: ["round": round.rawValue])
    }
    /// 笔试前：这家公司和同方向其他公司考过的题。
    public static func written(_ applicationID: String) -> Endpoint<WrittenSheet> { .init("GET", "/api/job-applications/\(applicationID)/written-sheet") }
    /// 公司笔试题页；`company` 为空时先看投递的这家。
    public static func bank(_ applicationID: String, company: String?, season: String?) -> Endpoint<WrittenBank> {
        .init("GET", "/api/job-applications/\(applicationID)/written-bank", query: ["company": company, "season": season])
    }
    /// 长期记忆里还没答稳的考点，和这条投递有关的排在前面。
    public static func weakTopics(_ applicationID: String) -> Endpoint<[MemorySummary.Topic]> {
        .init("GET", "/api/memory/summary", query: ["application_id": applicationID, "limit": String(MemorySummary.topicFetchLimit)]) { MemorySummary(json: $0).topics }
    }
    public static func atlas() -> Endpoint<MemoryAtlas> { .init("GET", "/api/memory/atlas") }
    /// 列出来的考点登记为已经告诉过用户。
    public static func disclose(_ issues: [String]) -> Endpoint<Void> {
        .init("POST", "/api/memory/disclosures", body: ["page": .string("prep"), "issues": .array(issues.map(JSONValue.string))])
    }
    public static func match(job: String, resume: String) -> Endpoint<JobMatch?> {
        .init("GET", "/api/job-descriptions/\(job)/match", query: ["resume_id": resume]) { JobMatch($0["match"]) }
    }
    /// 岗位库里对应的岗位；自己录入的岗位没有。
    public static func poolJobID(of job: String) -> Endpoint<String?> {
        .init("GET", "/api/job-descriptions/\(job)") { $0["job_description"].flatMap { $0.display("global_job_id").nonEmptyValue } }
    }
    public static func resumes() -> Endpoint<ResumeChoices> {
        .init("GET", "/api/resumes") { value in
            ResumeChoices(preferred: value.display("default_resume_id").nonEmptyValue,
                          items: (value["resumes"]?.items ?? []).map { .init(id: $0.display("id"), title: $0.text("title"), updatedAt: $0.text("updated_at")) })
        }
    }
}

public enum StudyRound: String, OpenEnum { case early, late, hr, unknown }

public struct StudySheet: Decodable, Sendable, Equatable {
    public struct Note: Decodable, Sendable, Equatable {
        public let noteId, question: String
        public let companyName: String?
        public let roundLabel, interviewDate: String
    }
    public struct Notes: Decodable, Sendable, Equatable { public let direction: String?; public let total: Int; public let items: [Note] }
    public struct Point: Decodable, Sendable, Equatable { public let node, name: String; public let count: Int }
    public struct Stage: Decodable, Sendable, Equatable { public let stage: StudyRound; public let total: Int; public let points: [Point]; public let questions: [String] }
    public struct Asked: Decodable, Sendable, Equatable {
        /// company：这家公司自己的统计；direction：所有公司同一方向的统计。
        public enum Scope: String, OpenEnum { case company, direction, unknown }
        public let scope: Scope
        public let name: String
        /// 统计了多少场。
        public let total: Int
        public let points: [Point]
        public let stages: [Stage]
    }
    public struct Line: Decodable, Sendable, Equatable { public let text: String; public let marks: [String] }
    public struct Requirements: Decodable, Sendable, Equatable { public let points: [String]; public let total: Int; public let lines: [Line] }
    public let notes: Notes
    public let asked: Asked?
    public let requirements: Requirements?
}

public struct WrittenTypeCount: Decodable, Sendable, Equatable {
    public let type: String?
    public let count: Int
    public var kind: WrittenQuestion.Kind { .init(type) }
}

public struct WrittenSheet: Decodable, Sendable, Equatable {
    public struct Item: Decodable, Sendable, Equatable { public let text: String; public let type: String?; public let companyName, testDate: String }
    public struct Company: Decodable, Sendable, Equatable {
        public let name, seasonLabel: String
        public let seasonCount, total: Int
        public let types: [WrittenTypeCount]
        public let items: [Item]
    }
    public struct Others: Decodable, Sendable, Equatable { public let total, companyCount: Int; public let items: [Item] }
    public let direction: String
    public let company: Company?
    public let others: Others
}

public struct WrittenBank: Decodable, Sendable, Equatable {
    public struct Season: Decodable, Sendable, Equatable, Identifiable { public let code, label: String; public let total: Int; public var id: String { code } }
    public struct Company: Decodable, Sendable, Equatable, Identifiable { public let name: String; public let total: Int; public var id: String { name } }
    public struct Question: Decodable, Sendable, Equatable {
        public let type: String?
        public let text: String
        public let options: [String]
        public let answer, explanation: String?
        /// 几个人记录过这道题。
        public let recordedCount: Int
    }
    public let direction, companyName, season: String
    public let seasons: [Season]
    public let companies: [Company]
    public let types: [WrittenTypeCount]
    public let questions: [Question]
}

public struct MemoryAtlas: Decodable, Sendable, Equatable {
    public struct Node: Decodable, Sendable, Equatable {
        public let key: String
        public let grade: String?
        public let level: Double?
        public let realCount, mockCount: Int
    }
    public let nodes: [Node]
}

public struct ResumeChoices: Sendable, Equatable {
    public struct Item: Sendable, Equatable { public let id, title, updatedAt: String }
    public let preferred: String?
    public let items: [Item]
}
