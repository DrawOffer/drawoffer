import AppKit
import DrawOfferCore
import DrawOfferRender
import SwiftUI

struct WorkspaceView: View {
    @Environment(SessionStore.self) private var session
    /// 当前栏目、整窗页面与带去各页的意图都在这里（规则见 `WorkspaceRouter`）；本视图只负责画。
    @State private var router = WorkspaceRouter()
    @State private var agentSessions = AgentSessionsModel()
    @State private var featureNotice = false
    @State private var pluginNotice = false
    @State private var network = NetworkStatus()
    @State private var networkNotice: NoticeToastItem?
    @State private var announcements = AnnouncementCenter()
    /// 后台录音上传（进度并入铃铛）。
    @State private var uploads = BackgroundUploads()
    /// 后台导入面试记录、录音等转写后自动复盘（进度并入铃铛）。
    @State private var recordImports = RecordImports()
    @State private var mockFullScreen = false
    /// 点首页的小绘进对话时花飞过去的过场
    @State private var flight = XiaohuiFlight()
    /// 首页“选择文件”导入简历：我的简历页收到后打开导入。
    @State private var importRequest: UUID?
    /// 第 17 页：侧栏可以收起（⌃⌘S 或左上角开关），收起后开关浮在内容区同一位置。
    @AppStorage("sidebarVisible") private var sidebarVisible = true

    private var user: User? {
        if case .signedIn(let user) = session.phase { return user }
        return nil
    }

    /// 导航规则里的「已登录」：离线示例没有账号，按已登录处理。
    private var account: String? { user?.id ?? (fixture ? "fixture" : nil) }

    /// Web 编辑器用 `V3Shell bare` + `.wb3-content { inset: 0; border: 0; radius: 0 }`：不显示侧栏，编辑器铺满窗口。
    private var bare: Bool { (router.section == .resumes && router.editResumeID != nil || router.section == .mock && mockFullScreen) && (user != nil || fixture) }
    #if DEBUG
    private var fixture: Bool { ProcessInfo.processInfo.environment["DRAWOFFER_MOCK_FIXTURE"] != nil }
    #else
    private let fixture = false
    #endif
    /// 编辑器铺满窗口（工具栏与红绿灯同一行）；模拟面试的场次画面只是不显示侧栏。
    private var edge: Bool { bare && router.section == .resumes }

