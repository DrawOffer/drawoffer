import Foundation

/// 模拟面试首页白板上的三栏（Web `v2/room/board.ts`）：没有答好的题、面经、简历经历。每一条带着面试官问的那句话、
/// 按钮开始哪一场、求职者那边引的那段话。只用接口给的内容，由规则得出，不调模型。
public struct MockBoard: Equatable, Sendable {
    public enum Tab: String, CaseIterable, Sendable {
        case missed, notes, experiences
        public var label: String { switch self { case .missed: "没有答好的题"; case .notes: "面经"; case .experiences: "简历经历" } }
    }
    public enum Status: Sendable { case held, partial, weak, none }
    public enum Mark: Equatable, Sendable { case status(Status), company(String, logo: String?) }
    public struct Action: Equatable, Sendable {
        public let label: String
        public let hint: String
        public let plan: MockStart.Plan
    }
    /// 说话气泡里的链接去哪。
    public enum Link: Equatable, Sendable { case mock(String), real(String, application: String?), note(String), resume(String) }
    /// 求职者那边：引一段话，或者只说一句。`missing` 是话里没说到的那几个字，下面画波浪线。
    public struct Said: Equatable, Sendable {
        /// 引一段话时上面那行小字；只说一句时为空
        public var title: String?
        public var text: String
        public var missing: String?
        public var foot: String?
        public var linkLabel: String
        public var link: Link
    }
    public struct Row: Equatable, Sendable, Identifiable {
        public let key: String
        public let name: String
        /// 右边那句：哪一场、几题、有没有被问过
        public let note: String
        public let mark: Mark
        /// 面试官说的：上面一行来由，下面的问题
        public let from: String
        public let ask: String
        public let start: Action
        /// 只练这道题
        public var single: MockStart.Plan?
        public var resumeID: String?
        public let said: Said
        public var id: String { key }
    }

    public var missed: [Row] = []
    public var notes: [Row] = []
    public var experiences: [Row] = []
    /// 一起练：一次只练同一份简历上的题
    public var together: (count: Int, plan: MockStart.Plan)?

    public static func == (a: MockBoard, b: MockBoard) -> Bool { a.missed == b.missed && a.notes == b.notes && a.experiences == b.experiences && a.together?.plan == b.together?.plan }

    public func rows(_ tab: Tab) -> [Row] { switch tab { case .missed: missed; case .notes: notes; case .experiences: experiences } }

    /// 进来先看哪一栏：还没练过看简历经历，否则第一个有内容的。
    public func opening(first: Bool) -> Tab { first ? .experiences : [.missed, .experiences, .notes].first { !rows($0).isEmpty } ?? .missed }

    public init(overview: JSONValue, data: MockBoardData) {
        let topics = overview["open_topics"]?.items ?? []
        missed = topics.prefix(MockStart.practiceMax).map { Self.missedRow($0, overview: overview) }
        notes = data.notes.map(Self.noteRow)
        experiences = data.experiences.map(Self.experienceRow)
        together = Self.together(topics)
    }

    // MARK: 称呼

