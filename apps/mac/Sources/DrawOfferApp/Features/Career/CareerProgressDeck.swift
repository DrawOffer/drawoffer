import DrawOfferCore
import SwiftUI

/// Web `features/interviews/progress/progressDeck.css` 的颜色。
enum PD {
    static let ink = Color(hex: 0x1D1D1B)
    static let body = Color(hex: 0x55554F)
    static let mute = Color(hex: 0x96968F)
    static let blue = Color(hex: 0x3F6FD8)
    static let blueText = Color(hex: 0x145ED6)
    static let red = Color(hex: 0xC2412D)
}

/// `.pd-btn`（Figma 07 页 macOS / Button / Prominent）：36 高胶囊，13.5 中黑；
/// 一页只有一个墨黑实心主按钮，其余白底细边，没通过是红字。
struct PDButtonStyle: ButtonStyle {
    enum Kind { case normal, primary, reject }
    var kind: Kind = .normal
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(13.5, weight: .medium)).lineLimit(1).fixedSize()
            .padding(.horizontal, 20).frame(height: 36)
            .foregroundStyle(kind == .primary ? .white : kind == .reject ? PD.red : PD.ink)
            .glass(kind == .primary ? .dark : .light, pressed: configuration.isPressed).opacity(enabled ? 1 : 0.55)
    }
}
