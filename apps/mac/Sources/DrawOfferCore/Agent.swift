import Foundation

/// AI 助手（用户侧 `/api/agent/*`）的流式接口判断与错误文案。
public enum AgentRequest {
    /// 流式接口：发送消息与重新接入进行中的运行。
    public static func streams(path: String, method: String) -> Bool {
        path.hasPrefix("/api/agent/") && DesktopRoutes.streams(path: path, method: method)
    }

    public static func errorMessage(_ error: Error) -> String {
        if case APIError.unauthorized = error { return "登录已失效，请重新登录。" }
        guard case APIError.server(let status, let code) = error else { return "连接中断，回复结果尚未确认。可以刷新对话查看。" }
        return [
            "AGENT_NOT_READY": "AI 助手暂未开放，请稍后再试。",
            "LLM_MODEL_NOT_CONFIGURED": "AI 模型尚未配置，请稍后再试。",
            "AGENT_SESSION_ARCHIVED": "这个对话已归档，请新建对话。",
            "AGENT_RUN_IN_PROGRESS": "上一条回复还在生成，请稍候。",
            "AGENT_STREAM_INCOMPLETE": "回复中断了，可以刷新对话查看结果。",
            "AGENT_PROPOSAL_CONFLICT": "简历已变化，这条修改建议无法直接应用。",
            "AGENT_PROPOSAL_EXPIRED": "修改建议已过期，请重新生成。",
            "AGENT_MESSAGE_NOT_EDITABLE": "这条消息现在不能编辑，可能已有新的回复。",
            "AGENT_MESSAGE_VERSION_UNAVAILABLE": "这个版本现在切换不了，请等回答结束后再试。",
            "AGENT_STEER_TARGET_FINISHED": "这次回答已经结束，消息会作为下一条发送。",
            "AGENT_STEER_BUSY": "上一条插入的消息还没接上，请稍后再插入。",
            "DESKTOP_ROUTE_FORBIDDEN": "当前服务尚未开放桌面端 AI 助手，请在 Web 使用。",
        ][code] ?? (status >= 500 ? "AI 助手暂时不可用，请稍后重试。" : "操作没有完成（\(code)）。")
    }
}

/// 一条 SSE 事件：`event:` 名称与 `data:` JSON。
public struct AgentEvent: Sendable {
    public let type: String
    public let data: JSONValue
    public var isTerminal: Bool { ["run.completed", "run.failed", "run.cancelled"].contains(type) }
    public static let known: Set<String> = [
        "user.message.accepted", "user.message.applied", "user.message.rejected", "assistant.message.completed",
        "run.started", "run.phase", "assistant.activity.delta", "assistant.activity.status", "assistant.activity.clear", "assistant.delta",
        "assistant.delta.reset", "clarification.requested", "tool.started", "tool.completed", "proposal.created", "run.completed", "run.failed", "run.cancelled",
    ]

    /// 解析一个以空行结尾的 SSE 帧；缺少字段、未知事件或 JSON 损坏时返回 nil（忽略单条，不中断整条流）。
    public static func parse(frame: String) -> AgentEvent? {
        var name: String?, payload: String?
        for line in frame.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("event: ") { name = String(line.dropFirst(7)) }
            else if line.hasPrefix("data: ") { payload = String(line.dropFirst(6)) }
        }
        guard let name, known.contains(name), let payload, let data = payload.data(using: .utf8),
              let value = try? JSONValue(data: data) else { return nil }
        return AgentEvent(type: name, data: value)
    }
}
