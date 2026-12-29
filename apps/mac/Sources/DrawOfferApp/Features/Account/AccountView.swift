import AppKit
import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

/// `/account` 与 `/account/career-profile`：求职画像是账号下的独立页面，左上角返回账号设置。
struct AccountSection: View {
    @Binding var career: Bool
    var body: some View {
        if career { CareerProfileView(back: { career = false }) } else { AccountView() }
    }
}

/// 账号设置（Figma 01 页 417:549 / 417:818；Web `AccountPage.tsx`）：左边一张工牌（头像、昵称、方案）加积分和空间用量，
/// 右边是偏好、插件与小程序、API Key，最后一行是反馈、条款和退出登录。窄窗口改成上下排。
/// 桌面端不提供修改密码、微信绑定和注销账号（后端只接受 Web Cookie）。
struct AccountView: View {
    @Environment(SessionStore.self) private var session
    @Environment(BillingStore.self) private var billing: BillingStore?
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    @State private var profile: JSONValue?
    @State private var loading = true
    @State private var loadFailed = false
    @State private var reload = UUID()
    @State private var avatar: NSImage?
    @State private var toast: AccountToast?
    @State private var avatarOpen = false
    @State private var logoutOpen = false
    @State private var loggingOut = false

    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private var user: JSONValue { profile?["user"] ?? .null }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                Group {
                    if profile != nil { content(width: geometry.size.width) }
                    else if loading { V3Loading("正在加载个人资料…", retry: { reload = UUID() }).font(V3.sans(13)).frame(maxWidth: .infinity, minHeight: 240).padding(.top, 120) }
                    else if loadFailed {
                        VStack(spacing: 10) {
                            Text("暂时无法读取个人资料").font(V3.serif(18)).foregroundStyle(V3.txt)
                            Text("请检查网络连接后重新加载。").font(V3.sans(13)).foregroundStyle(V3.sub)
                            Button("重新加载") { loading = true; reload = UUID() }.buttonStyle(V3ButtonStyle(kind: .ghost)).padding(.top, 6)
                        }.frame(maxWidth: .infinity).padding(.top, 160)
                    }
                }.frame(maxWidth: .infinity)
            }.scrollIndicators(.never)
        }
        .background(Color.white)
        .overlay(alignment: .top) { if let toast { AccountToastView(toast: toast) { self.toast = nil } } }
        .task(id: "\(account)|\(reload)") { await load() }
        .centeredSheet(isPresented: $avatarOpen) {
            AccountAvatarSheet(user: user, avatar: avatar, close: { avatarOpen = false }, updated: apply,
                               saved: { avatarOpen = false; toast = .init(kind: .success, title: $0) },
                               notice: { toast = .init(kind: .error, title: $0) })
        }
        .centeredSheet(isPresented: $logoutOpen) {
            V3StandardDialog(title: "确认退出登录？", subtitle: "退出后需要重新登录。", width: 400, close: { if !loggingOut { logoutOpen = false } }, note: { EmptyView() }) {
                Button("取消") { logoutOpen = false }.buttonStyle(AccountPillButtonStyle(kind: .ghost, width: 80, height: 36)).disabled(loggingOut)
                Button(loggingOut ? "正在退出…" : "退出登录") { Task { await logout() } }
                    .buttonStyle(AccountPillButtonStyle(kind: .danger, width: 100, height: 36)).disabled(loggingOut).keyboardShortcut(.defaultAction)
            }
        }
    }

    @ViewBuilder private func content(width: CGFloat) -> some View {
        let badge = AccountBadge(user: user, avatar: avatar, summary: billing?.summary, changeAvatar: { avatarOpen = true }, saveName: saveNickname,
                                 copied: { toast = $0 ? .init(kind: .success, title: "用户 ID 已复制") : .init(kind: .error, title: "复制失败，请手动选择复制。") },
                                 open: { router?.jump($0) })
        // 右栏最少要 460 才放得下偏好和两块插件，不够就上下排
        if width >= 268 + 40 + 460 + 80 {
            HStack(alignment: .top, spacing: min(87, width - 268 - 460 - 80)) {
                badge
                settings.frame(maxWidth: 608).padding(.top, 64)
            }.padding(.horizontal, 40).padding(.bottom, 48)
        } else {
            VStack(spacing: 48) {
                badge
                settings.frame(maxWidth: 608)
            }.padding(.horizontal, 32).padding(.bottom, 48)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 32) {
            AccountPreferencesSection(notify: { toast = $0 }).id(account)
            AccountClientsSection()
            AccountApiKeySection(notify: { toast = $0 })
            HStack(spacing: 20) {
                Button("反馈得积分") { router?.jump(.feedback) }
                Button("隐私政策") { WebBridge.open("/privacy", api: session.api) }
                Button("用户协议") { WebBridge.open("/terms", api: session.api) }
                Spacer(minLength: 0)
                Button("退出登录") { logoutOpen = true }.foregroundStyle(V3.red)
            }.buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.sub).frame(height: 24)
        }
    }

    private func apply(_ next: JSONValue) {
        guard case .object(var fields) = profile ?? .object([:]) else { return }
        let before = user.text("avatar_url")
        fields["user"] = next; profile = .object(fields)
        session.updateNickname(next.text("nickname"))
        if next.text("avatar_url") != before || next.text("avatar_url").isEmpty { session.updateAvatar(next.text("avatar_url").nonEmptyValue) }
        Task { await loadAvatar() }
    }

    // MARK: 动作

    private func load() async {
        let owner = account
        guard !owner.isEmpty else { return }
        loadFailed = false
        defer { if owner == account { loading = false } }
        async let refreshed = billing?.load(api: session.api)
        do {
            let value = try await session.api.careerRequest(path: "/api/account/profile", method: "GET", query: [:], body: nil)
            guard owner == account else { return }
            profile = value
            session.updateNickname(value["user"]?.text("nickname") ?? "")
            await loadAvatar()
        } catch is CancellationError {
        } catch {
            if profile == nil { loadFailed = true }
        }
        _ = await refreshed
    }

    private func loadAvatar() async {
        let path = user.text("avatar_url")
        guard !path.isEmpty else { avatar = nil; return }
        if User.isDefaultAvatar(path) { avatar = BundledImage.named("AppIcon"); return }
        avatar = (try? await session.api.accountAvatar(path: path)).flatMap(NSImage.init(data:))
    }

    /// 返回 nil 表示保存成功，否则是要显示在输入框下的错误。
    private func saveNickname(_ name: String) async -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 50 else { return "昵称需要 1–50 个字符。" }
        guard trimmed != user.text("nickname") else { return nil }
        do {
            apply(try await session.api.careerRequest(path: "/api/account/profile", method: "PATCH", query: [:], body: .object(["nickname": .string(trimmed)])))
            toast = .init(kind: .success, title: "昵称已保存")
            return nil
        } catch { return AccountRequest.errorMessage(error, fallback: "昵称保存失败，请稍后重试。") }
    }

    private func logout() async {
        guard !loggingOut else { return }
        loggingOut = true
        await session.signOut()
        loggingOut = false
        logoutOpen = false
    }
}

