import AppKit
import SwiftUI

/// 双击顶行空白处：放大到铺满屏幕，再双击还原。内容铺到了窗口顶边，双击都落在页面上，系统的标题栏收不到，由这里补上。
/// 直接看窗口收到的鼠标按下，不用 SwiftUI 的双击手势：手势会连着按钮一起触发，简历编辑器、资料预览里又收不到。
@MainActor final class TitleRowDoubleClick {
    /// 顶行里各个按钮的位置（窗口坐标，左上角为原点），由 `titleRowControl()` 登记
    fileprivate static var controls: [UUID: CGRect] = [:]

    private weak var window: NSWindow?
    private var monitor: Any?
    /// 连点的第一下是不是也在空白处：第一下点的是按钮（返回、开侧栏）时，换了画面后的第二下不算
    private var firstOnBlank = false

    func attach(to window: NSWindow?) {
        self.window = window
        if window == nil {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        } else if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }
    }

    /// 返回 true 表示这一下已经用掉，不再交给页面
    private func handle(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, !window.styleMask.contains(.fullScreen) else { return false }
        let blank = Self.isBlank(event.locationInWindow, in: window)
        guard event.clickCount.isMultiple(of: 2) else { firstOnBlank = blank; return false }
        guard blank, firstOnBlank else { return false }
        // 照系统设置「桌面与程序坞 → 连按窗口标题栏以」：没设过就是放大，也可能选了最小化或不执行任何操作
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "None": break
        case "Minimize": window.performMiniaturize(nil)
        default: window.performZoom(nil)
        }
        return true
    }

    private static func isBlank(_ point: NSPoint, in window: NSWindow) -> Bool {
        let top = CGPoint(x: point.x, y: window.frame.height - point.y)
        guard top.y >= 0, top.y < MainWindowSize.titleRow, !controls.values.contains(where: { $0.contains(top) }) else { return false }
        // 红绿灯、输入框和系统下拉菜单是 AppKit 控件，直接认得出；SwiftUI 的按钮和空白处是同一个视图，只能靠上面登记的位置
        let hit = window.contentView?.superview?.hitTest(point)
        return hit != nil && !(hit is NSControl) && !(hit is NSText)
    }
}

extension View {
    /// 会出现在顶行（窗口最上面 52）里的按钮都加上，连点它就不会当成双击标题栏去放大窗口。
    func titleRowControl() -> some View { modifier(TitleRowControl()) }
}

private struct TitleRowControl: ViewModifier {
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content
            // 滚出顶行就记成空，页面滚动时不会一直更新
            .onGeometryChange(for: CGRect.self, of: { proxy in
                let frame = proxy.frame(in: .global)
                return frame.minY < MainWindowSize.titleRow && frame.maxY > 0 ? frame : .null
            }) { TitleRowDoubleClick.controls[id] = $0.isNull ? nil : $0 }
            .onDisappear { TitleRowDoubleClick.controls[id] = nil }
    }
}
