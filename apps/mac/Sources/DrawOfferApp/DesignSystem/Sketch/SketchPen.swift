import SwiftUI

/// 手绘画笔（Web `features/sketch/pen.ts` 与 `interviews/progress/scene/ink.ts` 的 Swift 版）：变宽墨线、蜡笔涂色、圆角框、圆点、肢体。
/// 坐标就是设计稿坐标；种子固定，每次画出来一模一样，重新渲染不会抖。改画法时两边一起改。
enum SketchTone: Sendable {
    case ink, accent, wash, bud, crayon, crayonSoft, amber, amberSoft, sand, sandSoft, sun, mist, stone, wheat, tan, paper, slip, rule
    case custom(UInt32)

    /// Web `--ds-color-art-*`
    var color: Color {
        switch self {
        case .ink: Color(hex: 0x1D1D1B)
        case .accent: Color(hex: 0xB5462F)
        case .wash: Color(hex: 0xECD9BF)
        case .bud: Color(hex: 0xEE6A3C)
        case .crayon: Color(hex: 0xF2603A)
        case .crayonSoft: Color(hex: 0xF9A98C)
        case .amber: Color(hex: 0xF2A93B)
        case .amberSoft: Color(hex: 0xFBD79B)
        case .sand: Color(hex: 0xEAD5B8)
        case .sandSoft: Color(hex: 0xF6EDDE)
        case .sun: Color(hex: 0xF7C242)
        case .mist: Color(hex: 0xB9B1A6)
        case .stone: Color(hex: 0xA79E92)
        case .wheat: Color(hex: 0xE3C9A4)
        case .tan: Color(hex: 0xCDBB9F)
        case .paper: .white
        case .slip: Color(hex: 0xFAF9F5)
        case .rule: Color(hex: 0xE4E4E0)
        case .custom(let hex): Color(hex: hex)
        }
    }
}

/// 一笔：填色的路径、颜色和透明度。
struct SketchMark: Sendable {
    var path: Path
    var tone: SketchTone
    var opacity: Double = 1
    /// 描虚线而不是填色：还没有内容的框和圆（Web `.ink-outline`）
    var dashed = false
    static func outline(_ path: Path) -> SketchMark { SketchMark(path: path, tone: .stone, dashed: true) }
}

/// 颜色加透明度。
struct SketchPaint: Sendable {
    var tone: SketchTone
    var opacity: Double = 1
    init(_ tone: SketchTone, _ opacity: Double = 1) { self.tone = tone; self.opacity = opacity }
    static let ink = SketchPaint(.ink), paper = SketchPaint(.paper), accent = SketchPaint(.accent)
}

/// 平涂，或先铺浅底再用蜡笔逐笔涂。
enum SketchFill: Sendable {
    case flat(SketchPaint)
    case crayon(soft: SketchPaint, deep: SketchPaint)
    static let ink = SketchFill.flat(.ink), paper = SketchFill.flat(.paper)
    static let paperBack = SketchFill.crayon(soft: .init(.sandSoft), deep: .init(.sand))
    static let wood = SketchFill.crayon(soft: .init(.sandSoft), deep: .init(.wheat))
    static let orange = SketchFill.crayon(soft: .init(.crayonSoft), deep: .init(.crayon))
    static let yellow = SketchFill.crayon(soft: .init(.amberSoft), deep: .init(.sun))
}

/// -0.5 到 0.5 之间的固定序列。
final class SketchRandom {
    private var state: Int
    init(_ seed: Int) { state = seed }
    func next() -> Double {
        state = (state * 16807) % 2147483647
        return Double(state) / 2147483647 - 0.5
    }
}

typealias SketchPoints = [CGPoint]
func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

enum Sketch {
    /// 穿过每个点的平滑曲线（Catmull-Rom），每段取 steps 个点。
    static func curve(_ points: SketchPoints, _ steps: Int) -> SketchPoints {
        guard points.count > 1 else { return points }
        func at(_ index: Int) -> CGPoint { points[max(0, min(points.count - 1, index))] }
        var out: SketchPoints = []
        out.reserveCapacity(points.count * steps)
        for i in 0..<(points.count - 1) {
            let a = at(i - 1), b = at(i), c = at(i + 1), d = at(i + 2)
            for k in 0..<steps {
                let t = Double(k) / Double(steps)
                func axis(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                    let one = (c - a) * t
                    let two = (2 * a - 5 * b + 4 * c - d) * t * t
                    let three = (3 * b - a - 3 * c + d) * t * t * t
                    return 0.5 * (2 * b + one + two + three)
                }
                out.append(pt(axis(a.x, b.x, c.x, d.x), axis(a.y, b.y, c.y, d.y)))
            }
        }
        out.append(points[points.count - 1])
        return out
    }

