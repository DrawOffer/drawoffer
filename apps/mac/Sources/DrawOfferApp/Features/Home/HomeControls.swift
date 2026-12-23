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
            .foregroundStyle(enabled ? .white : Color(hex: 0x87867F))
            .padding(.leading, leading).padding(.trailing, trailing).frame(height: height)
            .background(enabled ? (hovering || configuration.isPressed ? Color(hex: 0x2F2F2C) : V3.txt) : Color(hex: 0xE7E6E0), in: Capsule())
            .onHover { hovering = $0 }
    }
}

struct HomeTextLinkStyle: ButtonStyle {
    var size: CGFloat = 15
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(size)).foregroundStyle(hovering ? V3.txt : V3.sub).onHover { hovering = $0 }
    }
}

struct BrandMark: View {
    var body: some View {
        if let image = BundledImage.named("mark", in: "Branding") {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        } else { AppIconImage() }
    }
}
