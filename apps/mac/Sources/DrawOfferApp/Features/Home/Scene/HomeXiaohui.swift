import DrawOfferCore
import SwiftUI

/// 小绘在首页停的位置（Web `scene/Xiaohui.tsx`）：花心、绕圈的虚线、气泡的右下角、尾巴从框上哪里伸到哪里。
struct HomePerch: Sendable, Equatable {
    let name: String
    let flower: CGPoint
    let loop: SketchPoints
    let corner, root, tip: CGPoint
    /// 气泡宽度；0 表示跟着文字走
    let width: Double
    /// 绕圈留下的虚线
    let trail: SketchArt
    /// 飞进来的路线
    let path: SketchTrack
    static func == (a: HomePerch, b: HomePerch) -> Bool { a.name == b.name }

    static let size = 46.0
    static let low = HomePerch("low", pt(749, 638), [pt(846, 660), pt(838, 640), pt(818, 626), pt(800, 628), pt(797, 641), pt(808, 645), pt(814, 633), pt(802, 620), pt(784, 622), pt(775, 628)],
                               corner: pt(714, 620), root: pt(714, 595.5), tip: pt(722, 622), width: 206)
    /// 旁边的方块堆得高时她飞高一些
    static let high = HomePerch("high", pt(755, 562), [pt(748, 684), pt(757, 664), pt(766, 640), pt(762, 612), pt(757, 592)], dash: (6, 5),
                                corner: pt(720, 500), root: pt(720, 475.5), tip: pt(738, 542), width: 206)
    static let few = HomePerch("few", pt(832, 632), [pt(898, 652), pt(890, 630), pt(870, 616), pt(854, 622), pt(856, 634), pt(866, 632), pt(868, 616), pt(856, 606)],
                               corner: pt(792, 616), root: pt(792, 591.5), tip: pt(806, 616), width: 226)
    static let paper = HomePerch("paper", pt(606, 632), [pt(682, 644), pt(670, 626), pt(652, 620), pt(642, 632), pt(651, 639), pt(658, 628), pt(648, 614), pt(636, 616)],
                                 corner: pt(566, 618), root: pt(566, 593.5), tip: pt(580, 616), width: 0)
    static let all = [low, high, few, paper]

    private init(_ name: String, _ flower: CGPoint, _ loop: SketchPoints, dash: (Double, Double) = (4.6, 4), corner: CGPoint, root: CGPoint, tip: CGPoint, width: Double) {
        self.name = name; self.flower = flower; self.corner = corner; self.root = root; self.tip = tip; self.width = width
        self.loop = Sketch.curve(loop, 10)
        trail = SketchArt(Sketch.dashes(loop, on: dash.0, off: dash.1, 0.9, 1.5, 11))
        path = SketchTrack(loop + [flower])
    }
}

/// 她说的话和画好的气泡；底边不动，行数多时往上长。
struct HomeSpeech: Sendable {
    let lines: [String]
    /// 没有要说的事，只留一小条「和小绘对话」
    let quiet: Bool
    let box: CGRect
    let tip: CGPoint
    let art: SketchArt

    init(_ lines: [String], quiet: Bool = false, at perch: HomePerch) {
        self.lines = lines; self.quiet = quiet
        let right = perch.corner.x, bottom = perch.corner.y, root: CGPoint
        if quiet {
            let w = (SketchText.width(lines[0]) * 13).rounded() + 51
            box = CGRect(x: right - 2 - w, y: bottom - 32, width: w, height: 36)
            root = pt(box.maxX, box.minY + 14.5); tip = pt(perch.tip.x + 2, perch.tip.y + 6)
        } else {
            let widest = lines.map { SketchText.width($0.hasSuffix("，") || $0.hasSuffix("。") ? String($0.dropLast()) + " " : $0) }.max() ?? 0
            let w = max(perch.width > 0 ? perch.width : 150, (widest * 13).rounded(.up) + (perch.width > 0 ? 38 : 54)), h = Double(lines.count) * 20 + 20
            box = CGRect(x: right - w, y: bottom - h, width: w, height: h)
            root = pt(perch.root.x, max(perch.root.y, bottom - h + 18)); tip = perch.tip
        }
        art = SketchArt(Sketch.speechBubble(box, root: root, tip: tip))
    }
    /// 一句话折成几行：逗号处换行，末行给箭头留位置。
    init(_ sentence: String, at perch: HomePerch) {
        let room = (perch.width - 38) / 13 + 0.15
        self.init(SketchText.speech(sentence, limit: room, last: room - 0.7), at: perch)
    }
}

/// 首页画面里的小绘：飞进来绕一小圈，停在小人旁边，留下一道虚线；她的话一直写在旁边的气泡里。点花或点气泡都进入对话。
/// 新用户的几屏里她只提示怎么开始，不能点。
struct HomeXiaohui: View {
    let perch: HomePerch
    let speech: HomeSpeech?
    /// 进场走到多少毫秒：`from`–`to` 里绕圈飞到位，随后气泡从尾巴尖长出来
    var time = Double.infinity
    var from = 0.0
    var to = 0.0
    /// 过场里花已经飞走，原位不再画
    var flying = false
    var moved: (CGRect) -> Void = { _ in }
    var talk: (() -> Void)?

    @Environment(\.sketchScale) private var k
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var hover = false

