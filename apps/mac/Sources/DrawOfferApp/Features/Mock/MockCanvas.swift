import DrawOfferCore
import SwiftUI

enum MI {
    static let ink = Color(hex: 0x1D1D1B)
}

/// 面试中全屏画面的排版：`MockSessionFrame` 按窗口实际大小算好放进环境，里面各部件照稿内纵坐标摆，跟着窗口等比缩放。
private struct MockLayoutKey: EnvironmentKey { static let defaultValue = MockSessionLayout.design }

extension EnvironmentValues {
    var mockLayout: MockSessionLayout {
        get { self[MockLayoutKey.self] }
        set { self[MockLayoutKey.self] = newValue }
    }
}

/// 横向居中的一条能有多宽。
enum MockBandWidth { case hug, column, wide }

private struct MockBand: ViewModifier {
    @Environment(\.mockLayout) private var layout
    let top: CGFloat
    let width: MockBandWidth
    let alignment: Alignment
    func body(content: Content) -> some View {
        let own: CGFloat? = width == .hug ? nil : width == .column ? layout.column : layout.wide
        content.frame(width: own, alignment: alignment).frame(width: layout.width).offset(y: layout.y(top))
    }
}

private struct MockAnswerArea: ViewModifier {
    @Environment(\.mockLayout) private var layout
    func body(content: Content) -> some View {
        content.frame(height: layout.answerHeight).mockBand(top: MockSessionLayout.answerTop, width: .wide)
    }
}

extension View {
    /// 横向居中，顶在稿内纵坐标 `top`。
    func mockBand(top: CGFloat, width: MockBandWidth = .hug, alignment: Alignment = .center) -> some View {
        modifier(MockBand(top: top, width: width, alignment: alignment))
    }
    /// 写字区：题目下面 300 高。
    func mockAnswerArea() -> some View { modifier(MockAnswerArea()) }
}