    /// 名称后面留的空格，两边都是中文时去掉。
    public static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: #"([\u4e00-\u9fa5）」])\s+(?=[\u4e00-\u9fa5（「])"#, with: "$1", options: .regularExpression)
    }
    static func day(_ value: String) -> String {
        guard let date = CareerApplication.date(value) else { return "" }
        let parts = Beijing.calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0) 月 \(parts.day ?? 0) 日"
    }
    private struct Session { var kind: String, id: String, title: String, date: String, application: String? }
    private static func session(_ json: JSONValue, date: String = "date") -> Session {
        Session(kind: json.text("kind"), id: json.display("id"), title: json.text("title"), date: json.text(date), application: json.display("application_id").nonEmptyValue)
    }
    /// 一场面试怎么称呼：模拟面试按日期，真实面试按公司和轮次。
    private static func name(_ session: Session) -> String { session.kind == "mock" ? "\(day(session.date))模拟" : tidy(session.title) }
    private static func review(_ session: Session) -> Link { session.kind == "mock" ? .mock(session.id) : .real(session.id, application: session.application) }

    public static let full = Action(label: "开始模拟面试", hint: "完整模拟 \(MockHome.fullCount) 题，约 \(MockHome.fullCount * MockHome.minutesPerQuestion) 分钟", plan: .full(count: nil, title: nil))
    /// 第一场：3 题先走一遍，开始前的确认弹窗里能改。
    public static let first = Action(label: "开始模拟面试", hint: "第一场 \(MockHome.firstCount) 题，约 \(MockHome.firstCount * MockHome.minutesPerQuestion) 分钟", plan: .full(count: MockHome.firstCount, title: "第一场"))

    // MARK: 没有答好的题

    private static func item(_ topic: JSONValue) -> MockStart.Item {
        MockStart.Item(label: topic.text("topic"), question: topic.text("question"), signals: (topic["signals"]?.items ?? []).compactMap(\.stringValue), source: topic.text("source").nonEmptyValue)
    }

    private static func missedRow(_ topic: JSONValue, overview: JSONValue) -> Row {
        let records = overview["records"]?.items ?? [], name = topic.text("topic")
        let latest = session(topic["latest"] ?? .null)
        let record = records.first { $0.text("kind") == latest.kind && $0.display("id") == latest.id && !latest.id.isEmpty }
        let source = topic.text("source").split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let asked = source.count > 1 ? records.first { $0.text("kind") == source[0] && $0.display("id") == source[1] } : nil
        let topics = record?["topics"]?.items ?? []
        // 判语说清了讲到哪、缺什么；没有判语时引当时的原话
        let note = topics.first { $0.text("name") == name }?.text("note").nonEmptyValue
        let quote = topic.text("quote").nonEmptyValue
        let quoted = note == nil && quote != nil ? (topic["quoted"].flatMap { $0 == .null ? nil : session($0) } ?? latest) : nil
        let judged = topics.filter { $0.text("outcome") != "not_judged" }
        let level = topic["level"]?.integer, target = topic["target"]?.integer
        let close = level.map { level in target.map { level > 0 && $0 > 0 && $0 - level <= 1 } ?? false } ?? false
        return Row(
            key: "missed:\(name)", name: name, note: Self.name(latest), mark: .status(close ? .partial : .weak),
            from: "\(Self.name(asked.map { session($0, date: "at") } ?? latest))问过，还没有答好",
            ask: topic.text("question").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue ?? "请讲一讲\(name)。",
            start: full,
            single: .single(item(topic), ref: nil, focusKind: nil, origin: nil, resume: .init(resumeID: topic.display("resume_id").nonEmptyValue, fixed: topic["bound"]?.bool == true)),
            said: Said(title: "上次的回答 · \(day((quoted ?? latest).date))", text: note ?? (quoted != nil ? "“\(quote ?? "")”" : "上次没有答到位。"),
                       missing: note != nil ? topic.text("detail").nonEmptyValue : nil,
                       foot: judged.isEmpty ? nil : "全场 \(judged.count) 题答出 \(judged.filter { $0.text("outcome") == "reached" }.count) 题",
                       linkLabel: "查看复盘", link: review(quoted ?? latest)))
    }

    /// 一起练：以排第一的那题用的简历为准；真实面试的题不挂简历，都能带上。
    static func together(_ topics: [JSONValue]) -> (count: Int, plan: MockStart.Plan)? {
        let resume = topics.lazy.compactMap { $0.display("resume_id").nonEmptyValue }.first
        let kept = topics.filter { let own = $0.display("resume_id").nonEmptyValue; return own == nil || own == resume }.prefix(MockStart.practiceMax)
        guard kept.count > 1 else { return nil }
        return (kept.count, .set(kept.map(item), title: "一起练这 \(kept.count) 题", resume: .init(resumeID: resume, fixed: kept.contains { $0["bound"]?.bool == true })))
    }

    // MARK: 面经、简历经历

    private static func noteRow(_ note: MockBoardData.Note) -> Row {
        let name = note.company.map { tidy("\($0) \(note.round)") } ?? note.title
        let said = note.practised.map { Said(text: "\(day($0.date))练过这份面经。", linkLabel: "查看复盘", link: .mock($0.id)) }
            ?? Said(text: "这份面经还没有练过。", linkLabel: "查看面经", link: .note(note.id))
        return Row(key: "note:\(note.id)", name: name, note: "\(note.count) 题", mark: .company(note.company ?? note.jobTitle, logo: note.logoUrl),
                   from: "面经 · \(name)", ask: note.question,
                   start: Action(label: "按这份面经练习", hint: "\(note.count) 题，约 \(note.count * MockHome.minutesPerQuestion) 分钟，按原来的顺序提问", plan: .note(ref: note.id, label: note.title, count: note.count)),
                   said: said)
    }

    private static func experienceRow(_ item: MockBoardData.Experience) -> Row {
        let latest = item.latest.map { name(Session(kind: $0.kind, id: $0.id, title: $0.title, date: $0.date, application: $0.applicationId)) }
        let status: Status = switch item.status { case .held: .held; case .weak: .weak; default: .none }
        return Row(key: "experience:\(item.ref):\(item.hook ?? "")", name: item.name, note: latest ?? "还没有被问过", mark: .status(status),
                   from: latest.map { item.status == .held ? "\($0)问过，已经答好" : "\($0)问过，还没有答好" } ?? "简历上的经历，还没有被问过",
                   ask: "请介绍一下\n\(item.name)这段经历。",
                   start: Action(label: "练习这段经历", hint: "围绕这段经历连续追问", plan: .experience(.init(ref: item.ref, label: item.experience, hook: item.hook))),
                   resumeID: item.resumeId,
                   said: Said(title: item.text.isEmpty ? nil : "简历原文", text: item.text.nonEmptyValue ?? "简历里还没有写具体内容。", linkLabel: "查看简历", link: .resume(item.resumeId)))
    }

    /// 这一栏没有内容时，白板上写的一句话。
    public static func empty(_ tab: Tab, first: Bool, hasResume: Bool) -> String {
        switch tab {
        case .missed: first ? "完成第一场以后，没有答好的题会列在这里。" : "问过的题都已经答好。"
        case .notes: "还没有可以练习的面经。"
        case .experiences: hasResume ? "这份简历里还没有写经历。" : "导入简历以后，写过的经历会列在这里。"
        }
    }
}
