import DrawOfferCore
import SwiftUI

/// 14 格的阶段图标（Web `ApplicationStatusIcon`）：虚线圈待投递、空圈筛选中、四分之一测评 / 笔试、半圆面试、
/// 实心绿勾 Offer、实心灰叉已结束。看板列头、列表和「显示的列」共用。
struct CareerStatusIcon: View {
    /// 阶段：pending / screening / assessment / written_test / interview / offer / ended
    let stage: String

    static func color(_ stage: String) -> Color {
        switch stage {
        case "assessment", "written_test": V3.orange
        case "interview": V3.blue
        case "offer": V3.green
        default: V3.quiet
        }
    }

    var body: some View {
        Canvas { context, _ in
            let color = GraphicsContext.Shading.color(Self.color(stage)), center = CGPoint(x: 7, y: 7)
            func ring(_ dash: [CGFloat] = []) {
                context.stroke(Path(ellipseIn: CGRect(x: 1.4, y: 1.4, width: 11.2, height: 11.2)), with: color, style: StrokeStyle(lineWidth: 1.5, dash: dash))
            }
            /// 从 12 点顺时针填的扇形
            func pie(_ degrees: Double) {
                var path = Path(); path.move(to: center)
                path.addArc(center: center, radius: 3.8, startAngle: .degrees(-90), endAngle: .degrees(degrees - 90), clockwise: false)
                path.closeSubpath(); context.fill(path, with: color)
            }
            func disc(_ mark: (inout Path) -> Void) {
                context.fill(Path(ellipseIn: CGRect(x: 0.6, y: 0.6, width: 12.8, height: 12.8)), with: color)
                var path = Path(); mark(&path)
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            switch stage {
            case "pending": ring([2.2, 2.2])
            case "assessment", "written_test": ring(); pie(90)
            case "interview": ring(); pie(180)
            case "offer": disc { $0.addLines([CGPoint(x: 4.4, y: 7.2), CGPoint(x: 6.2, y: 9), CGPoint(x: 9.6, y: 5.4)]) }
            case "ended": disc {
                $0.addLines([CGPoint(x: 4.9, y: 4.9), CGPoint(x: 9.1, y: 9.1)]); $0.addLines([CGPoint(x: 9.1, y: 4.9), CGPoint(x: 4.9, y: 9.1)])
            }
            default: ring()
            }
        }
        .frame(width: 14, height: 14).accessibilityHidden(true)
    }
}
