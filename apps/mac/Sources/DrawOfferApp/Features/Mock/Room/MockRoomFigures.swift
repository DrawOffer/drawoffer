import SwiftUI

/// 模拟面试首页画面里的人和物件（Web `mock-interview/v2/room/figures.ts`）：面试官、求职者、桌椅、白板、绿植、书包，和两只对话气泡。
/// 坐标是 1199 × 876 画布上的坐标；笔画第一次用到时生成，之后复用。
enum RoomFigures {
    static let stage = CGSize(width: 1199, height: 876)
    /// 地面
    static let base = 770.0
    /// 人物放大倍数和墨线粗细
    static let k = 2.52, line = 2.7
    static let askerX = 206.0, answererX = 698.0
    static let table = base - 64 * k
    static let board = CGRect(x: 793, y: 362, width: 350, height: 342)
    enum Row {
        static let x = 828.0, text = 857.0, right = 1109.0
        static func at(_ index: Int) -> Double { 362 + 83 + Double(index) * 42 }
    }

    // MARK: 人

    struct Pose { var arm: SketchPoints, hand: CGPoint, far: SketchPoints, farHand: CGPoint }
    private static let ask = Pose(arm: [pt(-1, -82), pt(6, -67), pt(19, -64.6), pt(31, -67.6)], hand: pt(34.6, -68.2),
                                  far: [pt(6, -82), pt(16, -71), pt(30, -69), pt(44, -69.4)], farHand: pt(46.4, -69.4))
    private static let answer = Pose(arm: [pt(-1, -81), pt(7, -67), pt(21, -66), pt(22.4, -76), pt(18.6, -88)], hand: pt(17.6, -91.6),
                                     far: [pt(4, -80), pt(14, -68), pt(26, -67), pt(37, -68)], farHand: pt(39.4, -68))
    private static let shortHair = [pt(-5, -101), pt(-6.4, -112), pt(0, -120.5), pt(11, -122), pt(20, -117.6), pt(22.6, -110), pt(16, -111.6), pt(9, -111), pt(4, -107), pt(1.4, -101), pt(-1, -97.6)]
    private static let bunHair = [pt(-4.6, -97), pt(-7, -109), pt(-2, -119), pt(9, -122.4), pt(18.6, -118.6), pt(22.4, -110.6), pt(14, -112.6), pt(7, -110), pt(4, -104), pt(1, -97), pt(-2, -95.6)]

    private static func pen(_ x: Double, _ y: Double = base) -> SketchPen { SketchPen(x: x, y: y, k: k, w: line) }
    /// 手：墨色圆套一个白圆
    private static func palm(_ pen: SketchPen, _ at: CGPoint, _ r: Double, _ edge: Double) -> [SketchMark] {
        [pen.dot(at.x, at.y, r, .ink), pen.dot(at.x, at.y, r - (line / k) * edge, .paper)]
    }
    private static func farArm(_ pen: SketchPen, _ arm: SketchPoints, _ hand: CGPoint, _ cloth: SketchFill) -> [SketchMark] {
        pen.tube(arm, { 8.4 - 2.6 * $0 }, cloth, line * 0.8, 61, from: 0.1) + palm(pen, hand, 3.6, 0.7)
    }
    private static func nearArm(_ pen: SketchPen, _ arm: SketchPoints, _ cloth: SketchFill) -> [SketchMark] { pen.tube(arm, { 9.4 - 3 * $0 }, cloth, line * 0.9, 55, from: 0.16) }
    private static func nearHand(_ pen: SketchPen, _ hand: CGPoint) -> [SketchMark] { palm(pen, hand, 3.9, 0.75) }