    /// 闭合的多边形。
    static func area(_ points: SketchPoints) -> Path { Path { $0.addLines(points); $0.closeSubpath() } }

    /// 一笔墨线：width(u) 是走到 u（0–1）时的粗细，wobble 是手抖的幅度。
    static func brush(_ points: SketchPoints, _ width: (Double) -> Double, _ random: SketchRandom, _ wobble: Double) -> Path {
        var left: SketchPoints = [], right: SketchPoints = []
        var shiftLeft = 0.0, shiftRight = 0.0
        for (index, point) in points.enumerated() {
            let before = points[max(0, index - 1)], after = points[min(points.count - 1, index + 1)]
            let length = hypot(after.x - before.x, after.y - before.y).nonZero
            let dx = (after.x - before.x) / length, dy = (after.y - before.y) / length
            let half = width(Double(index) / Double(max(1, points.count - 1))) / 2
            shiftLeft = shiftLeft * 0.8 + random.next() * wobble
            shiftRight = shiftRight * 0.8 + random.next() * wobble
            left.append(pt(point.x - dy * (half + shiftLeft), point.y + dx * (half + shiftLeft)))
            right.append(pt(point.x + dy * (half + shiftRight), point.y - dx * (half + shiftRight)))
        }
        return area(left + right.reversed())
    }

    /// 用蜡笔把一块多边形逐笔涂满，合成一条路径。angle 笔触角度，gap 笔距，width 笔宽，inset 离边多远收笔。
    static func crayon(_ shape: SketchPoints, angle: Double, gap: Double, width: Double, inset: Double, seed: Int) -> Path {
        crayon(shape, angle: angle, gap: gap, width: width, inset: inset, random: SketchRandom(seed))
    }

    /// 几层蜡笔叠着涂时共用一个随机序列。
    static func crayon(_ shape: SketchPoints, angle: Double, gap: Double, width: Double, inset: Double, random: SketchRandom) -> Path {
        let radians = angle * .pi / 180, c = cos(radians), s = sin(radians)
        let turned = shape.map { pt($0.x * c + $0.y * s, $0.y * c - $0.x * s) }
        guard let top = turned.map(\.y).min(), let bottom = turned.map(\.y).max() else { return Path() }
        var path = Path()
        var y = top + gap * 0.4
        while y < bottom {
            var crossings: [Double] = []
            for (index, one) in turned.enumerated() {
                let two = turned[(index + 1) % turned.count]
                if (one.y <= y && two.y > y) || (two.y <= y && one.y > y) { crossings.append(one.x + ((y - one.y) / (two.y - one.y)) * (two.x - one.x)) }
            }
            crossings.sort()
            var k = 0
            while k + 1 < crossings.count {
                let from = crossings[k] + inset + random.next() * 2.2
                let to = crossings[k + 1] - inset + random.next() * 2.2
                let span = to - from
                k += 2
                if span < 3 { continue }
                let row = y + random.next() * 0.9
                let line = [pt(from, row), pt(from + span * 0.35, row + random.next() * 1.3), pt(from + span * 0.7, row + random.next() * 1.3), pt(to, row)]
                path.addPath(brush(curve(line.map { pt($0.x * c - $0.y * s, $0.x * s + $0.y * c) }, 4), { _ in width }, random, 0.5))
            }
            y += gap
        }
        return path
    }

    static func mark(_ path: Path, _ paint: SketchPaint = .ink) -> SketchMark { SketchMark(path: path, tone: paint.tone, opacity: paint.opacity) }

    /// 整组转动或平移。
    static func moved(_ marks: [SketchMark], _ transform: CGAffineTransform) -> [SketchMark] {
        marks.map { SketchMark(path: $0.path.applying(transform), tone: $0.tone, opacity: $0.opacity, dashed: $0.dashed) }
    }

    static func filled(_ points: SketchPoints, _ fill: SketchFill?, seed: Int, angle: Double = -52, gap: Double = 3.6, width: Double = 3.2, inset: Double = 0.1) -> [SketchMark] {
        switch fill {
        case nil: []
        case .flat(let paint): [mark(area(points), paint)]
        case .crayon(let soft, let deep):
            [mark(area(points), soft), SketchMark(path: crayon(points, angle: angle, gap: gap, width: width, inset: inset, seed: seed), tone: deep.tone, opacity: 0.95 * deep.opacity)]
        }
    }