    var body: some View {
        let u = time >= to ? 1 : Ease.span(time, from, to), e = Ease.inOut(u), at = perch.path.at(e)
        SketchCanvas {
            SketchTrace(art: perch.trail, line: perch.loop, width: 14, to: min(1, e * 1.18))
            if let speech { say(speech) }
            HomeFlower().frame(width: HomePerch.size * k, height: HomePerch.size * k)
                .contentShape(Circle().inset(by: -4 * k))
                .onTapGesture { talk?() }.onHover { hover = $0 && talk != nil }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { moved($0) }
                .accessibilityElement().accessibilityLabel(talk == nil ? "" : "和小绘对话").accessibilityValue(speech?.quiet == false ? speech?.lines.joined() ?? "" : "")
                .accessibilityAddTraits(talk == nil ? [] : .isButton).accessibilityAction { talk?() }.accessibilityHidden(talk == nil)
                .rotationEffect(.degrees(160 * (1 - e))).scaleEffect(0.3 + 0.7 * (time >= to ? 1 : Ease.out(Ease.span(time, from, from + 350))))
                .opacity(flying ? 0 : time >= to ? 1 : Ease.span(time, from, from + 160))
                .offset(x: (at.x - perch.flower.x) * k, y: (at.y - perch.flower.y) * k)
                .offset(x: (perch.flower.x - HomePerch.size / 2) * k, y: (perch.flower.y - HomePerch.size / 2) * k)
                .animation(still ? nil : .timingCurve(0.45, 0, 0.2, 1, duration: 0.46), value: perch.name)
                .sketchTop(0, 0)
        }
    }

    private func say(_ speech: HomeSpeech) -> some View {
        let grown = time >= to + 260 ? 1 : Ease.pop(Ease.span(time, to - 60, to + 260)), box = speech.box
        return SketchZoom(at: speech.tip) {
            SketchLayer(speech.art)
            ForEach(Array(speech.lines.enumerated()), id: \.offset) { index, line in
                HomeSpeechLine(text: line, arrow: index == speech.lines.count - 1 && talk != nil, hover: hover)
                    .sketchPlace(.baseline(box.minX + (speech.quiet ? 17 : 19), box.minY + (speech.quiet ? 23 : 26 + Double(index) * 20), .left, width: nil))
            }
            if let talk { HomeHit(box: box, radius: 18, action: talk).onHover { hover = $0 }.accessibilityHidden(true).sketchTop(box.minX, box.minY) }
        }
        .scaleEffect(max(0.01, grown), anchor: UnitPoint(x: speech.tip.x / HomeFigures.stage.width, y: speech.tip.y / HomeFigures.stage.height))
        .opacity(Ease.clamp(grown * 2.4)).allowsHitTesting(grown >= 1)
    }
}

private struct HomeSpeechLine: View {
    let text: String
    let arrow: Bool
    let hover: Bool
    @Environment(\.sketchScale) private var k
    var body: some View {
        let point = SketchType.size(13, k)
        HStack(spacing: 6 * point / 13) {
            Text(verbatim: text).font(V3.sans(point)).foregroundStyle(V3.txt).lineLimit(1)
            if arrow { SketchGoArrow(scale: point / 13, hover: hover) }
        }.fixedSize()
    }
}

/// 画面上一块看不见的点击区。
struct HomeHit: View {
    let box: CGRect
    var radius = 6.0
    let action: () -> Void
    @Environment(\.sketchScale) private var k
    var body: some View {
        Button(action: action) { Color.white.opacity(0.001).frame(width: box.width * k, height: box.height * k).contentShape(RoundedRectangle(cornerRadius: radius * k)) }
            .buttonStyle(.plain).pointingHandCursor()
    }
}

/// 停在空中的花：轻轻起落，花瓣依次合一下；`floating` 为假时不动（她正忙着搬东西）。
struct HomeFlower: View {
    var floating = true
    @Environment(\.accessibilityReduceMotion) private var still
    private static let petals: [NSImage] = (1...5).compactMap { BundledImage.named("loading-petal-\($0)", in: "Library") }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let turn = time.truncatingRemainder(dividingBy: 7.8) / 3.9, up = still || !floating ? 0.5 : Ease.inOut(turn > 1 ? 2 - turn : turn)
            GeometryReader { box in
                let k = box.size.width / HomePerch.size
                ZStack {
                    ForEach(Array(Self.petals.enumerated()), id: \.offset) { index, image in
                        let shut = still ? 0 : Self.shut(time - Double(index) * 0.12)
                        Image(nsImage: image).resizable().interpolation(.high)
                            .scaleEffect(1 - 0.22 * shut, anchor: UnitPoint(x: 0.5, y: 0.547)).rotationEffect(.degrees(-12 * shut), anchor: UnitPoint(x: 0.5, y: 0.547))
                    }
                }
                .rotationEffect(.degrees(-3.5 + 7 * up)).offset(y: (-2.6 + 5.2 * up) * k)
            }
        }
    }
    /// 3 秒一轮：前 27% 合上，到 55% 打开，其余时间开着。
    private static func shut(_ time: Double) -> Double {
        let u = (time.truncatingRemainder(dividingBy: 3) + 3).truncatingRemainder(dividingBy: 3) / 3
        return u < 0.27 ? Ease.inOut(u / 0.27) : u < 0.55 ? 1 - Ease.inOut((u - 0.27) / 0.28) : 0
    }
}
