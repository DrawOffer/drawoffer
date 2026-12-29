import SwiftUI

// 手绘画面的公共零件（Web `features/sketch/Sketch.tsx`）：画布等比缩放，图和文字都按设计稿坐标摆。
// 图层只占自己那一块，内容不变就不重画；动的部分只改变换。

/// 一组画好的笔画和它占的范围，建好后不变。
final class SketchArt: Sendable {
    let marks: [SketchMark]
    let box: CGRect
    init(_ marks: [SketchMark]) {
        self.marks = marks
        let all = marks.reduce(CGRect.null) { $0.union($1.path.boundingRect) }
        box = all.isNull ? .zero : all.insetBy(dx: -2, dy: -2)
    }
}

private struct SketchScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
extension EnvironmentValues {
    /// 设计稿坐标到屏幕的倍数。
    var sketchScale: CGFloat {
        get { self[SketchScaleKey.self] }
        set { self[SketchScaleKey.self] = newValue }
    }
}

enum SketchType {
    /// 窗口再小，字也不小于这个字号
    static let smallest: CGFloat = 10
    static func size(_ size: Double, _ k: CGFloat) -> CGFloat { max(size * k, min(size, smallest)) }
}

/// 零件在画布上的位置。
enum SketchPlace: Equatable {
    enum From { case left, middle, right }
    /// 铺满画布
    case fill
    /// 文字的基线；`width` 是最宽多少
    case baseline(Double, Double, From, width: Double?)
    /// 左上角（或上边中点、右上角）
    case top(Double, Double, From, width: Double?)
}

private struct SketchPlaceKey: LayoutValueKey { static let defaultValue = SketchPlace.fill }
extension View {
    func sketchPlace(_ place: SketchPlace) -> some View { layoutValue(key: SketchPlaceKey.self, value: place) }
    func sketchTop(_ x: Double, _ y: Double, _ from: SketchPlace.From = .left, width: Double? = nil) -> some View { sketchPlace(.top(x, y, from, width: width)) }
}

private struct SketchLayout: Layout {
    let k: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions(by: .zero) }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            func put(_ x: Double, _ y: Double, _ from: SketchPlace.From, _ width: Double?, baseline: Bool) {
                let proposal = ProposedViewSize(width: width.map { $0 * k }, height: nil)
                let size = view.dimensions(in: proposal)
                let left = x * k - (from == .left ? 0 : from == .middle ? size.width / 2 : size.width)
                let top = y * k - (baseline ? size[.firstTextBaseline] : 0)
                view.place(at: CGPoint(x: bounds.minX + left, y: bounds.minY + top), anchor: .topLeading, proposal: proposal)
            }
            switch view[SketchPlaceKey.self] {
            case .fill: view.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
            case .baseline(let x, let y, let from, let width): put(x, y, from, width, baseline: true)
            case .top(let x, let y, let from, let width): put(x, y, from, width, baseline: false)
            }
        }
    }
}

/// 一块画布：里面的零件按设计稿坐标摆，后写的在上面。可以套着用，内层铺满外层。
struct SketchCanvas<Content: View>: View {
    @Environment(\.sketchScale) private var k
    @ViewBuilder var content: () -> Content
    var body: some View { SketchLayout(k: k) { content() } }
}

/// 整张画面：按窗口等比缩放并居中。
struct SketchStage<Content: View>: View {
    let size: CGSize
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { window in
            let k = max(0.1, min(window.size.width / size.width, window.size.height / size.height))
            SketchCanvas(content: content)
                .environment(\.sketchScale, k)
                .frame(width: size.width * k, height: size.height * k)
                .position(x: window.size.width / 2, y: window.size.height / 2)
        }.clipped()
    }
}

/// 整组绕一点放大：窗口很小、字已经到最小字号时，气泡跟着字一起大一点。
struct SketchZoom<Content: View>: View {
    let at: CGPoint
    var most: CGFloat = 1.08
    @Environment(\.sketchScale) private var k
    @ViewBuilder var content: () -> Content
    var body: some View {
        let zoom = min(most, max(1, SketchType.smallest * 1.1 / (14 * k)))
        SketchCanvas(content: content)
            .environment(\.sketchScale, k * zoom)
            .offset(x: at.x * k * (1 - zoom), y: at.y * k * (1 - zoom))
    }
}

/// 一层图。`move` 是设计稿坐标里的变换，动画只改它，不重画。
struct SketchLayer: View {
    let art: SketchArt
    var move: CGAffineTransform = .identity
    var opacity: Double = 1
    @Environment(\.sketchScale) private var k

    init(_ art: SketchArt, move: CGAffineTransform = .identity, opacity: Double = 1) { self.art = art; self.move = move; self.opacity = opacity }

