import DrawOfferCore
import SwiftUI

/// 首页画面里的人和物件（Web `home/scene/figures.ts`，Figma 02A1）：抱方块、推简历、举蜡笔的小人，台历、蜡笔、方块、简历纸、题签。
/// 坐标是 1199 × 876 画布上的坐标。
enum HomeFigures {
    static let stage = RoomFigures.stage
    /// 地面，方块和小人都站在这条线上
    static let base = RoomFigures.base

    static func status(_ mastery: HomeMastery) -> Sketch.Status {
        switch mastery { case .held: .held; case .partial: .partial; case .weak: .weak; case .none, .unknown: .none }
    }
    /// 写得下名称的大方块（记录还很少时）
    static func bigBlock(_ x: Double, _ y: Double, _ s: Double, _ status: Sketch.Status, _ seed: Int) -> [SketchMark] {
        status.fill.map { Sketch.box(x, y, s, s, 8, $0, 1.7, seed) } ?? Sketch.box(x, y, s, s, 8, .paper, 1.2, seed, .init(.mist, 0.7))
    }

    // MARK: 台历和蜡笔

    static let calendarAt = CGRect(x: 60, y: 204, width: 92, height: 104)
    static let calendar: [SketchMark] = {
        let x = calendarAt.minX, y = calendarAt.minY, w = calendarAt.width, h = calendarAt.height
        let pen = SketchPen(x: x, y: y, k: 1, w: 1, steps: 8, wobble: 0.06)
        let head = [pt(1.4, 7), pt(3, 3), pt(7, 1.4), pt(w * 0.5, 1), pt(w - 7, 1.4), pt(w - 3, 3), pt(w - 1.4, 7), pt(w - 1.4, 28), pt(w * 0.5, 29), pt(1.4, 28)].map { pt(x + $0.x, y + $0.y) }
        var marks = Sketch.box(x + 5, y + 6, w, h, 7, .flat(.init(.sandSoft)), 1.5, 3) + Sketch.box(x, y, w, h, 7, .paper, 1.8, 4)
        marks += [Sketch.mark(Sketch.area(head), .init(.crayonSoft)), Sketch.mark(Sketch.crayon(head, angle: -50, gap: 3.2, width: 2.9, inset: 0.1, seed: 23), .init(.crayon, 0.95)),
                  pen.line([pt(1, 29), pt(w * 0.5, 30), pt(w - 1, 28.8)], 1.5, 31, 0.1)]
        for (i, dx) in [w * 0.27, w * 0.73].enumerated() { marks.append(pen.line([pt(dx, -6), pt(dx + 0.5, 8)], 3, 66 + i * 42, 0.1)) }
        return marks
    }()
    private static func crayonStick(_ x: Double, _ y: Double, _ k: Double, _ turn: Double) -> [SketchMark] {
        let pen = SketchPen(x: 0, y: 0, k: 1, w: 1, steps: 8, wobble: 0.06)
        var marks = pen.shape([pt(-46, -11), pt(34, -11.6), pt(35, 11), pt(-46, 11.6)], .flat(.init(.crayon)), 1.7, 3)
        marks += pen.shape([pt(34, -9), pt(52, -4), pt(55, 0), pt(52, 4), pt(34, 9)], .flat(.init(.crayonSoft)), 1.6, 4)
        marks += pen.shape([pt(-30, -11.6), pt(20, -12), pt(20, 11.6), pt(-30, 12)], .flat(.init(.sandSoft)), 1.5, 5)
        marks += [pen.line([pt(-22, -11), pt(-22.5, 11)], 1.2, 6, 0), pen.line([pt(12, -11), pt(12.4, 11)], 1.2, 7, 0), pen.line([pt(-13, 0), pt(-4, -3), pt(3, 3)], 1.6, 8, 0.2, .accent)]
        return Sketch.moved(marks, CGAffineTransform(scaleX: k, y: k).concatenating(.init(rotationAngle: turn * .pi / 180)).concatenating(.init(translationX: x, y: y)))
    }
    /// 下一步是练某个知识点时，台历的位置画一支蜡笔和刚涂的一笔
    static let crayonNote: [SketchMark] = {
        let (x, y) = (62.0, 290.0)
        let scrawl = Sketch.curve([pt(x, y), pt(x + 16, y - 9), pt(x + 22, y + 4), pt(x + 40, y - 8), pt(x + 47, y + 5), pt(x + 66, y - 5)], 8)
        return [Sketch.mark(Sketch.brush(scrawl, { _ in 4.2 }, SketchRandom(4), 0.8), .init(.crayon, 0.85))] + crayonStick(112, 244, 1.05, -38)
    }()

