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
    /// 开始练几处知识点
    let practicePlan: (MockPracticePlan) -> Void
    /// 查看面试准备：打开那条投递，没有时进面试日程
    let prepare: (String?) -> Void
    /// 点小绘：带着她那句话（没话时为 nil）进新对话
    let talk: (HomeNudge?) -> Void
    /// 图谱「聊一聊」侧栏右上 ↗：在对话页打开这条对话；nil 时侧栏不显示 ↗
    var openChat: ((String) -> Void)? = nil
    /// 侧栏里新建或更新了对话：让侧栏“最近对话”重新读取
    var chatsChanged: (() -> Void)? = nil
    /// 从别处来看知识图谱：打开后清掉
    var openGraph: Binding<Bool> = .constant(false)

    @State private var graph: HomeGraph?
    @State private var mocks: HomeMockProgress?
    @State private var failed = false
    @State private var loaded = false
    /// 人和物件在后台先画好，进来不卡
    @State private var drawn = false
    @State private var request = 0
    /// 正在看知识图谱，`key` 是先打开的技术或知识点
    @State private var opened: GraphTarget?

    private struct GraphTarget: Equatable { let key: String? }

    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private var reportSeenKey: String { "home.firstReportSeen.\(account)" }

    var body: some View {
        Group {
            if failed && graph == nil {
                V3LoadFailed { Task { await load() } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let graph, loaded, drawn, graph.resumeID == nil || CoachGuide.shared.ready {
                let stage = HomeStage.pick(graph: graph, mocks: mocks, reportSeen: UserDefaults.standard.bool(forKey: reportSeenKey), guideOn: CoachGuide.shared.enabled)
                switch stage {
                case .newUser: SketchStage(size: HomeFigures.stage) { NewUserHome(reload: { Task { await load() } }, editResume: editResume) }
                case .firstSteps(let mode): SketchStage(size: HomeFigures.stage) { firstSteps(graph, mode) }
                case .daily: daily(graph)
                }
            } else {
                // 骨架和首页同一张画布，数据到了原地换成真的
                SketchStage(size: HomeFigures.stage) { V3SkeletonHome() }
                    .overlay(alignment: .bottom) { V3SlowLoadHint(retry: { Task { await load() } }).padding(.bottom, 24) }
            }
        }
        .background(.white)
        .task { await HomeArt.warm(); drawn = true }
        .task(id: account) { await load() }
        .onChange(of: account) { opened = nil }
        .onChange(of: openGraph.wrappedValue, initial: true) { _, wanted in if wanted { opened = GraphTarget(key: nil); openGraph.wrappedValue = false } }
    }

    /// 日常首页一直留在底下：从图谱回来时不重放进场。
    private func daily(_ graph: HomeGraph) -> some View {
        Group {
            if let digest = graph.digest, let board = digest.board {
                SketchStage(size: HomeFigures.stage) {
                    DayHome(graph: graph, digest: digest, board: board, practice: practicePlan, prepare: prepare,
                            openGraph: { key in withAnimation(.easeOut(duration: 0.2)) { opened = GraphTarget(key: key) } }, talk: talk)
                }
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

    private func firstSteps(_ graph: HomeGraph, _ mode: HomeStage.FirstSteps) -> some View {
        // 请用户再练一场时，第一场的状态与这一屏无关
        FirstStepsHome(graph: graph, mode: mode, mockID: mode == .start || mode == .again ? nil : mocks?.firstID,
                       open: { id in
                           if mode == .report { UserDefaults.standard.set(true, forKey: reportSeenKey) }
                           if let id { openMock(id, mode == .report) } else { practice(nil) }
                       },
                       jobs: { navigate(.opportunities) }, changed: { Task { await load() } })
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

/// 接口没给首页内容（长期记忆没开、还没读到）时的空状态。
struct HomePendingView: View {
    let start: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Text("图谱里还没有内容").font(V3.serif(26)).foregroundStyle(V3.txt).frame(height: 36)
            Text("简历里的经历和技术、练过的面试，都会画在这里。").font(V3.sans(14)).foregroundStyle(V3.sub).frame(height: 22)
            Button("练一场模拟面试", action: start).buttonStyle(HomePillStyle(height: 42, font: 14, leading: 22, trailing: 22)).padding(.top, 12)
        }
        .padding(.bottom, 64).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
    }
}