    var body: some View {
        let box = art.box
        SketchInk(art: art, k: k).equatable()
            .frame(width: box.width * k, height: box.height * k)
            .transformEffect(local(box))
            .opacity(opacity)
            .allowsHitTesting(false).accessibilityHidden(true)
            .sketchTop(box.minX, box.minY)
    }

    private func local(_ box: CGRect) -> CGAffineTransform { move.onScreen(k, from: box.origin) }
}

private extension CGAffineTransform {
    /// 设计稿坐标里的变换换到屏幕上；`from` 是这一层左上角在设计稿里的位置。
    func onScreen(_ k: CGFloat, from: CGPoint = .zero) -> CGAffineTransform {
        guard !isIdentity else { return .identity }
        return CGAffineTransform(scaleX: 1 / k, y: 1 / k).concatenating(.init(translationX: from.x, y: from.y)).concatenating(self)
            .concatenating(.init(translationX: -from.x, y: -from.y)).concatenating(.init(scaleX: k, y: k))
    }
}

/// 几层图和文字一起动。
struct SketchGroup<Content: View>: View {
    var move: CGAffineTransform = .identity
    var opacity: Double = 1
    @ViewBuilder var content: () -> Content
    @Environment(\.sketchScale) private var k
    var body: some View { SketchCanvas(content: content).transformEffect(move.onScreen(k)).opacity(opacity) }
}

/// 沿着 `line` 一笔画出来：只露出从 `from` 到 `to`（0–1）的一段。
struct SketchTrace: View {
    let art: SketchArt
    let line: SketchPoints
    /// 露出来的笔道有多宽，要盖得住图
    let width: Double
    var from = 0.0
    var to = 1.0
    @Environment(\.sketchScale) private var k
    var body: some View {
        SketchInk(art: art, k: k).equatable()
            .frame(width: art.box.width * k, height: art.box.height * k)
            .mask {
                if from <= 0, to >= 1 { Rectangle() } else {
                    Path { $0.addLines(line) }.applying(CGAffineTransform(translationX: -art.box.minX, y: -art.box.minY).concatenating(.init(scaleX: k, y: k)))
                        .trimmedPath(from: min(from, to), to: max(0, min(1, to))).stroke(style: StrokeStyle(lineWidth: width * k, lineCap: .round, lineJoin: .round))
                }
            }
            .opacity(to - from <= 0.001 ? 0 : 1).allowsHitTesting(false).accessibilityHidden(true)
            .sketchTop(art.box.minX, art.box.minY)
    }
}

/// 放一次就停的动画（Web `useTimeline`）：给出从头算起的毫秒数，放完停在 `length`；`key` 变了重放。
/// 窗口切走再回来时接着放，不跳过中间；系统减少动态效果时直接到最后。
struct SketchTimeline<Key: Hashable, Content: View>: View {
    let length: Double
    let key: Key
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var clock = Clock()
    @State private var done: Key?

    init(_ length: Double, key: Key, @ViewBuilder content: @escaping (Double) -> Content) { self.length = length; self.key = key; self.content = content }

    private final class Clock {
        var key: Key?, last: Date?, time = 0.0
        func step(_ now: Date, _ next: Key) -> Double {
            if key != next { key = next; last = nil; time = 0 }
            time += last.map { min(50, max(0, now.timeIntervalSince($0) * 1000)) } ?? 0
            last = now
            return time
        }
    }

    var body: some View {
        TimelineView(.animation(paused: still || done == key)) { context in
            let time = still || done == key ? length : min(length, clock.step(context.date, key))
            content(time).onChange(of: time >= length) { _, over in if over { done = key } }
        }
    }
}

struct SketchInk: View, Equatable {
    let art: SketchArt
    let k: CGFloat
    nonisolated static func == (a: SketchInk, b: SketchInk) -> Bool { a.art === b.art && a.k == b.k }
    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: k, y: k)
            context.translateBy(x: -art.box.minX, y: -art.box.minY)
            for mark in art.marks {
                let color = GraphicsContext.Shading.color(mark.tone.color.opacity(mark.opacity))
                if mark.dashed { context.stroke(mark.path, with: color, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [3, 3.2])) } else { context.fill(mark.path, with: color) }
            }
        }
    }
}

/// 按基线摆的文字。`reveal` 是从左往右写出了多少。
struct SketchWords: View {
    enum Tone {
        case main, soft, faint, white
        var color: Color { switch self { case .white: .white; case .main: V3.txt; case .soft: MockPalette.sub; case .faint: MockPalette.fnt } }
    }
    let text: String
    let x: Double, y: Double
    var size: Double = 14
    var from: SketchPlace.From = .left
    var tone: Tone = .main
    var bold = false
    var serif = false
    /// 一行最宽多少，放不下时截断
    var width: Double? = nil
    var reveal: Double = 1
    @Environment(\.sketchScale) private var k

