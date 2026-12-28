import Foundation

/// 工作区首页（Web `assistant/home/HomeMemory.tsx`，macOS 设计稿 02A 页）：读 `GET /api/memory/home/graph`，
/// 按“有没有简历、练过几场、有没有结论”选新用户首页、新手首页或日常首页。
public struct HomeGraph: Sendable, Equatable {
    public enum Status: String, Sendable { case top, good, ok, weak, none }
    public enum Kind: String, Sendable { case experience, highlight, technology, point, session }

    public struct Node: Sendable, Equatable, Identifiable {
        public let id: String
        public let kind: Kind
        public let name: String
        public let status: Status
        public let overstated: Bool
        public let changedUp: Bool
        /// 面试或练习问到过：status 为 none 时区分“问过，还说不准”和“还没问到”
        public let asked: Bool
        /// 经历节点（highlight）是服务的业务（business）还是做成的事（work）
        public let facet: String?
        public let size: Double

        /// 图上的分类（Web `stageNodeOf`）：橙色只给还不牢或写高了的，蓝色给刚练稳的；场次一律墨色。
        public enum Tone: Sendable { case plain, hot, new }
        public var tone: Tone {
            if kind == .session { return .plain }
            if status == .weak || overstated { return .hot }
            return changedUp ? .new : .plain
        }
        public var label: String { name.components(separatedBy: "（").first ?? name }
        /// 服务的业务：名字前带一个小方块
        public var business: Bool { kind == .highlight && facet == "business" }
        /// 掌握情况的一句话（Web `describe` 的 held）
        public var held: String {
            switch status {
            case .top: "答得很稳"
            case .good: "答得不错"
            case .ok: "答到了基础"
            case .weak: "还不牢"
            case .none: asked ? "问过，还说不准" : "还没问到"
            }
        }
        /// 「聊一聊」对话里挂着的状态（Web `describe` 的 state）
        public var chatState: String {
            switch kind {
            case .experience: return ""
            case .session: return "这一场"
            case .highlight: return business ? "服务的业务" : "做成的事"
            case .technology, .point:
                if overstated { return "写高了" }
                if kind == .technology { return status == .none ? "" : held }
                if changedUp && status != .weak { return "刚练稳" }
                return held
            }
        }
        /// 图上的短名：汉字算 2、字母数字算 1，经历和场次放宽到 20，其余 16；经历放不下就只留公司。
        public var short: String {
            func units(_ c: Character) -> Int { c.unicodeScalars.allSatisfy { $0.value < 0x250 } ? 1 : 2 }
            func width(_ s: String) -> Int { s.reduce(0) { $0 + units($1) } }
            func clip(_ s: String, _ limit: Int) -> String {
                var used = 0, out = ""
                for c in s { used += units(c); if used > limit { return out.trimmingCharacters(in: .whitespaces) + "…" }; out.append(c) }
                return s
            }
            let base = name.components(separatedBy: "（").first ?? name
            switch kind {
            case .experience: return width(base) <= 20 ? base : clip(base.components(separatedBy: " · ").first ?? base, 16)
            case .session: return clip(base, 20)
            default: return clip(base, 16)
            }
        }
    }

    public struct Edge: Sendable, Equatable { public let src: String; public let dst: String; public let kind: String }

    public let resumeID: String?
    /// 简历里能拿来出题的经历，项目在前
    public let topics: [HomeTopic]
    /// 简历里提到的技术
    public let technologies: [String]
    public let nodes: [Node]
    public let edges: [Edge]
    public let hasConclusions: Bool
    public let points: Int
    public let sources: (resumes: Int, mocks: Int, interviews: Int)
    /// 求职地图、日常首页的结论与小绘主动说的话；后端没给或结构对不上时为空，首页其余部分照常显示。
    public let map: HomeMap?
    public let digest: HomeDigest?
    public let nudge: HomeNudge?
    /// 有可说的事、话还没写好：随后读一次 `HomeAPI.nudge()`。
    public let nudgePending: Bool

    public static func == (lhs: HomeGraph, rhs: HomeGraph) -> Bool {
        lhs.resumeID == rhs.resumeID && lhs.topics == rhs.topics && lhs.technologies == rhs.technologies && lhs.nodes == rhs.nodes && lhs.edges == rhs.edges
            && lhs.map == rhs.map && lhs.digest == rhs.digest && lhs.nudge == rhs.nudge && lhs.nudgePending == rhs.nudgePending
    }

