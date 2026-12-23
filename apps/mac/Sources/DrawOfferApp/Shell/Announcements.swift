import AppKit
import DrawOfferCore
import SwiftUI

/// 站内消息点开后去哪（服务端关闭 `MEMORY_NUDGES_ENABLED` 时整组接口 404，客户端当作没有消息）。
extension InboxMessage {
    /// 站内路径对应的原生栏目；对不上的交给浏览器打开 Web 同一页面。反馈送的积分打开额度弹窗的积分页。
    var jump: WorkspaceRouter.Jump? {
        if opensCredits { return .credits }
        guard let link = safeLink, let parts = URLComponents(string: link) else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        guard let head = path.first else { return .section(.home) }
        switch head {
        case "mock-interviews":
            if path.count >= 2 { return path[1] == "new" ? .mock(nil) : .mockSession(path[1]) }
            return .section(.mock)
        case "interviews": return .section(.schedule)
        case "assistant", "home": return .section(.home)
        case "career":
            if path.count >= 3, path[1] == "applications" {
                // Web `careerMaterialsPath`：`?materials=<场次>|all` 进这条投递的资料页
                if let materials = parts.queryItems?.first(where: { $0.name == "materials" })?.value, !materials.isEmpty {
                    return .materials(application: path[2], session: materials == "all" ? nil : materials)
                }
                return .application(path[2])
            }
            // 面试复盘 `/career/reviews?session=…&application=…`：进这条投递的详情
            if path.count >= 2, path[1] == "reviews", let id = parts.queryItems?.first(where: { $0.name == "application" })?.value, !id.isEmpty { return .application(id) }
            return .section(.jobs)
        case "resumes":
            if path.count >= 3, path[2] == "edit" { return .editResume(path[1]) }
            return .section(.resumes)
        case "templates": return .section(.templates)
        case "datasets": return .section(.datasets)
        case "account": return .section(.account)
        case "feedback": return .feedback
        default: return nil
        }
    }
}

/// 公告与站内消息，对齐 Web `features/announcements/AnnouncementCenter.tsx`：铃铛未读点（公告未读 + 消息未读）、
/// 一个列表按时间从新到旧混排（读取中/失败/空态）、悬停换出 × 删除、公告详情弹窗（分页点、下一条/知道了）；
/// 打开列表时公告和消息全部标为已读，自动弹出重要公告时只读公告。
@MainActor @Observable
final class AnnouncementCenter {
    enum Status { case idle, loading, ready, error }
    private(set) var items: [Announcement] = []
    private(set) var messages: [InboxMessage] = []
    private(set) var unreadCount = 0
    private(set) var status: Status = .idle
    /// 列表打开那一刻还未读的条目（消息记为 `n:<id>`），蓝点只在这次查看里保留。
    private(set) var freshIDs: Set<String> = []
    var detail: (ids: [String], index: Int)?
    private var fetchedAt = Date.distantPast
    private var owner = ""

    nonisolated static func messageKey(_ id: String) -> String { "n:" + id }

    func reset(account: String) {
        guard owner != account else { return }
        owner = account; items = []; messages = []; unreadCount = 0; status = .idle; freshIDs = []; detail = nil; fetchedAt = .distantPast
    }

    /// 60 秒内的再次刷新复用上次结果（与 Web `REFRESH_INTERVAL_MS` 一致）。
    func refresh(api: any APIClient, force: Bool = false) async {
        guard !owner.isEmpty else { return }
        if !force, status == .ready, Date().timeIntervalSince(fetchedAt) < 60 { return }
        let account = owner
        status = .loading
        do {
            async let announcements = api.careerRequest(path: "/api/announcements", method: "GET", query: [:], body: nil)
            async let inbox = Self.loadMessages(api: api)
            let list = AnnouncementList(json: try await announcements)
            let (messageItems, messageUnread) = try await inbox
            guard account == owner else { return }
            items = list.items; messages = messageItems
            unreadCount = list.unreadCount + messageUnread; status = .ready
        } catch {
            guard account == owner else { return }
            status = .error
        }
        fetchedAt = Date()
    }

