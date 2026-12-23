import Foundation

/// 侧栏随窗口宽窄收放，规则照系统侧栏（`NSSplitViewController`）的实测行为：
/// 窗口窄到内容放不下时侧栏自动收起，拉宽后自己回来；窄窗口里手动打开，窗口往左变宽，内容的宽度和位置不变。
public enum SidebarLayout {
    /// 侧栏 240 加一条 1px 分隔线
    public static let width: CGFloat = 241
    /// 各页内容最窄这么宽
    public static let contentMinimum: CGFloat = 839
    /// 窗口到这个宽度才放得下侧栏
    public static let inlineMinimum: CGFloat = contentMinimum + width

    public static func fits(window: CGFloat) -> Bool { window >= inlineMinimum }

    /// 窄窗口里手动打开侧栏后的窗口位置；左边不够就往右让。屏幕太窄、怎么都放不下时返回 nil（改为浮在内容上）。
    public static func grown(_ frame: CGRect, in screen: CGRect) -> CGRect? {
        let width = min(frame.width + Self.width, max(frame.width, screen.width))
        guard fits(window: width) else { return nil }
        return CGRect(x: max(screen.minX, frame.maxX - width), y: frame.minY, width: width, height: frame.height)
    }
}
