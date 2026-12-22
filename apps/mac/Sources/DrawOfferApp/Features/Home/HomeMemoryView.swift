import DrawOfferCore
import SwiftUI

/// 工作区首页分流（macOS 设计稿 02A1，Web `assistant/home/HomeMemory.tsx`）：
/// 没有简历 → 新用户首页；有简历、第一份报告看完之前 → 新手首页（跟新手引导开关走）；之后一律是日常首页，接口没给 `digest` 时是图谱的空状态。
struct HomeMemoryView: View {
    @Environment(SessionStore.self) private var session
    let editResume: (String) -> Void
    let practice: (PracticeFocus?) -> Void
    let openMock: (String, Bool) -> Void
    let navigate: (WorkspaceSection) -> Void
    let addJob: () -> Void
    /// 点小绘：带着她那句话（没话时为 nil）进新对话
    let talk: (HomeNudge?) -> Void
    /// 图谱「聊一聊」侧栏右上 ↗：在对话页打开这条对话；nil 时侧栏不显示 ↗
    var openChat: ((String) -> Void)? = nil
    /// 侧栏里新建或更新了对话：让侧栏“最近对话”重新读取
    var chatsChanged: (() -> Void)? = nil

    @State private var graph: HomeGraph?
    @State private var mocks: HomeMockProgress?
    @State private var failed = false
    @State private var loaded = false
    @State private var request = 0
    /// 正在看知识图谱，`key` 是先打开的技术或知识点
    @State private var opened: GraphTarget?

    private struct GraphTarget: Equatable { let key: String? }

    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private var reportSeenKey: String { "home.firstReportSeen.\(account)" }

    var body: some View {
        Group {
            if failed && graph == nil {
                VStack(spacing: 14) {
                    Text("首页信息暂时无法读取").font(V3.sans(17, weight: .medium)).foregroundStyle(V3.txt)
                    Button("重试") { Task { await load() } }.buttonStyle(V3ButtonStyle())
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let graph, loaded, graph.resumeID == nil || CoachGuide.shared.ready {
                switch HomeStage.pick(graph: graph, mocks: mocks, reportSeen: UserDefaults.standard.bool(forKey: reportSeenKey), guideOn: CoachGuide.shared.enabled) {
                case .newUser:
                    HomeCanvas { NewUserHome(reload: { Task { await load() } }, editResume: { id in HomePaperHandoff.armed = true; editResume(id) }) }
                case .firstSteps(let mode):
                    HomeCanvas {
                        FirstStepsHome(graph: graph, mode: mode, mockID: mocks?.firstID,
                                       open: { id in
                                           if mode == .report { UserDefaults.standard.set(true, forKey: reportSeenKey) }
                                           if let id { openMock(id, mode == .report) } else { practice(nil) }
                                       },
                                       jobs: { navigate(.opportunities) }, changed: { Task { await load() } })
                    }
                case .daily: daily(graph)
                }
            } else {
                // Web `HomeMemory`：数据到达前首页本身就是一张空白画布（路由骨架同样留白），不画转圈或吉祥物
                Color.white.frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("正在读取首页…")
            }
        }
        .background(.white)
        .task(id: account) { opened = nil; await load() }
    }

    /// 日常首页一直留在底下：从图谱回来时滚动位置不变。
    private func daily(_ graph: HomeGraph) -> some View {
        Group {
            if let digest = graph.digest {
                DigestHomeView(graph: graph, digest: digest, practice: practice, addJob: addJob,
                               openGraph: { key in withAnimation(.easeOut(duration: 0.2)) { opened = GraphTarget(key: key) } }, talk: talk)
            } else { HomePendingView { practice(nil) } }
        }
        .accessibilityHidden(opened != nil)
        .overlay {
            if let opened {
                HomeGraphScreen(graph: graph, focus: opened.key, close: { withAnimation(.easeOut(duration: 0.2)) { self.opened = nil } },
                                practice: { practice(nil) }, openChat: openChat, chatsChanged: chatsChanged)
                    .transition(.opacity)
            }
        }
    }

    private func load() async {
        request += 1
        let own = request
        failed = false
        async let graphJSON = try? session.api.careerRequest(path: "/api/memory/home/graph", method: "GET", query: [:], body: nil)
        async let mockJSON = try? session.api.careerRequest(path: "/api/mock-interviews", method: "GET", query: [:], body: nil)
        async let guide: Void = CoachGuide.shared.refresh(api: session.api)
        let (g, m, _) = await (graphJSON, mockJSON, guide)
        guard own == request else { return }
        if let g { graph = HomeGraph(json: g) } else { failed = true }
        mocks = m.map(HomeMockProgress.init(json:))
        loaded = true
    }
}

/// 未登录时的首页：同一张新用户首页，点任何入口先登录。
struct GuestHomeView: View {
    let requireAccount: () -> Void
    var body: some View {
        HomeCanvas { NewUserHome(reload: {}, editResume: { _ in }, guest: requireAccount) }.background(.white)
    }
}
