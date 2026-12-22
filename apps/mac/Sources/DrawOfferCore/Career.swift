import Foundation

extension JSONValue {
    public var items: [JSONValue] { if case .array(let items) = self { return items }; return [] }
    public var integer: Int { if case .number(let value) = self { return Int(value) }; return 0 }
    public func text(_ field: String) -> String { self[field]?.stringValue ?? "" }
}

public struct CareerApplication: Identifiable, Sendable {
    public let raw: JSONValue
    public let completedSchedule: Date?
    public init(_ raw: JSONValue, completedSchedule: Date? = nil) { self.raw = raw; self.completedSchedule = completedSchedule }
    public func includingSessions(_ sessions: [JSONValue]) -> CareerApplication {
        let stageID = raw["current_stage"]?.text("id") ?? ""
        guard !stageID.isEmpty else { return self }
        let latest = sessions.filter { $0.text("application_id") == id && $0.text("application_stage_id") == stageID && $0.text("status") != "cancelled" }
            .max { (Self.date($0.text("start_at")) ?? .distantPast) < (Self.date($1.text("start_at")) ?? .distantPast) }
        return CareerApplication(raw, completedSchedule: latest?.text("status") == "completed" ? Self.date(latest?.text("start_at") ?? "") : nil)
    }
    public var id: String { raw.text("id") }
    public var company: String { raw.text("company_name_snapshot") }
    public var title: String { raw.text("job_title_snapshot") }
    public var lockVersion: Int { raw["lock_version"]?.integer ?? 0 }
    public var ended: Bool { raw.text("lifecycle_status") == "terminated" || !["", "active"].contains(raw.text("status")) }
    public var logoRequest: (path: String, revision: String)? {
        guard let url = URLComponents(string: raw.text("company_logo_url")), url.scheme == nil, url.host == nil, url.fragment == nil,
              DesktopRoutes.match(path: url.path, method: "GET")?.template == "/api/job-descriptions/{id}/logo",
              url.queryItems?.count == 1, let query = url.queryItems?.first, query.name == "v", let revision = query.value,
              revision.count == 64, revision.allSatisfy({ ("0"..."9").contains(String($0)) || ("a"..."f").contains(String($0)) }) else { return nil }
        return (url.path, revision)
    }
    public var category: String { raw["job_snapshot"]?.text("employment_type") ?? "" }
    public var categoryLabel: String { ["internship": "实习", "campus": "校招", "full_time": "正式"][category] ?? "未分类" }
    public var stage: String {
        if ended { return "ended" }
        if raw.text("phase") == "pending" || (raw.text("phase").isEmpty && raw.text("applied_at").isEmpty && (raw["current_stage"] == nil || raw["current_stage"] == .null) && raw.text("current_stage_type") == "screening") { return "pending" }
        let value = (raw["current_stage"]?.text("stage_type") ?? "").nonempty(raw.text("current_stage_type"))
        if value == "hr" { return "interview" }
        if value == "oc" { return "offer" }
        if value == "screening" {
            if raw.text("current_stage_label").contains("笔试") { return "written_test" }
            if raw.text("current_stage_label").contains("测评") { return "assessment" }
        }
        return CareerStage.keys.contains(value) ? value : "screening"
    }
    public var stageLabel: String { if stage == "offer" && raw.text("offer_status") == "none" { return "OC" }; return ["interview", "ai_interview"].contains(stage) ? (raw["current_stage"]?.text("stage_label") ?? "").nonempty(raw.text("current_stage_label")).nonempty(CareerStage.label(stage)) : CareerStage.label(stage) }
    /// Board column. An accepted Offer stays in the Offer column like Web, although the flow has ended.
    public var column: String {
        if raw.text("status") == "closed" && raw.text("offer_status") == "accepted" { return "offer" }
        return ["interview", "ai_interview"].contains(stage) ? "interview:\(stageLabel)" : stage
    }
    public var statusLabel: String {
        if raw.text("offer_status") == "accepted" { return "已接受 Offer" }; if raw.text("offer_status") == "declined" { return "已婉拒 Offer" }
        if stage == "pending" { return "等待确认投递" }
        if ended { return "结束阶段：" + raw.text("current_stage_label").nonempty(CareerStage.label(raw.text("current_stage_type"))) }
        if raw.text("stage_state") == "completed" || completedSchedule != nil { return "已完成" }
        if stage == "offer" { return raw.text("offer_status") == "none" ? "OC 口头意向" : "已收到 Offer" }
        if raw.text("stage_state") == "awaiting_schedule" { return "等待安排" }
        if raw.text("stage_state") == "awaiting_result" { return "等待结果" }
        if raw.text("stage_state") == "scheduled" { return "已安排" }
        return stageLabel
    }
    public var movable: Bool { !ended && stage != "offer" }
    public var scheduleDate: Date? { guard ["assessment", "written_test", "ai_interview", "interview"].contains(stage) else { return nil }; return Self.date(raw.text("next_session_start_at")) }
    public static func date(_ text: String) -> Date? {
        // 不带时区的时间（如 `2026-10-31T06:28:41.227684`）按本地时间读，与浏览器 `new Date()` 一致。
        ISOTime.parse(text, zoneless: .current)
    }
}

