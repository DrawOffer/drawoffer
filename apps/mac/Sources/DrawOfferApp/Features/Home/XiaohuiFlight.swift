import DrawOfferCore
import SwiftUI

/// 点小绘进入对话的过场（Web `home/xiaohuiFlight.ts`）：
/// 1. 点下去同一刻首页以她为中心缩小、模糊、淡出，花从原位抬起、开始转；
/// 2. 约 0.3 秒后换到新对话页，花沿弧线（横向先慢后快、纵向先快后慢）飞到开场白的花标处，转满一圈；
/// 3. 飞到六成时开场白从左扫出，输入框和快捷问题浮上来。
/// 对话页的花标等不到时花原地淡出；系统减少动态效果时直接进入，不播过场。
@MainActor @Observable final class XiaohuiFlight {
    enum Phase: Equatable { case idle, leaving, waiting, flying(CGRect), fading }
    private(set) var phase: Phase = .idle
    private(set) var from: CGRect = .zero
    /// 开场白、输入框可以出来了
    private(set) var landed = true
    /// 对话页花标的位置（窗口坐标），画出来以后才有
    @ObservationIgnored var target: CGRect?

    var active: Bool { phase != .idle }
    var leaving: Bool { phase == .leaving }

    func start(from flower: CGRect, still: Bool, go: @escaping () -> Void) {
        guard !active else { return }
        guard !still, flower.width > 0 else { go(); return }
        from = flower; target = nil; landed = false; phase = .leaving
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            phase = .waiting
            go()
            for _ in 0..<90 where target == nil { try? await Task.sleep(for: .milliseconds(16)) }
            if let target {
                phase = .flying(target)
                try? await Task.sleep(for: .milliseconds(372))
                landed = true
                try? await Task.sleep(for: .milliseconds(248))
            } else {
                phase = .fading; landed = true
                try? await Task.sleep(for: .milliseconds(200))
            }
            phase = .idle
        }
    }
}

/// 首页退到后面。
struct HomeLeaving: ViewModifier {
    let leaving: Bool
    let anchor: UnitPoint
    func body(content: Content) -> some View {
        content.scaleEffect(leaving ? 0.955 : 1, anchor: anchor).blur(radius: leaving ? 10 : 0)
            .animation(.timingCurve(0.3, 0, 0.2, 1, duration: 0.42), value: leaving)
            .opacity(leaving ? 0 : 1).animation(.easeInOut(duration: 0.3), value: leaving)
            .allowsHitTesting(!leaving)
    }
}

/// 飞行中的那朵花，画在整个窗口最上面。
struct XiaohuiFlightLayer: View {
    let flight: XiaohuiFlight
    var body: some View {
        GeometryReader { geometry in
            if flight.active { Bird(flight: flight, origin: geometry.frame(in: .global).origin) }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Bird: View {
        let flight: XiaohuiFlight
        let origin: CGPoint
        @State private var x: CGFloat = 0
        @State private var y: CGFloat = 0
        @State private var side: CGFloat = 40
        @State private var angle = 0.0
        @State private var scale: CGFloat = 1
        @State private var opacity = 1.0

        var body: some View {
            XiaohuiFlower().frame(width: side, height: side).rotationEffect(.degrees(angle)).scaleEffect(scale).opacity(opacity)
                .offset(x: x).offset(y: y)
                .onAppear {
                    let from = flight.from
                    x = from.minX - origin.x; y = from.minY - origin.y; side = from.width
                    withAnimation(.timingCurve(0.3, 0, 0.2, 1, duration: 0.3)) { x -= 6; y -= 10; angle = 70; scale = 1.12 }
                }
                .onChange(of: flight.phase) { _, phase in
                    switch phase {
                    case .flying(let to):
                        withAnimation(.timingCurve(0.55, 0, 0.6, 1, duration: 0.62)) { x = to.minX - origin.x }
                        withAnimation(.timingCurve(0.1, 0.7, 0.2, 1, duration: 0.62)) { y = to.minY - origin.y }
                        withAnimation(.timingCurve(0.3, 0, 0.2, 1, duration: 0.62)) { side = to.width; angle = 360; scale = 1 }
                    case .fading: withAnimation(.easeOut(duration: 0.2)) { opacity = 0 }
                    case .idle, .leaving, .waiting: break
                    }
                }
        }
    }
}

extension View {
    /// 对话页的花标：过场里先藏着，把自己的位置报给飞过来的花（文字还没定时 `ready` 为假，位置会变，先不报）。
    func xiaohuiLanding(_ flight: XiaohuiFlight?, ready: Bool = true, side: CGFloat? = nil) -> some View {
        modifier(XiaohuiLanding(flight: flight, ready: ready, side: side))
    }
    /// 过场里等花飞到六成再从左往右扫出来（开场白）。
    func xiaohuiReveal(_ flight: XiaohuiFlight?) -> some View {
        let open = flight?.landed ?? true
        return mask(alignment: .leading) { Rectangle().scaleEffect(x: open ? 1 : 0, anchor: .leading).padding(-20) }
            .animation(open && flight?.active == true ? .timingCurve(0.3, 0, 0.2, 1, duration: 0.5) : nil, value: open)
    }
    /// 过场里等花飞到六成再浮上来（输入框、快捷问题）。
    func xiaohuiRise(_ flight: XiaohuiFlight?, delay: Double = 0.04) -> some View {
        let open = flight?.landed ?? true
        return opacity(open ? 1 : 0).offset(y: open ? 0 : 10)
            .animation(open && flight?.active == true ? .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.32).delay(delay) : nil, value: open)
    }
}

private struct XiaohuiLanding: ViewModifier {
    let flight: XiaohuiFlight?
    let ready: Bool
    /// 目标比花大得多时（一段话）只取左上角这么大
    let side: CGFloat?

    private struct Spot: Equatable { let frame: CGRect; let ready: Bool }

    func body(content: Content) -> some View {
        content.opacity(side == nil && flight?.active == true ? 0 : 1)
            .onGeometryChange(for: Spot.self) { [ready] in Spot(frame: $0.frame(in: .global), ready: ready) } action: { spot in
                guard let flight, flight.active, spot.ready, spot.frame.width > 0 else { return }
                flight.target = side.map { CGRect(x: spot.frame.minX, y: spot.frame.minY, width: $0, height: $0) } ?? spot.frame
            }
    }
}

/// 小绘的山茶花。
struct XiaohuiFlower: View {
    var body: some View {
        if let image = BundledImage.named("mark", in: "Branding") { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
    }
}