    public init(json: JSONValue) {
        func int(_ value: JSONValue?) -> Int { Int(value?.numberValue ?? 0) }
        func opt(_ value: JSONValue?) -> String? { value?.stringValue.flatMap { $0.isEmpty ? nil : $0 } }
        let resume = json["resume"]
        resumeID = resume.flatMap { opt($0["id"]) }
        // 练之前的题签先按经历出两道题：项目、工作、实习、校园依次取
        let order = ["project", "work", "internship", "campus"]
        topics = (json["groups"]?.items ?? []).enumerated()
            .compactMap { at, group in order.firstIndex(of: group.text("kind")).map { (rank: $0, at: at, group: group) } }
            .sorted { ($0.rank, $0.at) < ($1.rank, $1.at) }
            .flatMap { $0.group["items"]?.items ?? [] }.map { HomeTopic(title: $0.text("title"), fullTitle: $0.text("full_title")) }
            // 同一家公司的两段只留一段，免得两张题签写成同一个名字
            .reduce(into: []) { list, topic in if !topic.name.isEmpty, !list.contains(where: { $0.name == topic.name }) { list.append(topic) } }
        technologies = (json["technologies"]?.items ?? []).filter { opt($0["claimed"]) != nil || !($0["entries"]?.items ?? []).isEmpty }.map { $0.text("name") }.filter { !$0.isEmpty }
        nodes = (json["graph"]?["nodes"]?.items ?? []).compactMap { item in
            guard let kind = Kind(rawValue: item.text("kind")), !item.text("key").isEmpty else { return nil }
            return Node(id: item.text("key"), kind: kind, name: item.text("name"), status: Status(rawValue: item.text("status")) ?? .none,
                        overstated: item.text("flag") == "overstated", changedUp: item.text("changed") == "up",
                        asked: item["asked"]?.bool == true, facet: opt(item["facet"]), size: item["size"]?.numberValue ?? 0)
        }
        edges = (json["graph"]?["edges"]?.items ?? []).map { Edge(src: $0.text("src"), dst: $0.text("dst"), kind: $0.text("kind")) }
        hasConclusions = json["has_conclusions"]?.bool == true
        points = int(json["points"])
        sources = (int(json["sources"]?["resumes"]), int(json["sources"]?["mocks"]), int(json["sources"]?["interviews"]))
        map = try? json["map"]?.decoded(HomeMap?.self)
        digest = try? json["digest"]?.decoded(HomeDigest?.self)
        nudge = try? json["nudge"]?.decoded(HomeNudge?.self)
        nudgePending = json["nudge_pending"]?.bool == true
    }
}

/// 已经完成或正在出报告的模拟面试（Web `readMockProgress`）：不含放弃和准备失败的场次，最近的在前。
public struct HomeMockProgress: Sendable, Equatable {
    public let count: Int
    public let firstID: String?
    public let firstStatus: String?
    public let firstFinishedAt: Date?
    public var none: Bool { count == 0 }

    public init(json: JSONValue) {
        let counted: Set<String> = ["in_progress", "evaluating", "evaluation_failed", "completed"]
        let items = (json["items"]?.items ?? []).filter { counted.contains($0.text("status")) }
        count = items.count
        let first = items.count == 1 ? items[0] : nil
        firstID = first?.text("id")
        firstStatus = first?.text("status")
        firstFinishedAt = first.flatMap { HomeStage.parseDate($0.text("finished_at")) }
    }
}

/// 首页选哪一屏（Web `HomeMemory` + `pickFirstSteps`）：新手阶段（03 / 06）属于新手引导，跟管理端开关走，关着时有简历一律是日常首页。
public enum HomeStage: Equatable, Sendable {
    /// again：练过，但还没有一道题落到具体技术上，请用户再练一场
    public enum FirstSteps: String, Sendable { case start, again, ongoing, evaluating, failed, report }
    /// 01：没有简历
    case newUser
    /// 03 / 06：有简历、第一份报告看完之前
    case firstSteps(FirstSteps)
    /// 日常首页（`digest.board`）；接口没给 `digest`（记忆没开、还没读到）时是图谱的空状态
    case daily

    /// 只给这套首页上线之后才练完第一场的人看“第一份报告好了”。
    static let firstReportSince = parseDate("2026-11-14T00:00:00+08:00")!

    public static func pick(graph: HomeGraph, mocks: HomeMockProgress?, reportSeen: Bool, guideOn: Bool) -> HomeStage {
        guard graph.resumeID != nil else { return .newUser }
        if guideOn, let mocks, let steps = firstSteps(mocks, hasConclusions: graph.hasConclusions, reportSeen: reportSeen) { return .firstSteps(steps) }
        // 画不出方块和图谱：第一场的状态与这一屏无关
        if let digest = graph.digest, digest.board == nil { return .firstSteps((mocks?.count ?? 0) > 0 || graph.hasConclusions ? .again : .start) }
        return .daily
    }

    static func firstSteps(_ mocks: HomeMockProgress, hasConclusions: Bool, reportSeen: Bool) -> FirstSteps? {
        if mocks.none { return hasConclusions ? nil : .start }
        guard mocks.count == 1 else { return nil }
        let mode: FirstSteps? = switch mocks.firstStatus {
        case "in_progress": .ongoing
        case "evaluating": .evaluating
        case "evaluation_failed": .failed
        case "completed": .report
        default: nil
        }
        guard mode == .report else { return mode }
        guard let finished = mocks.firstFinishedAt else { return nil }
        return reportSeen || finished < firstReportSince ? nil : .report
    }

    static func parseDate(_ text: String) -> Date? {
        ISOTime.parse(text)
    }
}
