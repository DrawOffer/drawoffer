import AppKit
import DrawOfferCore
import SwiftUI

/// 准备题目和检查设备共用的画面：按 1200 × 740 的设计稿坐标摆，整窗等比缩放并居中；顶栏不跟着缩放。
struct MockPrepCanvas<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { window in
            let k = max(0.1, min(window.size.width / 1200, (window.size.height - 72) / 828))
            SketchCanvas(content: content)
                .environment(\.sketchScale, k)
                .frame(width: 1200 * k, height: 740 * k)
                .offset(x: (window.size.width - 1200 * k) / 2, y: (window.size.height - 900 * k) / 2 + 120 * k)
        }
    }
}

/// 标题和下面一句（`.mi3-pc-head`）。
struct MockPrepHead: View {
    let title: String
    let desc: String
    @Environment(\.sketchScale) private var k
    var body: some View {
        VStack(spacing: 10 * k) {
            Text(verbatim: title).font(V3.serif(40 * k)).foregroundStyle(MockPalette.ink).frame(height: 56 * k).accessibilityAddTraits(.isHeader)
            Text(verbatim: desc).font(V3.sans(MockSessionLayout.font(17, k))).foregroundStyle(MockPalette.sub).frame(height: 28 * k)
        }
        .lineLimit(1).fixedSize().sketchTop(600, 0, .middle)
    }
}

extension MockPrep.Kind {
    var color: Color {
        switch self {
        case .practice: Color(hex: 0xEC835B)
        case .job: Color(hex: 0x6D95DC)
        case .basics: Color(hex: 0xDCAB35)
        case .resume: Color(hex: 0x5FA57D)
        case .new, .note: Color(hex: 0xA08AD2)
        case .competency: Color(hex: 0x8A8A83)
        }
    }
    var soft: Color {
        switch self {
        case .practice: Color(hex: 0xFDE3D8)
        case .job: Color(hex: 0xE3ECFB)
        case .basics: Color(hex: 0xFBECC4)
        case .resume: Color(hex: 0xE0F0E6)
        case .new, .note: Color(hex: 0xECE6F8)
        case .competency: Color(hex: 0xECECEA)
        }
    }
    /// 刚选出时下面那句原因的颜色
    var why: Color { self == .job ? MockPalette.blue : self == .new ? MockPrepInk.purple : MockPrepInk.weak }
}

enum MockPrepInk {
    static let good = Color(hex: 0x2F6B4A), weak = Color(hex: 0xB5462F), purple = Color(hex: 0x8A5CC7), mark = Color(hex: 0xC4C4BE), tile = Color(hex: 0xF4F4F2)
}

/// 动画走到哪了：画布每帧推进一步，不触发界面重算。
@MainActor private final class PrepClock {
    let scene: MockPrepScene
    private var last: Date?
    init(voice: Bool) {
        scene = MockPrepScene(voice: voice) { text, size in NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size)]).size().width }
    }
    func tick(_ date: Date) {
        if let last { scene.advance(min(0.05, max(0, date.timeIntervalSince(last)))) }
        last = date
    }
}

/// 选题动画：备选考点、选题结果和完成状态一到就交给画面，画面自己保证每一步的最短时长。
struct MockPrepSceneView: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let detail: JSONValue
    let voice: Bool
    let done: () -> Void
    @State private var clock: PrepClock
    @State private var told = false
    @State private var settled = false
    @State private var drawn = 0

    init(detail: JSONValue, voice: Bool, done: @escaping () -> Void) {
        self.detail = detail; self.voice = voice; self.done = done
        _clock = State(initialValue: PrepClock(voice: voice))
    }

    var body: some View {
        TimelineView(.animation(paused: still || settled)) { timeline in
            let scene = step(timeline.date)
            MockPrepCanvas { PrepDrawing(frame: scene.frame()) }
                .onChange(of: scene.finished, initial: true) { _, value in if value { tell() } }
                .onChange(of: scene.settled) { _, value in if value { settled = true } }
        }
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { window in
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    guard case .active(let at) = phase else { return }
                    clock.scene.lean = CGPoint(x: at.x / max(1, window.size.width) - 0.5, y: at.y / max(1, window.size.height) - 0.5)
                }
            }
        }
        .id(drawn)
        .onChange(of: detail, initial: true) { _, detail in feed(detail) }
    }

    private func step(_ date: Date) -> MockPrepScene {
        if !still { clock.tick(date) }
        return clock.scene
    }
    private func feed(_ detail: JSONValue) {
        let plan = MockPrep.plan(detail), ready = detail.text("status") == "in_progress"
        clock.scene.update(words: MockPrep.words(detail), plan: plan, ready: ready)
        if still { clock.scene.settle(); drawn += 1 }
        // 没有选题数据可演（旧的准备记录）：题目好了直接往下走
        if ready && plan == nil { tell() }
    }
    private func tell() { guard !told else { return }; told = true; done() }
}

