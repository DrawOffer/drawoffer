import Foundation

/// 首页图谱的摆位，照抄 Web `home/map/layout.ts`：径向树分扇区 → 按画布缩放 → 连线当弹簧、文字框互相推开、连线不穿过别的文字 → 收尾让开。
/// 确定性计算，同样的输入得到同样的结果。只搬了首页用到的部分（没有上一次方位、没有点开节点后的环形排布）。
public enum HomeGraphPlacement {
    public struct Item: Sendable, Equatable {
        public let id: String
        public let parent: String?
        /// 离中心几跳
        public let hop: Int
        /// 第一圈的排序：技术 0、知识点 3
        public let rank: Int
        public let width: Double
        public let height: Double
        public init(id: String, parent: String?, hop: Int, rank: Int, width: Double, height: Double) {
            self.id = id; self.parent = parent; self.hop = hop; self.rank = rank; self.width = width; self.height = height
        }
    }
    public struct Point: Sendable, Equatable {
        public var x: Double, y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    /// 每个节点中心在画布里的位置；`items` 第一个是中心。
    public static func place(_ items: [Item], width: Double, height: Double) -> [String: Point] {
        guard items.count > 1, width > 0, height > 0 else { return items.first.map { [$0.id: Point(x: width / 2, y: height / 2)] } ?? [:] }
        var points = fit(items, radial(items), width, height)
        refine(items, &points, width, height)
        relax(items, &points, width, height)
        return Dictionary(uniqueKeysWithValues: zip(items.map(\.id), points))
    }

    // MARK: 径向树

