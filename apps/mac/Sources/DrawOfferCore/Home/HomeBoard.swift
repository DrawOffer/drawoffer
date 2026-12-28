import Foundation

/// 日常首页的画面（`digest.board`，Web `home/scene/board.ts`）：选哪些技术、哪些知识点由后端决定，页面只管画在哪里。
public struct HomeBoard: Decodable, Sendable, Equatable {
    /// few：记录还很少，方块放大并写上名称
    public enum Scale: String, OpenEnum { case few, daily, unknown }
    /// 画面上的一个主题或知识点：`name` 是目录里的全名（开始练习时用），`label` 去掉技术名和括号，画面上写它
    public struct Node: Decodable, Sendable, Equatable {
        public let key: String
        public let name: String
        public let label: String
        public let status: HomeMastery
    }
    /// 图谱第一圈的一个主题：`reason` 是它为什么在这里，`note` 是写在它下面的理由；`leaves` 是第二圈，至多两个
    public struct Ring: Decodable, Sendable, Equatable {
        public enum Slot: String, OpenEnum { case left, top, bottom, unknown }
        /// 其余的值是掌握情况，没有图标
        public enum Reason: String, OpenEnum { case resume, job, session, unknown }
        public struct Job: Decodable, Sendable, Equatable { public let company: String; public let logo: String? }
        public let key: String
        public let label: String
        public let status: HomeMastery
        public let slot: Slot
        public let reason: Reason
        public let note: String
        public let job: Job?
        public let leaves: [Node]
    }
    public struct Say: Decodable, Sendable, Equatable { public let sentence: String; public let opening: String }
    /// 一门技术（或没有所属技术的领域）的一摞方块，和它放到当前位置时要画的图谱、优先练习和小绘说的话
    public struct Stack: Decodable, Sendable, Equatable {
        public enum Kind: String, OpenEnum { case tech, area, unknown }
        public let key: String
        public let kind: Kind
        public let name: String
        public let status: HomeMastery
        public let points: [Node]
        public let rings: [Ring]
        public let practice: [Node]
        public let say: Say
    }
    public struct Headline: Decodable, Sendable, Equatable {
        public enum Subject: String, OpenEnum { case tech, point, unknown }
        public enum State: String, OpenEnum { case weak, fresh, held, unknown }
        public let of: Subject
        public let strong: String?
        public let weak: String
        public let state: State
    }
    /// 现在要做的一件事：准备一场有日期的面试，或练一个知识点
    public struct Next: Decodable, Sendable, Equatable {
        public enum Kind: String, OpenEnum { case interview, practice, unknown }
        public let kind: Kind
        public let applicationId: String?
        public let company: String?
        public let round: String?
        public let date: String?
        public let time: String?
        public let days: Int?
        public let point: Node?
        public let tech: String?
        public let note: String
    }

    public let scale: Scale
    public let headline: Headline
    public let next: Next?
    public let current: String
    /// 第一摞是当前技术，其余从高到低
    public let stacks: [Stack]

    /// 当前技术在最前，其余从左往右；点了某一摞，两摞互换位置。
    public func order(picked: String) -> [Stack] {
        guard let first = stacks.first, let at = stacks.firstIndex(where: { $0.key == picked }), at > 0 else { return stacks }
        var order = stacks
        order[0] = stacks[at]; order[at] = first
        return order
    }
}

