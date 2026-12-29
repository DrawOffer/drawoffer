import AppKit
import DrawOfferCore
import SwiftUI

/// 工作区侧栏，按 macOS 设计稿第 17 页 03「外壳与小窗口优化」方案 A（Figma NuYmNOz50Af48mtAaj1kZA 315:22，2026-12-23）：
/// 不放 logo；顶行 52 高，红绿灯、侧栏开关、铃铛同一中线；图标导航；「最近对话」右侧「新对话」入口（02B·01 方案 A）；
/// 底部账户行两行字（名字、会员档位），上方不画线。
struct WorkspaceSidebar: View {
    @Environment(SessionStore.self) private var session
    @Binding var selection: WorkspaceSection?
    let activeChatID: String?
    let sessions: AgentSessionsModel
    let openChat: (String) -> Void
    let newChat: () -> Void
    let openPlans: () -> Void
    let openCareerProfile: () -> Void
    let chatDeleted: (String) -> Void
    let toggleSidebar: () -> Void

    static let width: CGFloat = 240
    static let background = Color(hex: 0xF6F6F4)

    @State private var collapsed: Set<String> = []
    @State private var showAll = false
    @State private var userMenu = false
    @State private var userHover = false
    @Environment(BillingStore.self) private var billing: BillingStore?

