import DrawOfferCore
import SwiftUI

/// 投递进度的山（Web `progress/scene/hills.ts`、`HillsFigure.tsx`）：每个阶段一座，走过的插小旗，正在走的这座涂成橙色、有人在爬；
/// 拿到 Offer 时站在山顶，投递结束时已经下山。坐标沿用设计稿的画布，改画法时两边一起改。
enum CareerHills {
    static let scene = CGRect(x: 380, y: 40, width: 826, height: 240)
    /// 山和下面的阶段名一共多高，以及露出来的宽度（最右边 7 点被内容卡裁掉）。
    static let height: CGFloat = 292, width: CGFloat = 819
    /// 地平线
    private static let base = 248.0
    /// 画得下日期的大山最多四座；阶段更多时只留最近三座，早先的缩成一排小山
    private static let large = [710.0, 830, 950, 1070]
    private static let smallHeights = [26.0, 54, 38, 64, 32, 58, 42, 50]
    private static let smallShifts = [0.0, 3, -4, 2, 5, -3, 2, -2]
    private static let heights = [710.0: 70.0, 830: 104, 950: 84, 1070: 134]
    private static let crowdedHeights = [830.0: 92.0, 950: 112, 1070: 136]
    /// 一共能画多少个阶段：再多时省掉最早的几个
    static let limit = smallHeights.count + 3

    struct Node { let x: Double, small: Bool }
    /// left：地平线最左端，标题写到这里为止
    final class Drawing: Sendable {
        let art: SketchArt, nodes: [Node], left: Double
        init(_ art: SketchArt, _ nodes: [Node], _ left: Double) { self.art = art; self.nodes = nodes; self.left = left }
        /// 山占的宽度（从内容卡右边算起）
        var width: CGFloat { CareerHills.scene.maxX - left }
    }

    @MainActor private static var drawn: [String: Drawing] = [:]
    @MainActor static func drawing(_ count: Int, _ pose: CareerScene.Pose) -> Drawing {
        let key = "\(count) \(pose)"
        if let known = drawn[key] { return known }
        let made = draw(count, pose)
        drawn[key] = made
        return made
    }

    private enum Face { case tone(SketchTone), crayoned }

    private static func hill(x: Double, height: Double, left: Double, right: Double, seed: Int, ink: SketchTone, face: Face, weight: Double, detailed: Bool) -> (marks: [SketchMark], ridge: SketchPoints) {
        let random = SketchRandom(seed)
        func slope(_ direction: Double, _ width: Double) -> SketchPoints {
            let bumps = 0.5 + random.next() * 0.5
            return (0..<7).map { index in
                let t = Double(index) / 6
                var y = base - height * (0.42 * t + 0.58 * pow(t, 1.9))
                if index > 0 && index < 6 { y += random.next() * height * 0.07 + sin(t * .pi * 2 * bumps) * height * 0.05 }
                return pt(x + direction * width * (1 - t), y)
            }
        }
        let peak = pt(x, base - height)
        var up = Sketch.curve(slope(-1, left), 8)
        var down = Array(Sketch.curve(slope(1, right), 8).reversed())
        up[up.count - 1] = peak
        down[0] = peak
        var marks = [Sketch.mark(Sketch.area(up + down), .paper)]

        // 山脊：从山顶折着走到山脚，右边是背光面
        let turns = detailed ? 5 : 3
        var zigzag = [peak]
        for i in 1...turns {
            let t = Double(i) / Double(turns), side = i % 2 == 1 ? 1.0 : -1
            zigzag.append(pt(x + right * 0.1 * t + side * left * 0.075 * (0.5 + t * 0.7) + random.next() * 3, base - height + height * t))
        }
        var spine: SketchPoints = []
        for i in 0..<(zigzag.count - 1) {
            for k in 0..<5 { spine.append(pt(zigzag[i].x + (zigzag[i + 1].x - zigzag[i].x) * Double(k) / 5, zigzag[i].y + (zigzag[i + 1].y - zigzag[i].y) * Double(k) / 5)) }
        }
        spine.append(zigzag[zigzag.count - 1])
        let shade = down + spine.reversed()
        switch face {
        case .tone(let tone): marks.append(Sketch.mark(Sketch.area(shade), .init(tone)))
        case .crayoned:
            marks.append(Sketch.mark(Sketch.area(shade), .init(.crayonSoft)))
            marks += CareerInk.crayon(shade, [(-52, .bud, 0.95, 2.5, 2.7, -0.3), (-44, .crayon, 0.75, 4.6, 1.8, 0.5)], seed + 3)
        }

        var line = Sketch.brush(up + down.dropFirst(), { weight * (0.55 + 0.75 * sin(.pi * $0)) }, random, weight * 0.22)
        let shown = Int((Double(spine.count) * (detailed ? 0.74 : 0.6)).rounded(.up))
        line.addPath(Sketch.brush(Array(spine.prefix(shown)), { weight * (0.95 - 0.65 * $0) }, random, weight * 0.15))
        if detailed {
            for i in 0..<3 {
                let from = pt(x - left * (0.1 + 0.17 * Double(i)), base - height * (0.62 - 0.17 * Double(i)) + random.next() * 4)
                let length = height * (0.16 + 0.05 * random.next())
                line.addPath(Sketch.brush(Sketch.curve([from, pt(from.x - length * 0.28, from.y + length * 0.5), pt(from.x - length * 0.75, from.y + length)], 6), { weight * 0.6 * (1 - $0 * 0.7) }, random, 0.12))
            }
            for i in 0..<2 {
                let from = pt(x + right * (0.2 + 0.2 * Double(i)), base - height * (0.5 - 0.2 * Double(i)) + random.next() * 4)
                let length = height * 0.15
                line.addPath(Sketch.brush(Sketch.curve([from, pt(from.x + length * 0.3, from.y + length * 0.5), pt(from.x + length * 0.8, from.y + length)], 6), { weight * 0.55 * (1 - $0 * 0.7) }, random, 0.12))
            }
        }
        marks.append(Sketch.mark(line, .init(ink)))
        return (marks, up)
    }

