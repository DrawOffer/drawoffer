import Foundation

/// 与 `GET /api/auth/me` 的 user 对齐（apps/web/src/api/client.ts `User`）。
public struct User: Codable, Equatable, Sendable {
    public let id: String
    public let email: String?
    public let nickname: String
    public let isAdmin: Bool
    /// 头像地址（`/api/auth/default-avatar` 或本人私有资源），经桌面会话下载显示。
    public let avatarURL: String?

    public init(id: String, email: String?, nickname: String, isAdmin: Bool, avatarURL: String? = nil) {
        self.id = id; self.email = email; self.nickname = nickname; self.isAdmin = isAdmin; self.avatarURL = avatarURL
    }

    enum CodingKeys: String, CodingKey {
        case id, email, nickname
        case isAdmin = "is_admin"
        case avatarURL = "avatar_url"
    }

    /// 默认头像：本机 `/api/auth/default-avatar`，或服务端复制到公共 OSS 的 `…/static/default-avatar-{内容指纹}.png`。
    /// 两种都用随包图标显示，不经桌面会话下载（OSS 地址不在可信源内）。
    public static func isDefaultAvatar(_ path: String) -> Bool {
        if path.hasPrefix("/api/auth/default-avatar") { return true }
        guard let url = URL(string: path), url.scheme == "https", url.query == nil else { return false }
        return url.path.range(of: "/static/default-avatar-[0-9a-f]{16}\\.png$", options: .regularExpression) != nil
    }
}

/// 简历模板。`data` / `style` / `layout_plan` 是后端契约（contracts/resume/*.schema.json）里的深层结构，
/// 原生层只负责「搬运」给纸面渲染器，不在 Swift 里解析，所以保留为原始 JSON。
public struct ResumeTemplate: Decodable, Identifiable, Sendable {
    public let id: String
    public let key: String
    public let name: String
    public let description: String?
    public let styleCategories: [String]
    public let useCases: [String]
    public let data: JSONValue
    public let style: JSONValue
    public let layoutPlan: JSONValue?
    /// 模板列表与详情接口返回的使用次数；嵌入简历响应时为空。
    public let useCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, key, name, description, data, style
        case styleCategories = "style_categories"
        case useCases = "use_cases"
        case layoutPlan = "layout_plan"
        case useCount = "use_count"
    }

    /// 组装纸面渲染请求（与 Web 端 client.ts 的 presentationForTemplate 同一规则）。
    public func renderRequest() -> ResumeRenderRequest {
        let templateKey = style["template_key"]?.stringValue ?? key
        let presentation: JSONValue = .object([
            "schema_version": .string("resume-presentation.v1"),
            "portable": .object(["smart_one_page": .bool(false)]),
            "template_scoped": .object([templateKey: .object([:])]),
            "template_snapshot": style,
        ])
        return ResumeRenderRequest(title: name, data: data, style: presentation, layoutPlan: layoutPlan)
    }

    /// 模板缩略图与预览用的纸面（Web `templatePreviewData`）：模板要显示头像、缺省用系统头像、示例数据又没有头像时，
    /// 换成按模板 key 固定的一张虚构证件照。只用于预览，不写进用户简历。
    public func previewRequest() -> ResumeRenderRequest {
        let base = renderRequest()
        guard case .object(var fields) = data, case .object(var identity)? = fields["identity"],
              identity["avatar"] == nil || identity["avatar"] == .null,
              style["avatar"]?["visibility"]?.stringValue == "show",
              style["avatar"]?["fallback_asset"]?.stringValue == "system-default" else { return base }
        identity["avatar"] = .object([
            "node_id": .string("node_templatesampleavatar"), "source_refs": .array([]), "media_kind": .string("avatar"),
            "src": .string(Self.samplePhoto(key)), "alt": .string("示例头像"), "width": .null, "width_unit": .null,
            "height_px": .null, "align": .null, "system_fallback": .bool(false),
        ])
        fields["identity"] = .object(identity)
        return ResumeRenderRequest(title: base.title, data: .object(fields), style: base.style, layoutPlan: base.layoutPlan)
    }

    /// 与 Web `templateSamplePhoto` 同一散列：同一套模板的卡片和预览弹窗是同一个人。
    public static func samplePhoto(_ key: String) -> String {
        var hash: UInt32 = 0
        for unit in key.utf16 { hash = hash &* 31 &+ UInt32(unit) }
        return ["/templates/sample-photo-female.jpg", "/templates/sample-photo-male.jpg"][Int(hash % 2)]
    }
}

/// 纸面渲染协议 v1，字段与 apps/web/src/features/preview/print/resumePrintDocument.ts 的
/// `ResumeRenderRequestV1` 一一对应。
public struct ResumeRenderRequest: Encodable, Equatable, Sendable {
    public let protocolVersion = 1
    public let title: String
    public let data: JSONValue
    public let style: JSONValue
    public let layoutPlan: JSONValue?
    public let assets: [String: String]
    /// 只画第一页（同 Web `ResumePreview firstPageOnly`，我的简历卡片用）：纸面不用智能一页、按 A4 分页后裁到第一页。原生纸面的扩展字段。
    public private(set) var firstPageOnly = false

