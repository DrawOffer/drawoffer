import Foundation

/// 面试中全屏画面（准备、检查设备、作答、结束）在不同窗口大小下的位置。设计稿正文是 1368 × 828（窗口 1392 × 852 去掉四周 12），
/// 各处仍写稿内的纵坐标，由 `y(_:)` 换算；字号不随窗口缩放。
public struct MockSessionLayout: Equatable, Sendable {
    public static let designWidth: CGFloat = 1368, designHeight: CGFloat = 828, inset: CGFloat = 12
    public static let design = MockSessionLayout(window: CGSize(width: 1392, height: 852))

    public let width: CGFloat
    public let height: CGFloat

    public init(window: CGSize) {
        width = max(0, window.width - Self.inset * 2)
        height = max(0, window.height - Self.inset * 2)
    }

    public var center: CGFloat { width / 2 }
    /// 题目、标题和居中说明的宽度
    public var column: CGFloat { min(1120, max(0, width - 96)) }
    /// 写字区和字幕的宽度
    public var wide: CGFloat { min(900, column) }

    /// 中间这一组整体挪多少：窗口矮时先收掉题目上方的空白（最多 80），高时往下居中
    public var shift: CGFloat {
        let extra = height - Self.designHeight
        return extra < 0 ? max(-80, extra) : (extra / 2).rounded()
    }
    public func y(_ design: CGFloat) -> CGFloat { design + shift }

    /// 底部一行贴着窗口底
    public var foot: CGFloat { height - 88 }
    /// 底部一行上方的提示：按稿内位置放，但总在底部一行之上
    public func aboveFoot(_ design: CGFloat) -> CGFloat { min(y(design), foot - 44) }
    /// 写字区（稿内顶 404）一直到底部一行上方 36
    public static let answerTop: CGFloat = 404
    public var answerHeight: CGFloat { max(120, foot - 36 - y(Self.answerTop)) }

    /// 大字题目固定占 160 高：按字数和一行放得下几个字，选放得下的最大字号。
    public func question(count: Int) -> (size: CGFloat, line: CGFloat) {
        let steps: [(size: CGFloat, line: CGFloat)] = [(46, 64), (36, 50), (28, 40)]
        return steps.first { count <= Int(column / $0.size) * Int(160 / $0.line) } ?? (22, 32)
    }

    /// 选题动画的轨道横向半径与旁边原句的宽度：窗口窄时收一点，原句不出窗口
    private var orbitRoom: CGFloat { center - 94 }
    public var orbitQuoteWidth: CGFloat { min(230, max(140, orbitRoom - 240)) }
    public var orbitRadius: CGFloat { min(345, orbitRoom - orbitQuoteWidth) }
}
