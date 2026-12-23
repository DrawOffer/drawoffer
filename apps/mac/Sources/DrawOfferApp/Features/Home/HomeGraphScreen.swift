import DrawOfferCore
import SwiftUI

/// 从首页进入的知识图谱：铺满内容区，左边图谱卡片，点「聊一聊」右边出对话栏；「收起」或 Esc 回首页。
/// Web 已换成带时间轴的知识图谱页（`MapHome` 的 page 形态），那一页单独同步，先用现有的展开图谱。
struct HomeGraphScreen: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.titleRowTaken) private var taken
    let graph: HomeGraph
    /// 先打开的技术或知识点；图上没有它时进总览
    let focus: String?
    let close: () -> Void
    let practice: () -> Void
    /// 「聊一聊」侧栏右上 ↗：在对话页打开同一条对话；nil 时不显示 ↗
    let openChat: ((String) -> Void)?
    /// 侧栏里新建或更新了对话：侧栏“最近对话”重新读取
    let chatsChanged: (() -> Void)?

    /// 节点多时排布要算一会儿，放到后台
    @State private var stage: HomeGraphStage?
    @State private var chat: HomeChatTopic?
    /// 同一个知识点再点「聊一聊」接着上次那段聊（只在这次打开期间记得）
    @State private var chatSessions: [String: String] = [:]

    private var coach: CoachSlot { CoachSlot(id: "memory-home-first", user: session.coachUser) }

    var body: some View {
        Group {
            if graph.nodes.isEmpty { HomePendingView(start: practice).overlay(alignment: .topTrailing) { closeButton } } else { board }
        }
        .background(.white)
        .onExitCommand { if chat != nil { withAnimation(.easeOut(duration: 0.2)) { chat = nil } } else { close() } }
    }

    private var board: some View {
        HStack(spacing: 0) {
            HomeGraphExpandedView(graph: graph, stage: stage, compact: chat != nil, chatKey: chat?.key, collapse: close,
                                  chat: { topic in withAnimation(.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.4)) { chat = topic } },
                                  focus: HomeDigestGraph.focus(focus, in: graph.nodes))
                .padding(.leading, 24).padding(.top, taken ? MainWindowSize.titleRow : 24).padding(.bottom, 24).padding(.trailing, chat == nil ? 24 : 16)
                .coachTarget(coach.open && graph.sources.mocks <= 1, label: "长期记忆引导", message: "这是你的长期记忆。简历、面试和岗位里的东西\n都连在这里，每练一场都会更新。",
                             actions: [CoachAction(label: "知道了")], padding: 0, corner: 16) { coach.dismiss() }
            if let chat {
                HomeGraphChatPanel(topic: chat, sessionID: chatSessions[chat.key],
                                   created: { id in chatSessions[chat.key] = id; chatsChanged?() },
                                   sessionsChanged: { chatsChanged?() },
                                   expand: openChat,
                                   close: { withAnimation(.easeOut(duration: 0.2)) { self.chat = nil } })
                    .id(chat.key)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .task(id: graph) {
            let graph = graph
            stage = await Task.detached(priority: .userInitiated) { HomeGraphStage(graph: graph) }.value
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            HStack(spacing: 4) { Text("收起"); Image(systemName: "xmark").font(.system(size: 11)) }.contentShape(Rectangle())
        }.buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.txt).padding(.top, 58).padding(.trailing, 56)
    }
}
