import Foundation

/// 日常首页右上的知识图谱（Web `home/DigestGraph.tsx`）：中心 1 个、技术至多 5 个、知识点至多 5 个，画哪些由后端给出。
public struct HomeDigestGraph: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case me, tech, know }
    public enum Tone: Sendable, Equatable { case red, green, plain }
    public struct Node: Sendable, Equatable, Identifiable {
        public let id: String
        public let kind: Kind
        public let name: String
        /// 右上角的 +N
        public let more: Int
        public let parent: String?
        public var status: HomeMastery = .none
        public var label: String? = nil
        public var tone: Tone = .plain
        public var strong = false
        /// 和上级之间画虚线（可接着练）
        public var dashed = false
        /// 离中心几跳
        public var hop: Int { kind == .me ? 0 : kind == .tech ? 1 : 2 }
    }

    public static let home = "me"
    public let nodes: [Node]

    public init(_ graph: HomeDigest.Graph, name: String) {
        var nodes = [Node(id: Self.home, kind: .me, name: name, more: graph.hiddenTechs, parent: nil)]
        nodes += graph.techs.map { Node(id: $0.key, kind: .tech, name: $0.name, more: $0.hidden, parent: Self.home) }
        let techs = Set(graph.techs.map(\.key))
        nodes += graph.points.map { point in
            let tag = Self.tag(point)
            // 所属技术没画出来时直接挂在中心，不让它飘着
            return Node(id: point.key, kind: .know, name: Self.clip(point.name), more: 0, parent: point.tech.flatMap { techs.contains($0) ? $0 : nil } ?? Self.home,
                        status: point.fresh == true ? .held : point.status, label: tag?.0, tone: tag?.1 ?? .plain,
                        strong: point.adjacent != true && point.status == .weak && point.asked >= 2, dashed: point.adjacent == true)
        }
        var seen = Set<String>()
        self.nodes = nodes.filter { seen.insert($0.id).inserted }
    }

    /// 知识点名超过 8 个字截断。
    static func clip(_ name: String) -> String { name.count > 8 ? name.prefix(8) + "…" : name }

    private static func tag(_ point: HomeDigest.Point) -> (String, Tone)? {
        if point.adjacent == true { return ("可接着练", .plain) }
        switch point.status {
        case .weak: return (point.asked >= 2 ? "考察 \(point.asked) 次" : "未掌握", .red)
        case .partial: return ("待加强", .plain)
        default: break
        }
        if point.fresh == true { return ("新掌握", .green) }
        return point.status == .held ? nil : ("未练习", .plain)
    }

    /// 首页上的键在展开图谱里对应哪个节点；对不上时进总览。
    public static func focus(_ key: String?, in nodes: [HomeGraph.Node]) -> String? {
        key.flatMap { key in nodes.contains { $0.id == key } ? key : nil }
    }

    /// 技术图标文件名（Web `map/html.ts` techFile）：`tech:` 前缀去掉，Spring 全家用一个图标；没有官方图标的技术不放图标。
    public static func icon(_ key: String) -> String? {
        let name = key.hasPrefix("tech:") ? String(key.dropFirst(5)) : key
        let base = name.hasPrefix("spring") ? "spring" : ["kafka": "apachekafka", "vue": "vuejs", "k8s": "kubernetes"][name] ?? name
        return icons.contains(base) ? base : nil
    }

    public static let icons: Set<String> = ["apachekafka", "docker", "elasticsearch", "go", "java", "kubernetes", "linux", "mongodb", "mysql", "nginx", "nodejs",
                                            "postgresql", "python", "react", "redis", "spring", "typescript", "vuejs"]
}