// MARK: - 共用小件

struct AccountHairline: View {
    var body: some View { Rectangle().fill(V3.line).frame(height: 1) }
}

/// 弹窗里的胶囊按钮（稿内 `DrawOffer / V3 / Button`）：墨黑实心 / 白底浅描边，14 中粗字，32 高；`width` 为最小宽度。
struct AccountPillButtonStyle: ButtonStyle {
    enum Kind { case dark, ghost, danger }
    var kind: Kind
    var width: CGFloat? = nil
    var height: CGFloat = 32
    var size: CGFloat = 14
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label.font(V3.sans(size, weight: .medium)).lineLimit(1).fixedSize()
            .foregroundStyle(kind == .ghost ? V3.txt : Color.white)
            .padding(.horizontal, 16).frame(minWidth: width, minHeight: height, maxHeight: height)
            .glass(kind == .dark ? .dark : kind == .danger ? .danger : .light, pressed: pressed).opacity(enabled ? 1 : 0.38)
    }
}

struct AvatarCircle: View {
    let image: NSImage?
    let initial: String
    let size: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Text(initial).font(.system(size: size * 0.4, weight: .medium)).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(V3.txt) }
        }.frame(width: size, height: size).clipShape(Circle())
    }
}

struct AccountToast: Equatable {
    enum Kind { case success, error, warn }
    let kind: Kind
    let title: String
    var message: String? = nil
}

