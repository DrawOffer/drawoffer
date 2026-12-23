import Foundation

/// 「左边一段话 + 右边两张纸」的首页（新用户、第一场之前、模拟面试开始页）在不同窗口大小下的位置（macOS 稿 17 页 03 · A1 / A4 / A5 / A6）。
/// 分紧凑和宽松两档，字号按档取整，不随窗口缩放；档内只移动位置。坐标都从内容区左上角算起，含 52 高的顶行。
public struct HomeHeroLayout: Equatable, Sendable {
    public let size: CGSize
    /// 宽松档：内容区够宽、够高，放得下 360 × 480 的纸
    public let large: Bool
    /// 文字左边
    public let textX: CGFloat
    /// 前面那张纸（逆时针 3°）的左上角，旋转也绕这里
    public let front: CGPoint

    public init(size: CGSize) {
        self.size = size
        large = size.width >= 1030 && size.height >= 690
        let middle = (size.height / 2).rounded()
        if large {
            // 1080 宽时文字在 88、纸在 630；1151 宽时 112、712；再宽就整组居中
            let step = min(1, (size.width - 1080) / 71)
            textX = (88 + 24 * step + max(0, size.width - 1151) / 2).rounded()
            front = CGPoint(x: (textX + 542 + 58 * step).rounded(), y: middle - 240)
        } else {
            // 839 宽（最小窗口带侧栏）时文字在 48、纸在 483
            let extra = max(0, size.width - 839)
            textX = (48 + extra * 0.3).rounded()
            front = CGPoint(x: (483 + extra * 0.65).rounded(), y: middle - 187)
        }
    }

    /// 前面那张纸
    public var paper: CGSize { large ? CGSize(width: 360, height: 480) : CGSize(width: 292, height: 390) }
    /// 后面那张简历（顺时针 6°）的大小与左上角
    public var backPaper: CGSize { large ? CGSize(width: 340, height: 481) : CGSize(width: 276, height: 390) }
    public var back: CGPoint { CGPoint(x: front.x - (large ? 90 : 10), y: front.y - (large ? 20 : 22)) }
    /// 两张纸的水平中心，也是纸下那行提示的中心
    public var paperCenterX: CGFloat { front.x + (large ? 194 : 158) }
    public var hintY: CGFloat { (size.height / 2).rounded() + (large ? 280 : 241) }
    /// 纸相对宽松档的比例，只用来摆骨架图形，不用来缩字
    public var paperScale: CGFloat { paper.width / 360 }

    /// 文字最宽到后面那张纸的边上；放不下就换行
    public var textWidth: CGFloat { back.x - (large ? 36 : 30) - textX }
    /// 文字整组中心比内容区中心低一点，和纸对齐
    public var textShift: CGFloat { large ? 6 : 10 }

    public var markSize: CGFloat { large ? 28 : 24 }
    public var greetingSize: CGFloat { large ? 16 : 15 }
    public var titleSize: CGFloat { large ? 48 : 40 }
    public var titleLine: CGFloat { large ? 64 : 54 }
    public var buttonHeight: CGFloat { large ? 44 : 40 }
    /// 招呼 – 标题 – 说明 – 按钮 – 进度之间的距离
    public var gaps: (title: CGFloat, intro: CGFloat, buttons: CGFloat, footer: CGFloat) { large ? (18, 16, 28, 48) : (14, 10, 28, 36) }
}
