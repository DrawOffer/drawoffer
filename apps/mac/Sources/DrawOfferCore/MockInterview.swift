import Foundation
public enum MockInterviewRequest {
    /// 回合 SSE 上限：语音面试的面试官语音以 base64 mp3 随流返回，比纯文字大得多。
    public static let maximumTurnBytes = 32 * 1024 * 1024
    /// 二进制音频接口：试听（mp3）与录音回放（wav）。
    public static func audio(path: String, method: String) -> Bool {
        DesktopRoutes.allowed(path: path, method: method) && (path.hasSuffix("/speech/playback") || path.hasSuffix("/recording"))
    }
    /// 作答、跳过与重取回复：以 SSE 返回一个回合。
    static func turn(_ template: String) -> Bool {
        ["answers", "skip", "reply:retry"].contains { template == "/api/mock-interviews/{uuid}/" + $0 }
    }
    public static func decodeEvents(_ data: Data) throws -> JSONValue {
        guard data.count <= MockInterviewRequest.maximumTurnBytes, let source = String(data: data, encoding: .utf8) else { throw APIError.invalidResponse }
        var events: [JSONValue] = []
        for block in source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n") {
            var kind = ""; var lines: [String] = []
            for line in block.components(separatedBy: "\n") {
                if line.hasPrefix("event:") { kind = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
                if line.hasPrefix("data:") { lines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)) }
            }
            if lines.isEmpty { continue }
            let value = try JSONValue(data: Data(lines.joined(separator: "\n").utf8))
            if kind == "interviewer.failed" { throw APIError.server(status: 502, code: value.text("error")) }
            events.append(.object(["event": .string(kind), "data": value]))
        }
        guard !events.isEmpty else { throw APIError.invalidResponse }
        return .object(["events": .array(events)])
    }
}