    /// 一笔平滑的线，中段略粗。
    static func stroke(_ points: SketchPoints, _ width: Double, _ seed: Int, _ paint: SketchPaint = .ink, taper: Double = 0.2) -> SketchMark {
        mark(brush(curve(points, 8), { width * (1 - taper * abs($0 * 2 - 1)) }, SketchRandom(seed), 0.08), paint)
    }

    /// 圆角框：四条边略弯，墨线粗细有变化。
    static func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ fill: SketchFill?, _ line: Double, _ seed: Int, _ paint: SketchPaint = .ink) -> [SketchMark] {
        let random = SketchRandom(seed)
        var points: SketchPoints = []
        func corner(_ cx: Double, _ cy: Double, _ from: Double) {
            for i in 0...6 { let angle = (from + Double(i) * 15) * .pi / 180; points.append(pt(cx + r * cos(angle), cy + r * sin(angle))) }
        }
        func edge(_ a: CGPoint, _ b: CGPoint) {
            let steps = max(3, Int((hypot(b.x - a.x, b.y - a.y) / 22).rounded()))
            let bow = random.next() * 0.9
            for i in 1..<steps {
                let u = Double(i) / Double(steps)
                let off = sin(.pi * u) * bow + random.next() * 0.35
                points.append(pt(a.x + (b.x - a.x) * u + (a.x == b.x ? off : 0), a.y + (b.y - a.y) * u + (a.y == b.y ? off : 0)))
            }
        }
        let right = x + w, bottom = y + h
        corner(right - r, y + r, -90); edge(pt(right, y + r), pt(right, bottom - r))
        corner(right - r, bottom - r, 0); edge(pt(right - r, bottom), pt(x + r, bottom))
        corner(x + r, bottom - r, 90); edge(pt(x, bottom - r), pt(x, y + r))
        corner(x + r, y + r, 180); edge(pt(x + r, y), pt(right - r, y))
        points.append(pt(right - r, y))
        var angle = -52.0
        if case .crayon = fill { angle += random.next() * 10 }
        var marks = filled(points, fill, seed: seed + 7, angle: angle)
        if line > 0 { marks.append(mark(brush(points, { line * (0.85 + 0.3 * pow(sin(.pi * $0 * 2), 2)) }, random, 0.08), paint)) }
        return marks
    }

    static func disc(_ cx: Double, _ cy: Double, _ r: Double, _ paint: SketchPaint) -> SketchMark {
        mark(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)), paint)
    }

    /// 一段段手绘短线，沿线从 w0 渐粗到 w1。
    static func dashes(_ points: SketchPoints, on: Double, off: Double, _ w0: Double, _ w1: Double, _ seed: Int) -> [SketchMark] {
        let path = SketchTrack(points, steps: 24)
        var marks: [SketchMark] = [], from = 0.0, k = 0
        while from < path.length {
            let to = min(path.length, from + on)
            if to - from > 1.5 {
                let width = w0 + (w1 - w0) * (from / path.length)
                marks.append(mark(brush([0, 0.25, 0.5, 0.75, 1].map { path.at((from + (to - from) * $0) / path.length) }, { _ in width }, SketchRandom(seed + k), 0.06)))
            }
            from += on + off; k += 1
        }
        return marks
    }

    /// 两个物件之间一笔有弧度的连线：两头各让开 ra、rb，bow 是弯的方向和程度。
    static func edge(_ a: CGPoint, _ b: CGPoint, _ ra: Double, _ rb: Double, _ width: Double, _ paint: SketchPaint, _ seed: Int, bow: Double) -> SketchMark {
        let random = SketchRandom(seed), dx = b.x - a.x, dy = b.y - a.y, length = hypot(dx, dy).nonZero, ux = dx / length, uy = dy / length, span = length - ra - rb
        let from = pt(a.x + ux * ra, a.y + uy * ra), to = pt(b.x - ux * rb, b.y - uy * rb)
        let points = (0..<7).map { i -> CGPoint in
            let u = Double(i) / 6
            let off = span * bow * 4 * u * (1 - u) + (i > 0 && i < 6 ? random.next() * 0.9 : 0)
            return pt(from.x + (to.x - from.x) * u - uy * off, from.y + (to.y - from.y) * u + ux * off)
        }
        return mark(brush(curve(points, 6), { width * (0.7 + 0.5 * sin(.pi * $0)) }, random, width * 0.05), paint)
    }

    /// 标题里要紧的几个字下面两笔朱砂线。
    static func cinnabarLine(_ x: Double, _ y: Double, _ w: Double, _ seed: Int = 9) -> [SketchMark] {
        [mark(brush(curve([pt(x - 2, y + 3), pt(x + w * 0.3, y + 0.6), pt(x + w * 0.7, y + 1.6), pt(x + w + 2, y - 0.6)], 10), { 1.4 + 1.2 * sin(.pi * $0) }, SketchRandom(seed), 0.12), .accent),
         mark(brush(curve([pt(x + w * 0.2, y + 8), pt(x + w * 0.5, y + 6.4), pt(x + w * 0.78, y + 6.8)], 10), { 0.6 + 0.9 * sin(.pi * $0) }, SketchRandom(seed + 3), 0.08), .init(.accent, 0.8))]
    }

    /// 朱砂笔圈一处：从左上起笔绕一圈多一点。
    static func ringPoints(_ cx: Double, _ cy: Double, _ a: Double, _ b: Double) -> SketchPoints {
        (0..<31).map { i in
            let angle = (-150 + Double(i) * 12.8) * .pi / 180, grow = 1 + Double(i) * 0.0035
            return pt(cx + a * grow * cos(angle), cy + b * grow * sin(angle))
        }
    }
    static func ring(_ points: SketchPoints, _ seed: Int) -> SketchMark { stroke(points, 1.7, seed, .accent, taper: 0.3) }
    /// 朱砂箭头：一条线加两笔箭头尖。
    static func hook(_ points: SketchPoints, _ seed: Int) -> [SketchMark] {
        let tip = points[points.count - 1], before = points[points.count - 2], angle = atan2(tip.y - before.y, tip.x - before.x)
        func wing(_ turn: Double) -> CGPoint { pt(tip.x - 9 * cos(angle + turn), tip.y - 9 * sin(angle + turn)) }
        return [stroke(points, 1.6, seed, .accent), stroke([wing(0.55), tip, wing(-0.5)], 1.6, seed + 1, .accent)]
    }

    /// 选中的标签下面一笔墨线。
    static func inkLine(_ x: Double, _ y: Double, _ w: Double, _ seed: Int) -> SketchMark {
        mark(brush(curve([pt(x - 1, y + 1), pt(x + w * 0.35, y - 0.6), pt(x + w * 0.7, y + 0.6), pt(x + w + 1, y - 0.6)], 10), { 1.5 + 0.9 * sin(.pi * $0) }, SketchRandom(seed), 0.12))
    }

    /// 荧光笔扫过一行字：两道杏黄。
    static func highlighter(_ x: Double, _ y: Double, _ w: Double, _ seed: Int) -> [SketchMark] {
        func one(_ row: Double, _ from: Double, _ to: Double, _ at: Int) -> SketchMark {
            mark(brush(curve([pt(from, row + 1.2), pt((from * 2 + to) / 3, row - 0.6), pt((from + to * 2) / 3, row + 0.7), pt(to, row - 1)], 14), { 12 * (0.94 + 0.06 * sin($0 * 9)) }, SketchRandom(at), 0.5), .init(.amberSoft))
        }
        return [one(y - 4.5, x + 2, x + w - 5, seed), one(y + 4.5, x - 1, x + w, seed + 5)]
    }

    /// 没说到的那句话下面的朱砂波浪线。
    static func wave(_ x: Double, _ y: Double, _ w: Double) -> SketchMark {
        let count = max(2, Int((w / 16).rounded()))
        let points = (0...count).map { pt(x + Double($0) * w / Double(count), y + ($0 % 2 == 1 ? -2 : 1)) }
        return mark(brush(curve(points, 6), { _ in 1.7 }, SketchRandom(3), 0.12), .accent)
    }

    /// 去别处看的箭头，起点在左、中线为 y。
    static func arrow(_ x: Double, _ y: Double) -> [SketchMark] {
        func one(_ points: SketchPoints, _ seed: Int) -> SketchMark {
            mark(brush(curve(points.map { pt(x + $0.x, y + $0.y) }, 8), { 1.5 * (1 - 0.25 * abs($0 * 2 - 1)) }, SketchRandom(seed), 0.08))
        }
        return [one([pt(0, 0.3), pt(6, -0.5), pt(13.4, 0.1)], 11), one([pt(9.2, -4.2), pt(11.4, -1.8), pt(14, 0.1), pt(11.6, 2), pt(9.4, 4.4)], 17)]
    }

    /// 地面：一条横贯画面的墨线，中段略粗；往两边各接出一段，窗口比画布宽时不断开。
    static func ground(_ width: Double, _ base: Double) -> [SketchMark] {
        let points = [pt(0, base + 3), pt(width * 0.183, base + 1.6), pt(width * 0.4, base + 3.4), pt(width * 0.634, base + 2), pt(width * 0.834, base + 3.2), pt(width, base + 2)]
        func beyond(_ from: Double, _ to: Double, _ y: Double, _ seed: Int) -> SketchMark {
            mark(brush(curve([pt(from, y), pt((from + to) / 2, y + 0.8), pt(to, y)], 16), { _ in 1.2 }, SketchRandom(seed), 0.2))
        }
        return [mark(brush(curve(points, 16), { 1.2 + 1.1 * sin(.pi * $0) }, SketchRandom(5), 0.35)), beyond(-width, 1, base + 3, 6), beyond(width - 1, width * 2, base + 2, 7)]
    }

    enum Status: Sendable {
        case held, partial, weak, none
        var fill: SketchFill? {
            switch self {
            case .held: .wood
            case .partial: .crayon(soft: .init(.amberSoft), deep: .init(.amber))
            case .weak: .orange
            case .none: nil
            }
        }
    }

    /// 一个知识点方块，边长 s，line 是墨线粗细。
    static func block(_ x: Double, _ y: Double, _ s: Double, _ status: Status, _ seed: Int, _ line: Double) -> [SketchMark] {
        let random = SketchRandom(seed), r = 4.0
        func j(_ k: Double) -> Double { random.next() * 1.8 * k }
        // 取随机数的先后与 Web 一致：先 x 后 y
        var points: SketchPoints = []
        points.append(pt(x + r + j(0.4), y + j(0.5)))
        points.append(pt(x + s * 0.5, y + j(0.6)))
        points.append(pt(x + s - r + j(0.4), y + j(0.5)))
        points.append(pt(x + s - 1, y + 1))
        points.append(pt(x + s + j(0.5), y + r))
        points.append(pt(x + s + j(0.6), y + s * 0.5))
        points.append(pt(x + s + j(0.5), y + s - r))
        points.append(pt(x + s - 1, y + s - 1))
        points.append(pt(x + s - r, y + s + j(0.5)))
        points.append(pt(x + s * 0.5, y + s + j(0.6)))
        points.append(pt(x + r, y + s + j(0.5)))
        points.append(pt(x + 1, y + s - 1))
        points.append(pt(x + j(0.5), y + s - r))
        points.append(pt(x + j(0.6), y + s * 0.5))
        points.append(pt(x + j(0.5), y + r))
        points.append(pt(x + 1, y + 1))
        let outline = curve(points + [points[0]], 3)
        if status == .none { return [mark(brush(outline, { _ in 1.1 }, random, 0.06), .init(.mist, 0.7))] }
        var marks = filled(points, status.fill, seed: seed + 7, angle: -52 + random.next() * 10, gap: 3.3, width: 2.9)
        if line > 0 { marks.append(mark(brush(outline, { line * (0.8 + 0.35 * sin(.pi * $0 * 2)) }, random, 0.1))) }
        return marks
    }
}