    private static func sun(_ x: Double, _ y: Double, _ radius: Double, close: Bool) -> [SketchMark] {
        let disc = (0..<48).map { index -> CGPoint in let angle = Double(index) / 48 * 2 * .pi; return pt(x + radius * cos(angle), y + radius * sin(angle)) }
        return CareerInk.crayon(disc, close ? [(-38, .sun, 0.95, 2.6, 3, 0), (-30, .crayon, 0.92, 2.9, 2.5, 0)] : [(-38, .sun, 0.95, 2.5, 3, 0), (-28, .sun, 0.6, 5.2, 1.6, 1)], 11)
    }

    // MARK: 登山的人：以脚底为原点，y 向上为负，按 100 高画再缩小

    private static func person(_ x: Double, _ y: Double, climbing: Bool) -> [SketchMark] {
        let k = 0.35, line = 1.45
        func place(_ points: [(Double, Double)]) -> SketchPoints { points.map { pt(x + $0.0 * k, y + $0.1 * k) } }
        func limb(_ points: [(Double, Double)], _ width: Double, _ seed: Int) -> SketchMark {
            Sketch.mark(Sketch.brush(Sketch.curve(place(points), 8), { line * width * (1 - 0.1 * abs($0 * 2 - 1)) }, SketchRandom(seed), line * width * 0.06))
        }
        func cloth(_ points: [(Double, Double)], _ tone: SketchTone, _ width: Double, _ seed: Int) -> [SketchMark] {
            let outline = Sketch.curve(place(points + [points[0]]), 8), fill = Sketch.mark(Sketch.area(outline), .init(tone))
            return width > 0 ? [fill, Sketch.mark(Sketch.brush(outline, { _ in line * width }, SketchRandom(seed), line * width * 0.06))] : [fill]
        }
        func disc(_ cx: Double, _ cy: Double, _ radius: Double, _ paint: SketchPaint) -> SketchMark { Sketch.disc(x + cx * k, y + cy * k, radius * k, paint) }
        let face = 12.5 - line / k * 0.9
        if climbing {
            return [limb([(-6, -40), (-9, -20), (-17, 5)], 1.9, 3), limb([(-17, 5), (-10, 2)], 1.7, 4)]
                + cloth([(-13, -78), (-30, -74), (-33, -52), (-24, -41), (-10, -44)], .accent, 0.9, 5)
                + cloth([(2, -80), (-12, -76), (-15, -56), (-13, -37), (2, -36), (9, -44), (12, -66)], .sun, 1, 6)
                + [limb([(0, -39), (17, -45), (13, -25)], 1.9, 7), limb([(13, -25), (20, -28)], 1.7, 8),
                   limb([(3, -69), (14, -60), (27, -66)], 1.25, 9), limb([(23, -84), (29, -62), (34, -43)], 0.8, 10),
                   disc(9, -93, 12.5, .ink), disc(10.5, -91, face, .paper)]
                + cloth([(-3, -93), (-1, -104), (8, -108), (18, -104), (21, -97), (9, -98), (2, -90)], .ink, 0, 11)
        }
        return [limb([(-4, -40), (-7, -18), (-7, 12)], 1.9, 3), limb([(4, -40), (7, -18), (7, 12)], 1.9, 7)]
            + cloth([(-9, -78), (-25, -74), (-28, -53), (-20, -42), (-8, -44)], .accent, 0.9, 5)
            + cloth([(2, -80), (-10, -77), (-13, -56), (-11, -37), (2, -36), (11, -38), (12, -60), (10, -76)], .sun, 1, 6)
            + [limb([(6, -72), (19, -80), (27, -98)], 1.25, 9), disc(2, -94, 12.5, .ink), disc(3.5, -92, face, .paper)]
            + cloth([(-10, -94), (-8, -105), (1, -109), (11, -105), (14, -98), (2, -99), (-5, -91)], .ink, 0, 11)
    }

