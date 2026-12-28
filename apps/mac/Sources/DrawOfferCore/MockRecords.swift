import Foundation

/// 全部面试记录与导入真实面试的纯逻辑，照 Web `v2/RecordsPage.tsx`、`v2/ImportDialog.tsx`。
public enum MockRecords {
    public static let lowScore = 60

    /// 卡在哪一处：差一步的是“待追问”，没答到的是“待补齐”。
    public static func stuck(_ record: JSONValue) -> (topic: String, label: String)? {
        guard let stuck = record["stuck"], stuck != .null else { return nil }
        let topic = stuck.text("topic")
        let outcome = (record["topics"]?.items ?? []).first { $0.text("name") == topic }?.text("outcome")
        return (topic, outcome == "one_short" ? "待追问" : "待补齐")
    }

    /// 投递分组的标题“公司 · 岗位”拆成公司和岗位。
    public static func splitTitle(_ title: String) -> (company: String, job: String?) {
        guard let range = title.range(of: " · ") else { return (title, nil) }
        return (String(title[..<range.lowerBound]), String(title[range.upperBound...]))
    }

    /// 表格里的一行。`company` 为空的是没挂投递的练习，图标用 DrawOffer 的标。
    public struct Line: Equatable, Identifiable, Sendable {
        public var record: JSONValue
        public var company: String?
        public var logoURL: String
        public var title: String
        public var sub: String
        public var id: String { record.text("kind") + "-" + record.display("id") }
        public var real: Bool { record.text("kind") == "real" }
        /// 一题都没答的没有复盘可看，这一行不能点
        public var blank: Bool { record["answered"]?.bool == false }
        public var unrecorded: Bool { record["unrecorded"]?.bool == true }
        public var reviewing: Bool { record.text("status") == "reviewing" }
    }

    /// 挂了投递的写“岗位 · 轮次 / 公司 · 来源”，没挂投递的写“练习名 / 来源 · 类型”（Web `lineOf`）。
    public static func lines(_ records: [JSONValue], _ overview: JSONValue) -> [Line] {
        let groups = Dictionary((overview["groups"]?.items ?? []).map { ($0.display("application_id"), $0) }) { $1 }
        return records.map { record in
            let source = record.text("kind") == "real" ? "真实面试" : "模拟练习", type = record.text("type_label").nonEmptyValue
            let round = record.text("round").nonEmptyValue ?? type
            guard let group = record.display("application_id").nonEmptyValue.flatMap({ groups[$0] }) else {
                return Line(record: record, company: nil, logoURL: "", title: record.text("title"), sub: [source, type].compactMap { $0 }.joined(separator: " · "))
            }
            let owner = splitTitle(group.text("title"))
            let title = owner.job.map { [$0, round].compactMap { $0 }.joined(separator: " · ") } ?? [owner.company, round].compactMap { $0 }.joined(separator: " ")
            return Line(record: record, company: owner.company, logoURL: group.text("logo_url"), title: title.nonEmptyValue ?? record.text("title"), sub: "\(owner.company) · \(source)")
        }
    }

    /// 面经一列：能投的显示「投稿」，投过的写状态，不能投的空着。
    public enum Note: Equatable, Sendable { case submit, status(String) }
    public static func note(_ record: JSONValue) -> Note? {
        guard record["answered"]?.bool != false, let note = record["note"], note != .null else { return nil }
        switch note.text("state") {
        case "", "closed": return nil
        case "available": return .submit
        case "pending": return .status("审核中")
        default: return .status("已投稿")
        }
    }

    /// 放弃的那几行：服务端在副标题里写了“未完成 x/y 题 · 未生成复盘”的照抄，其余写中途放弃。
    public static func offLabel(_ record: JSONValue) -> String {
        let text = record.text("subtitle")
        return text.range(of: #"未完成 \d+/\d+ 题 · 未生成复盘"#, options: .regularExpression).map { String(text[$0]) } ?? "中途放弃"
    }

    public static func rows(_ overview: JSONValue, filter: String) -> [JSONValue] { kept(overview).filter { filter == "all" || $0.text("kind") == filter } }
    public static func kept(_ overview: JSONValue) -> [JSONValue] { (overview["records"]?.items ?? []).filter { $0.text("status") != "abandoned" } }
    public static func abandoned(_ overview: JSONValue, filter: String) -> [JSONValue] {
        filter == "real" ? [] : (overview["records"]?.items ?? []).filter { $0.text("status") == "abandoned" }
    }
    public static func counts(_ overview: JSONValue) -> [String: Int] {
        let rows = kept(overview)
        return ["all": rows.count, "real": rows.filter { $0.text("kind") == "real" }.count, "mock": rows.filter { $0.text("kind") == "mock" }.count]
    }

    // MARK: 导入真实面试

    /// 挂到哪：已结束的一场，或已有投递下补一轮。
    public enum Target: Equatable {
        case session(JSONValue)
        case application(JSONValue)
        public var label: String {
            switch self {
            case .session(let s): "\(s.text("title")) · \(MockHome.mmdd(s.text("at"))) · 已结束"
            case .application(let a): "\(a.text("company_name")) · \(a.text("job_title"))"
            }
        }
        public var company: String {
            switch self {
            case .session(let s): s.text("title")
            case .application(let a): a.text("company_name")
            }
        }
    }

    /// 默认选中点进来的那一场，否则最近结束的一场，再没有就第一条投递。
    public static func defaultTarget(_ targets: JSONValue, sessionID: String?) -> Target? {
        let sessions = targets["sessions"]?.items ?? []
        if let session = sessions.first(where: { $0.display("session_id") == sessionID }) ?? sessions.first { return .session(session) }
        return (targets["applications"]?.items.first).map { .application($0) }
    }

    /// 补一轮时默认的轮次：下一轮在一到三面之间就用它，否则三面。
    public static func defaultRound(_ application: JSONValue) -> String {
        let next = application["next_round"]?.integer ?? 0
        return (1...3).contains(next) ? "\(next)" : "3"
    }

    /// `POST /api/mock-interviews/imports` 的请求体；round 为 "1"–"3" 或 "hr"，day 为 yyyy-MM-dd。
    public static func importBody(_ target: Target, replace: Bool, round: String, day: String) -> JSONValue {
        switch target {
        case .session(let s):
            var fields: [String: JSONValue] = ["session_id": .string(s.display("session_id"))]
            if replace { fields["replace"] = .bool(true) }
            return .object(fields)
        case .application(let a):
            var fields: [String: JSONValue] = ["application_id": .string(a.display("application_id")), "occurred_on": .string(day)]
            if round == "hr" { fields["stage_type"] = .string("hr") } else { fields["stage_type"] = .string("interview"); fields["round_no"] = .number(Double(Int(round) ?? 1)) }
            return .object(fields)
        }
    }
}
