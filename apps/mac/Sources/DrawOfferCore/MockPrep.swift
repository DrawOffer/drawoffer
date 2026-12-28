import Foundation

/// 准备题目的数据部分（Web `v2/prepPlan.ts`）：把备选考点（`prep_pool`）和选题结果（`prep`）整理成画面要用的考点、来源、步骤和时刻。
/// 画面怎么动在 `MockPrepScene`。
public enum MockPrep {
    public enum Kind: String, CaseIterable, Sendable {
        /// 顺序就是图例的顺序
        case practice, new, job, note, basics, resume, competency
        public var label: String {
            switch self {
            case .practice: "历史练习"
            case .new: "尚未练习"
            case .job: "岗位要求"
            case .note: "面经题目"
            case .basics: "方向高频考点"
            case .resume: "简历经历"
            case .competency: "综合素质"
            }
        }
    }
    public struct Pick: Equatable, Sendable { public var name: String; public var kind: Kind; public var why: String }
    public struct Word: Equatable, Sendable {
        public var name: String; public var kind: Kind; public var held: Bool
        public init(name: String, kind: Kind, held: Bool = false) { self.name = name; self.kind = kind; self.held = held }
    }
    public struct Heading: Equatable, Sendable { public var at: Double; public var title: String; public var desc: String }

    private static let whyText = [
        "missed": "上次回答未达标", "borderline": "上次回答刚达标", "review": "较长时间未复习", "unsure": "掌握情况有待确认", "practised": "继续巩固",
        "new": "尚未练习", "focus": "本次指定练习", "gap": "岗位要求，简历未体现", "required": "岗位要求", "common": "方向高频考点",
        "resume": "简历经历", "competency": "综合素质", "note": "面经题目",
    ]
    /// 旧的准备数据没有 kind 和 why：按 tag 推
    private static let fromTag: [String: (Kind, String)] = [
        "retest": (.practice, "missed"), "probe": (.practice, "unsure"), "practice": (.practice, "practised"), "focus": (.practice, "focus"),
        "job": (.job, "required"), "basics": (.basics, "common"), "resume": (.resume, "resume"), "competency": (.competency, "competency"),
    ]

    public static func prep(_ detail: JSONValue) -> JSONValue? { detail["prep"].flatMap { $0 == .null ? nil : $0 } }

    public static func picks(_ prep: JSONValue?) -> [Pick] {
        (prep?["picks"]?.items ?? []).map { pick in
            let (kind, why) = fromTag[pick.text("tag")] ?? (.basics, "common")
            return Pick(name: pick.text("topic"), kind: Kind(rawValue: pick.text("kind")) ?? kind, why: whyText[pick.text("why")] ?? whyText[why] ?? "")
        }
    }

    /// 云里的考点。旧后端没有备选考点：选题结果带的“比较过但没选中”的名字顶上。
    public static func words(_ detail: JSONValue) -> [Word] {
        let pool = detail["prep_pool"]?.items ?? []
        if !pool.isEmpty { return pool.map { Word(name: $0.text("name"), kind: Kind(rawValue: $0.text("kind")) ?? .basics, held: $0["held"]?.bool == true) } }
        return (prep(detail)?["candidates"]?.items ?? []).compactMap { $0.stringValue?.nonEmptyValue.map { Word(name: $0, kind: .basics) } }
    }

    /// 备选考点和选中的考点是不是同一个：选中的名字前面可能带着技术名（“Redis 持久化”和“持久化”）。
    public static func samePoint(_ a: String, _ b: String) -> Bool { a == b || a.hasSuffix(" \(b)") || b.hasSuffix(" \(a)") }

    /// 取考点最短停留
    static let gather = 2.8
    /// 选题结果没回来时停在这里等
    static let firstGate = 2.4
    /// 考点一个接一个变成题目的间隔
    static let gap = 0.45
    /// 画面上最多放这么多个考点；面经练习可能更多，多出来的只计入总数
    static let shown = 10

    /// 每一步从第几秒开始；没有这一步时为无穷大。
    public struct Plan: Equatable, Sendable {
        public var picks: [Pick]
        /// 这一场全部考点，图例按它计数
        public var all: [Pick]
        public var days: Int?
        public var near: Bool
        /// 每个考点展开成标签的时刻
        public var hot: [Double]
        /// 每个考点计入图例的时刻
        public var landAt: [Double]
        public var kinds: [Kind]
        public var headings: [Heading]
        public var past, daysAt, list, write, eat, gate, review, out, done, device: Double
    }

