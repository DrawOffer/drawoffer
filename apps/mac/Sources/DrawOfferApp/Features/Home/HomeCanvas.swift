import AppKit
import SwiftUI

// MARK: 1151×828 设计画布（Web DesignStage）：等比缩放、居中

struct HomeCanvas<Content: View>: View {
    static var size: CGSize { CGSize(width: 1151, height: 828) }
    @ViewBuilder let content: Content
    var body: some View {
        GeometryReader { geometry in
            // 只缩不放：scaleEffect 是位图缩放，放大会把字拉糊；窗口比设计画布大时居中留白。
            let scale = min(geometry.size.width / Self.size.width, geometry.size.height / Self.size.height, 1)
            content.frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
                .scaleEffect(scale)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }.clipped()
    }
}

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

extension View {
    /// 设计稿里的文字框：左上角在 (x, y)，高度 = 字号 × 1.2，文字在框里垂直居中；给了宽度就在框里居中或靠左。
    func slot(_ x: CGFloat, _ y: CGFloat, size: CGFloat, width: CGFloat? = nil, center: Bool = false) -> some View {
        fixedSize().frame(width: width, height: (size * 1.2).rounded(), alignment: center ? .center : .leading).offset(x: x, y: y)
    }
    /// 同上，但给的是文字框的竖直中心。
    func slotC(_ x: CGFloat, _ cy: CGFloat, size: CGFloat, width: CGFloat? = nil, center: Bool = false) -> some View {
        slot(x, cy - (size * 1.2).rounded() / 2, size: size, width: width, center: center)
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