    private static func flag(_ x: Double, _ y: Double, _ height: Double, _ s: Double, _ seed: Int) -> [SketchMark] {
        let top = y - height
        let cloth = Path { path in
            path.move(to: pt(x + 0.8, top + 0.3))
            path.addCurve(to: pt(x + 10 * s, top + 0.4 * s), control1: pt(x + 3.6 * s, top - 1.4 * s), control2: pt(x + 6.4 * s, top + 1.4 * s))
            path.addCurve(to: pt(x + 10 * s, top + 6.2 * s), control1: pt(x + 8.7 * s, top + 2.6 * s), control2: pt(x + 8.8 * s, top + 4 * s))
            path.addCurve(to: pt(x + 0.8, top + 6 * s), control1: pt(x + 6.4 * s, top + 7 * s), control2: pt(x + 3.6 * s, top + 4.4 * s))
            path.closeSubpath()
        }
        return [Sketch.mark(Sketch.brush(Sketch.curve([pt(x, y + 1), pt(x + 0.3, y - height * 0.5), pt(x + 0.6, top)], 6), { _ in 1.25 * s }, SketchRandom(seed), 0.08)), Sketch.mark(cloth, .accent)]
    }

    private static func draw(_ count: Int, _ pose: CareerScene.Pose) -> Drawing {
        let total = max(1, min(limit, count)), crowded = total > large.count, smallCount = crowded ? total - 3 : 0
        let places = crowded ? Array(large.dropFirst()) : Array(large.suffix(total))
        let heights = crowded ? Self.heights.merging(crowdedHeights) { $1 } : Self.heights
        let nodes = (0..<total).map { index in index < smallCount ? Node(x: 760 - Double(smallCount - 1 - index) * 40, small: true) : Node(x: places[index - smallCount], small: false) }
        let summit = pose == .summit, down = pose == .down

        var marks = summit ? sun(1152, 112, 33, close: true) : sun(1141, 138, 25, close: false)
        // 远处还没走到的山
        if !summit { marks += hill(x: 1186, height: 88, left: 92, right: 80, seed: 91, ink: .mist, face: .tone(.paper), weight: 1.3, detailed: false).marks }
        // 先画远的高山，再画近的矮山，让山脉互相叠压
        let small = nodes.prefix(smallCount).enumerated().map { index, node in
            let pick = (index + smallHeights.count - smallCount) % smallHeights.count, height = smallHeights[pick]
            return (index, height, hill(x: node.x + smallShifts[pick], height: height, left: 26 + height * 0.55, right: 24 + height * 0.55, seed: 101 + pick * 17,
                                        ink: .stone, face: .tone(.sandSoft), weight: height > 48 ? 1.1 : 1.25, detailed: false).marks)
        }
        for item in small.sorted(by: { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }) { marks += item.2 }
        var ridge: SketchPoints = []
        for (index, node) in nodes.enumerated() where !node.small {
            let current = index == total - 1 && !down, height = heights[node.x] ?? 0
            let drawn = hill(x: node.x + (current ? 2 : 0), height: height, left: height * 0.6 + 36, right: height * 0.52 + 34, seed: 211 + index * 31,
                             ink: .ink, face: current ? .crayoned : .tone(.wash), weight: current ? 2.4 : 1.9, detailed: true)
            marks += drawn.marks
            if current { ridge = drawn.ridge }
        }

        let wind = SketchRandom(23)
        func bird(_ x: Double, _ y: Double, _ s: Double) {
            marks.append(Sketch.mark(Sketch.brush(Sketch.curve([pt(x - 7 * s, y - 2.4 * s), pt(x - 3.4 * s, y - 4 * s), pt(x, y), pt(x + 3.8 * s, y - 4.4 * s), pt(x + 8 * s, y - 3 * s)], 7), { 0.7 + 1.1 * sin(.pi * $0) }, wind, 0.1)))
        }
        if summit { bird(1012, 96, 1); bird(992, 110, 0.75) } else { bird(1010, 100, 1); bird(990, 114, 0.75) }

        for (index, node) in nodes.enumerated() where !node.small && index < total - 1 { marks += flag(node.x, base - (heights[node.x] ?? 0), 15, 1, 31 + index) }
        switch pose {
        case .summit: marks += person(1071, base - 135, climbing: false) + flag(1082, base - 121, 53, 1.75, 77)
        case .down: marks += person(1150, base - 2.4, climbing: true)
        case .climb(let at):
            let target = base - (heights[1070] ?? 0) * at
            let foot = ridge.last { $0.y >= target } ?? ridge.first ?? pt(1070, base)
            marks += person(foot.x + 4.6, foot.y - 3.2, climbing: true)
        }

        // 地平线从最左边那座山的山脚画起
        let start = nodes[0].x - (smallCount > 0 ? 66 : (heights[nodes[0].x] ?? 0) * 0.6 + 38), end = scene.maxX
        let ground = start + 150 < 880
            ? [pt(start, base + 1), pt(start + 150, base - 0.4), pt(900, base + 1), pt(1080, base), pt(end, base - 0.6)]
            : [pt(start, base + 1), pt(start + (end - start) * 0.35, base - 0.4), pt(start + (end - start) * 0.7, base + 0.6), pt(end, base - 0.6)]
        marks.append(Sketch.mark(Sketch.brush(Sketch.curve(ground, 14), { 1.1 + 1.1 * sin(.pi * min(1, $0 * 1.2)) }, SketchRandom(5), 0.35)))
        return Drawing(SketchArt(marks), nodes, start)
    }
}

