import Foundation

/// 资料库（`/api/datasets`）：资料、文件夹，以及按岗位归档的档案。
public enum LibraryAPI {
    // MARK: 资料

    public static func datasets() -> Endpoint<LibrarySnapshot> {
        .init("GET", "/api/datasets") { LibrarySnapshot(datasets: ($0["datasets"]?.items ?? []).map(DatasetRecord.init), limits: LibraryBoard.Limits($0["limits"] ?? .null)) }
    }

    public static func dataset(_ id: String) -> Endpoint<DatasetRecord> { .init("GET", "/api/datasets/\(id)", decode: DatasetRecord.init) }

    public static func rename(_ id: String, name: String) -> Endpoint<DatasetRecord> { .init("PATCH", "/api/datasets/\(id)", body: ["name": .string(name)], decode: DatasetRecord.init) }

    public static func move(_ ids: [String], to folder: String) -> Endpoint<Void> {
        .init("POST", "/api/datasets/move-batch", body: ["folder_id": .string(folder), "dataset_ids": .array(ids.map(JSONValue.string))])
    }

    public static func delete(_ id: String) -> Endpoint<Void> { .init("DELETE", "/api/datasets/\(id)") }

    /// 重新开始：文档重新读取，录音录像重新转文字。
    public static func retry(_ item: DatasetRecord) -> Endpoint<Void> { .init("POST", "/api/datasets/\(item.id)/" + (item.media ? "transcribe" : "retry")) }

    /// 把资料挂到一场面试上，或者取消。取消走 `APIClient.detachKeepingFile`，不直接发 `detach`。
    public static func attach(_ id: String, to session: String) -> Endpoint<Void> { .init("POST", "/api/interview-sessions/\(session)/assets/attach", body: ["dataset_id": .string(id)]) }
    public static func detach(_ id: String, from session: String) -> Endpoint<Void> { .init("DELETE", "/api/interview-sessions/\(session)/assets/\(id)") }

    // MARK: 文件夹

    public static func folders() -> Endpoint<[LibraryFolder]> { .init("GET", "/api/datasets/folders") { try ($0["folders"] ?? .null).decoded([LibraryFolder].self) } }

    public static func createFolder(name: String, color: LibraryColor) -> Endpoint<Void> { .init("POST", "/api/datasets/folders", body: ["name": .string(name), "color": .string(color.rawValue)]) }

    /// 只传改了的字段。
    public static func updateFolder(_ id: String, name: String? = nil, color: LibraryColor? = nil) -> Endpoint<Void> {
        .init("PATCH", "/api/datasets/folders/\(id)", body: ["name": name.map(JSONValue.string), "color": color.map { .string($0.rawValue) }])
    }

    /// 连里面的资料一起删。
    public static func deleteFolder(_ id: String) -> Endpoint<Void> { .init("DELETE", "/api/datasets/folders/\(id)", query: ["confirm_contents": "true"]) }

    // MARK: 岗位档案（每个投递最多一份，可改名、改颜色或移除）

    public static func jobArchives() -> Endpoint<[JobArchive]> {
        .init("GET", "/api/datasets/job-archives") { try ($0["archives"] ?? .null).decoded([JobArchive].self) }
    }

    /// 只传要改的字段；隐藏等于从资料库里删掉这个文件夹，里面的文件不动。
    public static func updateJobArchive(_ applicationID: String, name: String? = nil, color: LibraryColor? = nil, hidden: Bool? = nil) -> Endpoint<JobArchive> {
        .init("PUT", "/api/datasets/job-archives/\(applicationID)",
              body: ["name": name.map(JSONValue.string), "color": color.map { .string($0.rawValue) }, "hidden": hidden.map(JSONValue.bool)])
    }
}

/// 直接传到某一轮、没放进文件夹的资料，后端在解除关联时会把文件一起删掉。
public struct RoundOnlyFile: LocalizedError, Sendable {
    public let name: String
    public init(name: String) { self.name = name }
    public var errorDescription: String? { "「\(name)」只存在这一轮面试里，解除关联会把文件一起删掉。请先在资料库的岗位档案里用「移动到…」把它放进文件夹，再操作。" }
}

extension APIClient {
    /// 解除资料和一场面试的关联；会连文件一起删掉的不发请求，抛 `RoundOnlyFile`。
    public func detachKeepingFile(_ id: String, from session: String) async throws {
        let item = try await send(LibraryAPI.dataset(id))
        guard !item.folder.isEmpty else { throw RoundOnlyFile(name: item.displayName) }
        try await send(LibraryAPI.detach(id, from: session))
    }
}

public struct LibrarySnapshot: Sendable {
    public let datasets: [DatasetRecord]
    public let limits: LibraryBoard.Limits
}

public struct LibraryFolder: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let color: LibraryColor?
    public let datasetCount: Int
    public let updatedAt: String?
    /// 认不出的颜色按默认的蓝色画
    public var tint: LibraryColor { color == .unknown ? .blue : color ?? .blue }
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
