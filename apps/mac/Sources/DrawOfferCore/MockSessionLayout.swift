import Foundation

/// 面试中全屏画面（作答、结束）在不同窗口大小下的位置（Figma 09 · 05–07）。画面按 1440 × 900 设计，整窗等比缩放并居中；
/// 顶栏不缩放，底部一行贴着窗口底。各处仍写 Web 稿内（1368 × 828）的纵坐标，由 `y(_:)` 换算。
public struct MockSessionLayout: Equatable, Sendable {
    public static let inset: CGFloat = 12
    public static let design = MockSessionLayout(window: CGSize(width: 1440, height: 900))

    public let window: CGSize
    /// 画面放大多少倍
    public let k: CGFloat

    public init(window: CGSize) {
        self.window = window
        k = max(0.1, min(window.width / 1200, (window.height - 72) / 828))
    }

    /// 去掉四周留边后的大小；下面的位置都从留边内的左上角算起
    public var width: CGFloat { max(0, window.width - Self.inset * 2) }
    public var height: CGFloat { max(0, window.height - Self.inset * 2) }
    public var center: CGFloat { width / 2 }
    /// 题目、标题和居中说明的宽度
    public var column: CGFloat { 1120 * k }
    /// 写字区和字幕的宽度
    public var wide: CGFloat { 900 * k }

    public func y(_ design: CGFloat) -> CGFloat { (window.height - 900 * k) / 2 + (design + 36) * k - Self.inset }
    /// 底部一行：高 70，左右各留 48
    public var foot: CGFloat { window.height - 70 * k - Self.inset }

    /// 写字区（稿内顶 404，高 300）
    public static let answerTop: CGFloat = 404
    public var answerHeight: CGFloat { 300 * k }

    /// 窗口再小也看得清：原 14 及以上不小于 11，更小的不小于 10
    public func font(_ size: CGFloat) -> CGFloat { Self.font(size, k) }
    public static func font(_ size: CGFloat, _ k: CGFloat) -> CGFloat { max(size * k, size >= 14 ? 11 : 10) }

    /// 大字题目固定占 160 高：长了收小字号。
    public func question(count: Int) -> (size: CGFloat, line: CGFloat) {
        let (size, line): (CGFloat, CGFloat) = count <= 48 ? (46, 64) : count <= 93 ? (36, 50) : count <= 160 ? (28, 40) : (22, 32)
        return (size * k, line * k)
    }
}