    public init(title: String, data: JSONValue, style: JSONValue, layoutPlan: JSONValue?, assets: [String: String] = [:]) {
        self.title = title; self.data = data; self.style = style; self.layoutPlan = layoutPlan; self.assets = assets
    }

    public func firstPage() -> ResumeRenderRequest {
        var copy = self
        copy.firstPageOnly = true
        return copy
    }

    enum CodingKeys: String, CodingKey {
        case title, data, style, assets
        case protocolVersion = "protocol_version"
        case layoutPlan = "layout_plan"
        case firstPageOnly = "first_page_only"
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(protocolVersion, forKey: .protocolVersion)
        try container.encode(title, forKey: .title)
        try container.encode(data, forKey: .data)
        try container.encode(style, forKey: .style)
        try container.encodeIfPresent(layoutPlan, forKey: .layoutPlan)
        try container.encode(assets, forKey: .assets)
        if firstPageOnly { try container.encode(true, forKey: .firstPageOnly) }
    }
}

/// `GET /api/resumes` 的列表项（apps/web/src/api/client.ts `ResumeSummary`）。
/// `preview` 已是后端编译好的 presentation 与 layout_plan，原生层原样转交纸面。
public struct ResumeSummary: Decodable, Identifiable, Equatable, Sendable {
    public struct Preview: Decodable, Equatable, Sendable {
        public let data: JSONValue
        public let style: JSONValue
        public let layoutPlan: JSONValue?

        enum CodingKeys: String, CodingKey {
            case data, style
            case layoutPlan = "layout_plan"
        }
    }

    public let id: String
    public let title: String
    public let sourceType: String
    public let lockVersion: Int
    public let createdAt: String
    public let updatedAt: String
    public let preview: Preview?

    public init(id: String, title: String, sourceType: String, lockVersion: Int, createdAt: String, updatedAt: String, preview: Preview?) {
        self.id = id; self.title = title; self.sourceType = sourceType; self.lockVersion = lockVersion
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.preview = preview
    }

    /// 从已经解析好的响应直接取，不再编码成文字重新解码一遍；缺必填字段时抛错，与 `Decodable` 一致。
    public init(json: JSONValue) throws {
        func text(_ key: String) throws -> String {
            guard let value = json[key]?.stringValue else { throw APIError.invalidResponse }
            return value
        }
        guard let lockVersion = json["lock_version"]?.numberValue.flatMap(Int.init(exactly:)) else { throw APIError.invalidResponse }
        var preview: Preview?
        if let value = json["preview"], value != .null {
            guard let data = value["data"], let style = value["style"] else { throw APIError.invalidResponse }
            preview = Preview(data: data, style: style, layoutPlan: value["layout_plan"].flatMap { $0 == .null ? nil : $0 })
        }
        self.init(id: try text("id"), title: try text("title"), sourceType: try text("source_type"), lockVersion: lockVersion,
                  createdAt: try text("created_at"), updatedAt: try text("updated_at"), preview: preview)
    }

    /// 响应里的简历数组；不是数组时抛错。
    public static func list(_ json: JSONValue?) throws -> [ResumeSummary] {
        guard case .array(let items) = json else { throw APIError.invalidResponse }
        return try items.map(ResumeSummary.init(json:))
    }

    enum CodingKeys: String, CodingKey {
        case id, title, preview
        case sourceType = "source_type"
        case lockVersion = "lock_version"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    /// 没有预览快照（旧数据或编译失败）时返回 nil，界面显示「预览不可用」。
    public func renderRequest() -> ResumeRenderRequest? {
        guard let preview else { return nil }
        return ResumeRenderRequest(title: title, data: preview.data, style: preview.style, layoutPlan: preview.layoutPlan)
    }

    /// 与 Web `formatUpdatedAt` 同一口径：今天显示时刻，昨天显示「昨天」，今年显示月-日，更早显示年-月-日。
    /// 后端返回不带时区的 UTC 时间，按 UTC 解析后换算到本地时区。
    public func updatedLabel(now: Date = Date(), calendar: Calendar = Beijing.calendar) -> String {
        guard let date = ResumeSummary.parseTimestamp(updatedAt) else { return "—" }
        let pad = { (value: Int) in String(format: "%02d", value) }
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let startOfToday = calendar.startOfDay(for: now)
        if date >= startOfToday { return "今天 \(pad(parts.hour ?? 0)):\(pad(parts.minute ?? 0))" }
        if date >= startOfToday.addingTimeInterval(-86_400) { return "昨天" }
        if parts.year != calendar.component(.year, from: now) { return "\(parts.year ?? 0)-\(pad(parts.month ?? 0))-\(pad(parts.day ?? 0))" }
        return "\(pad(parts.month ?? 0))-\(pad(parts.day ?? 0))"
    }

    public static func parseTimestamp(_ value: String) -> Date? {
        // 不带时区的按 UTC 读
        ISOTime.parse(value, zoneless: .gmt)
    }
}