/// 过这些点的平滑曲线，按弧长取点（u 从 0 到 1）。
struct SketchTrack: Sendable {
    let path: SketchPoints
    private let sums: [Double]
    let length: Double
    init(_ points: SketchPoints, steps: Int = 16) {
        path = Sketch.curve(points, steps)
        var sums = [0.0]
        for i in 1..<path.count { sums.append(sums[i - 1] + hypot(path[i].x - path[i - 1].x, path[i].y - path[i - 1].y)) }
        self.sums = sums; length = sums[sums.count - 1]
    }
    func at(_ u: Double) -> CGPoint {
        let distance = min(1, max(0, u)) * length
        var i = 1
        while i < sums.count - 1, sums[i] < distance { i += 1 }
        let k = (distance - sums[i - 1]) / (sums[i] - sums[i - 1]).nonZero
        return pt(path[i - 1].x + (path[i].x - path[i - 1].x) * k, path[i - 1].y + (path[i].y - path[i - 1].y) * k)
    }
}

/// 画人和物件的笔：局部坐标以脚底为 0、向上为负，k 是放大倍数，w 是墨线粗细。
struct SketchPen {
    let x: Double, y: Double, k: Double, w: Double
    var steps = 10
    var wobble = 0.05

    func place(_ points: SketchPoints) -> SketchPoints { points.map { pt(x + $0.x * k, y + $0.y * k) } }
    func line(_ points: SketchPoints, _ width: Double, _ seed: Int, _ taper: Double = 0.15, _ paint: SketchPaint = .ink) -> SketchMark {
        Sketch.mark(Sketch.brush(Sketch.curve(place(points), steps), { width * (1 - taper * abs($0 * 2 - 1)) }, SketchRandom(seed), width * wobble), paint)
    }
    func shape(_ points: SketchPoints, _ fill: SketchFill?, _ width: Double, _ seed: Int) -> [SketchMark] {
        let closed = Sketch.curve(place(points + [points[0]]), steps)
        var marks = Sketch.filled(closed, fill, seed: seed + 7, angle: -50, gap: 3.7, width: 3.3, inset: 0.3)
        if width > 0 { marks.append(Sketch.mark(Sketch.brush(closed, { _ in width }, SketchRandom(seed), width * wobble))) }
        return marks
    }
    func dot(_ cx: Double, _ cy: Double, _ r: Double, _ paint: SketchPaint) -> SketchMark { Sketch.disc(x + cx * k, y + cy * k, r * k, paint) }
    /// 有粗细的肢体：袖子、裤腿；from 之前的一段不画，接在身体里。
    func tube(_ points: SketchPoints, _ width: (Double) -> Double, _ fill: SketchFill?, _ outline: Double, _ seed: Int, from: Double = 0) -> [SketchMark] {
        let spine = Sketch.curve(points, 12)
        var left: SketchPoints = [], right: SketchPoints = []
        for (index, point) in spine.enumerated() {
            let before = spine[max(0, index - 1)], after = spine[min(spine.count - 1, index + 1)]
            let length = hypot(after.x - before.x, after.y - before.y).nonZero
            let nx = -(after.y - before.y) / length, ny = (after.x - before.x) / length
            let half = width(Double(index) / Double(spine.count - 1)) / 2
            left.append(pt(point.x + nx * half, point.y + ny * half))
            right.append(pt(point.x - nx * half, point.y - ny * half))
        }
        let start = Int(from * Double(left.count))
        let edge = place(Array(left[start...]) + right[start...].reversed())
        var marks = Sketch.filled(edge, fill, seed: seed + 3, angle: -50, gap: 3.4, width: 3.1)
        if outline > 0 { marks.append(Sketch.mark(Sketch.brush(edge, { _ in outline }, SketchRandom(seed), outline * 0.05))) }
        return marks
    }
}