    private static func chair(_ pen: SketchPen, _ x: Double) -> [SketchMark] {
        var marks = [pen.line([pt(-15, -42), pt(-18, -20), pt(-22, 0)], line * 1.25, 41), pen.line([pt(15, -42), pt(16, -20), pt(19, 0)], line * 1.25, 42), pen.line([pt(-16, -43), pt(-18.4, -58), pt(-19.6, -72)], line * 1.25, 43)]
        marks += Sketch.moved(Sketch.box(x - 22.6 * k, base - 98 * k, 5.4 * k, 31 * k, 2.6 * k, .wood, line * 0.85, 45), .rotate(-5, x - 20 * k, base - 82 * k))
        marks += Sketch.box(x - 21 * k, base - 47.4 * k, 42 * k, 6 * k, 2.8 * k, .wood, line * 0.85, 44)
        return marks
    }
    private static func legsAndBody(_ pen: SketchPen, _ cloth: SketchFill) -> [SketchMark] {
        func shoe(_ x: Double, _ seed: Int) -> [SketchMark] { pen.shape([pt(x - 4, -5.4), pt(x + 3.6, -5.6), pt(x + 10, -2.6), pt(x + 12, -0.2), pt(x + 3, 0.4), pt(x - 4.4, 0.2)], .ink, 0, seed) }
        let near = [pt(0, -50), pt(16, -51.4), pt(30, -50), pt(33.6, -42), pt(32.6, -22), pt(32, -2.4)]
        var marks = pen.tube([pt(0, -51), pt(14, -52), pt(24, -50), pt(25, -40), pt(20, -20), pt(16, -2.4)], { 11 - 4.2 * $0 }, .ink, 0, 46)
        marks += shoe(16, 47)
        // 近处的腿外面留一圈白，和后面那条分开
        marks += pen.tube(near, { 13.4 - 4.4 * $0 }, .paper, 0, 48)
        marks += pen.tube(near, { 11 - 4.2 * $0 }, .ink, 0, 48)
        marks += shoe(32, 49)
        marks += pen.shape([pt(7, -90.6), pt(-3, -90.6), pt(-10.6, -84), pt(-13.4, -66), pt(-12.6, -47), pt(0, -45), pt(13, -47), pt(14, -64), pt(13.4, -80)], cloth, line, 49)
        return marks
    }
    struct Head: Sendable { let back: [SketchMark], eye: SketchMark, front: [SketchMark] }
    private static func head(_ pen: SketchPen, bun: Bool, mouth: SketchPoints) -> Head {
        var back: [SketchMark] = bun ? [pen.dot(-9.4, -116, 6.6, .ink)] : []
        back += [pen.dot(9, -105, 13, .ink), pen.dot(9, -105, 13 - (line / k) * 0.85, .paper)]
        back += pen.shape(bun ? bunHair : shortHair, .ink, 0, 51)
        var front: [SketchMark] = []
        if bun {
            front.append(pen.line([pt(12.4, -104.6), pt(13.6, -108), pt(17.4, -108.6), pt(20, -106), pt(19.4, -102), pt(16, -100.4), pt(13, -102), pt(12.4, -104.6)], line * 0.55, 52, 0))
            front.append(pen.line([pt(12.4, -105), pt(4, -106.6)], line * 0.5, 53, 0))
        }
        front.append(pen.line(mouth, line * 0.75, 54, 0))
        return Head(back: back, eye: pen.dot(16.4, -104.4, 1.55, .ink), front: front)
    }

