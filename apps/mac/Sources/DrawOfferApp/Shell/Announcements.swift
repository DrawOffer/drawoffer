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

/// 顶行铃铛（Figma「12 · 用户通知」01.03）：28 方块、圆角 8，与侧栏开关同一套样式。
/// 有未读（公告、站内消息、传完还没看过的录音）时右上角一个橙色数字；上传或导入中外圈一道蓝色进度环、不亮标记；
/// 录音没传完、面试记录没导入完时只亮一个橙色圆点（优先于数字）。第一次上传时铃铛下方提示一句进度在哪看。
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
        let unread = unreadTotal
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
                    if !busy, warn {
                        Circle().fill(NoticeUploadPalette.warn).frame(width: 7, height: 7).background(Circle().fill(surface).padding(-1.5)).offset(x: 17, y: 5)
                    } else if !busy, unread > 0 {
                        Text(unread > 99 ? "99+" : String(unread)).font(V3.sans(10, weight: .medium)).foregroundStyle(.white).fixedSize()
                            .padding(.horizontal, 3).frame(minWidth: 14).frame(height: 14)
                            .background(NoticeUploadPalette.warn, in: Capsule())
                            .background(Capsule().fill(surface).padding(-1.5)).offset(x: 14, y: 1)
                            .accessibilityHidden(true)
                    }
                }
        }.buttonStyle(TitleIconStyle(open: open))
            .help("通知").accessibilityLabel(label(bell))
            .anchoredPanel(isPresented: $open, placement: .below, width: 360, corner: 12) { room in
                NoticeCenterList(maxHeight: room,
                                 pick: { ids, index in open = false; center.detail = (ids, index) },
                                 pickMessage: { message in open = false; openMessage(message) },
                                 leave: { open = false })
            }
            // 01.02：第一次后台上传时在铃铛下方提示一句，点「知道了」或打开铃铛后不再出现
            .anchoredPanel(isPresented: Binding(get: { uploads.hint && !open }, set: { if !$0 { uploads.dismissHint() } }), placement: .below, width: 280, corner: 12) { _ in
                VStack(alignment: .leading, spacing: 4) {
                    Text("录音在后台上传，进度在这里").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
                    Text("可以先去做别的。关掉 App 会中断，之后选回同一个文件就能接着传。").font(V3.sans(13)).foregroundStyle(V3.sub)
                        .lineHeight(13, 20).fixedSize(horizontal: false, vertical: true)
                    Button("知道了") { uploads.dismissHint() }.buttonStyle(.plain).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.link)
                        .frame(maxWidth: .infinity, alignment: .trailing).frame(height: 22).padding(.top, 4)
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

    /// 铃铛上的数字：未读公告与站内消息，加上传完还没看过的录音。
    private var unreadTotal: Int { center.unreadCount + uploads.items.filter { $0.status == .done && !$0.seen }.count }

    private func label(_ bell: UploadBellState) -> String {
        if let progress = bell.progress { return "通知，正在上传 \(Int(progress * 100))%" }
        if imports.items.contains(where: \.working) { return "通知，正在导入面试记录" }
        let unread = unreadTotal
        if unread > 0 { return "通知，\(unread > 99 ? "99+" : String(unread)) 条未读" }
        return bell.dot == .warn || !imports.items.isEmpty ? "通知，有需要处理的" : "通知"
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

/// 公告详情（Figma「12 · 用户通知」02）：640×400。一行灰字「分类 · 日期」、28 号衬线标题、16 号正文（超出在弹窗里滚，底部渐隐），
/// 按钮在右下角。有多条未读时左下角「1 / 3」，右下「关闭」+「下一条」；最后一条只有「知道了」。
struct AnnouncementDetailSheet: View {
    @Environment(AnnouncementCenter.self) private var center

    var body: some View {
        let byID = Dictionary(uniqueKeysWithValues: center.items.map { ($0.id, $0) })
        let ids = (center.detail?.ids ?? []).filter { byID[$0] != nil }
        let currentID = center.detail.flatMap { $0.ids.indices.contains($0.index) ? $0.ids[$0.index] : nil }
        let index = currentID.flatMap { ids.firstIndex(of: $0) } ?? -1
        if let currentID, let item = byID[currentID] {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if item.important { NoticeImportantChip() }
                        Text(item.metaText).font(V3.sans(16)).foregroundStyle(V3.sub)
                    }.frame(height: 24)
                    Text(item.title).font(V3.serif(28)).foregroundStyle(V3.txt).lineHeight(28, 40, .serif).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true).help(item.title)
                }.padding(.top, 32).padding(.horizontal, 40)
                ScrollView {
                    Group {
                        if NoticeBody.handles(item.body) { NoticeBody(source: item.body) }
                        else { NativeMarkdownView(source: item.body, size: 16, line: 28).foregroundStyle(V3.sub) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 40).padding(.bottom, 40)
                }
                .id(item.id)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.white.opacity(0), .white], startPoint: .top, endPoint: .bottom).frame(height: 40).allowsHitTesting(false)
                }
                .padding(.top, 16)
                HStack(spacing: 12) {
                    if ids.count > 1 {
                        Text("\(index + 1) / \(ids.count)").font(V3.sans(13)).foregroundStyle(V3.quiet)
                            .accessibilityLabel("第 \(index + 1) 条，共 \(ids.count) 条")
                    }
                    Spacer()
                    if index < ids.count - 1 {
                        Button("关闭") { center.detail = nil }.buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 104))
                        Button("下一条") { goTo(index + 1, ids: ids) }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 104)).keyboardShortcut(.defaultAction)
                    } else {
                        Button("知道了") { center.detail = nil }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 104)).keyboardShortcut(.defaultAction)
                    }
                }.padding(.leading, 40).padding(.trailing, 36).padding(.bottom, 24)
            }
            .modalFrame(width: 640, height: 400)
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