    /// 站内消息；服务端关掉时（404）没有消息，不算失败。
    private static func loadMessages(api: any APIClient) async throws -> ([InboxMessage], Int) {
        do {
            let json = try await api.careerRequest(path: "/api/notifications", method: "GET", query: [:], body: nil)
            let count: Int = if case .number(let value) = json["unreadCount"] { Int(value) } else { 0 }
            return ((json["items"]?.items ?? []).map(InboxMessage.init), count)
        } catch APIError.server(status: 404, code: _) {
            return ([], 0)
        }
    }

    private static func read(_ item: Announcement) -> Announcement {
        var json: [String: JSONValue] = ["id": .string(item.id), "level": .string(item.important ? "important" : "normal"),
            "category": .string(item.category), "title": .string(item.title), "body": .string(item.body), "read": .bool(true)]
        if let date = item.publishedAt { json["publishedAt"] = .string(ISO8601DateFormatter().string(from: date)) }
        return Announcement(json: .object(json))
    }

    private func recount() { unreadCount = items.filter { !$0.read }.count + messages.filter { !$0.read }.count }

    /// 先在本地标为已读；请求失败时下次刷新会带回未读状态。
    func markAllRead(api: any APIClient) {
        guard unreadCount > 0 else { return }
        let announcementsUnread = items.contains { !$0.read }, messagesUnread = messages.contains { !$0.read }
        unreadCount = 0
        items = items.map(Self.read)
        messages = messages.map { var message = $0; message.read = true; return message }
        if announcementsUnread { Task { _ = try? await api.careerRequest(path: "/api/announcements/read-all", method: "POST", query: [:], body: nil) } }
        if messagesUnread { Task { _ = try? await api.careerRequest(path: "/api/notifications/read-all", method: "POST", query: [:], body: nil) } }
    }

    func viewList(api: any APIClient) {
        freshIDs = Set(items.filter { !$0.read }.map(\.id) + messages.filter { !$0.read }.map { Self.messageKey($0.id) })
        markAllRead(api: api)
    }

    /// 有未读的重要公告时自动打开详情，从重要的开始（接口已把重要排在前面），可往后翻其余未读。
    /// 这里只读公告，未读消息继续点亮铃铛。
    func autoOpenImportant(api: any APIClient) {
        let unread = items.filter { !$0.read }
        guard detail == nil, unread.contains(where: \.important) else { return }
        detail = (unread.map(\.id), 0)
        items = items.map(Self.read)
        recount()
        Task { _ = try? await api.careerRequest(path: "/api/announcements/read-all", method: "POST", query: [:], body: nil) }
    }

    /// 点开一条消息：记一次打开（服务端同时标已读），返回它要去的地方。
    func openMessage(_ message: InboxMessage, api: any APIClient) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) { messages[index].read = true; recount() }
        Task { _ = try? await api.careerRequest(path: "/api/notifications/\(message.id)/open", method: "POST", query: [:], body: nil) }
    }

    /// 从铃铛删掉一条：消息真删除，公告只对本人隐藏。乐观删除，失败时下次刷新会带回来。
    func removeAnnouncement(_ id: String, api: any APIClient) {
        items.removeAll { $0.id == id }; recount()
        Task { _ = try? await api.careerRequest(path: "/api/announcements/\(id)", method: "DELETE", query: [:], body: nil) }
    }

    func removeMessage(_ id: String, api: any APIClient) {
        messages.removeAll { $0.id == id }; recount()
        Task { _ = try? await api.careerRequest(path: "/api/notifications/\(id)", method: "DELETE", query: [:], body: nil) }
    }
}

/// 顶行铃铛（17 页 03 · A2 / A4）：28 方块、圆角 8，与侧栏开关同一套样式；有未读时右上角 7px 橙点，外圈 1.5px 底色描边。
/// 后台录音上传并入铃铛（12 页 05.1–05.4，Web `AnnouncementBell` + `BackgroundUploadBell`）：上传中外圈一道蓝色进度环、不亮点；
/// 传完亮蓝点、失败或中断亮橙点（优先于未读点）；第一次上传时铃铛下方提示一句「进度在铃铛这里」。
/// 后台导入面试记录（Web `RecordImportBell`）也并进来：导入中外圈是估算进度环，没导入完的亮橙点（优先于上传的点）。
struct AnnouncementBell: View {
    @Environment(SessionStore.self) private var session
    @Environment(AnnouncementCenter.self) private var center
    @Environment(BackgroundUploads.self) private var uploads
    @Environment(RecordImports.self) private var imports
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    /// 铃铛所在的底色，未读点用它描一圈与铃铛分开
    let surface: Color
    @State private var open = false

