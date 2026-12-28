import Foundation

/// 岗位广场（`/api/job-pool`，Web `api/client.ts` 的 `PoolJob` 等）。
public enum JobPoolAPI {
    /// 广场总览：在招公司数、岗位数、今日新增。
    public static func summary() -> Endpoint<PoolSummary> { .init("GET", "/api/job-pool/summary") }

    /// 岗位卡片右上角的匹配分：列表先出，分数随后单独取。最多 50 个；已加入投递或没有默认简历的岗位没有分数。
    public static func matchScores(_ jobIDs: [String]) -> Endpoint<PoolMatchScores> {
        .init("GET", "/api/job-pool/match-scores", query: ["id": JobPool.multi(Array(jobIDs.prefix(50)))])
    }

    /// 岗位详情右栏的简历匹配：本地算法现算，不扣积分；已加入投递的沿用投递那份结果。
    public static func match(_ jobID: String) -> Endpoint<PoolJobMatch> {
        .init("GET", "/api/job-pool/\(jobID)/match") { value in
            let resume = value["resume"]
            return PoolJobMatch(match: JobMatch(value["match"]), resumeID: resume?["id"]?.stringValue,
                                resumeTitle: resume?["title"]?.stringValue ?? "", linked: resume?.text("source") == "linked",
                                byProfile: value.text("source") == "profile")
        }
    }

    /// 岗位详情「同方向岗位」。
    public static func similar(_ jobID: String, limit: Int? = nil) -> Endpoint<PoolSimilarJobs> {
        .init("GET", "/api/job-pool/\(jobID)/similar", query: ["limit": limit.map(String.init)])
    }
}

public struct PoolSummary: Codable, Sendable, Equatable {
    public let companyCount: Int
    public let openCount: Int
    public let todayNew: Int
}

public struct PoolMatchScores: Decodable, Sendable, Equatable {
    private let scores: [String: Double?]
    public func score(_ jobID: String) -> Int? { scores[jobID].flatMap { $0 }.map { Int($0.rounded()) } }
}

public struct PoolJobMatch: Sendable, Equatable {
    public let match: JobMatch?
    public let resumeID: String?
    public let resumeTitle: String
    /// 用的是投递绑定的那份简历，否则是默认简历。
    public let linked: Bool
    /// 没有简历，按求职画像算的。
    public let byProfile: Bool

    /// 右栏圆环下面的说明；有分数时为 nil。
    public var note: String? {
        if needsResume { return "创建第一份简历后，打开岗位就能自动算出匹配度。" }
        guard let match, match.ready else { return "官网没有写岗位正文，暂时算不出匹配度。" }
        return match.score == nil ? "暂未识别到可对比的专业技能，不计算匹配度。" : nil
    }
    public var needsResume: Bool { resumeID == nil && !byProfile }

    /// 「已覆盖」「还缺」一行：最多 6 个，再多写「… 等 N 项」。
    public static func words(_ list: [String]) -> String {
        list.prefix(6).joined(separator: "、") + (list.count > 6 ? " 等 \(list.count) 项" : "")
    }
}

public struct PoolSimilarJobs: Decodable, Sendable, Equatable {
    /// vector 按岗位内容找的相近岗位；category 没有向量时同方向的最新岗位。
    public enum Basis: String, OpenEnum { case vector, category, unknown }
    public let items: [PoolJob]
    public let basis: Basis
}

public struct PoolJob: Decodable, Sendable, Equatable, Identifiable {
    public enum Channel: String, OpenEnum { case campus, experienced, unknown }
    public enum Employment: String, OpenEnum { case internship, fullTime = "full_time", partTime = "part_time", contract, unknown }
    public enum Availability: String, OpenEnum { case active, missing, closed, unknown }
    public struct Company: Decodable, Sendable, Equatable { public let id: String; public let name: String; public let logoUrl: String? }
    public struct Locations: Decodable, Sendable, Equatable { public let cities: [String] }

    public let id: String
    public let company: Company
    public let title: String
    public let category: String?
    public let recruitmentChannel: Channel
    public let employmentType: Employment
    public let salaryText: String?
    public let locations: Locations
    public let availabilityStatus: Availability
    public let publishedAt: String?
    /// 投递截止日（北京时间日期）；官网没写时为空。
    public let deadline: String?
    public let education: String?
    public let newAt: String?
    public let sourceUrl: String
    public let joinedApplicationId: String?
    public let department: String?
    public let summary: String?

    /// 校招 / 实习 / 社招。
    public var recruitment: String { JobPool.recruitment(employment: employmentType.rawValue, channel: recruitmentChannel.rawValue) }
}