/// 账号页与求职画像的提示：走第 16 页「顶部提示栏统一」的 `NoticeToast`，居中浮在页面顶部 20pt。
struct AccountToastView: View {
    let toast: AccountToast
    let dismiss: () -> Void
    @State private var item: NoticeToastItem?
    var body: some View {
        NoticeToast(item: $item).padding(.top, 20)
            .onAppear { item = Self.item(toast) }
            .onChange(of: toast) { _, next in item = Self.item(next) }
            .onChange(of: item) { _, next in if next == nil { dismiss() } }
    }
    private static func item(_ toast: AccountToast) -> NoticeToastItem {
        switch toast.kind {
        case .success: return .done(toast.title, toast.message)
        case .error: return .failed(toast.title, toast.message)
        case .warn: return .attention(toast.title, toast.message)
        }
    }
}

// MARK: - 更换头像（446 宽，Figma 412:6580）

private struct AccountAvatarSheet: View {
    @Environment(SessionStore.self) private var session
    let user: JSONValue
    let avatar: NSImage?
    let close: () -> Void
    let updated: (JSONValue) -> Void
    let saved: (String) -> Void
    let notice: (String) -> Void

    @State private var image: NSImage?
    @State private var draft: AvatarCrop.Draft?
    @State private var removeAvatar = false
    @State private var saving = false
    @State private var error: String?
    @State private var dragStart: AvatarCrop.Draft?

