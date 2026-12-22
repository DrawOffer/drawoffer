import Foundation

/// 日常首页随内容区宽度变的尺寸（Web `digestHome.css` + `v3.css` 的页边距）。字号、行高和卡片高度不随宽度变。
public struct HomeDigestLayout: Sendable, Equatable {
    /// 左右页边距：内容区宽的 4%，最小 24、最大 80；正文封顶 1400 后居中
    public let gutter: Double
    public let top: Double
    public let bottom = 60.0
    /// 内容区不超过 900 时只有一栏
    public let single: Bool
    public let left: Double
    public let right: Double
    public let graphHeight: Double
    /// “后续待加强”一行放几张纸片（每张至少 236，间距 16）
    public let cardColumns: Int

    public static let gap = 40.0
    public static let cardGap = 16.0

    public init(width: Double) {
        gutter = max(min(80, max(24, width * 0.04)), (width - 1400) / 2)
        top = width <= 560 ? 28 : 52
        let body = max(0, width - gutter * 2)
        single = width <= 900
        // 520 : 447 分两栏，右栏最小 447，左栏让
        right = single ? body : max(447, (body - Self.gap) * 447 / 967)
        left = single ? body : max(0, body - Self.gap - right)
        graphHeight = single ? 372 : right * 372 / 447
        cardColumns = max(1, Int((left + Self.cardGap) / (236 + Self.cardGap)))
    }

    public var body: Double { single ? left : left + Self.gap + right }
}
