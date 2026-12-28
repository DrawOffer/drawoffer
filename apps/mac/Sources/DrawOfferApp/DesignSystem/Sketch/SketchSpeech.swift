import SwiftUI

/// 手绘对话气泡（Web `features/sketch/speech.ts`）：外框从尾巴尖出发绕一圈回到尾巴尖。
extension Sketch {
    /// 圆角框的周长：由走过的长度取点和朝外的方向，或由外面一点取框上最近的位置。
    private struct Rim {
        let r, a, b, q, length: Double
        let box: CGRect
        init(_ box: CGRect, _ radius: Double) {
            self.box = box
            r = max(0.01, min(radius, box.height / 2, box.width / 2)); q = .pi * r / 2
            a = box.width - 2 * r; b = box.height - 2 * r
            length = 2 * (a + b) + 4 * q
        }
        func at(_ position: Double) -> (x: Double, y: Double, nx: Double, ny: Double) {
            let x = box.minX, y = box.minY, X = box.maxX, Y = box.maxY
            func arc(_ cx: Double, _ cy: Double, _ angle: Double) -> (Double, Double, Double, Double) { (cx + r * cos(angle), cy + r * sin(angle), cos(angle), sin(angle)) }
            var s = (position.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(dividingBy: length)
            if s < a { return (x + r + s, y, 0, -1) }
            s -= a; if s < q { return arc(X - r, y + r, -.pi / 2 + s / r) }
            s -= q; if s < b { return (X, y + r + s, 1, 0) }
            s -= b; if s < q { return arc(X - r, Y - r, s / r) }
            s -= q; if s < a { return (X - r - s, Y, 0, 1) }
            s -= a; if s < q { return arc(x + r, Y - r, .pi / 2 + s / r) }
            s -= q; if s < b { return (x, Y - r - s, -1, 0) }
            s -= b; return arc(x + r, y + r, .pi + s / r)
        }
        func near(_ point: CGPoint) -> Double {
            let x = box.minX, y = box.minY, X = box.maxX, Y = box.maxY
            let cx = min(X - r, max(x + r, point.x)), cy = min(Y - r, max(y + r, point.y)), dx = point.x - cx, dy = point.y - cy, angle = atan2(dy, dx)
            if dy < 0, dx == 0 { return cx - x - r }
            if dx > 0, dy < 0 { return a + (angle + .pi / 2) * r }
            if dx > 0, dy == 0 { return a + q + cy - y - r }
            if dx > 0 { return a + q + b + angle * r }
            if dy > 0, dx == 0 { return a + 2 * q + b + X - r - cx }
            if dy > 0 { return 2 * a + 2 * q + b + (angle - .pi / 2) * r }
            if dy == 0 { return 2 * a + 3 * q + b + Y - r - cy }
            return 2 * a + 3 * q + 2 * b + (angle + .pi) * r
        }
    }

    /// `tip` 是尾巴尖，`root` 是尾巴从框上哪里伸出来。
    static func speechBubble(_ rect: CGRect, root: CGPoint, tip: CGPoint, radius: Double = 18, base: Double = 7.5, width: Double = 1.6) -> [SketchMark] {
        let rim = Rim(rect, radius), at = rim.near(root), steps = 110
        var points: SketchPoints = []
        func side(_ from: CGPoint, _ to: CGPoint, _ bend: Double) {
            for i in 0..<8 {
                let u = Double(i) / 8, off = bend * 4 * u * (1 - u)
                points.append(pt(from.x + (to.x - from.x) * u - (to.y - from.y) * off, from.y + (to.y - from.y) * u + (to.x - from.x) * off))
            }
        }
        let start = rim.at(at + base), stop = rim.at(at - base)
        side(tip, pt(start.x, start.y), -0.08)
        for i in 0...steps {
            let u = Double(i) / Double(steps), (x, y, nx, ny) = rim.at(at + base + (rim.length - 2 * base) * u)
            let off = min(1, u * 9, (1 - u) * 9) * (0.9 * sin(u * 12.6 + 0.6) + 0.45 * sin(u * 31 + 2))
            points.append(pt(x + nx * off, y + ny * off))
        }
        side(pt(stop.x, stop.y), tip, 0.05)
        points.append(tip)
        let last = points.count - 1
        var left: SketchPoints = [], right: SketchPoints = []
        for (i, point) in points.enumerated() {
            let before = points[max(0, i - 1)], after = points[min(last, i + 1)]
            let length = max(0.0001, hypot(after.x - before.x, after.y - before.y))
            let half = 0.5 * width * (0.85 + 0.3 * pow(sin(.pi * Double(i) / Double(last) * 3), 2))
            let nx = -(after.y - before.y) / length * half, ny = (after.x - before.x) / length * half
            left.append(pt(point.x + nx, point.y + ny)); right.append(pt(point.x - nx, point.y - ny))
        }
        return [mark(area(points), .paper), mark(area(left + right.reversed()))]
    }
}
