import Foundation

/// 从日常首页的图谱进到知识图谱页，和技术图标的对应。
public enum HomeDigestGraph {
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