    var body: some View {
        @Bindable var router = router
        return HStack(spacing: 0) {
            if !bare && sidebarVisible {
            WorkspaceSidebar(selection: Binding(get: { router.section }, set: { if let next = $0 { router.select(next) } }),
                             activeChatID: router.section == .assistant ? router.chat?.sessionID : nil, sessions: agentSessions,
                             openChat: { router.jump(.chat($0)) },
                             newChat: { router.jump(.chat(nil)) },
                             requestLogin: { requestLogin() },
                             openPlans: { router.jump(.plans) },
                             openCareerProfile: { router.jump(.careerProfile) },
                             chatDeleted: { router.chatDeleted($0) },
                             toggleSidebar: { withAnimation(.easeOut(duration: 0.18)) { sidebarVisible = false } })
                    .transition(.move(edge: .leading))
                // 单层窗口（NavigationSplitView 观感）：侧栏贴满左侧到顶，和内容之间只留 1px 分隔线。
                Rectangle().fill(.black.opacity(0.08)).frame(width: 1).accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                if let message = session.errorMessage {
                    HStack {
                        Text(message).font(.callout)
                        if case .restoring = session.phase {
                            Button("重试恢复") { Task { await session.restore() } }
                        }
                    }.padding(12).frame(maxWidth: .infinity).background(.yellow.opacity(0.1))
                }
                mainContent
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white)
                // 模拟面试场次画面不显示侧栏、直接铺满窗口：顶行和红绿灯同一行（Figma 09 · 05），左边从 x 80 起让开红绿灯。
                .overlay(alignment: .topLeading) {
                    if !bare && !sidebarVisible {
                        SidebarToggleButton { withAnimation(.easeOut(duration: 0.18)) { sidebarVisible = true } }
                            .padding(.leading, 88).padding(.top, 2)
                    }
                }
        }.background(.white).ignoresSafeArea(.container, edges: .top)
        .centeredAlert("安装浏览器插件", isPresented: $pluginNotice) {
            Button("在浏览器打开") { WebBridge.open("/career/applications", api: session.api) }
            Button("知道了", role: .cancel) {}
        } message: { Text("浏览器插件在 Chrome / Edge 中使用，安装包与安装说明在 Web 的岗位看板页面提供。") }
        .centeredAlert("此功能尚未开放", isPresented: $featureNotice) {
            Button("知道了", role: .cancel) {}
        } message: { Text("此功能将在后续版本开放。你已输入的内容会保留，可以继续浏览模板。") }
        // 反馈得积分（10.03–10.05）：整窗页面盖住侧栏，右上角「← 返回」回到原处；未登录时「登录后提交」叠出登录页
        .overlay {
            if router.feedbackShown {
                FeedbackPage(back: { router.feedbackShown = false }, login: { router.loginShown = true }).transition(.opacity)
            }
        }
        // 登录按 macOS 稿 01 页「02 · 登录页」做成整窗页面（盖住侧栏），右上角「暂不登录」回到游客模式
        .overlay {
            if router.loginShown {
                SignInView(fullPage: true, dismiss: { router.loginShown = false }).transition(.opacity)
            }
        }
        .centeredSheet(isPresented: Binding(get: { announcements.detail != nil }, set: { if !$0 { announcements.detail = nil } })) {
            AnnouncementDetailSheet().environment(announcements)
        }
        .centeredSheet(isPresented: $router.plansPresented) { PlansSheet(initialTab: router.plansTab) }
        // 断网时窗口顶部 20pt 常驻一枚警告胶囊（第 16 页 E 组 / Web `PageUpdateNotice`），网络恢复自动消失。
        // 恢复后换成一闪而过的「网络已恢复」（E2 → A1）。
        .overlay(alignment: .top) {
            VStack(spacing: 12) {
                if network.offline { StatusPill(tone: .warn, title: "网络断开了").transition(.opacity) }
                NoticeToast(item: $networkNotice)
            }.padding(.top, 20)
        }
        .animation(.easeOut(duration: 0.18), value: network.offline)
        .onChange(of: network.offline) { wasOffline, offline in
            networkNotice = wasOffline && !offline ? .done("网络已恢复") : nil
        }
        .overlay { XiaohuiFlightLayer(flight: flight) }
        // 所有弹窗与确认框画在整个窗口正中（设计稿 11-16）；浮层也要拿到 router 与公告，所以宿主放在这两个 environment 里面
        .modalHost()
        // 新手引导的压暗蒙层盖住整个窗口（含侧栏）；各页自己的 host 见到外层宿主后只登记目标、不重复绘制
        .environment(\.coachMarkExternalHost, true).coachMarkHost()
        .environment(router)
        .environment(flight)
        .environment(announcements)
        .environment(uploads)
        .environment(recordImports)
        .onAppear { router.update(account: account); if fixture { router.select(.mock) } }
        .task(id: user?.id ?? "") {
            announcements.reset(account: user?.id ?? "")
            uploads.imports = recordImports
            uploads.reset(account: user?.id ?? "", api: session.api)
            recordImports.reset(account: user?.id ?? "", api: session.api)
            await announcements.refresh(api: session.api)
            announcements.autoOpenImportant(api: session.api)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await announcements.refresh(api: session.api); announcements.autoOpenImportant(api: session.api) }
        }
        // 实时事件：后台任务状态变了就唤醒对应页面，新站内消息直接刷新消息中心；换账号或退出时断开重连
        .task(id: user?.id ?? "") {
            guard user != nil else { return }
            await EventHub.shared.run(api: session.api) { Task { await announcements.refresh(api: session.api, force: true) } }
        }
        .onChange(of: account) { _, next in router.update(account: next); PaperThumbnailer.shared.clear() }
        // 退出登录：这个账号存在这台电脑上的简历草稿一起删掉（Web `clearLocalResumeDraftsForUser`）
        .onChange(of: user?.id) { old, new in if let old, new == nil { ResumeDraftStore.standard()?.clearAll(user: old) } }
        .task(id: user?.id ?? "") { await agentSessions.load(api: session.api, account: user?.id ?? "") }
    }

    @ViewBuilder private var mainContent: some View {
        @Bindable var router = router
        switch router.section {
        case .home:
            if user != nil {
                // macOS 设计稿 02A：新用户 / 练第一场 / 有记忆三种首页，按长期记忆和模拟面试场次自动选
                HomeMemoryView(editResume: { router.jump(.editResume($0)) },
                               practice: { router.jump(.mock($0)) },
                               openMock: { id, _ in router.jump(.mockSession(id)) },
                               navigate: { router.select($0) },
                               addJob: { router.jump(.importJob) },
                               talk: { router.jump(.talk($0)) },
                               // 知识图谱「聊一聊」侧栏：↗ 在对话页接着聊同一条；新建对话后刷新侧栏「最近对话」
                               openChat: { router.jump(.chat($0)) },
                               chatsChanged: reloadChats)
            } else {
                GuestHomeView(requireAccount: { requestLogin() })
            }
        case .datasets: DatasetLibraryView(openDataset: $router.openDataset)
        case .mock:
            MockInterviewView(showSchedule: { router.select(.schedule) }, navigate: { router.select($0) }, incomingFocus: $router.mockFocus,
                              incomingSession: $router.mockSession, incomingPlan: $router.mockPlan, incomingApplication: $router.mockApplication,
                              fullScreen: $mockFullScreen)
        case .schedule: InterviewScheduleView()
        case .jobs: JobsBoardView(openApplication: $router.openApplication, openMaterials: $router.openMaterials, openImport: $router.openImport, openJob: $router.openJob)
        case .templates:
            TemplatesView(onCreated: { id in router.editResumeID = id.isEmpty ? nil : id; router.select(.resumes) })
        case .resumes:
            ResumesView(focusResumeID: $router.focusResumeID, editResumeID: $router.editResumeID, importRequest: importRequest)
        case .assistant:
            if user != nil, let chat = router.chat {
                AssistantChatView(sessionID: chat.sessionID, initialMessage: nil,
                                  created: { _ in reloadChats() },
                                  deleted: { router.chatDeleted(); reloadChats() },
                                  sessionsChanged: reloadChats,
                                  initialModelID: nil, initialDraft: chat.draft, nudge: chat.nudge,
                                  runningChanged: { id, running in
                                      if running { agentSessions.runningIDs.insert(id) } else { agentSessions.runningIDs.remove(id) }
                                  })
                    .id(chat.token)
            } else { Color.white }
        case .opportunities:
            if user != nil { JobPoolView(openApplication: { router.jump(.application($0)) }, openCareerProfile: { router.jump(.careerProfile) }) }
        case .account:
            if user != nil { AccountSection(career: $router.careerProfile) }
        }
    }

    private func reloadChats() {
        Task { await agentSessions.load(api: session.api, account: user?.id ?? "") }
    }

    private func requestLogin() {
        if user != nil { featureNotice = true; return }
        router.loginShown = true
    }
}

struct WebActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white).opacity(enabled ? 1 : 0.5).padding(.horizontal, 14).frame(height: 32)
            .background(Color(hex: 0x17191C).opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 6))
    }
}