    private var user: User? {
        if case .signedIn(let user) = session.phase { return user }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 顶行 52 高，开关和铃铛与红绿灯同一水平中线（y=26）；左 88 起是侧栏开关（全屏没有红绿灯，移到左边），右侧铃铛与导航行右边对齐
            HStack(spacing: 0) {
                SidebarToggleButton(action: toggleSidebar).padding(.leading, TitleRow.start)
                Spacer()
                AnnouncementBell(surface: Self.background).padding(.trailing, 8)
            }.frame(height: MainWindowSize.titleRow).background(Self.background).titleRowAbove()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(WorkspaceSection.sidebar) { section in navRow(section) }
                    }
                    if user != nil {
                        group("pin")
                        group("recent")
                    }
                }.padding(.horizontal, 8).padding(.top, 4)
            }.scrollIndicators(.never)
            Spacer(minLength: 8)
            userEntry.padding(.horizontal, 8).padding(.bottom, 8)
        }
        .frame(width: Self.width)
        .background(Self.background)
    }

    /// 导航行：224×32、圆角 8；图标 17 在左 10，文字 14 在左 38；选中 7% 黑底、图标和文字都是墨色、文字 Medium，没选中的浅一档。
    private func navRow(_ section: WorkspaceSection) -> some View {
        let active = selection == section && (section != .home || activeChatID == nil)
        return Button { selection = section } label: {
            HStack(spacing: 11) {
                SideIconView(icon: section.sidebarIcon)
                    .foregroundStyle(active ? V3.txt : V3.fnt)
                Text(section.title).font(.system(size: 14, weight: active ? .medium : .regular)).foregroundStyle(active ? V3.txt : Color(hex: 0x33332F))
                Spacer(minLength: 0)
            }.padding(.leading, 10).frame(height: 32).contentShape(Rectangle())
        }.buttonStyle(SideRowStyle(active: active)).accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder private func group(_ key: String) -> some View {
        let label = key == "pin" ? "置顶" : "最近对话"
        let items = sessions.sessions.filter { ($0["pinned"]?.bool == true) == (key == "pin") }
        if key == "recent" || !items.isEmpty {
            groupHeader(key, label: label)
            if !collapsed.contains(key) {
                VStack(alignment: .leading, spacing: 2) {
                    switch sessions.status {
                    case .loading, .idle:
                        VStack(alignment: .leading, spacing: 20) {
                            V3Skeleton(width: 132, height: 10); V3Skeleton(width: 96, height: 10)
                        }.padding(.horizontal, 10).padding(.vertical, 11).accessibilityElement(children: .ignore).accessibilityLabel("正在读取对话…")
                    case .error: muted("对话列表暂时无法读取")
                    case .ready:
                        if items.isEmpty { muted(key == "pin" ? "还没有置顶对话" : "还没有对话") }
                        let limit = key == "pin" || showAll ? 30 : 5
                        ForEach(Array(items.prefix(limit)), id: \.["id"]) { item in
                            SessionRow(item: item, active: selection == .assistant && activeChatID == item.text("id"),
                                       sessions: sessions, open: { openChat(item.text("id")) },
                                       deleted: { chatDeleted(item.text("id")) })
                        }
                        if key == "recent" && items.count > 5 {
                            Button(showAll ? "收起" : "查看全部") { showAll.toggle() }
                                .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(V3.fnt)
                                .padding(.leading, 10).frame(height: 28)
                        }
                    }
                }
            }
        }
    }

    /// 分组标题：12 号 #6c6c65，左 10、上 22、下 6；「最近对话」可折叠，右侧常显「新对话」（笔图标 + Medium 字，深一档）。
    private func groupHeader(_ key: String, label: String) -> some View {
        let isCollapsed = collapsed.contains(key)
        let toggle = { if isCollapsed { collapsed.remove(key) } else { collapsed.insert(key) } }
        return HStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 4) {
                    Text(label)
                    SideIconView(icon: .down).rotationEffect(.degrees(isCollapsed ? -90 : 0))
                }.frame(height: 18).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(isCollapsed ? "展开\(label)" : "收起\(label)")
            Spacer()
            if key == "recent" {
                Button(action: newChat) {
                    HStack(spacing: 4) {
                        SideIconView(icon: .pen)
                        Text("新对话").fontWeight(.medium)
                    }.padding(.horizontal, 6).frame(height: 20).contentShape(Rectangle())
                }.buttonStyle(SideIconStyle()).help("新建对话")
            }
        }.font(.system(size: 12)).foregroundStyle(V3.fnt)
            .padding(.leading, 10).padding(.trailing, 4).padding(.top, 22).padding(.bottom, 6)
    }

    private func muted(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(V3.fnt).padding(.horizontal, 10).padding(.vertical, 4)
    }

    /// 账户行：48 高、圆角 10；头像 30，名字 13.5 Medium，下面一行档位 12，右侧上下箭头；点开账户菜单。
    @ViewBuilder private var userEntry: some View {
        if let user {
            let name = user.nickname.isEmpty ? (user.email ?? "我") : user.nickname
            Button { userMenu.toggle() } label: {
                HStack(spacing: 10) {
                    UserAvatar(user: user, size: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(name).font(.system(size: 13.5, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 19)
                        if let tier = billing?.summary?.tierLabel { Text(tier).font(.system(size: 12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 16) }
                    }
                    Spacer(minLength: 0)
                    SideIconView(icon: .updown).foregroundStyle(V3.fnt)
                }.padding(.horizontal, 8).frame(height: 48).contentShape(Rectangle())
                    .background(userMenu ? .black.opacity(0.07) : selection == .account || userHover ? .black.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 10))
                    .onHover { userHover = $0 }
            }.buttonStyle(.plain).accessibilityLabel("打开个人菜单，当前账号：\(name)")
                .anchoredPanel(isPresented: $userMenu, placement: .above, width: 288, corner: 12) { _ in
                    UserMenu(user: user, openPlans: { userMenu = false; openPlans() },
                             openAccount: { userMenu = false; selection = .account },
                             openCareerProfile: { userMenu = false; openCareerProfile() },
                             close: { userMenu = false })
                }
        }
    }
}

/// 侧栏开关（28 方钮）：侧栏收起时也浮在内容区同一位置，保证随时能再打开。
struct SidebarToggleButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            SideIconView(icon: .side, size: 16, line: 1.5)
        }.buttonStyle(TitleIconStyle()).help("显示或隐藏侧栏").accessibilityLabel("显示或隐藏侧栏")
            .keyboardShortcut("s", modifiers: [.command, .control])
    }
}

