import Foundation
import Observation

/// 登录态。整个 App 共享一个实例；只有 `signedIn` 时才显示工作区，其余时候整窗是登录页。
@MainActor
@Observable
public final class SessionStore {
    public enum Phase: Equatable {
        case restoring
        case signedOut
        case signedIn(User)
    }

    public private(set) var phase: Phase = .restoring
    public private(set) var errorMessage: String?
    public let api: any APIClient
    private var operation = 0

    public init(api: any APIClient) {
        self.api = api
        // 登录失效只在这里处理：任何请求续期失败都会通知到这里，界面不用各自判断 401。
        let failures = api.authenticationFailures()
        Task { [weak self] in
            for await _ in failures {
                guard let self else { return }
                await self.confirmAuthenticationFailure()
            }
        }
    }

    /// 通知送达前用户可能已经退出或重新登录，确认会话确实没了再回到登录状态。
    private func confirmAuthenticationFailure() async {
        guard case .signedIn = phase, await api.sessionEnded(), case .signedIn = phase else { return }
        reportAuthenticationFailure()
    }

    /// 账号页改昵称后同步侧栏；只更新同一账号，不改变登录状态。
    public func updateNickname(_ nickname: String) {
        guard case .signedIn(let user) = phase, !nickname.isEmpty else { return }
        phase = .signedIn(User(id: user.id, email: user.email, nickname: nickname, isAdmin: user.isAdmin, avatarURL: user.avatarURL))
    }

    public func restore() async {
        operation += 1
        let current = operation
        errorMessage = nil
        do {
            let user = try await api.currentUser()
            guard current == operation else { return }
            phase = user.map(Phase.signedIn) ?? .signedOut
        } catch APIError.unauthorized {
            guard current == operation else { return }
            phase = .signedOut
            errorMessage = "登录已失效，请重新登录。"
        } catch {
            guard current == operation else { return }
            phase = .restoring
            errorMessage = "暂时无法恢复登录，可重试；已保留安全凭据。"
        }
    }

    public func signOut() async {
        operation += 1
        let current = operation
        browserLoginURL = nil
        phase = .signedOut
        errorMessage = nil
        do {
            try await api.signOut()
        } catch {
            guard current == operation else { return }
            errorMessage = "本地已退出；远端撤销或安全存储清理未确认，请重试。"
        }
    }

    /// 账号页换头像后同步侧栏。
    public func updateAvatar(_ path: String?) {
        guard case .signedIn(let user) = phase else { return }
        phase = .signedIn(User(id: user.id, email: user.email, nickname: user.nickname, isAdmin: user.isAdmin, avatarURL: path))
    }

    /// 浏览器登录：打开授权页后等待 URL Scheme 回调；`browserLoginPending` 用于界面显示等待状态。
    public var browserLoginPending: Bool { browserLoginURL != nil }
    private var browserLoginURL: URL?

    /// 返回要在浏览器打开的授权页。还在等回调时再点仍是同一个地址，先后打开的几个标签页都能完成登录。
    public func beginBrowserLogin(clientVersion: String) async throws -> URL {
        if let browserLoginURL {
            errorMessage = nil
            return browserLoginURL
        }
        operation += 1
        errorMessage = nil
        // 旧会话从这里起就作废（协调器先清本机凭据），打不开网页时也停在登录页。
        phase = .signedOut
        let challenge = try await api.beginBrowserLogin(clientVersion: clientVersion)
        browserLoginURL = challenge.authorizeURL
        return challenge.authorizeURL
    }

    /// 等待页点“返回”：不再等这次授权，下次登录用新的地址。
    /// 授权码已经在领取时不作废它：领取成功凭据就已存到本机，照常进入，界面和凭据才一致。
    public func cancelBrowserLogin() {
        browserLoginURL = nil
        errorMessage = nil
    }

    public func completeBrowserLogin(callback: URL) async {
        // 没有进行中的浏览器登录时忽略回调（例如重复点击了旧页面的“打开 DrawOffer”）。
        guard browserLoginPending else { return }
        let current = operation
        do {
            let user = try await api.completeBrowserLogin(callback: callback)
            guard current == operation else { return }
            errorMessage = nil
            browserLoginURL = nil
            phase = .signedIn(user)
        } catch APIError.server(status: 400, code: "LOGIN_CALLBACK_INVALID") {
            // 不是这次请求的回调（例如客户端重启前打开的旧网页）：这次登录仍然有效，继续等。
            guard current == operation, browserLoginPending else { return }
            errorMessage = "这个网页不是本次打开的登录页，请点“重新打开登录页”再试。"
        } catch {
            guard current == operation, browserLoginPending else { return }
            browserLoginURL = nil
            errorMessage = switch error {
            case APIError.server(status: 410, code: _): "授权已过期，请重新登录。"
            case APIError.unauthorized: "登录回调与本次请求不匹配，请从客户端重新点击登录。"
            default: "登录未完成，请检查网络后重新登录。"
            }
        }
    }

    public func reportAuthenticationFailure() {
        operation += 1
        phase = .signedOut
        errorMessage = "登录已失效，请重新登录。"
    }
}
