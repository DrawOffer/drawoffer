import AppKit
import DrawOfferCore
import DrawOfferRender
import SwiftUI

/// 主窗口。没登录时整窗只有登录页（`SignInView`），登录后才出现侧栏和各页；
/// 外壳本身一直在，退出登录时清草稿、停上传、断开实时事件这些收尾都挂在这里。
struct WorkspaceView: View {
    @Environment(SessionStore.self) private var session
    /// 当前栏目、整窗页面与带去各页的意图都在这里（规则见 `WorkspaceRouter`）；本视图只负责画。
    @State private var router = WorkspaceRouter()
    @State private var agentSessions = AgentSessionsModel()
    @State private var pluginNotice = false
    @State private var network = NetworkStatus()
    @State private var networkNotice: NoticeToastItem?
    @State private var announcements = AnnouncementCenter()
    /// 会员与积分摘要，侧栏、个人菜单、账号设置和会员中心共用
    @State private var billing = BillingStore()
    @State private var expiring: ExpiringMembership?
    /// 后台录音上传（进度并入铃铛）。
    @State private var uploads = BackgroundUploads()
    /// 后台导入面试记录、录音等转写后自动复盘（进度并入铃铛）。
    @State private var recordImports = RecordImports()
    @State private var mockFullScreen = false
    /// 点首页的小绘进对话时花飞过去的过场
    @State private var flight = XiaohuiFlight()
    /// 首页“选择文件”导入简历：我的简历页收到后打开导入。
    @State private var importRequest: UUID?
    /// 第 17 页：侧栏可以收起（⌃⌘S 或左上角开关），收起后开关浮在内容区同一位置。这里只记用户自己的选择，
    /// 窗口窄时的自动收起不改它，拉宽后侧栏照旧回来。
    @AppStorage("sidebarVisible") private var sidebarVisible = true
    /// 窗口宽到放得下侧栏（`SidebarLayout`）
    @State private var roomy = true
    /// 窗口没法再变宽（全屏分屏）时，侧栏浮在内容上面，点外面或选了栏目就收
    @State private var floating = false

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

    private static let sidebarMotion = Animation.easeOut(duration: 0.18)

    private var sidebar: some View {
        WorkspaceSidebar(selection: Binding(get: { router.section }, set: { if let next = $0 { router.select(next); closeFloating() } }),
                         activeChatID: router.section == .assistant ? router.chat?.sessionID : nil, sessions: agentSessions,
                         openChat: { router.jump(.chat($0)); closeFloating() },
                         newChat: { router.jump(.chat(nil)); closeFloating() },
                         openPlans: { router.jump(.plans); closeFloating() },
                         openCareerProfile: { router.jump(.careerProfile); closeFloating() },
                         chatDeleted: { router.chatDeleted($0) },
                         toggleSidebar: { if floating { closeFloating() } else { withAnimation(Self.sidebarMotion) { sidebarVisible = false } } })
    }

    private func closeFloating() {
        if floating { withAnimation(Self.sidebarMotion) { floating = false } }
    }

    /// 打开侧栏：放得下就直接出来；窗口窄时像系统侧栏那样把窗口往左变宽，内容不动。
    private func showSidebar() {
        if roomy { withAnimation(Self.sidebarMotion) { sidebarVisible = true }; return }
        guard let window = MainWindowFitter.window, !window.styleMask.contains(.fullScreen),
              let screen = (window.screen ?? NSScreen.main)?.visibleFrame, let frame = SidebarLayout.grown(window.frame, in: screen) else {
            withAnimation(Self.sidebarMotion) { floating = true }
            return
        }
        sidebarVisible = true; roomy = true
        window.setFrame(frame, display: true)
    }