/// 顶行的图标钮（侧栏开关、铃铛）：28 方块、圆角 8；悬停 5% 黑底，按下或展开时 7%。
struct TitleIconStyle: ButtonStyle {
    var open = false
    func makeBody(configuration: Configuration) -> some View {
        HoverRegion { hovering in
            configuration.label.foregroundStyle(V3.sub).frame(width: 28, height: 28)
                .background(.black.opacity(open || configuration.isPressed ? 0.07 : hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.titleRowControl()
    }
}

/// 导航与对话行：选中 7% 黑、悬停 4% 黑，圆角 8。
private struct SideRowStyle: ButtonStyle {
    let active: Bool
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(active ? .black.opacity(0.07) : hovering || configuration.isPressed ? .black.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .onHover { hovering = $0 }
    }
}

extension WorkspaceSection {
    /// 第 17 页侧栏的线性图标（设计稿矢量，见 `SideIcon`）；其余分区不在侧栏导航里。
    var sidebarIcon: SideIcon {
        switch self {
        case .home: .home
        case .resumes: .doc
        case .templates: .layout
        case .jobs: .kanban
        case .schedule: .cal
        case .mock: .mic
        case .notes: .book
        case .opportunities: .brief
        default: .folder
        }
    }
}

/// 对话行：悬停出现 ⋯；置顶、行内重命名（Enter 保存、Esc 取消、120 字）与删除确认。
private struct SessionRow: View {
    @Environment(SessionStore.self) private var session
    let item: JSONValue
    let active: Bool
    let sessions: AgentSessionsModel
    let open: () -> Void
    let deleted: () -> Void
    @State private var hovering = false
    @State private var renaming = false
    @State private var draft = ""
    @State private var confirming = false
    @State private var busy = false
    @State private var pinError = false
    @FocusState private var focused: Bool

    private var id: String { item.text("id") }
    private var title: String { item.text("title").isEmpty ? "新对话" : item.text("title") }
    private var pinned: Bool { item["pinned"]?.bool == true }
    private var running: Bool { sessions.runningIDs.contains(id) }

    var body: some View {
        if renaming {
            VStack(alignment: .leading, spacing: 3) {
                TextField("", text: $draft).textFieldStyle(.plain).font(.system(size: 14)).focused($focused)
                    .padding(.horizontal, 10).frame(width: 224, height: 32)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: 0x1D1D1B)))
                    .accessibilityLabel("重命名对话 \(title)")
                    .onSubmit { save() }
                    .onExitCommand { draft = title; renaming = false }
                    .onChange(of: draft) { if draft.count > 120 { draft = String(draft.prefix(120)) } }
                    .onChange(of: focused) { if !focused && renaming { save() } }
                Text("Enter 保存 · Esc 取消").font(.system(size: 12)).foregroundStyle(V3.fnt).padding(.leading, 10).padding(.top, 2).padding(.bottom, 3)
            }.onAppear { focused = true }
        } else {
            // 第 17 页对话行：224×32、14px 黑字、左 10 右 36 留给 ⋯；悬停 4% 黑、当前 7% 黑。
            ZStack(alignment: .trailing) {
                Button(action: open) {
                    Text(title).font(.system(size: 14, weight: active ? .medium : .regular)).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10).padding(.trailing, 36)
                        .frame(height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).help(title)
                Menu {
                    rowActions
                } label: { Image(systemName: "ellipsis").font(.system(size: 12)).frame(width: 24, height: 24) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .foregroundStyle(Color(hex: 0x6C6C65)).padding(.trailing, 6)
                    // 与 Web 一样悬停才显示；保留极低不透明度让键盘与读屏仍能找到它。
                    .opacity(hovering ? 1 : 0.001).accessibilityLabel("\(title) 的更多操作")
            }
            .frame(width: 224, height: 32)
            .foregroundStyle(active ? V3.txt : Color(hex: 0x33332F))
            .background(active ? .black.opacity(0.07) : (hovering ? .black.opacity(0.04) : .clear), in: RoundedRectangle(cornerRadius: 8))
            .onHover { hovering = $0 }
            .contextMenu { rowActions }
            .centeredAlert("置顶状态保存失败，请重试", isPresented: $pinError) { Button("知道了", role: .cancel) {} }
            .centeredConfirmation("删除这条对话？", isPresented: $confirming) {
                Button(busy ? "正在删除…" : "删除", role: .destructive) { Task { await remove() } }.disabled(busy)
                Button("取消", role: .cancel) {}
            } message: { Text("「\(title)」及其中的全部消息将被永久删除。\n此操作无法撤销。") }
        }
    }

    /// 对话菜单（02B·01 方案 A）：16 号灰色细线圆角图标 + 置顶 / 重命名 / 删除。
    @ViewBuilder private var rowActions: some View {
        Button { Task { await togglePin() } } label: { Label(pinned ? "取消置顶" : "置顶", systemImage: pinned ? "pin.slash" : "pin") }.disabled(busy)
        Button { draft = title; renaming = true } label: { Label("重命名", systemImage: "pencil") }
        Divider()
        Button(role: .destructive) { confirming = true } label: { Label("删除", systemImage: "trash") }.disabled(running)
    }

    private func save() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = false
        guard !value.isEmpty, value != title else { return }
        Task { try? await sessions.rename(api: session.api, id: id, title: value) }
    }