    /// 按跳数分层，第一圈按类型排开，下级只摆在上级自己的扇区里，主线不交叉。
    static func radial(_ items: [Item]) -> [Point] {
        let index = Dictionary(items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var kids = [[Int]](repeating: [], count: items.count)
        for (i, item) in items.enumerated() { if let parent = item.parent.flatMap({ index[$0] }), parent != i { kids[parent].append(i) } }
        func leaves(_ i: Int) -> Double { kids[i].isEmpty ? 1 : kids[i].reduce(0) { $0 + leaves($1) } }
        func ordered(_ list: [Int], _ before: (Int, Int) -> Bool) -> [Int] {
            list.enumerated().sorted { before($0.element, $1.element) || (!before($1.element, $0.element) && $0.offset < $1.offset) }.map(\.element)
        }
        let radius: [Double] = [0, 210, 380, 520, 620, 700]
        var angle = [Double](repeating: 0, count: items.count), far = angle
        var wedge = [(Double, Double)](repeating: (0, 0), count: items.count)
        let first = ordered(kids[0]) { items[$0].rank != items[$1].rank ? items[$0].rank < items[$1].rank : leaves($0) > leaves($1) }
        let n = first.count, start = -Double.pi * 0.75, turn = 2 * Double.pi, degree = Double.pi / 180
        switch n {
        case 0: break
        case 1:
            angle[first[0]] = start; far[first[0]] = 150; wedge[first[0]] = (start - .pi, start + .pi)
        case 2:
            let (a, b) = leaves(first[0]) >= leaves(first[1]) ? (first[0], first[1]) : (first[1], first[0])
            let gap = 130 * degree, wide = 230 * degree
            wedge[a] = (start, start + wide); wedge[b] = (start + wide, start + turn)
            angle[a] = start + wide - gap / 2; angle[b] = start + wide + gap / 2
            far[a] = radius[1]; far[b] = radius[1] + 40
        case 3:
            let w = first.map(leaves)
            var g = (0..<3).map { (w[$0] + w[($0 + 1) % 3]) / 2 }
            func normalize() { let s = g.reduce(0, +); g = g.map { $0 / s * 360 } }
            normalize()
            for _ in 0..<20 { g = g.map { max(100, min(150, $0)) }; normalize() }
            var a = start
            for (i, id) in first.enumerated() { angle[id] = a; far[id] = radius[1] + [0, 45, 20][i]; a += g[i] * degree }
            for (i, id) in first.enumerated() {
                let p = angle[first[(i + 2) % 3]], q = angle[first[(i + 1) % 3]], me = angle[id]
                wedge[id] = (me - (me - p + 2 * turn).truncatingRemainder(dividingBy: turn) / 2, me + (q - me + 2 * turn).truncatingRemainder(dividingBy: turn) / 2)
            }
        default:
            let total = first.reduce(0) { $0 + leaves($1) }
            var a = start
            for id in first {
                let share = (0.35 / Double(n) + 0.65 * leaves(id) / total) * turn
                wedge[id] = (a, a + share); angle[id] = a + share / 2; far[id] = radius[1]; a += share
            }
        }
        func place(_ parent: Int, _ hop: Int) {
            let list = ordered(kids[parent]) { leaves($0) > leaves($1) }
            guard !list.isEmpty else { return }
            let (w0, w1) = wedge[parent], mine = angle[parent], count = Double(list.count)
            let total = list.reduce(0) { $0 + leaves($1) }
            if hop == 1 && n == 1 {
                let gap = 1.75, half = (turn - gap) / count / 2
                for (i, c) in list.enumerated() {
                    let th = mine + .pi + gap / 2 + (turn - gap) * (Double(i) + 0.5) / count
                    angle[c] = th; far[c] = radius[1] + (list.count >= 4 && i % 2 == 1 ? 50 : 0) + 40
                    wedge[c] = (th - half * 0.8, th + half * 0.8)
                }
            } else {
                var span = w1 - w0
                if list.count <= 3 && total <= count + 2 { span = min(span, list.count == 1 ? 0.001 : list.count == 2 ? 0.7 : 1.05) } else { span = min(span, 2.4) }
                var a = max(w0, min(mine - span / 2, w1 - span))
                for (i, c) in list.enumerated() {
                    let share = span * leaves(c) / total
                    wedge[c] = (a, a + share); angle[c] = a + share / 2; a += share
                    far[c] = radius[min(hop + 1, 5)] + (list.count >= 3 && i % 2 == 1 ? 28 : 0)
                }
                if list.count == 1 { angle[list[0]] = max(w0, min(w1, mine + 0.5)) }
            }
            for c in list { place(c, hop + 1) }
        }
        for id in first { place(id, 1) }
        return items.indices.map { Point(x: cos(angle[$0]) * far[$0] * 1.45, y: sin(angle[$0]) * far[$0] * 0.8) }
    }

    // MARK: 缩放进画布

    /// 左右各自缩放：一边伸得远时只收那一边，两边倍数相差不超过 1.25；中心始终在正中。上下留 20。
    static func fit(_ items: [Item], _ raw: [Point], _ width: Double, _ height: Double) -> [Point] {
        func largest(_ ok: (Double) -> Bool) -> Double {
            var lo = 0.2, hi = 1.6
            for _ in 0..<30 { let mid = (lo + hi) / 2; if ok(mid) { lo = mid } else { hi = mid } }
            return lo
        }
        let cx = width / 2, cy = height / 2
        let ky = largest { k in items.indices.allSatisfy { cy + raw[$0].y * k - items[$0].height / 2 >= 20 && cy + raw[$0].y * k + items[$0].height / 2 <= height - 20 } }
        func side(_ sign: Double) -> Double {
            let mine = items.indices.filter { raw[$0].x * sign >= 0 }
            return largest { k in mine.allSatisfy { let edge = cx + raw[$0].x * k + sign * items[$0].width / 2; return sign > 0 ? edge <= width : edge >= 0 } }
        }
        let l = side(-1), r = side(1), limit = min(l, r) * 1.25
        return raw.map { Point(x: cx + $0.x * ($0.x < 0 ? min(l, limit) : min(r, limit)), y: cy + $0.y * ky) }
    }

    // MARK: 避让

    /// 连线当弹簧、文字框互斥、连线不穿过别的文字；单轮最大位移小于 0.3 即停。中心不动。
    static func refine(_ items: [Item], _ points: inout [Point], _ width: Double, _ height: Double) {
        let n = items.count, center = 0
        let index = Dictionary(items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var x = points.map(\.x), y = points.map(\.y)
        let hw = items.map { $0.width / 2 + 10 }, hh = items.map { $0.height / 2 + 6 }
        let edges = items.enumerated().compactMap { i, item in item.parent.flatMap { index[$0] }.map { (a: $0, b: i) } }
        let rest = edges.map { max(60, hypot(x[$0.b] - x[$0.a], y[$0.b] - y[$0.a])) }
        let margin = 14.0
        func clamp(_ i: Int) {
            x[i] = max(margin + hw[i], min(width - margin - hw[i], x[i]))
            y[i] = max(margin + hh[i], min(height - margin - hh[i], y[i]))
        }
        /// 线段穿过文字框（外扩 pad）时：推开的方向和穿过处在线段上的位置
        func hit(_ i: Int, _ e: (a: Int, b: Int), _ pad: Double) -> (nx: Double, ny: Double, t: Double)? {
            let x0 = x[e.a], y0 = y[e.a], dx = x[e.b] - x0, dy = y[e.b] - y0
            let l = x[i] - hw[i] + 10 - pad, r = x[i] + hw[i] - 10 + pad, tp = y[i] - hh[i] + 6 - pad, bt = y[i] + hh[i] - 6 + pad
            var t0 = 0.0, t1 = 1.0
            func clip(_ p: Double, _ q: Double) -> Bool {
                if p == 0 { return q >= 0 }
                let v = q / p
                if p < 0 { if v > t1 { return false }; if v > t0 { t0 = v } } else { if v < t0 { return false }; if v < t1 { t1 = v } }
                return true
            }
            guard clip(-dx, x0 - l), clip(dx, r - x0), clip(-dy, y0 - tp), clip(dy, bt - y0) else { return nil }
            let length = hypot(dx, dy)
            var nx = -dy / (length == 0 ? 1 : length), ny = dx / (length == 0 ? 1 : length)
            let t = (t0 + t1) / 2
            if (x[i] - (x0 + dx * t)) * nx + (y[i] - (y0 + dy * t)) * ny < 0 { nx = -nx; ny = -ny }
            return (nx, ny, t)
        }
        var heat = 1.0
        for _ in 0..<120 {
            var fx = [Double](repeating: 0, count: n), fy = fx
            for (k, e) in edges.enumerated() {
                let dx = x[e.b] - x[e.a], dy = y[e.b] - y[e.a], d = hypot(dx, dy) == 0 ? 1 : hypot(dx, dy), f = (d - rest[k]) * 0.06 / d
                fx[e.a] += dx * f; fy[e.a] += dy * f; fx[e.b] -= dx * f; fy[e.b] -= dy * f
            }
            for i in 0..<n { for j in (i + 1)..<max(n, i + 1) {
                let dx = x[j] - x[i], dy = y[j] - y[i], g = max(abs(dx) - hw[i] - hw[j], (abs(dy) - hh[i] - hh[j]) * 1.6)
                if g > 260 { continue }
                let force = g < 0 ? 2 - g * 0.35 : 2400 / ((g + 24) * (g + 24)), length = hypot(dx, dy * 1.4), d = length == 0 ? 1 : length
                let ux = dx / d * force, uy = dy * 1.4 / d * force
                fx[i] -= ux; fy[i] -= uy; fx[j] += ux; fy[j] += uy
            } }
            for i in 0..<n { for e in edges where e.a != i && e.b != i {
                guard let s = hit(i, e, 14) else { continue }
                let nx = s.nx * 6, ny = s.ny * 6
                fx[i] += nx; fy[i] += ny
                fx[e.a] -= nx * (1 - s.t) * 0.5; fy[e.a] -= ny * (1 - s.t) * 0.5
                fx[e.b] -= nx * s.t * 0.5; fy[e.b] -= ny * s.t * 0.5
            } }
            var moved = 0.0
            let cap = 14 * heat
            for i in 0..<n where i != center {
                let force = hypot(fx[i], fy[i]), k = force > cap ? cap / force : 1, x0 = x[i], y0 = y[i]
                x[i] += fx[i] * k; y[i] += fy[i] * k; clamp(i)
                moved = max(moved, abs(x[i] - x0) + abs(y[i] - y0))
            }
            if moved < 0.3 { break }
            heat *= 0.97
        }
        for _ in 0..<60 {
            var clash = 0
            for i in 0..<n { for e in edges where e.a != i && e.b != i {
                guard let s = hit(i, e, 10) else { continue }
                clash += 1
                let outer = e.a == center ? e.b : e.b == center ? e.a : s.t > 0.5 ? e.b : e.a
                if i != center { x[i] += s.nx * 3; y[i] += s.ny * 3; clamp(i) }
                if outer != center { x[outer] -= s.nx * 2; y[outer] -= s.ny * 2; clamp(outer) }
            } }
            if clash == 0 { break }
        }
        points = zip(x, y).map { Point(x: $0, y: $1) }
    }

    /// 收尾：仍然重叠的一对里，外层的那个沿离开中心的方向（推不动时侧向）让开。
    static func relax(_ items: [Item], _ points: inout [Point], _ width: Double, _ height: Double) {
        let pad = 12.0, center = points[0]
        func clamp(_ i: Int) {
            points[i].x = max(items[i].width / 2, min(width - items[i].width / 2, points[i].x))
            points[i].y = max(10 + items[i].height / 2, min(height - 10 - items[i].height / 2, points[i].y))
        }
        let away = points.map { p in
            let dx = p.x - center.x, dy = p.y - center.y, d = hypot(dx, dy) == 0 ? 1 : hypot(dx, dy)
            return (x: dx / d, y: dy / d)
        }
        for i in points.indices { clamp(i) }
        func reach(_ i: Int) -> Double { hypot(points[i].x - center.x, points[i].y - center.y) }
        for _ in 0..<260 {
            var clash = 0
            for i in items.indices { for j in items.indices where j > i {
                let ox = (items[i].width + items[j].width) / 2 + pad - abs(points[i].x - points[j].x)
                let oy = (items[i].height + items[j].height) / 2 + pad / 2 - abs(points[i].y - points[j].y)
                if ox <= 0 || oy <= 0 { continue }
                clash += 1
                let step = min(ox, oy) * 0.5 + 0.5
                let outer = items[i].hop == items[j].hop ? (reach(i) >= reach(j) ? i : j) : items[i].hop > items[j].hop ? i : j
                if items[outer].hop == 0 { continue }
                let before = points[outer], u = away[outer]
                points[outer].x += u.x * step * 1.2; points[outer].y += u.y * step * 1.2; clamp(outer)
                if hypot(points[outer].x - before.x, points[outer].y - before.y) < step * 0.5 {
                    let other = outer == i ? j : i, px = -u.y, py = u.x
                    let sign: Double = (points[outer].x - points[other].x) * px + (points[outer].y - points[other].y) * py >= 0 ? 1 : -1
                    points[outer].x += px * sign * step * 1.2; points[outer].y += py * sign * step * 1.2; clamp(outer)
                }
            } }
            if clash == 0 { break }
        }
    }
}
