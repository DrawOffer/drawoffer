import Foundation

/// 模拟面试各页共用的几条规则（Web `v2/homeV3Model.ts`）：接下来要面的场次、场次怎么称呼、一题几分钟。白板上的内容见 `MockBoard`。
public enum MockHome {
    public static let minutesPerQuestion = 5
    public static let fullCount = 8
    public static let firstCount = 3

    // MARK: 场次

    /// 首页能选的一场：日程里还没开始的面试，或者不针对岗位的通用练习。
    public enum Target: Equatable, Sendable {
        case session(JSONValue, application: JSONValue?)
        case general
        public var session: JSONValue? { if case .session(let value, _) = self { return value }; return nil }
        public var application: JSONValue? { if case .session(_, let value) = self { return value }; return nil }
        public var id: String { session?.display("id") ?? "general" }
    }

    /// 还值得按它准备下一场面试的投递（Web `preparableApplication`）：进行中、没结束，也还没走到 Offer。
    public static func preparable(_ application: JSONValue) -> Bool {
        let stage = application["current_stage"]?.text("stage_type").nonEmptyValue ?? application.text("current_stage_type")
        let offer = application.text("offer_status")
        return application.text("status") == "active" && application.text("lifecycle_status") != "terminated" && (offer.isEmpty || offer == "none") && stage != "offer"
    }

    static func date(_ text: String) -> Date { CareerApplication.date(text) ?? .distantPast }

    /// 日程里接下来的面试（一面二面与 HR 面），已到 Offer 或已结束的岗位不推荐。
    public static func upcomingSessions(_ sessions: [JSONValue], applications: [JSONValue], now: Date) -> [JSONValue] {
        let live = Set(applications.filter(preparable).map { $0.display("id") })
        return sessions
            .filter { ["interview", "hr"].contains($0.text("stage_type")) && $0.text("status") == "scheduled" && date($0.text("end_at")) >= now && live.contains($0.display("application_id")) }
            .sorted { date($0.text("start_at")) < date($1.text("start_at")) }
    }

    public static func sessionTitle(_ session: JSONValue) -> String { session.text("company_name") + session.text("stage_label") }

    public static func mmdd(_ value: String, calendar: Calendar = Beijing.calendar) -> String {
        guard let date = CareerApplication.date(value) else { return "" }
        let parts = calendar.dateComponents([.month, .day], from: date)
        return String(format: "%02d-%02d", parts.month ?? 0, parts.day ?? 0)
    }

    public static func whenLabel(_ start: Date, now: Date, calendar: Calendar = Beijing.calendar) -> String {
        let diff = max(0, MockMap.dayDiff(now, start, calendar: calendar))
        return diff == 0 ? "今天" : diff == 1 ? "明天" : "\(diff) 天后"
    }

    /// 这条投递在这场之前最近的一场真实面试（上一轮）。
    public static func previousRound(_ records: [JSONValue], applicationID: String, before: Date) -> JSONValue? {
        records.filter { $0.text("kind") == "real" && $0.display("application_id") == applicationID && $0["unrecorded"]?.bool != true
            && $0.text("status") != "abandoned" && date($0.text("at")) < before }
            .sorted { $0.text("at") > $1.text("at") }.first
    }

    /// 换一场弹层里每一场下面那句：几天后 · 上一轮多少分 / 首次面试。
    public static func sessionLine(_ session: JSONValue, records: [JSONValue], now: Date, calendar: Calendar = Beijing.calendar) -> String {
        let start = date(session.text("start_at"))
        let when = MockMap.dayDiff(now, start, calendar: calendar) <= 7 ? whenLabel(start, now: now, calendar: calendar) : mmdd(session.text("start_at"), calendar: calendar)
        guard let previous = previousRound(records, applicationID: session.display("application_id"), before: start) else { return "\(when) · 首次面试" }
        return "\(when) · " + (previous["score"]?.numberValue.map { "上一轮 \(Int($0)) 分" } ?? "上一轮复盘中")
    }
}