    private func togglePin() async {
        busy = true; defer { busy = false }
        do { try await sessions.setPinned(api: session.api, id: id, pinned: !pinned) } catch { pinError = true }
    }

    private func remove() async {
        busy = true; defer { busy = false }
        do { try await sessions.delete(api: session.api, id: id); deleted() } catch {}
    }
}

/// 个人菜单（Figma 01 页 420:5580，Web `UserMenu.tsx`）：头像、名字和方案，下面是会员中心（剩余积分）、求职画像、个人设置与退出登录。
private struct UserMenu: View {
    @Environment(SessionStore.self) private var session
    @Environment(BillingStore.self) private var billing: BillingStore?
    let user: User
    let openPlans: () -> Void
    let openAccount: () -> Void
    let openCareerProfile: () -> Void
    let close: () -> Void
    @State private var loggingOut = false

    var body: some View {
        let summary = billing?.summary
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                UserAvatar(user: user, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(user.nickname.isEmpty ? (user.email ?? "我") : user.nickname).font(.system(size: 15, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 22)
                    Text(summary?.tierLabel ?? " ").font(.system(size: 12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 18)
                }
            }.padding(.horizontal, 10).padding(.vertical, 6)
            divider
            item("会员中心", symbol: "crown", trailing: summary.map { "\($0.availableText) 积分" } ?? "—", warn: summary?.exhausted == true, action: openPlans)
            item("求职画像", symbol: "person", action: openCareerProfile)
            item("个人设置", symbol: "gearshape", action: openAccount)
            divider
            item(loggingOut ? "正在退出…" : "退出登录", symbol: "rectangle.portrait.and.arrow.right") {
                guard !loggingOut else { return }
                loggingOut = true
                close()
                Task { await session.signOut() }
            }.disabled(loggingOut)
        }.padding(8)
            .task { await billing?.load(api: session.api) }
    }

    private var divider: some View { Rectangle().fill(V3.line).frame(height: 1).padding(.vertical, 6).padding(.horizontal, 2) }

    private func item(_ title: String, symbol: String, trailing: String? = nil, warn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(V3.sub).frame(width: 16, height: 16)
                Text(title).font(.system(size: 14)).foregroundStyle(V3.txt).frame(maxWidth: .infinity, alignment: .leading)
                if let trailing { Text(trailing).font(.system(size: 13)).foregroundStyle(warn ? V3.red : V3.fnt).fixedSize() }
            }.padding(.horizontal, 10).frame(height: 36).contentShape(Rectangle())
        }.buttonStyle(MenuRowStyle(corner: 8))
    }
}

struct MenuRowStyle: ButtonStyle {
    var corner: CGFloat = 6
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed || hovering ? V3.field : .clear, in: RoundedRectangle(cornerRadius: corner))  // `.v3-menu-item:hover`
            .onHover { hovering = $0 }
    }
}

/// 头像：默认头像（本机或公共 OSS 地址，见 `User.isDefaultAvatar`）用随包的羽毛 Logo，私有头像经桌面会话下载。
struct UserAvatar: View {
    @Environment(SessionStore.self) private var session
    let user: User
    let size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else {
                Text(String((user.nickname.isEmpty ? (user.email ?? "我") : user.nickname).prefix(1)))
                    .font(.system(size: size * 0.4, weight: .medium)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0x17191C))
            }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
            .task(id: user.avatarURL ?? "") { await load() }
    }

    private func load() async {
        guard let path = user.avatarURL, !path.isEmpty else { image = nil; return }
        if User.isDefaultAvatar(path) {
            image = BundledImage.named("AppIcon")
            return
        }
        image = (try? await session.api.accountAvatar(path: path)).flatMap(NSImage.init(data:))
    }
}

/// 侧栏里的小文字钮（新对话）：平时深灰，悬停 5% 黑底、文字转墨色。
struct SideIconStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(hovering ? V3.txt : V3.sub)
            .background(hovering ? .black.opacity(0.05) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .onHover { hovering = $0 }
    }
}