    // MARK: 小人

    /// 走路的格数；再加一格站定
    static let walk = 8
    struct Walker: Sendable { let back: [[SketchMark]], pack: [SketchMark], front: [[SketchMark]], body: [SketchMark], eye: SketchMark, over: [SketchMark] }

    private static func legs(_ pen: SketchPen, _ hip: CGPoint, _ seed: Int, _ phase: Double, rest: (SketchPoints, SketchPoints)) -> [[SketchMark]] {
        let w = pen.w
        let walking = (0..<walk).map { i -> [SketchMark] in
            let angle = (Double(i) / Double(walk) + phase) * 2 * .pi
            let foot = pt(hip.x + 2 + 15 * cos(angle), -max(0, 8 * sin(angle)))
            let knee = pt((hip.x + foot.x) / 2 + 5 + 3 * max(0, sin(angle)), (hip.y + foot.y) / 2 - 1)
            return [pen.line([hip, knee, pt(foot.x, foot.y - 1)], w * 1.9, seed, 0.1), pen.line([pt(foot.x, foot.y - 0.6), pt(foot.x + 8, foot.y + 0.2)], w * 1.7, seed + 1, 0.1)]
        }
        return walking + [[pen.line(rest.0, w * 1.9, seed, 0.1), pen.line(rest.1, w * 1.7, seed + 1, 0.1)]]
    }
    private static let hair = [pt(-6, -90), pt(-7, -101), pt(0, -108), pt(10, -109), pt(18, -104), pt(20, -97), pt(8, -99), pt(1, -96), pt(-1, -88)]
    private static let trunk = [pt(3, -80), pt(-11, -77), pt(-14, -57), pt(-12, -38), pt(3, -36), pt(11, -40), pt(12, -62), pt(10, -76)]
    private static let backpack = [pt(-13, -79), pt(-29, -76), pt(-32, -54), pt(-24, -42), pt(-11, -45)]
    private static let cloth = SketchFill.flat(.init(.sun)), bag = SketchFill.flat(.accent)
    private static func brush(_ x: Double) -> SketchPen { SketchPen(x: x, y: base, k: 1, w: 1.85, steps: 8, wobble: 0.06) }
    private static func head(_ pen: SketchPen, _ cx: Double) -> [SketchMark] { [pen.dot(cx, -93, 12.6, .ink), pen.dot(cx, -93, 12.6 - pen.w * 0.8, .paper)] }

