import AppKit
import Foundation
import DrawOfferCore
import SwiftUI

/// 登录页：没登录时整个窗口只有它，登录后才进工作区。登录只有一种方式：点「在浏览器中登录」打开网页 `/desktop-login`，在网页登录并授权后，
/// 授权码经 `drawoffer://auth/callback` 回到客户端。账号密码、扫码和用户协议都在网页上，客户端里没有。
/// 版式照 macOS 稿 01 页「02 · 登录页 · 浏览器登录」304:356 的 A–E。
struct SignInView: View {
    @Environment(SessionStore.self) private var session
    @State private var capabilities: DesktopCapabilities?
    @State private var message: String?
    /// 只在「连不上」页显示，离开那一页就不该再出现
    @State private var offlineMessage: String?
    @State private var opening = false
    @State private var retrying = false

    var body: some View {
        Group {
            if case .restoring = session.phase {
                if session.errorMessage == nil && !retrying { RestoringMark() } else { unreachablePage }
            } else if session.browserLoginPending { waitingPage }
            else if capabilities?.browser_login_enabled == false { unavailablePage }
            else { welcomePage }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SignInPalette.page)
        // 按整个窗口居中，不让隐藏的标题栏把内容往下推
        .ignoresSafeArea()
        // 登录页会一直停着，状态变了（例如连上了）就重读一次
        .task(id: session.phase) { if let value = try? await session.api.capabilities() { capabilities = value } }
    }

    // MARK: 浏览器登录

    /// 稿 A / C：标识 88 → 手写字标（距 32）→ 一句话（距 20）→ 按钮（距 36），整组居中。错误挂在按钮下面，不挤动上面。
    private var welcomePage: some View {
        VStack(spacing: 0) {
            BrandMark().frame(width: 88, height: 88).accessibilityHidden(true)
            SignInWordmark().padding(.top, 32)
            Text("下一场面试，会比这一场更好").font(V3.sans(16)).foregroundStyle(SignInPalette.sub).frame(height: 24).padding(.top, 20)
            Button { openBrowser() } label: {
                Text("在浏览器中登录")
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).frame(width: 16, height: 16).accessibilityHidden(true)
            }
            .buttonStyle(SignInPrimaryStyle()).keyboardShortcut(.defaultAction).disabled(opening)
            .overlay(alignment: .top) { errorLine(message ?? session.errorMessage).offset(y: 54) }
            .padding(.top, 36)
        }
    }

    /// 稿 B：网页已经打开，等授权回来。
    private var waitingPage: some View {
        SignInStatusPage(title: "请在浏览器中继续", note: "在网页登录并点“授权并打开客户端”，\n完成后会自动回到这里。") {
            Button("返回") { message = nil; session.cancelBrowserLogin() }.buttonStyle(SignInSmallStyle(quiet: true)).keyboardShortcut(.cancelAction)
            Button("重新打开登录页") { openBrowser() }.buttonStyle(SignInSmallStyle()).keyboardShortcut(.defaultAction).disabled(opening)
        } footer: { errorLine(message ?? session.errorMessage) }
    }

    /// 稿 D：本机有登录凭据，但这次没连上。凭据还在，先重试；也可以直接重新登录。
    private var unreachablePage: some View {
        SignInStatusPage(title: "暂时连不上 DrawOffer", note: "你的登录还保留着，检查网络后再试一次。") {
            Button("重新登录") { signInAgain() }.buttonStyle(SignInSmallStyle(quiet: true)).disabled(opening || retrying)
            Button(retrying ? "重试中…" : "重试") { retryRestore() }.buttonStyle(SignInSmallStyle()).keyboardShortcut(.defaultAction).disabled(opening || retrying)
        } footer: { errorLine(offlineMessage) }
    }

    /// 服务端没开浏览器登录（通常是没配 AUTH_DESKTOP_RETRY_ENCRYPTION_KEY）：同 Web，提示暂不可用并可重试。稿里没有这一状态，沿用 D 的版式。
    private var unavailablePage: some View {
        SignInStatusPage(title: "登录服务暂时不可用", note: "请稍后再试一次。") {
            Button("重试") { recheckService() }.buttonStyle(SignInSmallStyle()).keyboardShortcut(.defaultAction)
        } footer: { errorLine(message ?? session.errorMessage) }
    }

    @ViewBuilder private func errorLine(_ text: String?) -> some View {
        if let text {
            Text(text).font(V3.sans(13)).foregroundStyle(V3.red).multilineTextAlignment(.center).lineSpacing(3)
                .frame(width: 384).fixedSize()
        }
    }

    // MARK: 动作

    /// 没读到就留在「暂时不可用」页说明原因，不当成已经恢复。
    private func recheckService() {
        message = nil
        Task { @MainActor in
            do { capabilities = try await session.api.capabilities() }
            catch { message = "还是连不上，请检查网络后再试。" }
        }
    }

    /// 重试时停在这一页（`restore()` 会先清掉错误），连不上也不会来回闪。
    private func retryRestore() {
        retrying = true
        offlineMessage = nil
        Task { @MainActor in
            await session.restore()
            retrying = false
        }
    }

    /// 重新登录会清掉本机保留的凭据，所以先确认连得上服务端，连不上就什么都不动。
    private func signInAgain() {
        opening = true
        message = nil
        offlineMessage = nil
        Task { @MainActor in
            defer { opening = false }
            do { capabilities = try await session.api.capabilities() }
            catch { offlineMessage = "还是连不上，请检查网络后再试。"; return }
            // 网络恢复时会自动恢复登录：已经成功，或正在进行（错误已清空），都不要把凭据清掉
            guard case .restoring = session.phase, session.errorMessage != nil else { return }
            await startBrowserLogin()
        }
    }

    private func openBrowser() {
        opening = true
        message = nil
        Task { @MainActor in
            defer { opening = false }
            await startBrowserLogin()
        }
    }

    private func startBrowserLogin() async {
        do {
            let url = try await session.beginBrowserLogin(clientVersion: DesktopClient.version)
            if !DebugSnapshot.recordBrowserURL(url) { NSWorkspace.shared.open(url) }
        } catch {
            message = "暂时无法打开登录页，请检查网络后重试。"
        }
    }
}