/// 每个阶段一座山，点名称回看那一轮；picked 是正在回看的阶段。
struct CareerHillsView: View {
    let stops: [CareerScene.Stop]
    let pose: CareerScene.Pose
    let picked: String?
    var scale: CGFloat = 1
    let pick: (String) -> Void

    /// 只画得下最近的几个阶段
    static func visible(_ stops: [CareerScene.Stop]) -> [CareerScene.Stop] { Array(stops.suffix(CareerHills.limit)) }

    var body: some View {
        let shown = Self.visible(stops), hills = CareerHills.drawing(shown.count, pose), scene = CareerHills.scene
        ZStack(alignment: .topLeading) {
            InkFigure(art: hills.art, width: scene.width, height: scene.height, x: scene.minX, y: scene.minY, scale: scale)
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, stop in
                StopButton(stop: stop, small: hills.nodes[index].small, last: index == shown.count - 1, picked: picked == stop.id, scale: scale) { pick(stop.id) }
                    .frame(width: 0, alignment: .top)
                    .offset(x: (hills.nodes[index].x - scene.minX) * scale, y: (223 - 6) * scale)
            }
        }
        .frame(width: CareerHills.width * scale, height: CareerHills.height * scale, alignment: .topLeading)
        .accessibilityElement(children: .contain).accessibilityLabel("投递进度")
    }

    private struct StopButton: View {
        let stop: CareerScene.Stop
        let small: Bool, last: Bool, picked: Bool
        let scale: CGFloat
        let action: () -> Void
        @State private var hover = false
        var body: some View {
            Button(action: action) {
                VStack(spacing: 0) {
                    Text(stop.label).font(V3.sans(max(10, (small ? 12 : 14) * scale), weight: small ? .regular : .medium))
                        .foregroundStyle(small && !picked ? V3.fnt : V3.txt).frame(height: (small ? 18 : 22) * scale)
                    if !small, let date = stop.date { Text(date).font(V3.sans(max(10, 12 * scale))).foregroundStyle(last ? V3.txt : V3.fnt).frame(height: 18 * scale) }
                }
                .lineLimit(1).fixedSize()
                .padding(.vertical, 6 * scale).padding(.horizontal, (small ? 2 : 8) * scale)
                .background(hover && !picked ? Color.black.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .background(alignment: .top) {
                    if picked { CareerArt("pick-ring", width: (small ? 50 : 98) * scale, height: (small ? 40 : 62) * scale).fixedSize().offset(y: (small ? -3 : -6) * scale) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }
            .help([stop.label, stop.date].compactMap { $0 }.joined(separator: " · "))
            .accessibilityAddTraits(picked ? .isSelected : [])
        }
    }
}
