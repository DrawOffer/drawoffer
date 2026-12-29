import SwiftUI

/// 毛玻璃按钮的三种底色（Figma 00 页「玻璃按钮」）：次要、搜索、下拉用白，每处唯一的主按钮用墨黑，找不回来的操作用红。
enum GlassTone {
    case light, dark, danger

    var fill: Color {
        switch self {
        case .light: .white.opacity(0.72)
        case .dark: Color(red: 0.09, green: 0.09, blue: 0.085).opacity(0.95)
        case .danger: Color(red: 0.84, green: 0.25, blue: 0.25).opacity(0.92)
        }
    }
    var text: Color { self == .light ? V3.txt : .white }
}

/// 胶囊形毛玻璃底：玻璃 + 半透明底色 + 顶部一道亮边 + 两层柔和阴影。macOS 26 起用系统玻璃，更早的系统用模糊材质代替。
struct GlassCapsule: View {
    var tone: GlassTone = .light
    var pressed = false
    var hover = false

    var body: some View {
        let light = tone == .light
        ZStack {
            // 阴影只画在胶囊外侧，不透过半透明底色把按钮压灰
            Capsule().fill(.black).shadow(color: .black.opacity(light ? 0.05 : 0.12), radius: 1, y: 1)
                .shadow(color: .black.opacity(light ? 0.07 : 0.18), radius: light ? 7 : 8, y: light ? 5 : 6)
                .mask { Rectangle().padding(-28).overlay { Capsule().blendMode(.destinationOut) }.compositingGroup() }
            backdrop
            Capsule().fill(tone.fill)
            if pressed || hover { Capsule().fill((light ? Color.black : .white).opacity(light ? (pressed ? 0.07 : 0.03) : (pressed ? 0.16 : 0.1))) }
            Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(light ? 1 : 0.3), .white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1)
            if light { Capsule().strokeBorder(.black.opacity(0.1), lineWidth: 0.5) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    @ViewBuilder private var backdrop: some View {
        if #available(macOS 26.0, *) { Color.clear.glassEffect(.regular, in: Capsule()) }
        else { Capsule().fill(.ultraThinMaterial) }
    }
}

extension View {
    /// 给按钮文字垫上毛玻璃底；尺寸、字号由各按钮自己定。
    func glass(_ tone: GlassTone = .light, pressed: Bool = false, hover: Bool = false) -> some View {
        background { GlassCapsule(tone: tone, pressed: pressed, hover: hover) }.contentShape(Capsule())
    }
}
