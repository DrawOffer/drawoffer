import SwiftUI

/// 14.1 画布缩放（Web `.wbs-zoom`）：右下角 30 高白底胶囊，#d6d4cc 细边、圆角 14；− 百分比 +，点百分比回到 100%。
struct ResumeZoomBar: View {
    static let width: CGFloat = 110
    let zoom: Double
    let range: ClosedRange<Double>
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 2) {
            button("−", label: "缩小", disabled: zoom <= range.lowerBound + 0.001) { set(zoom - 0.1) }
            Button { set(1) } label: {
                Text("\(Int((zoom * 100).rounded()))%").font(V3.sans(12.5)).monospacedDigit().foregroundStyle(V3.txt)
                    .frame(minWidth: 46).frame(height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).help("回到合适大小").accessibilityLabel("回到合适大小")
            button("+", label: "放大", disabled: zoom >= range.upperBound - 0.001) { set(zoom + 0.1) }
        }
        .padding(.horizontal, 4).frame(height: 30)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0xD6D4CC)))
        .accessibilityElement(children: .contain).accessibilityLabel("画布缩放")
    }

    private func button(_ symbol: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol).font(V3.sans(15)).foregroundStyle(disabled ? Color(hex: 0xBDBBB3) : V3.txt)
                .frame(minWidth: 26).frame(height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled).accessibilityLabel(label)
    }
}
