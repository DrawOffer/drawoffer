import AppKit
import SwiftUI

/// 首页里的墨黑胶囊主按钮（一页只有一个黑按钮）。
struct HomePillStyle: ButtonStyle {
    var height: CGFloat = 44
    var font: CGFloat = 15
    var leading: CGFloat = 22
    var trailing: CGFloat = 20
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(font, weight: .medium))
            .foregroundStyle(.white)
            .padding(.leading, leading).padding(.trailing, trailing).frame(height: height)
            .glass(.dark, pressed: configuration.isPressed, hover: hovering && enabled).opacity(enabled ? 1 : 0.38)
            .onHover { hovering = $0 }
    }
}

struct BrandMark: View {
    var body: some View {
        if let image = BundledImage.named("mark", in: "Branding") {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        } else { AppIconImage() }
    }
}
