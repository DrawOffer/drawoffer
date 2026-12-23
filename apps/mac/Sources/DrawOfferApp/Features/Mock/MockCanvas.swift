import DrawOfferCore
import SwiftUI

enum MI {
    static let ink = Color(hex: 0x1D1D1B)
}

/// 面试中全屏画面的排版：`MockSessionFrame` 按窗口实际大小算好放进环境，里面各部件照稿内纵坐标摆，字号不缩放。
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
    let aboveFoot: Bool
    func body(content: Content) -> some View {
        let own: CGFloat? = width == .hug ? nil : width == .column ? layout.column : layout.wide
        content.frame(width: own, alignment: alignment).frame(width: layout.width).offset(y: aboveFoot ? layout.aboveFoot(top) : layout.y(top))
    }
}

private struct MockSpot: ViewModifier {
    @Environment(\.mockLayout) private var layout
    let dx: CGFloat
    let top: CGFloat
    func body(content: Content) -> some View { content.offset(x: layout.center + dx, y: layout.y(top)) }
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
        modifier(MockBand(top: top, width: width, alignment: alignment, aboveFoot: false))
    }
    /// 同上，窗口矮时不压到底部一行。
    func mockBandAboveFoot(top: CGFloat, width: MockBandWidth = .column) -> some View {
        modifier(MockBand(top: top, width: width, alignment: .center, aboveFoot: true))
    }
    /// 左上角在窗口中线左右 `dx` 处。
    func mockSpot(dx: CGFloat, top: CGFloat) -> some View { modifier(MockSpot(dx: dx, top: top)) }
    /// 写字区：从题目下面一直到底部一行上方。
    func mockAnswerArea() -> some View { modifier(MockAnswerArea()) }
}