/// 登录页专用色（Web 新登录页 `auth.css`）。
private enum SignInPalette {
    static let page = Color(hex: 0xFAF9F5)
    static let ink = Color(hex: 0x141413)
    static let sub = Color(hex: 0x5E5D59)
    static let line = Color(hex: 0xD9D6CB)
}

/// 稿 B / D 共用：标识 48 → 标题 24 宋体（距 16）→ 说明 15（距 16）→ 一排按钮（距 16，行高 40）。footer 挂在下面，不挤动上面。
private struct SignInStatusPage<Actions: View, Footer: View>: View {
    let title: String
    let note: String
    @ViewBuilder let actions: Actions
    @ViewBuilder let footer: Footer
    var body: some View {
        VStack(spacing: 0) {
            BrandMark().frame(width: 48, height: 48).accessibilityHidden(true)
            Text(title).font(V3.serif(24)).foregroundStyle(SignInPalette.ink).frame(height: 34).padding(.top, 16)
            // 稿的行高是 24；SwiftUI 只给行间距，用系统字体 15 号的自然行高（约 18）补到 24
            Text(note).font(V3.sans(15)).foregroundStyle(SignInPalette.sub).multilineTextAlignment(.center).lineSpacing(6).padding(.vertical, 3).padding(.top, 16)
            HStack(spacing: 8) { actions }.frame(height: 40).padding(.top, 16)
                .overlay(alignment: .bottom) { footer.alignmentGuide(.bottom) { $0[.top] - 10 } }
        }
    }
}

/// 稿 E：打开时正在恢复登录，只有居中的标识。网慢时过 2 秒在下面补一行字，免得像卡住。
private struct RestoringMark: View {
    @State private var slow = false
    var body: some View {
        BrandMark().frame(width: 48, height: 48)
            .overlay(alignment: .bottom) {
                Text("正在恢复登录…").font(V3.sans(13)).foregroundStyle(SignInPalette.sub).fixedSize()
                    .opacity(slow ? 1 : 0).alignmentGuide(.bottom) { $0[.top] - 16 }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("正在恢复登录")
            .task {
                guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                withAnimation(.easeOut(duration: 0.2)) { slow = true }
            }
    }
}

/// 手写字标（Web `assets/drawoffer-wordmark-hand.svg`，稿 Wordmark 高 40）。
private struct SignInWordmark: View {
    var body: some View {
        if let image = BundledImage.named("wordmark-hand", "svg", in: "Branding") {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(height: 40).accessibilityLabel("DrawOffer")
        } else {
            Text("DrawOffer").font(.system(size: 34, weight: .bold)).foregroundStyle(SignInPalette.ink).frame(height: 40)
        }
    }
}

/// 稿 Login Button / Primary：40 高、圆角 10、#141413，14 号中粗白字，后面跟一个 16 的箭头。
private struct SignInPrimaryStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return HStack(spacing: 6) { configuration.label }
            .font(V3.sans(14, weight: .medium)).foregroundStyle(.white).lineLimit(1).fixedSize()
            .padding(.leading, 20).padding(.trailing, 16).frame(height: 40)
            .background(configuration.isPressed ? Color.black : hovering ? Color(hex: 0x30302E) : SignInPalette.ink, in: shape)
            .opacity(enabled ? 1 : 0.38).contentShape(shape).onHover { hovering = $0 }
    }
}

/// 稿 Login Button / Ghost：32 高、圆角 8、14 号字；默认白底描边，`quiet` 没有底和边。
private struct SignInSmallStyle: ButtonStyle {
    var quiet = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        let active = hovering || configuration.isPressed
        return configuration.label.font(V3.sans(14)).foregroundStyle(quiet && !active ? SignInPalette.sub : SignInPalette.ink).lineLimit(1).fixedSize()
            .padding(.horizontal, quiet ? 16 : 17).frame(height: 32)
            .background {
                if quiet { shape.fill(SignInPalette.ink.opacity(configuration.isPressed ? 0.09 : hovering ? 0.05 : 0)) }
                else { shape.fill(configuration.isPressed ? Color(hex: 0xF0EEE6) : hovering ? SignInPalette.page : .white).overlay(shape.strokeBorder(SignInPalette.line)) }
            }
            .opacity(enabled ? 1 : 0.38).contentShape(shape).onHover { hovering = $0 }
    }
}

enum DesktopClient {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }
}