/// 日常首页的文案。
public enum HomeBoardText {
    /// 名称可能是中文也可能是英文：文案里名称后面留的空格，两边都是中文时去掉。
    public static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: #"([\u4e00-\u9fa5）」])\s+(?=[\u4e00-\u9fa5（「])"#, with: "$1", options: .regularExpression)
    }

    public struct Title: Equatable, Sendable {
        public let size: Double
        public let first: String
        /// 第二行分两段：朱砂线画在后半句 `tail` 底下
        public let head: String
        public let tail: String
    }
    /// 两行：先说扎实的，再说要补的。
    public static func title(_ headline: HomeBoard.Headline) -> Title {
        let weak = headline.weak, tech = headline.of == .tech
        let second = switch headline.state {
        case .held: "\(weak) 练过的都已掌握"
        case .fresh: "\(weak) 还没有练过"
        default: tech ? "\(weak) 是当前短板" : "\(weak) 需要补强"
        }
        let first = headline.strong.map { tech ? "\($0) 基础扎实，" : "\($0) 已经掌握，" } ?? (headline.state == .held ? "答得很扎实，" : "先从这里开始，")
        let lines = [tidy(first), tidy(second)]
        let widest = lines.map(SketchText.width).max() ?? 0
        let size = [36.0, 33, 30, 27, 24].first { widest * $0 <= 372 } ?? 21
        let tail = lines[1].hasPrefix(weak) ? String(lines[1].dropFirst(weak.count).drop(while: \.isWhitespace)) : lines[1]
        return Title(size: size, first: lines[0], head: String(lines[1].dropLast(tail.count)), tail: tail)
    }

    public static func day(_ days: Int) -> String { days <= 0 ? "今天" : days == 1 ? "明天" : days == 2 ? "后天" : "\(days) 天后" }

    /// 台历上的月、日、星期。
    public static func calendar(_ date: String) -> (month: Int, day: Int, week: String)? {
        let parts = date.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .gmt
        guard let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        return (parts[1], parts[2], ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][calendar.component(.weekday, from: day) - 1])
    }

    /// 准备面试那一行说明，或练一个知识点那一行；放不下时截断。
    public static func note(_ next: HomeBoard.Next) -> String {
        let text: String = if next.kind == .interview {
            [day(next.days ?? 0) + (next.time.map { " " + $0 } ?? ""), next.tech.map { tidy("先补 \($0)") } ?? ""].filter { !$0.isEmpty }.joined(separator: "，")
        } else { "\(next.note)，约 5 分钟" }
        return oneLine(text, box: 250, size: 13)
    }
    public static func oneLine(_ text: String, box: Double, size: Double) -> String { SketchText.fit(text, box: box, sizes: [size], most: 1).lines.first ?? text }

    public static func basis(_ basis: HomeDigest.Basis) -> String {
        let parts = [basis.interviews > 0 ? "\(basis.interviews) 场面试" : "", basis.resumes > 0 ? "\(basis.resumes) 份简历" : "", basis.jobs > 0 ? "\(basis.jobs) 个在投岗位" : ""].filter { !$0.isEmpty }
        return parts.isEmpty ? "" : "基于 " + parts.joined(separator: "、")
    }

    /// 开始练习带过去的题（Web `topicItem`）：没练过的是岗位要求，其余是重练。
    public static func plan(_ points: [HomeBoard.Node]) -> MockPracticePlan {
        MockPracticePlan(back: "/assistant", items: points.prefix(MockStart.practiceMax).map {
            MockPracticeItem(label: String($0.name.prefix(120)), question: "", signals: [], last: "", goal: "", basis: $0.status == .none ? "required" : "retest")
        })
    }
}

extension HomeMastery {
    public var label: String {
        switch self {
        case .held: "已掌握"
        case .partial: "待加强"
        case .weak: "未掌握"
        case .none, .unknown: "未练习"
        }
    }
}

/// 简历里的一段经历（Web `home/interviewTopics.ts`）：`name` 写在题签上，`aliases` 是在简历里找它时依次试的写法（从长到短）。
public struct HomeTopic: Sendable, Equatable {
    public let name: String
    public let aliases: [String]

    /// 经历名后面接的副标题、说明或仓库链接
    private static let tail = #"\s+[-–—|｜·]\s*|——|[（(：:，,；;|｜]|\s+(?:https?:|www\.|[Gg][Ii][Tt][Hh][Uu][Bb]|[Gg][Ii][Tt][Ee][Ee])"#
    /// 首页接口给的名字最多 12 个字，题签上用全名去掉副标题后的写法。
    public init(title: String, fullTitle: String) {
        let whole = fullTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = whole.isEmpty ? title : whole
        let cut = full.range(of: Self.tail, options: .regularExpression).map { String(full[..<$0.lowerBound]).trimmingCharacters(in: .whitespaces) } ?? full
        let head = cut.isEmpty ? full : cut
        name = head.count <= 16 ? head : head.prefix(15).trimmingCharacters(in: .whitespaces) + "…"
        var seen = Set<String>()
        aliases = [head, name, title].filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 题干里提到了哪一段。
    public static func mentioned(_ question: String, in topics: [HomeTopic]) -> Int? {
        topics.firstIndex { $0.aliases.contains { alias in question.contains(alias.hasSuffix("…") ? String(alias.dropLast()) : alias) } }
    }

    /// 两处离得比这还近，两个圈会叠在一起
    public static let gap = 28.0
    /// 没练过时问哪两段：`found` 是每段名字在画布上的纵坐标，圈不到的是 nil。先挑露出来的，按纸上的先后排；不够两段再用圈不到的补上。
    public static func pick(count: Int, found: [Double?]) -> [Int] {
        // 再往下只露出标题、正文看不到，箭头也太长：有别的可挑时不选
        let visible = found.enumerated().compactMap { index, y in y.map { (index: index, y: $0) } }
        var seen: [(index: Int, y: Double)] = []
        for one in visible.filter({ $0.y <= 640 }) + visible.filter({ $0.y > 640 }) where seen.count < 2 && seen.allSatisfy({ abs($0.y - one.y) >= gap }) { seen.append(one) }
        let first = seen.sorted { $0.y < $1.y }.map(\.index)
        return Array((first + (0..<count).filter { !first.contains($0) }).prefix(2))
    }
}
