import Foundation

/// 看板和列表的排序方式（Web `ApplicationSortMode`）。看板默认「最近修改」，列表默认「最近安排」，各记各的。
public enum CareerSort: String, Sendable { case recentUpdated, earliestAdded, upcoming }

/// 筛选菜单里的状态（Web `applicationFilterStatus`）：已结束的只在「全部状态」里出现。
public enum CareerStatusFilter: String, Sendable { case all, inProgress, completed }

/// 看板的一列。面试按阶段名分成多列（一面、二面…），其余阶段各一列。
public struct CareerBoardColumn: Identifiable, Sendable {
    public let id: String
    /// 阶段：pending / screening / assessment / written_test / interview / offer / ended。
    public let key: String
    public let label: String
    public var items: [CareerApplication]
    let round: Int?
}

/// 把卡片拖到某一列之后该做什么（Web `validateApplicationDrop`）。
public enum CareerDrop: Equatable, Sendable {
    case blocked(String)
    case terminate
    /// 待投递的先记录投递；`stage`、`label` 是预选的那一步。
    case apply(stage: String, label: String)
    case advance(stage: String, label: String)
}

/// 分组用的求职分类，空的不显示，未分类放最后。
public struct CareerLane: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let items: [CareerApplication]
}

/// 页头的四个数（Web `summarizeApplicationFunnel`）：已投递为基数，进过面试 / HR / Offer 算进面，到了 Offer 算拿到 Offer。
public struct CareerFunnel: Equatable, Sendable {
    public let applied, reached, offers: Int
    public init(_ applications: [CareerApplication]) {
        let submitted = applications.filter { $0.raw.text("phase") != "pending" }
        applied = submitted.count
        reached = submitted.filter { $0.raw["reached_interview"] == .bool(true) || ["interview", "hr", "offer"].contains($0.raw.text("current_stage_type")) }.count
        offers = submitted.filter { $0.raw.text("current_stage_type") == "offer" }.count
    }
    public var interviewRate: String? { Self.percent(reached, applied) }
    public var offerRate: String? { Self.percent(offers, reached) }
    private static func percent(_ part: Int, _ whole: Int) -> String? {
        whole > 0 ? "\(Int((Double(part) / Double(whole) * 100).rounded()))%" : nil
    }
}

extension CareerBoard {
    static let fallbackInterview = "面试中"
    private static let fixedColumns = [("pending", "待投递"), ("screening", "筛选中"), ("assessment", "测评"), ("written_test", "笔试"),
                                       ("interview", fallbackInterview), ("offer", "Offer"), ("ended", "已结束")]

    // MARK: 列

    private static func interviewLabel(_ raw: JSONValue) -> String {
        let label = raw.text("current_stage_label").trimmingCharacters(in: .whitespaces)
        return label.isEmpty ? fallbackInterview : label
    }

    public static func columnID(_ raw: JSONValue) -> String {
        let key = projection(raw).column
        return key == "interview" ? "interview:" + interviewLabel(raw) : key
    }

    /// 从「一面 / 二面 / 第 3 面 / 第 4 轮」推出轮次；认不出时返回 nil（Web `inferInterviewRoundNo`）。
    static func round(from label: String) -> Int? {
        let text = label.trimmingCharacters(in: .whitespaces)
        if let match = text.firstMatch(of: /(\d+)\s*(?:轮|面)/), let value = Int(match.1) { return value > 0 ? value : nil }
        guard let match = text.firstMatch(of: /^(?:第\s*)?([零〇一二两三四五六七八九]+)\s*(?:面|轮)/) else { return nil }
        let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let value = match.1.reduce(0) { $0 * 10 + (digits[$1] ?? 0) }
        return value > 0 ? value : nil
    }

    /// 轮次先看阶段名，名字看不出（「终面」）才用记录里的轮次号：旧数据有名字是「二面」、轮次号却是 1 的。
    private static func round(_ raw: JSONValue) -> Int? {
        round(from: interviewLabel(raw)) ?? raw["current_round_no"].map(\.integer).flatMap { $0 > 0 ? $0 : nil }
    }

    /// 所有列，卡片保持传入的顺序。面试列按轮次从早到晚，认不出轮次的排在后面。
    public static func columns(_ applications: [CareerApplication]) -> [CareerBoardColumn] {
        var byKey: [String: [CareerApplication]] = [:], rounds: [CareerBoardColumn] = []
        for item in applications {
            let key = projection(item.raw).column
            guard key == "interview" else { byKey[key, default: []].append(item); continue }
            let label = interviewLabel(item.raw), number = round(item.raw)
            if let index = rounds.firstIndex(where: { $0.label == label }) {
                let known = rounds[index]
                rounds[index] = .init(id: known.id, key: key, label: label, items: known.items + [item], round: [known.round, number].compactMap { $0 }.min())
            } else { rounds.append(.init(id: "interview:" + label, key: key, label: label, items: [item], round: number)) }
        }
        let ordered = rounds.enumerated().sorted { ($0.element.round ?? .max, $0.offset) < ($1.element.round ?? .max, $1.offset) }.map(\.element)
        return fixedColumns.flatMap { key, label in
            guard key == "interview" else { return [CareerBoardColumn(id: key, key: key, label: label, items: byKey[key] ?? [], round: nil)] }
            return ordered.isEmpty ? [CareerBoardColumn(id: "interview:" + label, key: key, label: label, items: [], round: nil)] : ordered
        }
    }

    /// 套用用户拖出来的列顺序；后来才出现的列插回它默认的前一列后面。
    public static func arranged(_ columns: [CareerBoardColumn], order: [String]) -> [CareerBoardColumn] {
        let available = columns.map(\.id)
        var ids = order.filter(available.contains)
        for (index, id) in available.enumerated() where !ids.contains(id) {
            let previous = available[..<index].last { ids.contains($0) }
            ids.insert(id, at: previous.flatMap(ids.firstIndex(of:)).map { $0 + 1 } ?? 0)
        }
        return ids.compactMap { id in columns.first { $0.id == id } }
    }