    /// 抱着一块方块走到最高的一摞前
    static let carrier: Walker = {
        let x = 782.0, pen = brush(x), w = pen.w, size = 40.0, bx = x + 17, by = base - 46 - size + 6
        return Walker(back: legs(pen, pt(-4, -40), 3, 0.5, rest: ([pt(-4, -40), pt(-10, -22), pt(-19, -3)], [pt(-19, -3), pt(-12, -1)])),
                      pack: pen.shape(backpack, bag, w * 0.9, 5),
                      front: legs(pen, pt(2, -40), 7, 0, rest: ([pt(2, -40), pt(10, -21), pt(9, 0)], [pt(9, 0), pt(17, 0)])),
                      body: pen.shape(trunk, cloth, w, 6) + head(pen, 7), eye: pen.dot(12.6, -92, 1.5, .ink),
                      over: pen.shape(hair, .ink, 0, 11) + Sketch.moved(Sketch.block(bx, by, size, .partial, 77, 1.5), .rotate(-5, bx + size / 2, by + size / 2))
                          + [pen.line([pt(2, -70), pt(11, -53), pt(23, -42), pt(40, -43)], w * 1.35, 9, 0.1)])
    }()
    /// 推着一张大简历往前走
    static let pusher: Walker = {
        let pen = brush(650), w = pen.w, reach = 46.0
        return Walker(back: legs(pen, pt(-6, -40), 3, 0.5, rest: ([pt(-6, -40), pt(-14, -23), pt(-25, -4)], [pt(-25, -4), pt(-18, -1)])),
                      pack: pen.shape([pt(-10, -79), pt(-26, -77), pt(-31, -55), pt(-24, -42), pt(-11, -45)], bag, w * 0.9, 5),
                      front: legs(pen, pt(1, -40), 7, 0, rest: ([pt(1, -40), pt(8, -21), pt(4, 0)], [pt(4, 0), pt(12, 0)])),
                      body: [pen.line([pt(8, -72), pt(20, -72), pt(reach - 1, -84)], w * 1.35, 19, 0.1)]
                          + pen.shape([pt(6, -80), pt(-8, -78), pt(-13, -58), pt(-14, -38), pt(1, -35), pt(10, -39), pt(13, -61), pt(12, -76)], cloth, w, 6) + head(pen, 11),
                      eye: pen.dot(16.6, -93, 1.5, .ink),
                      over: pen.shape(hair.map { pt($0.x + 4, $0.y) }, .ink, 0, 11) + [pen.line([pt(4, -69), pt(14, -58), pt(reach, -64)], w * 1.35, 9, 0.1)])
    }()
    /// 举着蜡笔站在方块旁边
    static let painter: Walker = {
        let x = 905.0, pen = brush(x), w = pen.w
        return Walker(back: legs(pen, pt(-4, -40), 3, 0.5, rest: ([pt(-4, -40), pt(-9, -22), pt(-12, 0)], [pt(-12, 0), pt(-3, 0)])),
                      pack: pen.shape(backpack, bag, w * 0.9, 5),
                      front: legs(pen, pt(3, -40), 7, 0, rest: ([pt(3, -40), pt(9, -21), pt(9, 0)], [pt(9, 0), pt(18, 0)])),
                      body: pen.shape(trunk, cloth, w, 6) + head(pen, 7), eye: pen.dot(12.6, -93, 1.5, .ink),
                      over: pen.shape(hair, .ink, 0, 11) + crayonStick(x + 47, base - 100, 0.5, -30) + [pen.line([pt(2, -70), pt(14, -66), pt(26, -78), pt(37, -94)], w * 1.35, 9, 0.1)])
    }()

    // MARK: 简历纸、纸块、题签

    static let paper = RoomFigures.paper
    static let paperSheet = Sketch.box(paper.minX, paper.minY, paper.width, paper.height, 5, .paper, 1.9, 64)
    static let paperBack = Sketch.moved(Sketch.box(paper.minX + 18, paper.minY + 8, paper.width - 10, paper.height - 10, 5, .paperBack, 1.5, 61), .rotate(3.2, paper.maxX, base))

    /// 左下角写着技术名的纸块
    enum Tile {
        static let size = 64.0, y = base - 64 + 1, most = 6
        static func x(_ index: Int) -> Double { 56 + Double(index) * 74 }
    }
    static func tile(_ index: Int) -> [SketchMark] { Sketch.box(Tile.x(index), Tile.y, Tile.size, Tile.size, 7, .paper, 1.3, 200 + index * 13, .init(.mist)) }

    /// 三张题签：前两张是题目，第三张是追问
    static let slips = [CGRect(x: 952, y: paper.minY + 146, width: 222, height: 92), CGRect(x: 952, y: paper.minY + 292, width: 222, height: 92), CGRect(x: 1002, y: paper.minY + 452, width: 172, height: 62)]
    static func slip(_ index: Int) -> [SketchMark] {
        let box = slips[index]
        return Sketch.box(box.minX, box.minY, box.width, box.height, 7, .flat(.init(.slip)), index < 2 ? 1.6 : 1.3, 71 + index * 2, index < 2 ? .ink : .init(.mist))
    }
}

/// 画好的图层，第一次用到时生成；`warm()` 在后台先画好，进页面不卡。
enum HomeArt {
    struct Walker: Sendable {
        let back, front: [SketchArt], pack, body, eye, over: SketchArt
        init(_ figure: HomeFigures.Walker) {
            back = figure.back.map(SketchArt.init); front = figure.front.map(SketchArt.init)
            pack = SketchArt(figure.pack); body = SketchArt(figure.body); eye = SketchArt([figure.eye]); over = SketchArt(figure.over)
        }
    }
    static let floor = SketchArt(RoomFigures.floor)
    static let carrier = Walker(HomeFigures.carrier), painter = Walker(HomeFigures.painter), pusher = Walker(HomeFigures.pusher)
    static let calendar = SketchArt(HomeFigures.calendar), crayon = SketchArt(HomeFigures.crayonNote)
    static let legend = SketchArt([Sketch.Status.held, .partial, .weak, .none].enumerated().flatMap { Sketch.block(57 + Double($0) * 84, 444, 14, $1, 500 + $0 * 9, 1.1) })
    static let paperBack = SketchArt(HomeFigures.paperBack), paperSheet = SketchArt(HomeFigures.paperSheet)
    /// 纸的墨线压在内容上面，内容盖不住边
    static let paperFrame = SketchArt([HomeFigures.paperSheet[HomeFigures.paperSheet.count - 1]])
    static let blank = SketchArt(RoomFigures.blankResume)
    static let tiles = (0..<HomeFigures.Tile.most).map { SketchArt(HomeFigures.tile($0)) }
    static let slips = (0..<3).map { SketchArt(HomeFigures.slip($0)) }