    struct Asker: Sendable { let chair, far, body: [SketchMark], head: Head, near, hand: [SketchMark] }
    static let asker: Asker = {
        let pen = Self.pen(askerX)
        return Asker(chair: chair(pen, askerX), far: farArm(pen, ask.far, ask.farHand, .orange),
                     body: legsAndBody(pen, .orange) + pen.shape([pt(1, -92), pt(12, -91.6), pt(12.6, -87), pt(6, -86), pt(0.6, -87.6)], .paper, line * 0.75, 56),
                     head: head(pen, bun: true, mouth: [pt(14, -97.4), pt(16, -96.4), pt(18.4, -97.4)]), near: nearArm(pen, ask.arm, .orange), hand: nearHand(pen, ask.hand))
    }()
    struct Answerer: Sendable { let behind: [SketchMark], head: Head, near: [SketchMark] }
    /// 求职者是面朝右画好的，画的时候用 `facing` 翻过来
    static let answerer: Answerer = {
        let pen = Self.pen(answererX)
        return Answerer(behind: chair(pen, answererX) + farArm(pen, answer.far, answer.farHand, .yellow) + legsAndBody(pen, .yellow),
                        head: head(pen, bun: false, mouth: [pt(14.4, -97.6), pt(17.8, -97.2)]), near: nearArm(pen, answer.arm, .yellow) + nearHand(pen, answer.hand))
    }()
    static let facing = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * answererX, ty: 0)

    // MARK: 接简历的手臂：放在电脑上 → 抬起来接 → 拿着看，中间逐格画

    static let half = 8
    private static let reach = Pose(arm: [pt(-1, -82), pt(8, -71), pt(21, -74), pt(32, -84)], hand: pt(36, -87.4), far: [pt(6, -82), pt(17, -74), pt(31, -77), pt(43, -86)], farHand: pt(45.6, -87.6))
    private static let hold = Pose(arm: [pt(-1, -82), pt(6.6, -67.6), pt(20, -66.4), pt(33, -70.6)], hand: pt(38, -72), far: [pt(6, -82), pt(16, -71), pt(30, -69), pt(44, -69.4)], farHand: pt(45.4, -69.4))
    private static func between(_ a: CGPoint, _ b: CGPoint, _ u: Double) -> CGPoint { pt(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u) }
    private static func pose(_ i: Int) -> Pose {
        let (from, to, u) = i <= half ? (ask, reach, Double(i) / Double(half)) : (reach, hold, Double(i) / Double(half) - 1)
        func limb(_ a: SketchPoints, _ b: SketchPoints) -> SketchPoints { zip(a, b).map { between($0, $1, u) } }
        return Pose(arm: limb(from.arm, to.arm), hand: between(from.hand, to.hand, u), far: limb(from.far, to.far), farHand: between(from.farHand, to.farHand, u))
    }
    private static let hands: SketchPoints = (0...(half * 2)).map { pose($0).hand }
    /// 抬到 u（0–1）时手在哪里，局部坐标
    static func hand(at u: Double) -> CGPoint {
        let place = min(1, max(0, u)) * Double(half * 2)
        let index = min(half * 2 - 1, Int(place))
        return between(hands[index], hands[index + 1], place - Double(index))
    }
    struct Arms: Sendable { let far, near: [SketchMark] }
    static let arms: [Arms] = (0...(half * 2)).map { i in
        let pen = Self.pen(askerX), pose = Self.pose(i)
        return Arms(far: farArm(pen, pose.far, pose.farHand, .orange), near: nearArm(pen, pose.arm, .orange))
    }
    /// 拿着纸的那只手，画在原点，由动画平移到位
    static let grip = nearHand(pen(askerX), .zero)

    // MARK: 桌上、地上的东西

    static let tableTop: [SketchMark] = {
        let pen = SketchPen(x: 0, y: 0, k: 1, w: line)
        let x0 = askerX + 19 * k, x1 = answererX - 19 * k, h = 7 * k
        let inset = (x1 - x0) * 0.13
        func leg(_ from: Double, _ to: Double, _ seed: Int) -> SketchMark { pen.line([pt(from, table + h - 2), pt((from + to) / 2 + (to > from ? 1 : -1), (table + base) / 2), pt(to, base)], line * 1.35, seed) }
        return [leg(x0 + inset, x0 + inset - 10, 61), leg(x1 - inset, x1 - inset + 10, 62)] + Sketch.box(x0, table, x1 - x0, h, h * 0.42, .wood, line * 0.9, 63)
    }()
    /// 电脑屏幕的转轴；24 度是翻开，-88 度是合上
    static let lidAt = pt(askerX + 80 * k, table - 3 * k)
    static let lidOpen = 24.0, lidShut = -88.0
    static let lid = Sketch.box(askerX + 78.6 * k, table - 35 * k, 2.8 * k, 33 * k, 1.3 * k, .paper, line * 0.85, 72)
    static let onTable: [SketchMark] = {
        let x = answererX - 98 * k, cup = pen(answererX - 66 * k, table)
        var marks = Sketch.box(askerX + 43 * k, table - 3.2 * k, 38 * k, 3.2 * k, 1.5 * k, .ink, 0, 71)
        marks += Sketch.box(x - 18 * k, table - 3.6 * k, 34 * k, 3.5 * k, k, .wood, line * 0.75, 91)
        marks += Sketch.box(x - 14 * k, table - 7 * k, 32 * k, 3.4 * k, k, .paper, line * 0.75, 92)
        marks.append(cup.line([pt(6.4, -11), pt(11, -10.6), pt(11, -5), pt(6, -4)], line * 0.75, 82, 0))
        marks += cup.shape([pt(-6.6, -14), pt(6.8, -14), pt(6.4, -2), pt(4.6, -0.2), pt(-4.4, -0.2), pt(-6.2, -2)], .paper, line * 0.85, 81)
        return marks
    }()
    /// 热气四格，逐格换
    static let steam: [[SketchMark]] = (0..<4).map { n in
        let cup = pen(answererX - 66 * k, table)
        return [-3.0, 2.4].enumerated().map { side, x in
            let points = (0..<9).map { i -> CGPoint in
                let u = Double(i) / 8
                return pt(x + sin(u * 7.4 + Double(n) * .pi / 2) * 1.9 * (0.55 + u * 0.6), -18 - u * 13)
            }
            return cup.line(points, line * 0.65, 83 + side, 0.6, .accent)
        }
    }
    static let bag: [SketchMark] = {
        let pen = SketchPen(x: 462, y: base, k: k * 0.72, w: line * 0.95), w = line * 0.95
        let cloth = SketchFill.crayon(soft: .init(.accent, 0.84), deep: .accent)
        var marks = [pen.line([pt(-5, -37), pt(-4, -45), pt(4.4, -45), pt(6, -37)], w * 0.9, 96, 0)]
        marks += pen.shape([pt(-14, -2), pt(-15.4, -24), pt(-9, -36.6), pt(1, -38.4), pt(10, -36.4), pt(16, -24), pt(14.6, -2), pt(0, 0.2)], cloth, w * 0.85, 95)
        marks += pen.shape([pt(-8.6, -17), pt(0, -17.6), pt(9, -17), pt(9.4, -6), pt(0, -5), pt(-9, -6)], cloth, w * 0.65, 97)
        return marks
    }()
    private static let plant = SketchPen(x: 84, y: base, k: k * 0.78, w: line)
    static let leafAt = pt(84, 724)
    static let leaves: [[SketchMark]] = [(-15.0, -66.0, -34.0), (-4, -84, -8), (9, -76, 16), (19, -56, 38)].enumerated().map { i, leaf in
        let (dx, dy, turn) = leaf
        let angle = turn * .pi / 180
        func at(_ u: Double, _ v: Double) -> CGPoint { pt(dx + u * cos(angle) - v * sin(angle), dy + u * sin(angle) + v * cos(angle)) }
        let stem = plant.line([pt(0, -22), pt(dx * 0.45, dy * 0.55 - 6), pt(dx, dy)], line * 0.85, 102 + i, 0.3)
        return [stem] + plant.shape([at(0, -13), at(6.4, -3), at(5, 7), at(0, 12), at(-5, 7), at(-6.4, -3)], .crayon(soft: .init(.sandSoft), deep: .init(.wash)), line * 0.75, 110 + i)
    }
    static let pot = plant.shape([pt(-13, -23), pt(13, -23), pt(11.4, -2), pt(9, 0), pt(-9, 0), pt(-11.4, -2)], .wood, line * 0.85, 101)
        + plant.shape([pt(-15, -26.4), pt(15, -26.4), pt(15.4, -22.4), pt(-15.4, -22.4)], .wood, line * 0.8, 100)
    /// 可移动的白板：板面、笔槽、两根立柱、横杆和轮子
    static let whiteboard: [SketchMark] = {
        let x = 793.0, y = 362.0, w = 350.0, h = 342.0, line = RoomFigures.line * 0.92
        let pen = SketchPen(x: 0, y: 0, k: 1, w: line)
        let posts = [x + 34, x + w - 34]
        var marks = posts.enumerated().map { i, at in pen.line([pt(at, y + h - 4), pt(at + (i > 0 ? -0.6 : 0.6), (y + h + base) / 2), pt(at, base - 13)], line * 1.35, 201 + i, 0.06) }
        for (i, at) in posts.enumerated() {
            marks.append(pen.line([pt(at - 25, base - 12), pt(at, base - 13), pt(at + 25, base - 12)], line * 1.5, 210 + i * 10, 0.06))
            for side in [-22.0, 22] { marks += [Sketch.disc(at + side, base - 5, 5.4, .ink), Sketch.disc(at + side, base - 5, 2, .paper)] }
        }
        let tray = y + h + 2
        marks += Sketch.box(x, y, w, h, 12, .wood, line, 205)
        marks += Sketch.box(x + 10, y + 10, w - 20, h - 20, 5, .paper, line * 0.6, 209)
        marks += Sketch.box(x + w / 2 - 62, tray - 2, 124, 8, 3, .wood, line * 0.75, 206)
        marks += Sketch.box(x + w / 2 - 40, tray - 8, 30, 6, 2.6, .orange, line * 0.6, 207)
        marks += Sketch.box(x + w / 2 + 2, tray - 8, 26, 6, 2.6, .ink, 0, 208)
        return marks
    }()
    static let floor = Sketch.ground(stage.width, base)
    /// 求职者头上的一团线：说到没答好的题时才有
    static let tangle: [SketchMark] = {
        let x = answererX - 15 * k, y = base - 134 * k, s = 1.25
        let points = (0..<47).map { n -> CGPoint in
            let i = Double(n), angle = (i / 46) * .pi * 5.4 + 0.6, r = (3 + i * 0.17) * s
            return pt(x + i * 0.14 * s + r * 1.5 * cos(angle) * (1 + 0.12 * sin(i)), y + r * 0.92 * sin(angle) + sin(i * 1.7) * 0.5)
        }
        return [Sketch.mark(Sketch.brush(Sketch.curve(points, 6), { 1.8 * (1 - 0.3 * abs($0 * 2 - 1)) }, SketchRandom(33), 0.1), .accent)]
    }()

    // MARK: 对话气泡：圆角框，尾巴从底边 [from, to] 伸到说话的人头顶

    private static func balloon(_ x: Double, _ y: Double, _ w: Double, _ h: Double, tail: (from: Double, to: Double, tip: CGPoint), radius: Double, line: Double, seed: Int) -> [SketchMark] {
        let right = x + w, bottom = y + h
        func arc(_ cx: Double, _ cy: Double, _ from: Double) -> SketchPoints { (0..<9).map { let a = (from + Double($0) * 11.25) * .pi / 180; return pt(cx + radius * cos(a), cy + radius * sin(a)) } }
        func side(_ a: CGPoint, _ b: CGPoint, _ bow: Double) -> SketchPoints {
            (0..<15).map { i in
                let u = Double(i + 1) / 16, off = sin(.pi * u) * bow
                return a.y == b.y ? pt(a.x + (b.x - a.x) * u, a.y + off) : pt(a.x + off, a.y + (b.y - a.y) * u)
            }
        }
        func bend(_ a: CGPoint, _ b: CGPoint, _ by: Double) -> SketchPoints {
            (0..<11).map { i in
                let u = Double(i) / 10, off = by * 4 * u * (1 - u)
                return pt(a.x + (b.x - a.x) * u - (b.y - a.y) * off, a.y + (b.y - a.y) * u + (b.x - a.x) * off)
            }
        }
        let near = pt(tail.to, bottom), far = pt(tail.from, bottom)
        var outline = arc(right - radius, y + radius, -90)
        outline += side(pt(right, y + radius), pt(right, bottom - radius), 1.6) + arc(right - radius, bottom - radius, 0)
        outline += side(pt(right - radius, bottom), near, -1.2) + bend(near, tail.tip, 0.05) + bend(tail.tip, far, -0.09).dropFirst()
        outline += side(far, pt(x + radius, bottom), -1) + arc(x + radius, bottom - radius, 90)
        outline += side(pt(x, bottom - radius), pt(x, y + radius), -1.4) + arc(x + radius, y + radius, 180)
        outline += side(pt(x + radius, y), pt(right - radius, y), 1.8) + [pt(right - radius, y)]
        let points = outline.enumerated().filter { i, point in i == 0 || hypot(point.x - outline[i - 1].x, point.y - outline[i - 1].y) > 0.25 }.map(\.element)
        return [Sketch.mark(Sketch.area(points), .paper), Sketch.mark(Sketch.brush(points, { line * (0.85 + 0.3 * pow(sin(.pi * $0 * 3), 2)) }, SketchRandom(seed), 0.1))]
    }
    static let askTip = pt(254, 444), sayTip = pt(736, 448)
    private static let askTail = (from: 262.0, to: 298.0, tip: askTip), sayTail = (from: 722.0, to: 752.0, tip: sayTip)
    static let askQuestion = balloon(56, 96, 566, 222, tail: askTail, radius: 22, line: 2.1, seed: 33)
    static let askGreeting = balloon(56, 96, 504, 222, tail: askTail, radius: 22, line: 2.1, seed: 33)
    static let sayQuote = balloon(664, 158, 286, 158, tail: sayTail, radius: 18, line: 1.9, seed: 47)
    static let sayLine = balloon(664, 215, 230, 101, tail: sayTail, radius: 18, line: 1.9, seed: 47)

    // MARK: 简历：钉在白板上的一张，面试官手里的一张

    /// 首页上那张大简历的位置和大小
    static let paper = CGRect(x: 694, y: base - 604 + 1, width: 424, height: 604)
    private static let small = 0.42
    static let pinned = CGRect(x: 968 - 424 * small / 2, y: 384, width: 424 * small, height: 604 * small)
    static let pinnedTilt = -1.6
    static let pinnedBack = Sketch.box(pinned.minX + 7, pinned.minY + 5, pinned.width, pinned.height, 4, .paperBack, 1.4, 61)
    static let pinnedSheet = Sketch.box(pinned.minX, pinned.minY, pinned.width, pinned.height, 4, .paper, 1.7, 64)
        + Sketch.moved(blankResume, CGAffineTransform(a: small, b: 0, c: 0, d: small, tx: pinned.minX - paper.minX * small, ty: pinned.minY - paper.minY * small))
    static let pins = [pt(pinned.minX + 30, pinned.minY + 5), pt(pinned.maxX - 30, pinned.minY + 5)]
    static func pin(_ at: CGPoint) -> [SketchMark] { [Sketch.disc(at.x, at.y, 6.4, .ink), Sketch.disc(at.x, at.y, 4.9, .init(.crayon))] }

    /// 空白简历：淡淡的蜡笔条，占着姓名、头像和三段经历的位置
    static let blankResume: [SketchMark] = {
        let light = SketchPaint(.tan, 0.55), tan = SketchPaint(.tan)
        func bar(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ seed: Int, _ paint: SketchPaint? = nil) -> SketchMark {
            Sketch.stroke([pt(x + h / 2, y), pt(x + w * 0.35, y - 0.8), pt(x + w * 0.7, y + 0.7), pt(x + w - h / 2, y)], h, seed, paint ?? light, taper: 0.05)
        }
        let top = paper.minY, w = paper.width, x = paper.minX + 30, right = paper.maxX - 30
        var marks = [bar(x, top + 44, 118, 13, 3, tan), bar(x, top + 68, 74, 7, 4), bar(x, top + 88, 52, 5, 5), bar(x + 64, top + 88, 70, 5, 6), bar(x + 146, top + 88, 44, 5, 7)]
        let random = SketchRandom(8)
        let avatar = (0..<27).map { i -> CGPoint in
            let angle = Double(i) / 26 * 2 * .pi, r = 25 + random.next() * 0.6
            return pt(right - 26 + r * cos(angle), top + 58 + r * sin(angle))
        }
        marks += [Sketch.mark(Sketch.area(avatar), .init(.sandSoft)), Sketch.stroke(avatar, 1.4, 9, tan, taper: 0.05), Sketch.stroke([pt(x, top + 110), pt(x + 150, top + 108.8), pt(right, top + 110)], 1.4, 10, tan, taper: 0.3)]
        var y = top + 142, seed = 20
        for rows in [[0.44], [0.5, 0.92, 0.8, 0.6], [0.36, 0.84, 0.95, 0.7]] {
            marks.append(bar(x, y, 66, 9, seed, tan)); seed += 1; y += 26
            marks += [bar(x, y, w * 0.38, 6, seed), bar(right - 54, y, 54, 5, seed + 1)]; seed += 2; y += 20
            for part in rows { marks += [Sketch.disc(x + 3, y, 1.8, light), bar(x + 12, y, (w - 72) * part, 5, seed)]; seed += 1; y += 18 }
            y += 20
        }
        marks.append(bar(x, y, 66, 9, seed, tan)); seed += 1; y += 28
        var left = x
        for width in [52.0, 66, 44, 60] { marks += Sketch.box(left, y - 10, width, 20, 9, .paper, 1.1, seed, tan); seed += 1; left += width + 10 }
        return marks
    }()

    /// 手里的纸：左上角位置，和五行字的 [左, 上, 长]（按人物倍数）
    static let held = CGRect(x: askerX + 37 * k, y: table - 33 * k, width: 25 * k, height: 33 * k)
    static let heldTilt = 9.0
    private static let heldLines = [(4.0, 7.5, 9.0), (4, 13, 16), (4, 17.8, 13), (4, 22.6, 16), (4, 27.4, 12)]
    static let readLines = 5
    /// 第几行在画布上的起点和长度
    static func heldLine(_ index: Int) -> (x: Double, y: Double, w: Double) { let (x, y, w) = heldLines[index]; return (held.minX + x * k, held.minY + y * k, w * k) }
    private static func ruled(_ line: (x: Double, y: Double, w: Double), _ height: Double, _ seed: Int, _ paint: SketchPaint, lift: Double = 0.6, taper: Double = 0.2) -> SketchMark {
        Sketch.stroke([pt(line.x, line.y), pt(line.x + line.w / 2, line.y - lift), pt(line.x + line.w, line.y)], height, seed, paint, taper: taper)
    }
    static let heldSheet = Sketch.box(held.minX, held.minY, held.width, held.height, 3, .paper, line * 0.8, 171)
        + (0..<readLines).map { ruled(heldLine($0), $0 > 0 ? 3 : 5, 180 + $0, $0 > 0 ? .init(.tan, 0.55) : .init(.tan)) }
    static let heldRead = (0..<readLines).map { ruled(heldLine($0), $0 > 0 ? 3.4 : 5, 190 + $0, .init($0 > 0 ? .amber : .crayon)) }
    /// 气泡里正在读的那份文件：小纸片
    private static let fileLines = [(99.0, 256.0, 13.0, 3.0), (99, 264, 21, 2.6), (99, 271, 17, 2.6), (99, 278, 21, 2.6), (99, 284, 12, 2.6)]
    static func fileLine(_ index: Int) -> CGPoint { pt(fileLines[index].0, fileLines[index].1) }
    static let fileSheet = Sketch.box(93, 247, 34, 43, 3, .paper, 1.6, 411)
        + fileLines.enumerated().map { ruled(($1.0, $1.1, $1.2), $1.3, 420 + $0, .init(.tan, 0.55), lift: 0.5, taper: 0.05) }
    static let fileRead = fileLines.enumerated().map { ruled(($1.0, $1.1, $1.2), $1.3, 430 + $0, .init($0 > 0 ? .amber : .crayon), lift: 0.5, taper: 0.05) }
    /// 白板上还没读到的一行：淡淡的方框和一道横线
    static let placeholders: [(square: [SketchMark], bar: SketchMark)] = (0..<readLines).map { i in
        let y = Row.at(i), w = i == readLines - 1 ? 70.0 : 84
        return (Sketch.box(Row.x, y, 13, 13, 3, .paper, 1, 500 + i, .init(.mist, 0.5)),
                Sketch.stroke([pt(Row.text, y + 7), pt(Row.text + w / 2, y + 6.2), pt(Row.text + w, y + 7)], 6, 510 + i, .init(.tan, 0.3), taper: 0.05))
    }
    /// 一行前面的小方块
    static func square(_ index: Int, _ status: Sketch.Status) -> [SketchMark] { Sketch.block(Row.x, Row.at(index), 13, status, 702 + index, 1.2) }
}