/// 把一帧画出来。
private struct PrepDrawing: View {
    let frame: MockPrepScene.Frame
    @Environment(\.sketchScale) private var k

    var body: some View {
        // 圈上的考点会伸出画面，画布四周留出余地，不裁掉
        Canvas { context, _ in
            context.scaleBy(x: k, y: k)
            context.translateBy(x: 200, y: 60)
            for head in frame.heads { draw(head, context) }
            if let timeline = frame.timeline { draw(timeline, context) }
            for legend in frame.legends { draw(legend, context) }
            if frame.tile > 0 {
                let side = MockPrepScene.tileSide * frame.tile, y = MockPrepScene.tileTop + MockPrepScene.tileSide / 2
                for x in MockPrepScene.tileX { context.fill(Path(roundedRect: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side), cornerRadius: 46 * frame.tile), with: .color(MockPrepInk.tile)) }
            }
            for item in stacked { item(context) }
            if let leave = frame.leave { context.draw(text(leave, 14, MockPalette.fnt), at: CGPoint(x: 600, y: 729)) }
        }
        .frame(width: 1600 * k, height: 860 * k)
        .accessibilityElement(children: .ignore).accessibilityLabel(frame.heads.last.map { [$0.title, $0.desc].filter { !$0.isEmpty }.joined(separator: "，") } ?? "准备题目")
        .sketchTop(-200, -60)
    }

    /// 前后层次：越靠前越后画
    private var stacked: [(GraphicsContext) -> Void] {
        var items: [(z: Double, draw: (GraphicsContext) -> Void)] = []
        items += frame.words.map { word in (word.z.rounded(), { draw(word, $0) }) }
        if let bubble = frame.bubble { items.append((110, { draw(bubble, $0) })) }
        items += frame.chips.map { chip in (chip.z.rounded(), { draw(chip, $0) }) }
        items += frame.whys.map { why in (why.z.rounded(), { context in
            var context = context
            context.opacity = why.opacity
            context.draw(text(why.text, 15, why.kind?.why ?? MockPalette.sub), at: CGPoint(x: why.x, y: why.y + 11))
        }) }
        return items.enumerated().sorted { ($0.element.z, $0.offset) < ($1.element.z, $1.offset) }.map(\.element.draw)
    }

    private func text(_ value: String, _ size: Double, _ color: Color) -> Text {
        Text(verbatim: value).font(V3.sans(MockSessionLayout.font(size, k) / k)).foregroundColor(color)
    }

    private func draw(_ head: MockPrepScene.Frame.Head, _ base: GraphicsContext) {
        var context = base
        context.opacity = head.opacity
        context.translateBy(x: 0, y: head.dy)
        context.draw(Text(verbatim: head.title).font(V3.serif(40)).foregroundColor(MockPalette.ink), at: CGPoint(x: 600, y: 28))
        if !head.desc.isEmpty { context.draw(text(head.desc, 17, MockPalette.sub), at: CGPoint(x: 600, y: 80)) }
    }

    private func draw(_ legend: MockPrepScene.Frame.Legend, _ base: GraphicsContext) {
        let items = legend.items.map { item in
            let label = base.resolve(text(item.kind.label, 17, MockPalette.sub)), count = item.count.map { base.resolve(text(String($0), 17, MockPalette.ink).monospacedDigit()) }
            let open = CGSize(width: 1000, height: 100)
            return (item, label, label.measure(in: open).width, count, count.map { $0.measure(in: open).width + 8 } ?? 0)
        }
        var x = 600 - (items.reduce(0) { $0 + 19 + $1.2 + $1.4 } + 30 * Double(items.count - 1)) / 2
        for (item, label, width, count, extra) in items {
            var context = base
            context.opacity = legend.opacity * item.opacity
            context.translateBy(x: x, y: 80 + item.dy)
            context.fill(Path(ellipseIn: CGRect(x: 0, y: -5, width: 10, height: 10)), with: .color(item.kind.color))
            context.draw(label, at: CGPoint(x: 19, y: 0), anchor: .leading)
            if let count { context.draw(count, at: CGPoint(x: 27 + width, y: 0), anchor: .leading) }
            x += 49 + width + extra
        }
    }

    private func draw(_ timeline: MockPrepScene.Frame.Timeline, _ base: GraphicsContext) {
        var context = base
        context.opacity = timeline.opacity
        context.translateBy(x: 390, y: 128)
        context.fill(Path(CGRect(x: 0, y: -1, width: 420 * timeline.rail, height: 2)), with: .color(Color(hex: 0xDCDCD8)))
        let count = timeline.dots.count
        for (i, scale) in timeline.dots.enumerated() {
            let side = (i == count - 1 ? 15.0 : 9) * scale, x = 420 * Double(i) / Double(max(1, count - 1))
            context.fill(Path(ellipseIn: CGRect(x: x - side / 2, y: -side / 2, width: side, height: side)),
                         with: .color(i == count - 1 ? MockPrep.Kind.practice.color : i == 0 ? MockPalette.ink : MockPrepInk.mark))
        }
        for (i, label) in ["今天", timeline.end].enumerated() {
            var context = context
            context.opacity = timeline.opacity * timeline.labels[i]
            context.draw(text(label, 14, MockPalette.sub), at: CGPoint(x: 420 * Double(i), y: 25))
        }
    }

    private func draw(_ word: MockPrepScene.Frame.Word, _ base: GraphicsContext) {
        var context = base
        context.opacity = word.opacity
        context.translateBy(x: word.x, y: word.y)
        context.scaleBy(x: word.scale, y: word.scale)
        context.translateBy(x: -word.width / 2, y: -15)
        if word.dot > 0.01 {
            let side = 9 * word.dot, dot = Path(ellipseIn: CGRect(x: 8.5 - side / 2, y: 15.5 - side / 2, width: side, height: side))
            context.fill(dot, with: .color(MockPrepInk.mark))
            if let kind = word.kind {
                var named = context
                named.opacity = word.opacity * word.label
                named.fill(dot, with: .color(kind.color))
            }
        }
        if word.mark > 0.01 { tick(context, center: CGPoint(x: 8, y: 15), size: 18 * word.mark, points: [(5, 10.5), (8.3, 13.8), (15, 7)], color: MockPalette.sub) }
        guard word.label > 0.004, !word.name.isEmpty else { return }
        context.opacity = word.opacity * word.label
        name(context, word.name, word.held ? MockPalette.sub : MockPalette.ink, x: 20, y: 15, width: word.width - 20)
    }

    private func draw(_ chip: MockPrepScene.Frame.Chip, _ base: GraphicsContext) {
        var context = base
        context.opacity = chip.opacity
        context.translateBy(x: chip.x, y: chip.y)
        context.scaleBy(x: chip.scale, y: chip.scale)
        context.translateBy(x: -chip.width / 2, y: -26)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * chip.spread }
        let height = max(0, mix(9, 52)), fill = Path(roundedRect: CGRect(x: mix(4, 0), y: mix(21.5, 0), width: max(0, mix(9, chip.width)), height: height), cornerRadius: height / 2)
        if chip.tint < 1 { context.fill(fill, with: .color(chip.from.color)) }
        context.fill(fill, with: .color(chip.kind.soft.opacity(chip.tint)))
        name(context, chip.name, MockPalette.ink, x: 22, y: 26, width: chip.width - 44)
        guard chip.ok > 0.01 else { return }
        let at = CGPoint(x: chip.width + 9 - 19, y: 8), ring = 38 * chip.ok, disc = 30 * chip.ok
        context.fill(Path(ellipseIn: CGRect(x: at.x - ring / 2, y: at.y - ring / 2, width: ring, height: ring)), with: .color(.white))
        context.fill(Path(ellipseIn: CGRect(x: at.x - disc / 2, y: at.y - disc / 2, width: disc, height: disc)), with: .color(MockPrepInk.good))
        tick(context, center: at, size: disc, points: [(6, 10.3), (8.7, 13), (14, 7.5)], color: .white)
    }

    private func draw(_ bubble: MockPrepScene.Frame.Bubble, _ base: GraphicsContext) {
        var context = base
        let box = MockPrepScene.bubble
        context.opacity = bubble.opacity
        context.translateBy(x: box.midX, y: box.midY)
        context.scaleBy(x: max(0.001, bubble.sx), y: max(0.001, bubble.sy))
        let shape = UnevenRoundedRectangle(topLeadingRadius: 62, bottomLeadingRadius: 16, bottomTrailingRadius: 62, topTrailingRadius: 62)
        context.fill(shape.path(in: CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height)), with: .color(MockPrep.Kind.practice.soft))
        for (i, dy) in bubble.dots.enumerated() { context.fill(Path(ellipseIn: CGRect(x: Double(i - 1) * 46 - 13, y: dy - 13, width: 26, height: 26)), with: .color(MockPrep.Kind.practice.color)) }
    }

    /// 考点的名字：一行，竖直居中，放不下时截断
    private func name(_ context: GraphicsContext, _ value: String, _ color: Color, x: Double, y: Double, width: Double) {
        let line = context.resolve(Text(verbatim: value).font(V3.sans(22)).foregroundColor(color)), size = line.measure(in: CGSize(width: 4000, height: 100))
        if size.width <= width + 2 { context.draw(line, at: CGPoint(x: x, y: y), anchor: .leading) }
        else { context.draw(line, in: CGRect(x: x, y: y - size.height / 2, width: width, height: size.height + 1)) }
    }

    /// 20 × 20 的勾
    private func tick(_ context: GraphicsContext, center: CGPoint, size: Double, points: [(Double, Double)], color: Color) {
        let s = size / 20
        var path = Path()
        path.addLines(points.map { CGPoint(x: center.x + ($0.0 - 10) * s, y: center.y + ($0.1 - 10) * s) })
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.2 * s, lineCap: .round, lineJoin: .round))
    }
}
