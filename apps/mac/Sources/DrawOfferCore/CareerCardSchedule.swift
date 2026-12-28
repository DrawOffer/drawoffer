import Foundation

/// 看板卡片底部、列表「最近安排」那一行：阶段（可选）+ 时间 + 相对时间。每一列只写下一步要关心的那个时间。
/// 对应 Web `ApplicationsBoard.tsx` 的 `applicationCardSchedule`，日期一律按北京时间。
public struct CareerCardSchedule: Equatable, Sendable {
    /// near：不到一天，相对时间用阶段色；muted：还没有确定的安排；ended：已结束，整张卡变淡。
    public enum Tone: Sendable { case normal, muted, near, ended }
    public let stage: String?
    public let time: String
    public let relative: String?
    public let tone: Tone

    init(stage: String? = nil, _ time: String, _ relative: String? = nil, _ tone: Tone = .normal) {
        self.stage = stage; self.time = time; self.relative = relative; self.tone = tone
    }

    /// 阶段和时间连成一句，列表用。
    public var text: String { [stage ?? "", time].filter { !$0.isEmpty }.joined(separator: " ") }
}

extension CareerBoard {
    /// `completed`：当前阶段那一场已经标成完成。
    public static func cardSchedule(_ raw: JSONValue, completed: Bool = false, now: Date = Date()) -> CareerCardSchedule {
        let column = projection(raw).column
        func date(_ field: String) -> Date? { CareerApplication.date(raw.text(field)) }
        switch column {
        case "pending":
            return .init(date("created_at").map { monthDay($0) + " 加入" } ?? "加入时间未知", "还没投递", .muted)
        case "screening":
            let applied = date("applied_at")
            return .init(applied.map { monthDay($0) + " 投递" } ?? "投递时间未记", applied.flatMap { waited(since: $0, now: now) }, .muted)
        case "assessment", "written_test":
            if completed { return .init("已完成 · 等结果") }
            guard let deadline = date("next_session_end_at") ?? date("next_session_start_at") else {
                return .init("还没记\(column == "assessment" ? "测评" : "笔试")时间", nil, .muted)
            }
            if deadline <= now { return .init(monthDay(deadline) + " 截止 · 等结果", waited(since: deadline, now: now)) }
            return .init("\(monthDay(deadline)) \(clock(deadline)) 前", remaining(from: now, to: deadline), near(deadline, now) ? .near : .normal)
        case "interview":
            guard let start = date("next_session_start_at") else {
                return raw.text("stage_state") == "awaiting_result" || completed ? .init("面完 · 等结果") : .init("还没约时间", nil, .muted)
            }
            let end = date("next_session_end_at") ?? start
            if completed || end <= now { return .init(monthDay(end) + " 面完 · 等结果", waited(since: end, now: now)) }
            let day = Beijing.calendar.isDate(start, inSameDayAs: now)
                ? "今天 " + clock(start) : "\(monthDay(start)) \(weekday(start)) \(clock(start))"
            let mode = ["video": " · 线上", "onsite": " · 现场", "phone": " · 电话"][raw.text("next_session_mode")] ?? ""
            let relative = start <= now ? "进行中" : near(start, now) ? hoursLeft(from: now, to: start) : "\(days(from: now, to: start)) 天后"
            return .init(day + mode, relative, near(start, now) ? .near : .normal)
        case "offer":
            if raw.text("offer_status") == "accepted" {
                return .init(stage: "已接受", dateOnly(raw.text("offer_start_on")).map { monthDay($0) + " 入职" } ?? "入职时间未定")
            }
            if stableType(raw) == "oc" { return .init(stage: "口头意向", "等正式 Offer") }
            guard let due = dateOnly(raw.text("offer_reply_due_on")) else { return .init(stage: "待回复", "还没记答复期限") }
            let left = days(from: now, to: due)
            return .init(stage: "待回复", monthDay(due) + " 前答复", left > 0 ? "还有 \(left) 天" : left == 0 ? "今天截止" : "已过期", left <= 1 ? .near : .normal)
        default:
            return .init(stage: endedLabel(raw), (date("terminated_at") ?? date("updated_at")).map(monthDay) ?? "", nil, .ended)
        }
    }

    private static func endedLabel(_ raw: JSONValue) -> String {
        let reason = raw.text("termination_reason"), status = raw.text("status")
        if reason == "company_rejected" || status == "rejected" { return "未通过" }
        if reason == "user_withdrew" || reason == "offer_declined" || status == "withdrawn" || raw.text("offer_status") == "declined" { return "已放弃" }
        return "已结束"
    }

    private static func near(_ date: Date, _ now: Date) -> Bool { date.timeIntervalSince(now) < 86400 }
    private static func monthDay(_ date: Date) -> String {
        CareerFormat.two(Beijing.calendar.component(.month, from: date)) + "-" + CareerFormat.two(Beijing.calendar.component(.day, from: date))
    }
    private static func clock(_ date: Date) -> String {
        CareerFormat.two(Beijing.calendar.component(.hour, from: date)) + ":" + CareerFormat.two(Beijing.calendar.component(.minute, from: date))
    }
    private static func weekday(_ date: Date) -> String {
        ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][Beijing.calendar.component(.weekday, from: date) - 1]
    }
    /// 隔了几个自然日：周一晚上到周三早上算 2 天。
    private static func days(from: Date, to: Date) -> Int {
        let calendar = Beijing.calendar
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }
    private static func waited(since date: Date, now: Date) -> String? {
        let count = days(from: date, to: now)
        return count >= 1 ? "等了 \(count) 天" : nil
    }
    private static func hoursLeft(from: Date, to: Date) -> String { "还有 \(max(1, Int((to.timeIntervalSince(from) / 3600).rounded(.up)))) 小时" }
    private static func remaining(from: Date, to: Date) -> String {
        near(to, from) ? hoursLeft(from: from, to: to) : "还有 \(days(from: from, to: to)) 天"
    }
    /// 只有日期的字段（答复期限、入职日），按北京时间那一天的零点。
    private static func dateOnly(_ text: String) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Beijing.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