/// 开始前确认弹窗（Web `v2/StartDialog.tsx`）：这一场练什么、几题几分钟、积分与 `practice_focus`。
public enum MockStart {
    public struct Item: Equatable, Hashable, Sendable {
        public var label: String
        public var question: String
        public var signals: [String]
        public var source: String?
        /// 为什么练这一题：retest 之前没答好、note 同岗位面经原题、asked 面试常考、required 岗位要求；服务端按它写这一题的来由
        public var basis: String?
        public init(label: String, question: String = "", signals: [String] = [], source: String? = nil, basis: String? = nil) {
            self.label = label; self.question = question; self.signals = signals; self.source = source; self.basis = basis
        }
    }

    public struct Experience: Equatable, Hashable, Sendable {
        public var ref: String
        public var label: String
        public var scope: String?
        public var hook: String?
        public var short: Bool
        public var origin: String?
        public init(ref: String, label: String, scope: String? = nil, hook: String? = nil, short: Bool = false, origin: String? = nil) {
            self.ref = ref; self.label = label; self.scope = scope; self.hook = hook; self.short = short; self.origin = origin
        }
    }

    /// 带来的题原来那场用的简历：默认用它；`fixed` 为有题挂在那份简历的经历上，不能换简历。
    public struct Source: Equatable, Hashable, Sendable {
        public var resumeID: String?
        public var fixed: Bool
        public init(resumeID: String? = nil, fixed: Bool = false) { self.resumeID = resumeID; self.fixed = fixed }
    }

    /// 这一场练什么：练这几处、练这一处、完整模拟、从复盘报告带来的几题、练经历，或照面经练一场
    /// （`ref` 是已发布面经的 ID，题、顺序和追问都照面经，题量由服务端按面经定，不含反问）。
    public enum Plan: Equatable, Hashable, Sendable {
        case set([Item], title: String?, resume: Source = .init())
        case single(Item, ref: String?, focusKind: String?, origin: String?, resume: Source = .init())
        case note(ref: String, label: String, count: Int)
        case full(count: Int?, title: String?)
        case practice([Item])
        case experience(Experience)
    }

    /// 一次最多练几题，和服务端 `practice_focus.items` 同一上限
    public static let practiceMax = 5
    public static let followUps = ["junior": 2, "intermediate": 2, "senior": 3]

    /// 练经历的题数由服务端定（`MockInterviewAPI.experienceQuestions`），这里给 0。
    public static func count(_ plan: Plan) -> Int {
        switch plan {
        case .set(let items, _, _), .practice(let items): items.count
        case .single: 1
        case .full(let count, _): count ?? MockHome.fullCount
        case .note(_, _, let count): count
        case .experience: 0
        }
    }

    public static func title(_ plan: Plan, hasSession: Bool) -> String {
        switch plan {
        case .set(let items, let title, _): title ?? "练这 \(items.count) 处"
        case .single(let item, _, _, _, _): item.label
        case .practice(let items): items.count > 1 ? "练这 \(items.count) 题" : items.first?.label ?? "练这一题"
        case .experience: "练这段经历"
        case .note: "照面经练一场"
        case .full(_, let title): title ?? (hasSession ? "完整模拟" : "通用练习")
        }
    }

    /// `counted`：练经历时题数读到了没有。
    public static func subtitle(_ plan: Plan, count: Int, counted: Bool = true) -> String {
        if case .experience(let experience) = plan { return [experience.label, counted ? "共 \(count) 题" : ""].filter { !$0.isEmpty }.joined(separator: " · ") }
        let minutes = count * MockHome.minutesPerQuestion
        switch plan {
        case .note: return "\(count) 题 · 约 \(minutes) 分钟 · 按原来的顺序提问"
        case .single: return "单题练习 · 约 \(minutes) 分钟"
        case .practice where count == 1: return "单题练习 · 约 \(minutes) 分钟"
        default: return "\(count) 题 · 约 \(minutes) 分钟"
        }
    }