    var body: some View {
        @Bindable var router = router
        let inline = !bare && sidebarVisible && roomy
        return HStack(spacing: 0) {
            if account == nil { Color.white } else {
            if inline {
                sidebar.transition(.move(edge: .leading))
                // 单层窗口（NavigationSplitView 观感）：侧栏贴满左侧到顶，和内容之间只留 1px 分隔线。
                Rectangle().fill(.black.opacity(0.07)).frame(width: 1).accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                GeometryReader { area in
                    mainContent.frame(width: area.size.width, height: area.size.height).contentCanvas(height: area.size.height)
                }.environment(\.titleRowTaken, !bare && !inline)
                    // 会员中心盖住当前页面但不卸掉它：关掉后写到一半的内容还在，快捷键也不会穿过去
                    .disabled(router.plansPresented).accessibilityHidden(router.plansPresented)
            }.overlay {
                if router.plansPresented, user != nil {
                    MemberCenterView(covered: announcements.detail != nil || expiring != nil) { router.plansPresented = false }.environment(\.titleRowTaken, !inline)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                // 被盖住的输入框交出焦点，打字和回车不会落到下面的页面
                .onChange(of: router.plansPresented) { _, shown in if shown { NSApp.keyWindow?.makeFirstResponder(nil) } }
                .background(.white)
                .overlayPreferenceValue(TitleRowOwnedKey.self, alignment: .top) { owned in
                    if !bare && !inline && !owned { TitleRowFade() }
                }
                // 模拟面试场次画面不显示侧栏、直接铺满窗口：顶行和红绿灯同一行（Figma 09 · 05），左边从 x 80 起让开红绿灯。
                // 侧栏收起后，开关和铃铛留在内容区左上（17 页 03 · A4）
                .overlay(alignment: .topLeading) {
                    if !bare && !inline {
                        HStack(spacing: 4) {
                            SidebarToggleButton(action: showSidebar)
                            AnnouncementBell(surface: .white)
                        }.frame(height: MainWindowSize.titleRow).padding(.leading, TitleRow.start)
                    }
                }
            }
        }.background(.white)
        .overlay(alignment: .leading) {
            if floating && !bare && account != nil {
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.001).onTapGesture(perform: closeFloating).accessibilityHidden(true)
                    sidebar.shadow(color: .black.opacity(0.16), radius: 24, x: 6)
                }.transition(.move(edge: .leading)).onExitCommand(perform: closeFloating)
            }
        }
        .onGeometryChange(for: Bool.self, of: { SidebarLayout.fits(window: $0.size.width) }) { fits in
            guard fits != roomy else { return }
            withAnimation(Self.sidebarMotion) { roomy = fits; if fits { floating = false } }
        }
        .centeredAlert("安装浏览器插件", isPresented: $pluginNotice) {
            Button("在浏览器打开") { WebBridge.open("/career/applications", api: session.api) }
            Button("知道了", role: .cancel) {}
        } message: { Text("浏览器插件在 Chrome / Edge 中使用，安装包与安装说明在网页版的投递看板页面提供。") }
        // 反馈得积分（10.03–10.05）：整窗页面盖住侧栏，右上角「← 返回」回到原处；登录失效时压在登录页下面，写到一半的反馈还在
        .overlay {
            if router.feedbackShown {
                FeedbackPage(back: { router.feedbackShown = false }).transition(.opacity)
                    .disabled(account == nil).accessibilityHidden(account == nil)
            }
        }
        .overlay { if account == nil { SignInView() } }
        .centeredSheet(isPresented: Binding(get: { announcements.detail != nil }, set: { if !$0 { announcements.detail = nil } })) {
            AnnouncementDetailSheet().environment(announcements)
        }
        .centeredSheet(item: $expiring) { item in
            ExpiryReminder(membership: item.membership, close: { expiring = nil }, renew: { expiring = nil; router.jump(.plans) })
        }
        // 断网时窗口顶行下面常驻一枚警告胶囊（第 16 页 E 组 / Web `PageUpdateNotice`），网络恢复自动消失。
        // 恢复后换成一闪而过的「网络已恢复」（E2 → A1）。
        .overlay(alignment: .top) {
            VStack(spacing: 12) {
                if network.offline { StatusPill(tone: .warn, title: "网络断开了").transition(.opacity) }
                NoticeToast(item: $networkNotice)
            }.padding(.top, MainWindowSize.titleRow)
        }
        .animation(.easeOut(duration: 0.18), value: network.offline)
        .onChange(of: network.offline) { wasOffline, offline in
            networkNotice = wasOffline && !offline ? .done("网络已恢复") : nil
            // 断网时打开的 App 停在「暂时连不上」：网络回来自己再试一次
            if !offline, case .restoring = session.phase, session.errorMessage != nil { Task { await session.restore() } }
        }
        .overlay { XiaohuiFlightLayer(flight: flight) }
        // 通知面板与账户菜单：窗口内浮层，在弹窗下面
        .anchoredPanelHost()
        // 所有弹窗与确认框画在整个窗口正中（设计稿 11-16）；浮层也要拿到 router 与公告，所以宿主放在这两个 environment 里面
        .modalHost(margin: 42)
        // 新手引导的压暗蒙层盖住整个窗口（含侧栏）；各页自己的 host 见到外层宿主后只登记目标、不重复绘制
        .environment(\.coachMarkExternalHost, true).coachMarkHost()
        // 放在所有浮层之后：内容和浮层都从窗口顶边算起，弹窗才真正在窗口正中
        .ignoresSafeArea(.container, edges: .top)
        .environment(router)
        .environment(flight)
        .environment(announcements)
        .environment(billing)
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
        // 会员快到期时提醒续费；已经打开会员中心的不用再提醒
        .task(id: user?.id ?? "") {
            let id = user?.id ?? ""
            billing.reset(account: id); expiring = nil
            guard let member = await billing.load(api: session.api)?.membership, member.renewable, !router.plansPresented,
                  ExpiryReminder.firstToday(account: id) else { return }
            expiring = ExpiringMembership(membership: member)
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
            if user != nil { // 离线示例没有账号，不读首页接口
                // macOS 设计稿 02A1：新用户 / 练第一场 / 日常三种首页，按长期记忆和模拟面试场次自动选
                HomeMemoryView(editResume: { router.jump(.editResume($0)) },
                               practice: { router.jump(.mock($0)) },
                               openMock: { id, _ in router.jump(.mockSession(id)) },
                               navigate: { router.select($0) },
                               practicePlan: { router.jump(.mockPractice($0)) },
                               prepare: { id in router.jump(id.map { .application($0) } ?? .section(.schedule)) },
                               talk: { router.jump(.talk($0)) },
                               // 知识图谱「聊一聊」侧栏：↗ 在对话页接着聊同一条；新建对话后刷新侧栏「最近对话」
                               openChat: { router.jump(.chat($0)) },
                               chatsChanged: reloadChats, openGraph: $router.openGraph)
            } else { Color.white }
        case .datasets: DatasetLibraryView(openDataset: $router.openDataset)
        case .mock:
            MockInterviewView(showSchedule: { router.select(.schedule) }, navigate: { router.select($0) }, incomingFocus: $router.mockFocus,
                              incomingSession: $router.mockSession, incomingPlan: $router.mockPlan, incomingApplication: $router.mockApplication,
                              incomingNote: $router.mockNote, incomingRecords: $router.openMockRecords,
                              fullScreen: $mockFullScreen)
        case .schedule: InterviewScheduleView()
        case .jobs: JobsBoardView(openApplication: $router.openApplication, openMaterials: $router.openMaterials, openImport: $router.openImport, openJob: $router.openJob)
        case .templates:
            TemplatesView(onCreated: { id in router.editResumeID = id.isEmpty ? nil : id; router.select(.resumes) })
        case .resumes:
            ResumesView(focusResumeID: $router.focusResumeID, editResumeID: $router.editResumeID, importRequest: importRequest, createRequest: $router.createResume)
        case .assistant:
            if user != nil, let chat = router.chat {
                AssistantChatView(sessionID: chat.sessionID, initialMessage: nil,
                                  created: { _ in reloadChats() },
                                  deleted: { router.chatDeleted(); reloadChats() },
                                  sessionsChanged: reloadChats,
                                  initialModelID: nil, initialDraft: chat.draft, nudge: chat.nudge, note: chat.note,
                                  runningChanged: { id, running in
                                      if running { agentSessions.runningIDs.insert(id) } else { agentSessions.runningIDs.remove(id) }
                                  })
                    .id(chat.token)
            } else { Color.white }
        case .notes:
            if user != nil { InterviewNotesView(incoming: $router.openNote, direction: $router.openNotesDirection) }
        case .opportunities:
            if user != nil { JobPoolView(incomingJob: $router.openPoolJob, openApplication: { router.jump(.application($0)) }, openCareerProfile: { router.jump(.careerProfile) }) }
        case .account:
            if user != nil { AccountSection(career: $router.careerProfile) }
        }
    }

    private func reloadChats() {
        Task { await agentSessions.load(api: session.api, account: user?.id ?? "") }
    }
}

private struct ExpiringMembership: Identifiable { let membership: MembershipView; var id: String { membership.endTime } }

struct WebActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white).opacity(enabled ? 1 : 0.5).padding(.horizontal, 14).frame(height: 32)
            .glass(.dark, pressed: configuration.isPressed)
    }
}
