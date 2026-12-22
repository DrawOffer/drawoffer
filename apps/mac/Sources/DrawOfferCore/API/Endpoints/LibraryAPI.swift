import Foundation

/// 资料库按岗位归档（`/api/datasets/job-archives`）：每个投递一个自动文件夹，可改名、改颜色或隐藏。
public enum LibraryAPI {
    public static func jobArchives() -> Endpoint<[JobArchive]> {
        .init("GET", "/api/datasets/job-archives") { try ($0["archives"] ?? .null).decoded([JobArchive].self) }
    }

    /// 只传要改的字段；隐藏等于从资料库里删掉这个文件夹，里面的文件不动。
    public static func updateJobArchive(_ applicationID: String, name: String? = nil, color: LibraryColor? = nil, hidden: Bool? = nil) -> Endpoint<JobArchive> {
        .init("PUT", "/api/datasets/job-archives/\(applicationID)",
              body: ["name": name.map(JSONValue.string), "color": color.map { .string($0.rawValue) }, "hidden": hidden.map(JSONValue.bool)])
    }
}

public enum LibraryColor: String, OpenEnum, CaseIterable { case red, orange, yellow, green, blue, purple, gray, unknown }

public struct JobArchive: Decodable, Sendable, Equatable, Identifiable {
    public let applicationId: String
    /// 用户没改过名时为空，界面用「公司 · 岗位」。
    public let name: String
    public let color: LibraryColor
    public let hidden: Bool
    public let updatedAt: String
    public var id: String { applicationId }
}