/// 公告正文的排版（02.06 / 02.07）：小标题 16 Medium 墨色，正文与列表 16/28 灰字，段与段隔 16。
/// 公共的 `NativeMarkdownView` 标题字号偏大，这里只处理公告用到的标题、列表、引用和行内样式。
private struct NoticeBody: View {
    private struct Line {
        enum Kind { case heading, bullet, text }
        let kind: Kind
        let text: AttributedString
        let gap: Bool
    }
    let source: String
    /// 表格、代码块和图片交给公共的 `NativeMarkdownView`。
    static func handles(_ source: String) -> Bool { !["```", "![", "|--", "| --", "|:-", "| :-"].contains(where: source.contains) }

    private var lines: [Line] {
        var out: [Line] = [], blank = false
        for raw in source.components(separatedBy: .newlines) {
            var text = raw.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { blank = true; continue }
            var kind = Line.Kind.text
            let level = text.prefix(while: { $0 == "#" }).count
            if level > 0, text.dropFirst(level).hasPrefix(" ") { kind = .heading; text = String(text.dropFirst(level + 1)) }
            else if text.hasPrefix("- ") || text.hasPrefix("* ") { kind = .bullet; text = String(text.dropFirst(2)) }
            else if text.hasPrefix("> ") { text = String(text.dropFirst(2)) }
            // 小标题上面总是隔开，紧跟小标题的那一行不再隔
            let gap = !out.isEmpty && (kind == .heading || (blank && out.last?.kind != .heading))
            let styled = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
            out.append(Line(kind: kind, text: styled, gap: gap))
            blank = false
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 0) {
                    if line.kind == .bullet {
                        Circle().fill(V3.quiet).frame(width: 4, height: 4).padding(.leading, 5).padding(.trailing, 11).padding(.top, 12).accessibilityHidden(true)
                    }
                    Text(line.text).font(V3.sans(16, weight: line.kind == .heading ? .medium : .regular))
                        .foregroundStyle(line.kind == .heading ? V3.txt : V3.sub).lineHeight(16, 28)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                .padding(.top, line.gap ? 16 : 0)
                .accessibilityAddTraits(line.kind == .heading ? .isHeader : [])
            }
        }.tint(V3.link)
    }
}

enum NoticeUploadPalette {
    static let warn = Color(hex: 0xD9730D)
    static let line = Color(hex: 0xE8E8E4)
}

/// 套在铃铛外面的进度环（Web `UploadRing`）：26 直径、2 线宽，#E4E4E0 底轨、蓝色进度，从 12 点顺时针走。
struct UploadRing: View {
    let progress: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color(hex: 0xE4E4E0), lineWidth: 2)
            Circle().trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(V3.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: progress)
        }.frame(width: 26, height: 26).accessibilityHidden(true).allowsHitTesting(false)
    }
}
