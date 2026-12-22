import Foundation

/// 桌面端能调的接口。表由 `scripts/desktop-routes.py` 从后端源码生成（`DesktopRoutes.generated.swift`），
/// 这里只负责匹配：不在表里的路径或方法在本机就拒绝，不会带着登录态发出去。
///
/// 占位符：`{id}` 正整数编号，`{index}` 从 0 起的序号，`{uuid}` 小写 UUID，`{hex}` 32 位小写十六进制（上传号），
/// `{file}` 文件名，`{token}` 其他标识符（字母、数字、`-`、`_`，最多 64 位）。
public enum DesktopRoutes {
    public struct Route: Sendable, Equatable {
        public let method: String
        public let template: String
        public let query: Set<String>
        let segments: [Substring]

        init?(line: Substring) {
            let halves = line.split(separator: "?", maxSplits: 1)
            let head = (halves.first ?? "").split(separator: " ")
            guard head.count == 2 else { return nil }
            method = String(head[0]); template = String(head[1])
            query = Set(halves.dropFirst().first?.split(separator: " ").map(String.init) ?? [])
            segments = head[1].split(separator: "/", omittingEmptySubsequences: false)
        }
    }

    public static let all: [Route] = source.split(separator: "\n").compactMap { Route(line: $0) }
    private struct Key: Hashable { let method: String; let count: Int }
    /// 同方法、同段数的放一起；字面量多的在前，`/job-pool/filters` 先于 `/job-pool/{id}`。
    private static let index: [Key: [Route]] = Dictionary(grouping: all) { Key(method: $0.method, count: $0.segments.count) }
        .mapValues { $0.sorted { literals($0) > literals($1) } }

    private static func literals(_ route: Route) -> Int { route.segments.filter { !$0.contains("{") }.count }

    /// 路径必须已经是规范形式：`..`、空段、查询串、非 ASCII 数字都匹配不上任何占位符。
    public static func match(path: String, method: String) -> Route? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return index[Key(method: method, count: parts.count)]?.first { route in zip(route.segments, parts).allSatisfy { segment(fits: $0, $1) } }
    }

    /// 普通 JSON 接口：在表里，且不是要用专门方法调的流式接口。
    public static func allowed(path: String, method: String) -> Bool {
        match(path: path, method: method).map { !streaming.contains($0.method + " " + $0.template) } ?? false
    }

    /// 以 SSE 返回、必须走 `streamAgent` / `streamEvents` 的接口。
    static let streaming: Set<String> = [
        "POST /api/agent/sessions/{token}/messages", "POST /api/agent/sessions/{token}/messages/{index}:edit",
        "POST /api/agent/sessions/{token}/compact", "GET /api/agent/runs/{token}/events", "GET /api/events",
    ]
    public static func streams(path: String, method: String) -> Bool {
        match(path: path, method: method).map { streaming.contains($0.method + " " + $0.template) } ?? false
    }

    /// 后端不认识的查询参数会被它悄悄忽略，筛选就失效了；测试与调试日志用它找出来，不拦请求。
    public static func unknownQuery(path: String, method: String, query: some Sequence<String>) -> [String] {
        guard let route = match(path: path, method: method) else { return [] }
        return query.filter { !route.query.contains($0) }.sorted()
    }

    private static func segment(fits pattern: Substring, _ value: Substring) -> Bool {
        guard let open = pattern.firstIndex(of: "{"), let close = pattern.firstIndex(of: "}") else { return pattern == value }
        // `{index}:switch` 这类带动作后缀的段
        let suffix = pattern[pattern.index(after: close)...]
        guard value.hasSuffix(suffix) else { return false }
        return placeholder(pattern[pattern.index(after: open)..<close], value.dropLast(suffix.count))
    }

    private static func placeholder(_ kind: Substring, _ value: Substring) -> Bool {
        let digits = { value.allSatisfy { ("0"..."9").contains($0) } }
        guard !value.isEmpty else { return false }
        switch kind {
        case "id": return value.count <= 20 && value.first != "0" && digits()
        case "index": return value.count <= 9 && (value == "0" || value.first != "0") && digits()
        case "uuid": return (UUID(uuidString: String(value))?.uuidString.lowercased()).map { value == $0 } ?? false
        case "hex": return value.count == 32 && value.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
        case "file": return value.count <= 255 && value != "." && value != ".." && !value.contains { "?#%\\".contains($0) }
        default: return value.count <= 64 && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
    }
}