    static func warm() async {
        await Task.detached(priority: .userInitiated) {
            _ = [floor, carrier.body, painter.body, pusher.body, calendar, crayon, legend, paperBack, paperSheet, paperFrame, blank].count + tiles.count + slips.count
            _ = HomePerch.all.map(\.trail.box)
        }.value
    }
}

/// 首页画面里的小人（Web `scene/Person.tsx`）：走进来时逐格换腿，站定后只眨眼；目光可以跟着小绘走。
struct HomePerson: View {
    let walker: HomeArt.Walker
    /// 走了多少毫秒；从左边 `distance` 处走到位，用时 `lasts`，之后站定
    var time = Double.infinity
    var distance = 0.0
    var lasts = 1.0
    var gaze = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let step = 115.0, u = time >= lasts ? 1 : Ease.span(time, 0, lasts), walking = u < 0.93
        let frame = walking ? Int(time / step) % HomeFigures.walk : HomeFigures.walk
        let bob = CGAffineTransform(translationX: 0, y: walking ? -1.6 * abs(sin(time / step * .pi / 4)) : 0)
        SketchGroup(move: .init(translationX: -distance * pow(1 - u, 2), y: 0), opacity: time >= 200 ? 1 : Ease.span(time, 0, 200)) {
            SketchLayer(walker.back[frame])
            SketchLayer(walker.pack, move: bob)
            SketchLayer(walker.front[frame])
            SketchLayer(walker.body, move: bob)
            TimelineView(.animation(minimumInterval: 1.0 / 12, paused: still)) { context in
                SketchCanvas { SketchLayer(walker.eye, move: blink(context.date.timeIntervalSinceReferenceDate).concatenating(.init(translationX: gaze.width, y: gaze.height)).concatenating(bob)) }
            }
            SketchLayer(walker.over, move: bob)
        }.accessibilityHidden(true)
    }

    /// 每隔 4 秒眨一次眼。
    private func blink(_ time: Double) -> CGAffineTransform {
        guard !still else { return .identity }
        let u = time.truncatingRemainder(dividingBy: 4.1) / 4.1, shut = u < 0.964 ? 0 : 1 - abs(u - 0.982) / 0.018
        return .scale(at: walker.eye.box.midX, walker.eye.box.midY, 1, max(0.1, 1 - 0.9 * shut))
    }
}

/// 衬线大标题的一行：`word` 下面两笔朱砂线，跟着这几个字的实际宽度走。
struct HomeTitleLine: View {
    let head: String
    let word: String
    var rest = ""
    let size: Double
    private let under: SketchArt
    private let natural: Double
    @Environment(\.sketchScale) private var k

    init(head: String, word: String, rest: String = "", size: Double) {
        self.head = head; self.word = word; self.rest = rest; self.size = size
        natural = max(1, SketchText.width(word) * size)
        under = SketchArt(word.isEmpty ? [] : Sketch.cinnabarLine(0, 0, natural))
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            text(head)
            text(word).background { GeometryReader { box in line(box.size) } }
            text(rest)
        }.fixedSize().accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private func text(_ part: String) -> some View { Text(verbatim: part).font(V3.serif(SketchType.size(size, k))).fontWeight(.medium).foregroundStyle(V3.txt).lineLimit(1) }

    /// 线在基线下面 7，字的下沿离基线约 0.29 个字号
    private func line(_ box: CGSize) -> some View {
        let stretch = box.width / (natural * k), art = under.box
        return SketchInk(art: under, k: k).equatable().frame(width: art.width * k, height: art.height * k)
            .scaleEffect(x: stretch, y: 1, anchor: .topLeading)
            .offset(x: art.minX * k * stretch, y: box.height - 0.29 * SketchType.size(size, k) + (7 + art.minY) * k)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