    init(_ text: String, x: Double, y: Double, size: Double = 14, from: SketchPlace.From = .left, tone: Tone = .main, bold: Bool = false, serif: Bool = false, width: Double? = nil, reveal: Double = 1) {
        self.text = text; self.x = x; self.y = y; self.size = size; self.from = from; self.tone = tone
        self.bold = bold; self.serif = serif; self.width = width; self.reveal = reveal
    }

    var body: some View {
        let point = SketchType.size(size, k)
        Text(verbatim: text)
            .font(serif ? V3.serif(point) : V3.sans(point, weight: bold ? .medium : .regular)).fontWeight(serif ? .medium : nil)
            .foregroundStyle(tone.color).lineLimit(1).truncationMode(.tail)
            .fixedSize(horizontal: width == nil, vertical: true)
            .mask(alignment: .leading) { Rectangle().padding(.horizontal, -4).scaleEffect(x: max(0.0001, reveal), anchor: .leading) }
            .help(width == nil ? "" : text)
            .sketchPlace(.baseline(x, y, from, width: width))
    }
}

/// 画面里的胶囊按钮（Web `.v3-btn`）：默认高 32，is-lg 36，is-xl 44；跟画面一起缩放。
struct SketchButton: ButtonStyle {
    enum Height { case md, lg, xl }
    var dark = true
    var height: Height = .md
    var minWidth: Double = 108
    /// 字不小于这个字号
    var least: CGFloat = SketchType.smallest
    @Environment(\.sketchScale) private var k
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        let (h, pad): (Double, Double) = switch height { case .md: (32, 14); case .lg: (36, 18); case .xl: (44, 24) }
        let on = hover || configuration.isPressed
        configuration.label.font(V3.sans(max(SketchType.size(14, k), least), weight: .medium)).lineLimit(1).fixedSize()
            .foregroundStyle(dark ? .white : V3.txt)
            .padding(.horizontal, pad * k).frame(minWidth: minWidth * k).frame(height: max(h * k, 24))
            .glass(dark ? .dark : .light, pressed: configuration.isPressed, hover: on && enabled).opacity(enabled ? 1 : 0.5).onHover { hover = $0 }
    }
}

/// 一句话后面的手绘小箭头；`scale` 是相对 14 号字的倍数。
struct SketchGoArrow: View {
    var scale: CGFloat
    var hover = false
    @Environment(\.accessibilityReduceMotion) private var still
    private static let art = SketchArt(Sketch.arrow(1, 6))
    var body: some View {
        SketchInk(art: Self.art, k: scale).frame(width: Self.art.box.width * scale, height: Self.art.box.height * scale)
            .offset(x: hover ? 3 * scale : 0).animation(still ? nil : .easeOut(duration: 0.16), value: hover).accessibilityHidden(true)
    }
}

/// 去别处看：墨色文字加手绘箭头，悬停时箭头往前挪一点。
struct SketchGoLink: View {
    let label: String
    var size: Double = 14
    let action: () -> Void
    @Environment(\.sketchScale) private var k
    @State private var hover = false

    init(_ label: String, size: Double = 14, action: @escaping () -> Void) { self.label = label; self.size = size; self.action = action }

    var body: some View {
        let point = SketchType.size(size, k), scale = point / size
        Button(action: action) {
            HStack(spacing: 6 * scale) {
                Text(verbatim: label).font(V3.sans(point, weight: .medium)).foregroundStyle(V3.txt)
                SketchGoArrow(scale: scale, hover: hover)
            }
            .fixedSize().frame(height: 20 * scale).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
    }
}

/// 换内容时淡入。
private struct SketchFadeIn: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false
    func body(content: Content) -> some View {
        content.opacity(shown || still || !on ? 1 : 0).onAppear { withAnimation(.easeOut(duration: 0.24)) { shown = true } }
    }
}

/// 从左往右扫出来。
struct SketchSweep: View {
    let art: SketchArt
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.sketchScale) private var k
    @State private var shown = false
    var body: some View {
        SketchInk(art: art, k: k)
            .frame(width: art.box.width * k, height: art.box.height * k)
            .mask(alignment: .leading) { Rectangle().scaleEffect(x: shown || still ? 1 : 0, anchor: .leading) }
            .onAppear { withAnimation(.easeOut(duration: 0.22)) { shown = true } }
            .allowsHitTesting(false).accessibilityHidden(true)
            .sketchTop(art.box.minX, art.box.minY)
    }
}

extension View {
    func sketchFadeIn(_ on: Bool = true) -> some View { modifier(SketchFadeIn(on: on)) }
}
