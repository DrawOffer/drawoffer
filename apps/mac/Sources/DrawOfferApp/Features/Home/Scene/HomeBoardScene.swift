import DrawOfferCore
import SwiftUI

/// 日常首页画面的排布（Web `scene/board.ts`）：右上知识图谱的位置和连线、下方方块的坐标。选哪些技术、哪些知识点由后端决定，这里只管画在哪里。
struct HomeBoardScene: Sendable {
    static let hub = pt(796, 178)

    /// 没有图标的主题：名称写在蜡笔底色上，`rx`、`ry` 是底色的半宽、半高
    struct Wash: Sendable { let rx, ry, size: Double; let lines: [String] }
    struct Leaf: Sendable { let label: SketchText.Fit; let status: HomeMastery; let at: CGPoint }
    struct Ring: Sendable { let ring: HomeBoard.Ring; let at: CGPoint; let wash: Wash?; let label: SketchText.Fit; let leaves: [Leaf] }
    struct Block: Sendable { let point: HomeBoard.Node; let x, y, size: Double; let name: SketchText.Fit? }
    struct Pile: Sendable, Identifiable {
        let stack: HomeBoard.Stack
        let focus: Bool
        let x, width: Double
        let blocks: [Block]
        /// 每一行画成一层，换位置时一行行落下
        let rows: [SketchArt]
        var id: String { stack.key }
        var top: Double { blocks.map(\.y).min() ?? HomeFigures.base }
    }

    let picked: String
    let few: Bool
    let piles: [Pile]
    /// 在右侧的那一摞，图谱、清单和小绘的话都是它的
    let current: HomeBoard.Stack
    /// 当前这一摞就是后端给的那一摞
    let main: Bool
    let icon: String?
    let hubWidth: Double
    let rings: [Ring]
    let graph: SketchArt
    let practice: SketchArt
    let perch: HomePerch

    init?(_ board: HomeBoard, picked: String) {
        let order = board.order(picked: picked)
        guard let current = order.first else { return nil }
        self.picked = picked; self.current = current
        few = board.scale == .few
        main = current.key == board.stacks.first?.key
        piles = Self.stack(order, all: board.stacks, few: few)
        icon = current.kind == .tech ? HomeDigestGraph.icon(current.key) : nil
        let hub = icon != nil ? (rx: 48.0, ry: 48.0) : (rx: min(84, max(54, SketchText.width(current.name) * 20 / 2 + 20)), ry: 42.0)
        hubWidth = hub.rx * 2 - 16
        rings = current.rings.map(Self.place)
        graph = SketchArt(Self.draw(current, rings, hub))
        let shown = current.practice.prefix(MockStart.practiceMax), top = Self.practiceTop(shown.count)
        practice = SketchArt(few ? [] : shown.enumerated().flatMap { Sketch.block(992, top + 18 + Double($0) * 29, 13, HomeFigures.status($1.status), 700 + $0 * 11, 1.1) })
        // 花停在第 5、6 摞上面，这两摞堆得高时她飞高一些
        perch = few ? .few : piles.enumerated().contains { $0 >= 5 && $1.rows.count > 3 } ? .high : .low
    }

    /// 条数少时整组往下靠，按钮和最高的一摞底部对齐
    static func practiceTop(_ count: Int) -> Double { 550 + Double(MockStart.practiceMax - count) * 14 }

    // MARK: 图谱

    private static func place(_ ring: HomeBoard.Ring) -> Ring {
        let wash: Wash? = {
            guard ring.reason == .unknown else { return nil }
            let fit = SketchText.pair(ring.label, box: 112, sizes: [14, 13]), two = fit.lines.count > 1
            let half = (fit.lines.map(SketchText.width).max() ?? 0) * fit.size / 2
            return Wash(rx: min(76, max(36, half + (two ? 17 : 15))), ry: two ? 29 : 19, size: fit.size, lines: fit.lines)
        }()
        let left = ring.slot == .left, x = left ? (wash == nil ? 548.0 : 524) : (wash == nil ? 1040 : 1044)
        let (at, one, two): (CGPoint, Double, [Double]) = switch (ring.slot, wash == nil) {
        case (.left, true): (pt(640, 148), 148, [118, 180])
        case (.left, false): (pt(616, 148), 112, [108, 190])
        case (.bottom, true): (pt(934, 256), 256, [228, 284])
        case (.bottom, false): (pt(938, 258), 258, [230, 290])
        case (_, true): (pt(940, 104), 112, [84, 140])
        case (_, false): (pt(944, 108), 114, [80, 140])
        }
        let ys = ring.leaves.count > 1 ? two : [one]
        return Ring(ring: ring, at: at, wash: wash, label: SketchText.pair(ring.label, box: 132, sizes: [14]),
                    leaves: zip(ring.leaves, ys).map { Leaf(label: SketchText.pair($0.label, box: left ? 80 : 90, sizes: [12]), status: $0.status, at: pt(x, $1)) })
    }