    var body: some View {
        let bell = uploads.bell
        let importing = imports.items.filter(\.working)
        let busy = bell.progress != nil || !importing.isEmpty
        let warn = imports.items.count > importing.count || bell.dot == .warn
        let dot: Color? = busy ? nil : warn ? NoticeUploadPalette.warn : bell.dot == .info ? V3.blue : center.unreadCount > 0 ? Color(hex: 0xE8791A) : nil
        Button {
            if open { open = false } else { show() }
        } label: {
            SideIconView(icon: .bell, size: 16, line: 1.5)
                .frame(width: 28, height: 28)
                .overlay {
                    if let progress = bell.progress { UploadRing(progress: progress) }
                    else if !importing.isEmpty {
                        // Web `importRing`：各场导入的估算进度取平均
                        TimelineView(.periodic(from: .now, by: 2)) { context in
                            UploadRing(progress: importing.reduce(0) { $0 + $1.progress(now: context.date) } / Double(importing.count))
                        }
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let dot {
                        Circle().fill(dot).frame(width: 7, height: 7).background(Circle().fill(surface).padding(-1.5)).offset(x: 17, y: 4)
                    }
                }
        }.buttonStyle(TitleIconStyle(open: open))
            .help("通知").accessibilityLabel(label(bell))
            .anchoredPanel(isPresented: $open, placement: .below, width: 372) { room in
                NoticeCenterList(maxHeight: room,
                                 pick: { ids, index in open = false; center.detail = (ids, index) },
                                 pickMessage: { message in open = false; openMessage(message) },
                                 leave: { open = false })
            }
            // 05.1：第一次后台上传时在铃铛下方提示一句，点「知道了」或打开铃铛后不再出现
            .anchoredPanel(isPresented: Binding(get: { uploads.hint && !open }, set: { if !$0 { uploads.dismissHint() } }), placement: .below, width: 276) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    Text("录音在后台上传，进度在铃铛这里").font(V3.sans(13.5, weight: .medium)).foregroundStyle(V3.txt)
                    Text("可以先去做别的。关掉 App 会中断，之后选回同一个文件就能接着传。").font(V3.sans(12.5)).foregroundStyle(V3.sub)
                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    Button("知道了") { uploads.dismissHint() }.buttonStyle(.plain).font(V3.sans(12.5, weight: .medium)).foregroundStyle(V3.link)
                }.padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: open) { _, now in if !now { uploads.markSeen() } }
            .onChange(of: uploads.revealed) { _, _ in if !open { show() } }
    }

    private func show() {
        open = true
        uploads.opened()
        Task { await center.refresh(api: session.api, force: true); center.viewList(api: session.api) }
    }

    private func label(_ bell: UploadBellState) -> String {
        if let progress = bell.progress { return "通知，正在上传 \(Int(progress * 100))%" }
        if imports.items.contains(where: \.working) { return "通知，正在导入面试记录" }
        if center.unreadCount > 0 { return "通知，\(center.unreadCount > 99 ? "99+" : String(center.unreadCount)) 条未读" }
        return bell.dot != nil ? "通知，有未读" : "通知"
    }

    /// Web `openMessage`：记一次打开，再去消息指向的页面；原生没有对应栏目的交给浏览器。
    private func openMessage(_ message: InboxMessage) {
        center.openMessage(message, api: session.api)
        if let jump = message.jump, let router { router.jump(jump) }
        else if let link = message.safeLink { WebBridge.open(link, api: session.api) }
    }
}

/// 「重要」标签（Web `.ann-chip-important`）：浅橙底、橙字。
struct NoticeImportantChip: View {
    var body: some View {
        Text("重要").font(V3.sans(12, weight: .medium)).foregroundStyle(Color(hex: 0xB86014))
            .padding(.horizontal, 7).frame(height: 20).background(Color(hex: 0xFDECDF), in: RoundedRectangle(cornerRadius: 5))
    }
}

