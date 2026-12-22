import Foundation

public enum ProfileAPI {
    /// 求职画像还差什么才能找匹配岗位。
    public static func jobReadiness() -> Endpoint<JobReadinessReport> { .init("GET", "/api/account/career-profile/job-readiness") }
}

public struct JobReadinessReport: Decodable, Sendable, Equatable {
    public struct Item: Decodable, Sendable, Equatable {
        /// target_role / education / skills
        public let key: String
        public let label: String
    }
    public let ready: Bool
    public let missing: [Item]
}