    /// 一圈略有起伏的椭圆；turn 错开起伏的位置
    private static func oval(_ at: CGPoint, _ rx: Double, _ ry: Double, _ turn: Double, _ sway: Double = 0.05) -> SketchPoints {
        (0..<60).map { i in let angle = Double(i) / 60 * 2 * .pi, r = 1 + sway * sin(angle * 3 + turn); return pt(at.x + rx * r * cos(angle), at.y + ry * r * sin(angle)) }
    }
    /// 写名称的蜡笔底色，颜色是掌握情况
    private static func washed(_ points: SketchPoints, _ status: HomeMastery, _ seed: Int) -> SketchMark {
        let tint: SketchPaint = switch status { case .weak: .init(.crayonSoft, 0.6); case .partial: .init(.amberSoft); case .held: .init(.sand); case .none, .unknown: .init(.sandSoft) }
        return Sketch.mark(Sketch.crayon(points, angle: -48, gap: 4.2, width: 4.4, inset: 0, seed: seed), tint)
    }
    /// 从中心朝 to 走多远到椭圆边上
    private static func reach(_ rx: Double, _ ry: Double, _ from: CGPoint, _ to: CGPoint) -> Double {
        let angle = atan2(to.y - from.y, to.x - from.x)
        return 1 / hypot(cos(angle) / rx, sin(angle) / ry)
    }
    private static func draw(_ stack: HomeBoard.Stack, _ rings: [Ring], _ size: (rx: Double, ry: Double)) -> [SketchMark] {
        var marks = [washed(oval(hub, size.rx, size.ry, 1), stack.status, 19)]
        for (i, ring) in rings.enumerated() {
            func room(_ to: CGPoint) -> Double { ring.wash.map { reach($0.rx, $0.ry, ring.at, to) + 5 } ?? (ring.ring.reason == .job ? 30 : 36) }
            marks.append(Sketch.edge(hub, ring.at, reach(size.rx, size.ry, hub, ring.at) + 6, room(hub), 2.2, .ink, 140 + i * 7, bow: ring.at.y > hub.y ? -0.05 : 0.05))
            if let wash = ring.wash { marks.append(washed(oval(ring.at, wash.rx, wash.ry, 2 + Double(i)), ring.ring.status, 31 + i)) }
            for (j, leaf) in ring.leaves.enumerated() {
                let bow = (leaf.at.y < ring.at.y ? 1.0 : -1) * (leaf.at.x > ring.at.x ? 0.05 : -0.05), seed = 60 + i * 9 + j
                marks.append(Sketch.edge(ring.at, leaf.at, room(leaf.at), 9, 1.5, .init(.mist, 0.75), 40 + i * 11 + j * 5, bow: bow))
                // 没练过是一个小灰点，练过是一小团蜡笔色
                let status = HomeFigures.status(leaf.status)
                if status == .none { marks.append(Sketch.disc(leaf.at.x + (ring.ring.slot == .left ? 3 : -3), leaf.at.y, 2.6, .init(.stone))) }
                else { marks += Sketch.filled(oval(leaf.at, 6, 5.6, Double(seed), 0.06), status.fill, seed: seed, angle: -50, gap: 2.4, width: 2.3, inset: 0) }
            }
        }
        return marks
    }

    // MARK: 方块

    private static func stack(_ order: [HomeBoard.Stack], all: [HomeBoard.Stack], few: Bool) -> [Pile] {
        let slots: [Double] = few ? [56, 182, 308, 434] : [56, 172, 288, 404, 520, 636], gap: Double = few ? 4 : 3
        return order.prefix(slots.count + 1).enumerated().map { index, stack in
            let focus = index == 0, size: Double = few ? 84 : focus ? 48 : 40
            // 记录少时其余技术只排一列，至多两块；换到右侧的那一摞也按它自己的块数排
            let columns = few && stack.points.count <= 2 ? 1 : 2, x = focus ? (few ? 971.0 : 868) : slots[index - 1]
            let seed = all.firstIndex { $0.key == stack.key } ?? 0
            var rows: [[SketchMark]] = []
            let blocks = stack.points.prefix(few ? (focus ? 6 : 2) : focus ? 10 : 12).enumerated().map { i, point -> Block in
                let random = SketchRandom(few ? 70 + seed * 50 + i * 7 : 900 + seed * 50 + i * 7), row = i / columns
                let left = x + Double(i % columns) * (size + gap) + random.next() * (few ? 1.2 : 1.6)
                let top = HomeFigures.base - Double(row + 1) * (size + gap) + (few ? 3 : 1) + random.next() * 0.8
                let own = 300 + seed * 97 + i * 13, status = HomeFigures.status(point.status)
                if rows.count == row { rows.append([]) }
                rows[row] += few ? HomeFigures.bigBlock(left, top, size, status, own) : Sketch.block(left, top, size, status, own, 1.5)
                return Block(point: point, x: left, y: top, size: size, name: few ? SketchText.fit(point.label, box: size - 10, sizes: [12], most: 4) : nil)
            }
            return Pile(stack: stack, focus: focus, x: x, width: columns == 1 ? size : size * 2 + gap, blocks: blocks, rows: rows.map(SketchArt.init))
        }
    }
}
