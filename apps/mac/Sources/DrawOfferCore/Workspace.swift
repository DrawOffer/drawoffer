import Foundation

/// 公告（Web `features/announcements`）：列表、未读数与“全部已读”。
public struct Announcement: Identifiable, Equatable, Sendable {
    public let id: String
    public let important: Bool
    public let category: String
    public let title: String
    public let body: String
    public let publishedAt: Date?
    public let read: Bool

    public init(json: JSONValue) {
        id = json.text("id")
        important = json.text("level") == "important"
        category = json.text("category")
        title = json.text("title")
        body = json.text("body")
        publishedAt = ISOTime.parse(json.text("publishedAt"))
        read = json["read"]?.bool ?? false
    }

    public var categoryLabel: String {
        switch category {
        case "product_update": "产品更新"
        case "service_notice": "服务通知"
        case "promotion": "活动福利"
        default: "公告"
        }
    }

    /// 详情页头的一行灰字（Web `.ann-card-meta`）：「产品更新 · 11 月 13 日」，没有日期只写分类。
    public var metaText: String { dateText.isEmpty ? categoryLabel : "\(categoryLabel) · \(dateText)" }

    /// 与 Web `announcementDate` 相同：“10 月 19 日”。
    public var dateText: String {
        guard let publishedAt else { return "" }
        let parts = Beijing.calendar.dateComponents([.month, .day], from: publishedAt)
        return "\(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
    }

    /// 与 Web `announcementPlainText` 一致的单行摘要：去掉 Markdown 标记并折叠空白。
    public var summary: String {
        var text = body
        for pattern in [#"\[([^\]]*)\]\([^)]*\)"#: "$1", #"[*_`>#~]+"#: "", #"^\s*[-+]\s+"#: "", #"^\s*\d+\.\s+"#: ""].sorted(by: { $0.key < $1.key }) {
            text = text.replacingOccurrences(of: pattern.key, with: pattern.value, options: .regularExpression)
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

public struct AnnouncementList: Sendable {
    public let items: [Announcement]
    public let unreadCount: Int
    public init(json: JSONValue) {
        items = (json["items"]?.items ?? []).map(Announcement.init)
        if case .number(let count) = json["unreadCount"] { unreadCount = Int(count) } else { unreadCount = 0 }
    }
}

/// 额度摘要（`GET /api/billing/summary`）：侧栏个人菜单只展示档位和可用积分。
public struct BillingSummary: Equatable, Sendable {
    public let tier: String
    public let available: String
    /// 方案名用服务端给的（初级 / 中级 / 高级会员，早期会员是「旧版…」），没有会员时是免费版。
    public let tierLabel: String

    public init(json: JSONValue) {
        let tier = json.text("tier"); self.tier = tier.isEmpty ? "none" : tier
        available = json.display("available")
        let title = json["membership"]?.text("title") ?? ""
        tierLabel = title.isEmpty ? ["basic": "初级会员", "advanced": "中级会员", "premium": "高级会员"][tier] ?? "免费版" : title
    }

    /// 与 Web `formatCredits` 一致：最多两位小数、千分位，负数保留负号。
    public var availableText: String { Self.credits(available) }
    public var exhausted: Bool { (Double(available) ?? 0) <= 0 }

    public static func credits(_ value: String) -> String {
        guard let number = Double(value), number.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        formatter.locale = Locale(identifier: "en_US")
        let text = formatter.string(from: NSNumber(value: abs(number))) ?? "—"
        return number < 0 ? "-" + text : text
    }
}