    /// 选题结果还没到时没有编排。
    public static func plan(_ detail: JSONValue) -> Plan? {
        guard let prep = prep(detail) else { return nil }
        let all = picks(prep), picks = Array(all.prefix(shown)), n = picks.count
        guard n > 0 else { return nil }
        // 题目由用户或复盘指定（接着练、只练这一题、练经历、面经原题）：没有按练习记录和面试时间挑选这回事
        let mode = detail["practice_focus"]?.text("mode") ?? ""
        let given = !mode.isEmpty && mode != "full"
        func has(_ kind: Kind) -> Bool { all.contains { $0.kind == kind } }
        let hasPast = !given && has(.practice) && words(detail).contains { $0.kind == .practice }
        // 只有出题策略接管、并且这场约了时间，才说按面试时间安排
        let strategy = prep.text("strategy"), left = prep["days_left"].flatMap { $0 == .null ? nil : $0.integer } ?? 0
        let days: Int? = !given && !strategy.isEmpty && strategy != "none" && left > 0 ? left : nil
        let near = strategy != "far"

        var clock = gather
        func step(_ length: Double) -> Double { defer { clock += length }; return clock }
        let past = hasPast ? step(3.2) : .infinity
        let daysAt = days != nil ? step(3) : .infinity
        let list = step(3.2)
        let write = step(max(3, 1.4 + Double(n) * gap))
        let review = step(1.9)
        let done = step(1.9)
        let eat = write + 0.8

        var headings = [Heading(at: 0, title: "正在梳理考察范围", desc: "")]
        if hasPast { headings.append(.init(at: past, title: "正在分析历史练习", desc: "优先考察掌握不足的考点，已掌握的考点降低优先级")) }
        if let days {
            headings.append(.init(at: daysAt, title: "正在结合面试时间",
                                  desc: "距离\(detail.text("stage_label").nonEmptyValue ?? "面试") \(days) 天，\(near || !has(.new) ? "优先安排对结果影响较大的考点" : "适当增加尚未练习的考点")"))
        }
        headings += [
            .init(at: list, title: "已确定 \(all.count) 个考点", desc: ""),
            .init(at: write, title: "正在生成面试题", desc: "题目内容将在面试中呈现"),
            .init(at: review, title: "正在审核题目", desc: "考点准确、岗位相关、难度适中、内容无重复"),
            .init(at: done, title: "面试题已准备完成", desc: "共 \(all.count) 道题"),
        ]

        // 历史练习与面试时间各自逐个选出，其余在确定时补齐
        var inPast = 0.0, inDays = 0.0, inList = 0.0
        let hot = picks.map { pick -> Double in
            if pick.kind == .practice && hasPast { defer { inPast += 1 }; return past + 0.65 + inPast * 0.34 }
            if days != nil && pick.kind == (near ? .job : .new) { defer { inDays += 1 }; return daysAt + 1.25 + inDays * 0.34 }
            defer { inList += 1 }
            return list + 0.05 + inList * 0.09
        }
        let kinds = Kind.allCases.filter(has)
        let order = kinds.flatMap { kind in all.indices.filter { all[$0].kind == kind } }
        let landAt = all.indices.map { index in list + 0.55 + Double(order.firstIndex(of: index) ?? 0) * 1.04 / Double(max(8, all.count)) }
        return Plan(picks: picks, all: all, days: days, near: near, hot: hot, landAt: landAt, kinds: kinds, headings: headings, past: past, daysAt: daysAt, list: list, write: write,
                    eat: eat, gate: eat + max(0, Double(n) - 2.5) * gap, review: review, out: review + 0.6, done: done, device: clock + 0.25)
    }

    /// 至少答过一题（不算开场自我介绍）才有复盘（Web `hasAnswers`）。
    public static func hasAnswers(_ detail: JSONValue) -> Bool {
        if case .array(let items)? = detail["report"]?["questions"] {
            return items.isEmpty || items.contains { $0["is_intro"]?.bool != true && $0["skipped"]?.bool != true }
        }
        let intro = detail["has_intro"]?.bool == true
        return (detail["questions"]?.items ?? []).contains { $0.text("answer_status") == "answered" && !(intro && $0["plan_index"]?.integer == 0) }
    }
}