    /// 范围下面的一句说明：问什么、怎么问；不写时长。
    public static func scopeNote(_ experience: Experience, scope: String, questions: MockExperienceQuestions?, failed: Bool = false) -> String {
        if failed { return "题数没有读取成功，请关闭后重新打开" }
        if scope == "packaged" { return questions.map { "只问新补上的 \($0.packaged) 处延伸点，沿着追问一轮轮往下问" } ?? "只问新补上的延伸点，沿着追问一轮轮往下问" }
        if experience.short { return "沿着追问一轮轮往下问" }
        return questions?.packaged == 0 ? "这段还没有延伸点，按整段经历从头问，沿着追问一轮轮往下问" : "从这段经历的开场介绍问起，延伸点和原有做法都会问到"
    }

    /// 积分：文字定价为主，语音另有定价时按语音；免费、按量计。
    public struct Cost: Equatable, Sendable { public var label: String; public var points: Double? }

    public static func cost(text: JSONValue?, voice: JSONValue?, count: Int) -> Cost? {
        func mode(_ price: JSONValue?) -> String { price?.text("priceMode").nonEmptyValue ?? price?.text("price_mode") ?? "" }
        func unit(_ price: JSONValue?) -> Double? {
            let value = price?["unitPoints"] ?? price?["unit_points"]
            return value?.numberValue ?? value?.stringValue.flatMap(Double.init)
        }
        if mode(text) == "free" { return Cost(label: "本次免费", points: 0) }
        if mode(text) == "usage" { return Cost(label: "按实际用量计积分", points: nil) }
        guard mode(text) == "fixed", let base = unit(text) else { return nil }
        if mode(voice) == "free" { return Cost(label: "本次免费", points: 0) }
        let per = mode(voice) == "fixed" ? unit(voice) ?? base : base
        let points = (per * Double(count) * 100).rounded() / 100
        return Cost(label: "消耗 \(number(points)) 积分", points: points)
    }

    public static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%g", (value * 100).rounded() / 100)
    }

    /// 创建时带的 `practice_focus`（完整模拟不带）。
    public static func practiceFocus(_ plan: Plan, scope: String) -> JSONValue? {
        func strings(_ values: [String]) -> JSONValue { .array(values.map { .string($0) }) }
        if case .note(let ref, let label, _) = plan {
            return .object(["kind": .string("note"), "ref": .string(ref), "label": .string(String(label.prefix(120))), "mode": .string("note")])
        }
        if case .experience(let experience) = plan {
            var fields: [String: JSONValue] = [
                "kind": .string("experience"), "ref": .string(experience.ref), "label": .string(String(experience.label.prefix(120))),
                "origin": .string(experience.origin ?? "settings"), "mode": .string("experience"), "scope": .string(scope),
            ]
            if let hook = experience.hook { fields["hook"] = .string(hook) }
            if experience.short { fields["short"] = .bool(true) }
            return .object(fields)
        }
        let items: [Item]
        var ref: String?, kind = "topic", origin: String?
        switch plan {
        case .set(let list, _, _), .practice(let list): items = list
        case .single(let item, let singleRef, let focusKind, let singleOrigin, _):
            items = [item]; ref = singleRef?.nonEmptyValue; kind = focusKind ?? "topic"; origin = singleOrigin
        default: return nil
        }
        guard let first = items.first else { return nil }
        var fields: [String: JSONValue] = [
            "kind": .string(kind), "ref": .string(ref ?? String("free:\(first.label)".prefix(128))), "label": .string(String(first.label.prefix(120))),
            "origin": .string(origin ?? "settings"), "mode": .string("single"),
            "items": .array(items.map { item in
                var row: [String: JSONValue] = ["label": .string(String(item.label.prefix(120))), "signals": strings(item.signals.prefix(5).map { $0 })]
                if !item.question.isEmpty { row["question"] = .string(String(item.question.prefix(500))) }
                if let basis = item.basis { row["basis"] = .string(basis) }
                if let source = item.source { row["source"] = .string(source) }
                return .object(row)
            }),
        ]
        if !first.question.isEmpty { fields["question"] = .string(String(first.question.prefix(500))) }
        return .object(fields)
    }
}