/// 公告详情（5:32 · 06.1 / 06.2，Web `AnnouncementDialogHost` 680×440）：一行灰字「分类 · 日期」（重要公告前加橙色标签）
/// 与右上角 ×，下面 28 号粗体标题和 15 号正文，正文在弹窗里滚动；底部一道细线，左侧「1 / 3」，右侧墨黑胶囊「下一条 →」或「知道了」。
struct AnnouncementDetailSheet: View {
    @Environment(AnnouncementCenter.self) private var center

    var body: some View {
        let byID = Dictionary(uniqueKeysWithValues: center.items.map { ($0.id, $0) })
        let ids = (center.detail?.ids ?? []).filter { byID[$0] != nil }
        let currentID = center.detail.flatMap { $0.ids.indices.contains($0.index) ? $0.ids[$0.index] : nil }
        let index = currentID.flatMap { ids.firstIndex(of: $0) } ?? -1
        if let currentID, let item = byID[currentID] {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    if item.important { NoticeImportantChip() }
                    Text(item.metaText).font(V3.sans(13)).foregroundStyle(V3Skeleton.faint)
                    Spacer(minLength: 12)
                    Button { center.detail = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .regular)).frame(width: 28, height: 28).contentShape(Rectangle())
                    }.buttonStyle(NoticeCloseStyle()).accessibilityLabel("关闭").padding(.trailing, -8)
                }.frame(height: 20).padding(.top, 32).padding(.horizontal, 40)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(item.title).font(V3.sans(28, weight: .bold)).foregroundStyle(V3.txt).lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                        NativeMarkdownView(source: item.body, size: 15, line: 26).foregroundStyle(Color(hex: 0x3D3D39))
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 40).padding(.top, 10).padding(.bottom, 8)
                }.scrollIndicators(.automatic).frame(maxHeight: .infinity)
                HStack(spacing: 10) {
                    if ids.count > 1 {
                        Text("\(index + 1) / \(ids.count)").font(V3.sans(13)).foregroundStyle(V3Skeleton.faint)
                            .accessibilityLabel("第 \(index + 1) 条，共 \(ids.count) 条")
                    }
                    Spacer()
                    if index < ids.count - 1 {
                        Button { goTo(index + 1, ids: ids) } label: { HStack(spacing: 6) { Text("下一条"); Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)) } }
                            .buttonStyle(AccountPillButtonStyle(kind: .dark, width: 86, height: 35)).keyboardShortcut(.defaultAction)
                    } else {
                        Button("知道了") { center.detail = nil }.buttonStyle(AccountPillButtonStyle(kind: .dark, width: 86, height: 35)).keyboardShortcut(.defaultAction)
                    }
                }.padding(.leading, 40).padding(.trailing, 32).padding(.top, 16).padding(.bottom, 20)
                    .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0xF1F1EF)).frame(height: 1) }
            }
            .modalFrame(width: 680, height: 440)
            .background { Button("") { center.detail = nil }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        } else {
            Color.clear.frame(width: 1, height: 1).onAppear { center.detail = nil }
        }
    }

    private func goTo(_ position: Int, ids: [String]) {
        guard let detail = center.detail, ids.indices.contains(position), let target = detail.ids.firstIndex(of: ids[position]) else { return }
        center.detail = (detail.ids, target)
    }
}

/// `.ann-dialog-close`：28 方块，悬停浅灰底、字转深。
private struct NoticeCloseStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(hover ? V3.txt : V3.fnt)
            .background(hover || configuration.isPressed ? Color(hex: 0xF1F1EF) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .onHover { hover = $0 }
    }
}

enum NoticeUploadPalette {
    static let warn = Color(hex: 0xD9822B)
    static let line = Color(hex: 0xECECEA)
}

/// 套在铃铛外面的进度环（Web `UploadRing`）：r 12.5、1.6 线宽，#E4E4E0 底轨、蓝色进度，从 12 点顺时针走。
struct UploadRing: View {
    let progress: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color(hex: 0xE4E4E0), lineWidth: 1.6)
            Circle().trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(V3.blue, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: progress)
        }.frame(width: 25, height: 25).accessibilityHidden(true).allowsHitTesting(false)
    }
}