    /// 裁剪区 472×240，圆窗直径 178（按 178/264 缩小显示）。
    private let scale = 178 / AvatarCrop.window
    private var currentAvatar: NSImage? { removeAvatar ? nil : avatar }
    private var initial: String { String((user.text("nickname").nonEmptyValue ?? "我").prefix(1)) }
    private var changed: Bool { draft != nil || (removeAvatar && !user.text("avatar_url").isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("更换头像").font(V3.serif(20)).foregroundStyle(V3.txt).frame(height: 28)
            Text("支持 JPG、PNG、WebP，最大 10 MB。").font(V3.sans(13)).foregroundStyle(V3.fnt).frame(height: 20).padding(.top, 4)
            crop.padding(.top, 20)
            HStack(spacing: 14) {
                Text("缩放").font(V3.sans(13)).foregroundStyle(V3.fnt)
                Slider(value: Binding(get: { draft?.zoom ?? 1 }, set: { value in if var next = draft { next.zoom = value; draft = AvatarCrop.clamp(next) } }),
                       in: AvatarCrop.minZoom...AvatarCrop.maxZoom).controlSize(.small).tint(V3.txt).disabled(draft == nil || saving).accessibilityLabel("缩放")
            }.frame(height: 21).padding(.top, 20)
            if let error { Text(error).font(V3.sans(12)).foregroundStyle(V3.red).padding(.top, 10) }
            HStack(spacing: 16) {
                Button { Task { await pick() } } label: {
                    HStack(spacing: 2) { Image(systemName: "arrow.up.to.line").font(.system(size: 13)); Text("重新选择") }
                }.buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(Color(hex: 0x2966D9)).disabled(saving)
                Button("移除头像") { draft = nil; image = nil; removeAvatar = true }.buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.fnt)
                    .disabled(saving || (draft == nil && currentAvatar == nil)).opacity(saving || (draft == nil && currentAvatar == nil) ? 0.4 : 1)
                Spacer()
                HStack(spacing: 8) {
                    Button("取消", action: close).buttonStyle(AccountPillButtonStyle(kind: .ghost, width: 80, height: 36)).disabled(saving)
                    Button(saving ? "保存中…" : "保存") { Task { await save() } }.buttonStyle(AccountPillButtonStyle(kind: .dark, width: 100, height: 36))
                        .disabled(saving || !changed).keyboardShortcut(.defaultAction)
                }
            }.padding(.top, 24)
        }
        .padding(24).frame(width: 520)
        .background { Button("", action: close).keyboardShortcut(.cancelAction).disabled(saving).opacity(0).accessibilityHidden(true) }
    }

    /// 472×240、圆角 10 的深色区；圆窗外 45% 墨黑遮罩 + 白色描边；还没选图时底部有「点击选择图片」提示（稿内选图后无提示）。
    private var crop: some View {
        let window = AvatarCrop.window * scale
        return ZStack {
            V3.txt
            Group {
                if let draft, let image {
                    let layout = AvatarCrop.layout(draft)
                    Image(nsImage: image).resizable().frame(width: layout.renderedWidth * scale, height: layout.renderedHeight * scale)
                        .offset(x: draft.offsetX * scale, y: draft.offsetY * scale)
                } else {
                    AvatarCircle(image: currentAvatar, initial: initial, size: window)
                }
            }
            Rectangle().fill(V3.txt.opacity(0.45))
                .mask { Rectangle().overlay(Circle().frame(width: window, height: window).blendMode(.destinationOut)).compositingGroup() }
            Circle().stroke(.white, lineWidth: 2).frame(width: window, height: window)
            if draft == nil {
                Text("点击选择图片").font(V3.sans(11, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 12).frame(height: 22)
                    .background(V3.txt.opacity(0.8), in: Capsule()).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10)
            }
        }
        .frame(width: 472, height: 240).clipShape(RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
        .onTapGesture { if draft == nil { Task { await pick() } } }
        .gesture(DragGesture(minimumDistance: 1).onChanged { value in
            guard let current = draft, !saving else { return }
            let start = dragStart ?? current
            if dragStart == nil { dragStart = current }
            var next = start
            next.offsetX = start.offsetX + value.translation.width / scale
            next.offsetY = start.offsetY + value.translation.height / scale
            draft = AvatarCrop.clamp(next)
        }.onEnded { _ in dragStart = nil })
        .accessibilityElement().accessibilityLabel(draft == nil ? "头像区域，点击选择图片" : "头像裁剪区域，可拖动调整")
        .accessibilityAddTraits(.isButton).accessibilityAction { if draft == nil { Task { await pick() } } }
    }

    private func pick() async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .webP]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 10 * 1024 * 1024 { notice("头像图片不能超过 10MB。"); return }
        guard let picked = NSImage(contentsOf: url), let cg = picked.cgImage(forProposedRect: nil, context: nil, hints: nil), cg.width > 0, cg.height > 0 else {
            notice("头像图片无法读取，请选择其他图片。"); return
        }
        image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        draft = AvatarCrop.Draft(width: Double(cg.width), height: Double(cg.height))
        removeAvatar = false
        error = nil
    }

    /// 按圆窗取原图正方形，缩到 512 输出 PNG（与 Web `createAvatarCropDataUrl` 一致）。
    private func cropped() -> Data? {
        guard let draft, let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let source = AvatarCrop.source(draft)
        guard let part = cg.cropping(to: CGRect(x: source.x, y: source.y, width: source.size, height: source.size).integral) else { return nil }
        let side = Int(AvatarCrop.output)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(cgImage: part, size: NSSize(width: part.width, height: part.height)).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// 新头像上传或移除头像；失败保留弹窗和裁剪状态。
    private func save() async {
        guard !saving, changed else { return }
        saving = true; error = nil
        defer { saving = false }
        var latest = user
        if draft != nil {
            do {
                guard let png = cropped() else { throw APIError.invalidResponse }
                let result = try await session.api.careerRequest(path: "/api/account/avatar", method: "PUT", query: [:],
                    body: .object(["fileName": .string("avatar.png"), "dataUrl": .string("data:image/png;base64," + png.base64EncodedString())]))
                if case .object(var fields) = latest { fields["avatar_url"] = result["url"] ?? .null; latest = .object(fields) }
                updated(latest)
                saved("头像已更新")
            } catch { self.error = AccountRequest.errorMessage(error, fallback: "头像处理或上传失败，请重试。") }
        } else {
            do {
                _ = try await session.api.careerRequest(path: "/api/account/avatar", method: "DELETE", query: [:], body: nil)
                if case .object(var fields) = latest { fields["avatar_url"] = .null; latest = .object(fields) }
                updated(latest)
                saved("头像已移除")
            } catch { self.error = AccountRequest.errorMessage(error, fallback: "头像删除失败，请稍后重试。") }
        }
    }
}