private extension Double { var nonZero: Double { self == 0 ? 1 : self } }

/// 动画里用的几条缓动（Web `sketch/motion.ts`）。
enum Ease {
    static func clamp(_ value: Double, _ from: Double = 0, _ to: Double = 1) -> Double { min(to, max(from, value)) }
    /// 时间 t 在 from–to 这一段里走了多少（0–1）
    static func span(_ t: Double, _ from: Double, _ to: Double) -> Double { clamp((t - from) / (to - from)) }
    static func mix(_ from: Double, _ to: Double, _ u: Double) -> Double { from + (to - from) * u }
    static func inOut(_ u: Double) -> Double { u < 0.5 ? 2 * u * u : 1 - pow(-2 * u + 2, 2) / 2 }
    static func swing(_ u: Double) -> Double { u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2 }
    static func out(_ u: Double) -> Double { 1 - pow(1 - u, 3) }
    /// 冒出来时略微过头再回正
    static func pop(_ u: Double) -> Double { u <= 0 ? 0 : 1 + 2.4 * pow(u - 1, 3) + 1.4 * pow(u - 1, 2) }
}

extension CGAffineTransform {
    /// 绕 (x, y) 缩放
    static func scale(at x: Double, _ y: Double, _ sx: Double, _ sy: Double? = nil) -> CGAffineTransform {
        CGAffineTransform(translationX: -x, y: -y).concatenating(.init(scaleX: sx, y: sy ?? sx)).concatenating(.init(translationX: x, y: y))
    }
    /// 绕 (x, y) 转 degrees 度
    static func rotate(_ degrees: Double, _ x: Double, _ y: Double) -> CGAffineTransform {
        CGAffineTransform(translationX: -x, y: -y).concatenating(.init(rotationAngle: degrees * .pi / 180)).concatenating(.init(translationX: x, y: y))
    }
}
