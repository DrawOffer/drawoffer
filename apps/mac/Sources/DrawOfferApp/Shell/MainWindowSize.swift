import AppKit
import DrawOfferCore
import SwiftUI

/// 主窗口尺寸：登录页用居中的小窗，登录后换成工作区大小，退出登录再缩回来。
/// 工作区上次的位置和大小单独记着，重新登录后还原。这里都是整个窗口的大小，含顶上那一行。
enum MainWindowSize {
    static let login = CGSize(width: 800, height: 600)
    static let loginMinimum = CGSize(width: 640, height: 512)
    static let workspace = CGSize(width: 1280, height: 820)
    /// 最窄只放内容，侧栏自动收起（`SidebarLayout`）
    static let workspaceMinimum = CGSize(width: 840, height: 732)
    /// 顶行高度：装了空工具栏后标题栏是 52 高，红绿灯中线在 y=26；侧栏开关、铃铛和编辑器工具栏都按这条线对齐。
    static let titleRow: CGFloat = 52

    /// 给 SwiftUI 内容用的最小尺寸：内容排在顶行下面，窗口最小高度 = 它 + 顶行。
    static func contentMinimum(compact: Bool) -> CGSize {
        let window = compact ? loginMinimum : workspaceMinimum
        return CGSize(width: window.width, height: window.height - titleRow)
    }
}

/// 放在内容背后，拿到所在窗口后装上空工具栏、按 `compact` 调整大小；同一种状态只调一次，之后用户自己拖的大小不再动。
struct MainWindowFitter: NSViewRepresentable {
    let compact: Bool
    /// 主窗口：窄窗口里打开侧栏时要把它变宽
    private(set) static weak var window: NSWindow?

    func makeNSView(context: Context) -> FitterView { FitterView() }
    func updateNSView(_ view: FitterView, context: Context) {
        view.compact = compact
        view.schedule()
    }

    final class FitterView: NSView {
        private static let frameKey = "workspaceWindowFrame"
        var compact = true
        private var applied: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { MainWindowFitter.window = window }
            installTitleRow()
            schedule()
        }

        /// 空的统一工具栏：只为把标题栏撑到 52 高、让红绿灯落到顶行中线，里面什么都不放。
        /// 全屏时系统会把工具栏单独画成一条白边，所以进全屏先收起，退出再放回来。
        private func installTitleRow() {
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: "main")
                toolbar.displayMode = .iconOnly
                toolbar.allowsUserCustomization = false
                window.toolbar = toolbar
            }
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
            window.toolbar?.isVisible = !window.styleMask.contains(.fullScreen)
            NotificationCenter.default.addObserver(self, selector: #selector(enterFullScreen), name: NSWindow.willEnterFullScreenNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(exitFullScreen), name: NSWindow.willExitFullScreenNotification, object: window)
        }

        @objc private func enterFullScreen() { window?.toolbar?.isVisible = false }
        @objc private func exitFullScreen() { window?.toolbar?.isVisible = true }

        /// 等 SwiftUI 这一轮布局（最小尺寸、系统还原的窗口位置）落定再调。
        func schedule() {
            guard window != nil, applied != compact else { return }
            DispatchQueue.main.async { [weak self] in self?.fit() }
        }

        private func fit() {
            guard let window, applied != compact else { return }
            let first = applied == nil
            applied = compact
            guard !window.styleMask.contains(.fullScreen) else { return }
            let frame = window.frame
            if compact {
                let large = frame.width >= MainWindowSize.workspaceMinimum.width && frame.height >= MainWindowSize.workspaceMinimum.height
                // 本来就是小窗：保留上次登录页的大小和位置
                guard large else { return }
                UserDefaults.standard.set(NSStringFromRect(frame), forKey: Self.frameKey)
                window.setFrame(centered(MainWindowSize.login, in: window), display: true)
            } else if !first {
                window.setFrame(savedFrame() ?? centered(MainWindowSize.workspace, in: window), display: true)
            }
            // 打开时已经登录：系统还原的就是上次工作区的窗口，不动它
        }

        private func savedFrame() -> NSRect? {
            guard let text = UserDefaults.standard.string(forKey: Self.frameKey) else { return nil }
            let frame = NSRectFromString(text)
            guard frame.width >= MainWindowSize.workspaceMinimum.width, frame.height >= MainWindowSize.workspaceMinimum.height,
                  NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) else { return nil }
            return frame
        }

        private func centered(_ size: CGSize, in window: NSWindow) -> NSRect {
            guard let area = (window.screen ?? NSScreen.main)?.visibleFrame else { return NSRect(origin: window.frame.origin, size: size) }
            let width = min(size.width, area.width), height = min(size.height, area.height)
            return NSRect(x: (area.midX - width / 2).rounded(), y: (area.midY - height / 2).rounded(), width: width, height: height)
        }
    }
}