    /// 把一列移到另一列的前面或后面，返回新的顺序。
    public static func moving(_ source: String, to target: String, after: Bool, in ids: [String]) -> [String] {
        guard source != target, ids.contains(source) else { return ids }
        var result = ids.filter { $0 != source }
        guard let index = result.firstIndex(of: target) else { return ids }
        result.insert(source, at: index + (after ? 1 : 0))
        return result
    }

    public static func lanes(_ applications: [CareerApplication]) -> [CareerLane] {
        let known = [("internship", "实习"), ("campus", "校招"), ("full_time", "正式")]
        let grouped = Dictionary(grouping: applications) { item in known.contains { $0.0 == item.category } ? item.category : "" }
        return (known + [("", "未分类")]).compactMap { key, label in grouped[key].map { CareerLane(id: key, label: label, items: $0) } }
    }

    // MARK: 排序、筛选、搜索

    public static func sorted(_ applications: [CareerApplication], by mode: CareerSort) -> [CareerApplication] {
        // 比较器会被调用几千次，时间先各取一次。
        struct Keyed { let item: CareerApplication; let created, updated, start: Date? }
        func order(_ left: Date?, _ right: Date?, ascending: Bool) -> Bool? {
            guard left != right else { return nil }
            guard let left, let right else { return left != nil }
            return ascending ? left < right : left > right
        }
        let keyed = applications.map { item in
            let created = CareerApplication.date(item.raw.text("created_at"))
            return Keyed(item: item, created: created, updated: mode == .earliestAdded ? nil : CareerApplication.date(item.raw.text("updated_at")) ?? created,
                         start: mode == .upcoming ? CareerApplication.date(item.raw.text("next_session_start_at")) : nil)
        }
        return keyed.sorted {
            order($0.start, $1.start, ascending: true) ?? order($0.updated, $1.updated, ascending: false)
                ?? order($0.created, $1.created, ascending: true) ?? earlier($0.item.id, $1.item.id)
        }.map(\.item)
    }

    /// 编号是十进制长整数：先比位数再比大小。
    private static func earlier(_ left: String, _ right: String) -> Bool {
        let numeric = [left, right].allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }
        return numeric && left.count != right.count ? left.count < right.count : left < right
    }

    public static func matches(_ item: CareerApplication, status: CareerStatusFilter) -> Bool {
        if status == .all { return true }
        let column = projection(item.raw).column
        if column == "ended" { return false }
        return (item.completedSchedule != nil && scheduled.contains(column)) == (status == .completed)
    }

    /// 搜索公司、岗位和进度文字。
    public static func matches(_ item: CareerApplication, query: String, now: Date = Date()) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return needle.isEmpty || (item.company + item.title + progressLabel(item.raw, completed: false, now: now) + projection(item.raw).statusLabel)
            .localizedCaseInsensitiveContains(needle)
    }

    /// 列表「当前进度」一格：有图标了，只写阶段名；待投递和已结束写状态。
    public static func listProgress(_ raw: JSONValue) -> String {
        let value = projection(raw)
        switch value.column {
        case "pending", "ended": return value.statusLabel
        case "offer": return "Offer · " + value.statusLabel
        default: return value.stageLabel
        }
    }

    // MARK: 拖动

    private static let stageOrder = ["screening", "assessment", "written_test", "ai_interview", "interview", "offer"]

    /// 只能往后走：筛选 → 测评 → 笔试 → 面试（多轮）→ Offer，中间可以跳过；面试之间允许再加一场笔试。
    public static func drop(_ item: CareerApplication, on target: CareerBoardColumn, columns: [CareerBoardColumn]) -> CareerDrop {
        let source = projection(item.raw).column
        if item.raw.text("status") != "active" { return .blocked("该求职流程已经结束，不能拖入其他状态栏。") }
        if target.key == "ended" { return .terminate }
        if source == "offer" { return .blocked("该求职流程已经进入 Offer 阶段，只能拖到「已结束」。") }
        let round = target.label == fallbackInterview ? "" : target.label
        if source == "pending" {
            switch target.key {
            case "pending": return .blocked("该记录已经位于待投递。")
            case "offer": return .blocked("先记录投递，再记录 Offer。")
            case "interview": return .apply(stage: "interview", label: round)
            default: return .apply(stage: target.key, label: target.label)
            }
        }
        let rank = { (key: String) in stageOrder.firstIndex(of: key) ?? 0 }
        switch target.key {
        case "assessment", "written_test":
            if rank(target.key) > rank(source) || (target.key == "written_test" && source == "interview") { return .advance(stage: target.key, label: target.label) }
            return .blocked("当前已经在\(fixedColumns.first { $0.0 == source }?.1 ?? "当前阶段")，不能退回\(target.label)。")
        case "offer": return .advance(stage: "offer", label: "Offer")
        case "interview":
            guard source == "interview" else { return .advance(stage: "interview", label: round) }
            let sourceID = columnID(item.raw), current = Self.round(item.raw), next = Self.round(from: target.label) ?? target.round
            let position = { (id: String) in columns.firstIndex { $0.id == id } ?? -1 }
            let later: Bool = switch (current, next) {
            case let (current?, next?): next > current
            case (nil, _?): false
            default: position(target.id) > position(sourceID)
            }
            return later && target.id != sourceID ? .advance(stage: "interview", label: round) : .blocked("不能拖回当前或更早的面试阶段。")
        default: return .blocked("只能拖动到后续的测评、笔试、面试或 Offer 阶段。")
        }
    }
}
