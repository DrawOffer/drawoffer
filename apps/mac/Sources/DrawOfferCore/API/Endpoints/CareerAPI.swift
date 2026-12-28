import Foundation

/// 投递看板与导入岗位（`/api/job-applications`、`/api/job-descriptions`）。
public enum CareerAPI {
    /// 看板「显示的列」：存在账号上，和网页端共用同一份；从没设置过时为空。
    public static func hiddenColumns() -> Endpoint<Set<String>> {
        .init("GET", stageVisibility, decode: columnIDs)
    }

    /// 整份替换，返回保存后的结果。
    public static func setHiddenColumns(_ ids: Set<String>) -> Endpoint<Set<String>> {
        .init("PUT", stageVisibility, body: ["hidden_column_ids": .array(ids.sorted().map(JSONValue.string))], decode: columnIDs)
    }

    /// 求职分类：`category` 为空就是改回未分类。
    public static func setCategory(_ category: String, of application: CareerApplication) -> Endpoint<Void> {
        .init("PUT", "/api/job-applications/\(application.id)",
              body: ["base_lock_version": .number(Double(application.lockVersion)), "employment_type": category.isEmpty ? .null : .string(category)])
    }

    /// 自己结束这条求职；同一次操作重试要用同一个 `requestID`。
    public static func withdraw(_ application: CareerApplication, requestID: String) -> Endpoint<Void> {
        .init("POST", "/api/job-applications/\(application.id)/terminate",
              body: ["client_request_id": .string(requestID), "base_lock_version": .number(Double(application.lockVersion)), "reason": .string("user_withdrew")])
    }

    public static func delete(_ application: CareerApplication) -> Endpoint<Void> { .init("DELETE", "/api/job-applications/\(application.id)") }

    /// 公司库里这个名字对应的图标地址，没有就是 nil。
    public static func companyLogo(_ name: String) -> Endpoint<String?> {
        .init("GET", "/api/job-descriptions/company-logo", query: ["name": String(name.prefix(200))]) { $0["logo_url"]?.stringValue }
    }

    /// 创建岗位并放进看板「待投递」。来源链接已经有岗位时抛 `JobDuplicateError`；带上 `replacing` 再发一次就更新原来那条。
    public static func createJob(_ fields: [String: JSONValue], replacing: JobDuplicateError? = nil) -> Endpoint<CreatedJob> {
        var body: [String: JSONValue?] = fields
        if let replacing {
            body["duplicate_resolution"] = .object(["action": .string("update"), "job_description_id": .string(replacing.jobID),
                                                    "base_lock_version": .number(Double(replacing.lockVersion))])
        }
        return .init("POST", "/api/job-descriptions", body: body) { value in
            let job = value["job_description"]
            return CreatedJob(applicationID: value["application"]?["id"]?.stringValue, company: job?.text("company_name") ?? "", title: job?.text("job_title") ?? "")
        }
    }

    private static let stageVisibility = "/api/account/preferences/career.applications.stage_visibility"
    @Sendable private static func columnIDs(_ value: JSONValue) -> Set<String> { Set((value["hidden_column_ids"]?.items ?? []).compactMap(\.stringValue)) }
}

public struct CreatedJob: Equatable, Sendable {
    /// 没有生成求职进程时为 nil。
    public let applicationID: String?
    public let company, title: String
}

/// 同一个来源链接的岗位已经存在：带回原来那条，用户可以选择更新它。
public struct JobDuplicateError: Error, Equatable, Sendable {
    public static let code = "JD_SOURCE_DUPLICATE"
    public let jobID, title: String
    public let lockVersion: Int
    /// 从错误响应体（`{error, duplicate:{existing:{id, job_title, lock_version, ...}}}`）读出；不是这个错误返回 nil。
    public init?(body: JSONValue?) {
        guard body?["error"]?.stringValue == Self.code, let existing = body?["duplicate"]?["existing"], !existing.text("id").isEmpty else { return nil }
        jobID = existing.text("id"); title = existing.text("job_title"); lockVersion = existing["lock_version"]?.integer ?? 0
    }
}