public enum CareerStage {
    public static let keys = ["pending", "screening", "assessment", "written_test", "ai_interview", "interview", "offer", "ended"]
    public static func nextStages(_ item: CareerApplication?) -> [String] {
        let candidates = keys.filter { !["pending", "ended"].contains($0) }
        guard let item else { return candidates }
        let rank = keys.firstIndex(of: item.stage) ?? 0
        return candidates.filter { $0 == "interview" ? rank <= (keys.firstIndex(of: $0) ?? 0) : rank < (keys.firstIndex(of: $0) ?? 0) }
    }
    public static func canAdvance(_ item: CareerApplication, to column: String, stage: String? = nil) -> Bool {
        let target = stage ?? (column.hasPrefix("interview:") ? "interview" : column)
        guard item.movable, item.column != column, target != "pending" else { return false }
        return target == "ended" || (keys.firstIndex(of: target) ?? -1) >= (keys.firstIndex(of: item.stage) ?? Int.max)
    }
    public static func label(_ key: String) -> String { ["pending": "待投递", "screening": "筛选中", "assessment": "测评", "written_test": "笔试", "ai_interview": "AI 面试", "interview": "面试中", "offer": "Offer", "ended": "已结束"][key] ?? key }
    public static func columns(_ applications: [CareerApplication]) -> [String] {
        let rounds = Dictionary(grouping: applications.filter { ["interview", "ai_interview"].contains($0.stage) }, by: \.column)
        let ordered = rounds.keys.sorted {
            let left = rounds[$0]?.compactMap { $0.raw["current_round_no"]?.integer }.filter { $0 > 0 }.min() ?? Int.max
            let right = rounds[$1]?.compactMap { $0.raw["current_round_no"]?.integer }.filter { $0 > 0 }.min() ?? Int.max
            return left == right ? $0 < $1 : left < right
        }
        return keys.filter { $0 != "ai_interview" }.flatMap { $0 == "interview" ? (ordered.isEmpty ? ["interview:面试中"] : ordered) : [$0] }
    }
    public static func sorted(_ applications: [CareerApplication], earliest: Bool) -> [CareerApplication] {
        // 比较器会被调用几千次，时间先各取一次。
        struct Keyed { let item: CareerApplication; let id: String; let schedule, completed: Date?; let created: Date }
        return applications.map {
            Keyed(item: $0, id: $0.id, schedule: earliest ? nil : $0.scheduleDate, completed: earliest ? nil : $0.completedSchedule,
                  created: CareerApplication.date($0.raw.text("created_at")) ?? .distantFuture)
        }.sorted { left, right in
            if left.schedule != right.schedule {
                guard let l = left.schedule, let r = right.schedule else { return left.schedule != nil }
                return l < r
            }
            if left.completed != right.completed {
                guard let l = left.completed, let r = right.completed else { return left.completed != nil }
                return l > r
            }
            return left.created == right.created ? left.id.localizedStandardCompare(right.id) == .orderedAscending : left.created < right.created
        }.map(\.item)
    }
}

private extension String { func nonempty(_ fallback: String) -> String { isEmpty ? fallback : self } }

/// V4 fields that the shared schema keeps in notes. Preserve all unrelated lines.
public enum CareerNotes {
    public static let fields = ["投递渠道", "口头薪酬", "收到日期", "回复截止", "薪酬说明", "预计入职", "试用期", "Offer 材料"]
    public static func value(_ field: String, in notes: String) -> String {
        notes.components(separatedBy: "\n").first(where: { $0.hasPrefix(field + "：") }).map { String($0.dropFirst(field.count + 1)) } ?? ""
    }
    public static func merging(_ values: [String: String], into notes: String) -> String {
        let keys = Set(values.keys.filter { fields.contains($0) })
        var lines = notes.components(separatedBy: "\n").filter { line in !keys.contains(where: { line.hasPrefix($0 + "：") }) }
        for key in fields where keys.contains(key) { if let value = values[key], !value.isEmpty { lines.append(key + "：" + value.replacingOccurrences(of: "\n", with: " ")) } }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }
}
