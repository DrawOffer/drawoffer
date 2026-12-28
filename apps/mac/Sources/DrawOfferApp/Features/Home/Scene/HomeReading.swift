import DrawOfferCore
import SwiftUI

/// 正在读简历（Web `home/useReading.tsx`，Figma 02A1）：纸上铺开用户刚选的原文件，小绘贴着纸边从上往下读一遍，再把读到的技术一块块搬到左下角。
/// 接口不给解析进度，这里只表示“正在看”：搬完还没解析好，她就回到纸边慢慢再看，直到读完。
/// 原文件拿不到（重开过 App、加密或损坏）时纸上仍是空白简历，她照着空行看，没有纸块可搬。
struct HomeReadingPlan: Sendable {
    typealias Row = HomeResumeSheet.Row
    /// 时间表（毫秒）：飞到纸边、扫一遍、一块块搬，每块 `each`，其中飞行 `fly`
    static let reach = 900.0, fly = 760.0, each = 1300.0
    private static let paper = HomeFigures.paper, inset = 2.0
    private static let edge = paper.minX - 2, home = HomePerch.paper.flower
    /// 空白简历上几行字的位置，和 `RoomFigures.blankResume` 对应
    private static let blank: [Row] = [(44, 118), (68, 74), (88, 190), (142, 66), (168, 161), (188, 154), (226, 66), (252, 161), (272, 176), (290, 324), (308, 282), (326, 211), (364, 66), (390, 161), (410, 127), (428, 296), (446, 334), (464, 246), (502, 66), (530, 262)].map { Row(x: 28, y: $0.0, w: $0.1, size: 8) }

    struct Route: Sendable { let from: CGPoint; let go, back: SketchTrack }
    let rows: [Row]
    let skills: [HomeResumeSheet.Skill]
    let routes: [Route]
    let scan, first, end, pass: Double
    private let arrive: SketchTrack

    init(_ sheet: HomeResumeSheet?) {
        rows = sheet.flatMap { $0.rows.isEmpty ? nil : $0.rows } ?? Self.blank
        skills = sheet?.skills ?? []
        scan = Ease.clamp(Double(rows.count) * 82, 1500, 4000)
        first = Self.reach + scan + 150; end = first + Double(skills.count) * Self.each; pass = Double(rows.count) * 170
        arrive = SketchTrack([Self.home, pt(640, 520), pt(652, 330), Self.edge(rows[0])])
        let paper = Self.paper
        func word(_ skill: HomeResumeSheet.Skill) -> CGPoint { pt(paper.minX + Self.inset + skill.x + skill.w / 2, paper.minY + Self.inset + skill.y - 5) }
        func exit(_ point: CGPoint, _ most: Double) -> Double { Ease.clamp(point.y + 40, paper.minY + 80, paper.minY + most) }
        let words = skills.map(word)
        routes = words.enumerated().map { i, from in
            let to = Self.drop(i), next = i + 1 < words.count ? words[i + 1] : nil, middle = (paper.minX + to.x) / 2, n = Double(i)
            return Route(from: from,
                         go: SketchTrack([from, pt(paper.minX - 14, exit(from, 470)), pt(middle + 40, 526 + n * 7), pt(to.x + 46, 560 + n * 4), to]),
                         back: SketchTrack([to, pt(middle, 596), pt(paper.minX - 8, next.map { exit($0, 500) } ?? paper.minY + 500), next ?? pt(paper.minX + 2, paper.minY + 500)]))
        }
    }

    private static func edge(_ row: Row) -> CGPoint { pt(edge, paper.minY + inset + row.y - 4) }
    /// 她提着纸块到达的位置，在落点上方
    private static func drop(_ i: Int) -> CGPoint { pt(HomeFigures.Tile.x(i) + HomeFigures.Tile.size / 2, HomeFigures.Tile.y - 34) }

    /// 第 b 毫秒的样子。
    struct Frame {
        struct Carried { var move = CGAffineTransform.identity; var opacity = 0.0; var swept = 0.0 }
        var flower: CGPoint
        var lit: (row: Row, u: Double)?
        var tiles: [Carried]
        var trail: (points: SketchPoints, phase: Double, opacity: Double)?
        /// 小人的目光跟着她
        var gaze: CGSize { CGSize(width: Ease.clamp((flower.x - 666) / 60, -1.6, 1.6), height: Ease.clamp((flower.y - 677) / 60, -1.4, 1.2)) }
    }

    func frame(_ b: Double) -> Frame {
        let top = Self.edge(rows[0]), last = Self.edge(rows[rows.count - 1]), reach = Self.reach, fly = Self.fly, each = Self.each
        var out = Frame(flower: top, tiles: skills.map { _ in .init() })
        func read(_ u: Double, slow: Bool) -> CGPoint {
            let place = min(Double(rows.count) - 0.001, u * Double(rows.count)), index = Int(place), into = place - Double(index)
            out.lit = (rows[index], Ease.out(Ease.clamp(into * (slow ? 1.6 : 1))))
            return pt(Self.edge, Ease.mix(Self.edge(rows[index]).y, Self.edge(rows[min(rows.count - 1, index + 1)]).y, Ease.inOut(Ease.clamp((into - 0.55) / 0.45))))
        }
        if b < reach { out.flower = arrive.at(Ease.inOut(Ease.span(b, 200, reach))) }
        else if b < reach + scan { out.flower = read((b - reach) / scan, slow: false) }
        else if b < first { out.flower = last }

        // 一块块搬
        let tile = HomeFigures.Tile.size, ground = HomeFigures.Tile.y
        for i in skills.indices {
            let z = b - first - Double(i) * each, route = routes[i], to = Self.drop(i)
            out.tiles[i].swept = Ease.out(Ease.span(z, -60, 200))
            let flown = Ease.inOut(Ease.span(z, 190, 190 + fly)), fall = Ease.span(z, 190 + fly, 190 + fly + 130)
            if z > 150 {
                let size = Ease.mix(0.3, 1, Ease.out(Ease.span(z, 190, 520))), hung = route.go.at(flown)
                let squash = 1 - 0.07 * sin(.pi * Ease.span(z, 190 + fly + 120, 190 + fly + 300))
                let y = fall > 0 ? Ease.mix(to.y + 20, ground, fall * fall) : hung.y + 20 * size + (1 - size) * 4, x = fall > 0 ? to.x : hung.x
                let turn = fall > 0 ? -5 * (1 - fall) : -5 * Ease.span(z, 190, 400)
                out.tiles[i].move = CGAffineTransform.scale(at: to.x, ground, size * (2 - squash), size * squash).concatenating(.rotate(turn, to.x, ground))
                    .concatenating(.init(translationX: x - to.x, y: y - ground + tile * (1 - squash)))
                out.tiles[i].opacity = Ease.span(z, 170, 260)
            }
            if z >= -150, z < 190 { out.flower = i > 0 ? route.from : SketchTrack([last, route.from]).at(Ease.inOut(Ease.span(z, -150, 120))) }
            if z >= 190, z < 190 + fly {
                out.flower = route.go.at(flown)
                let tail = max(0, flown - 0.5)
                out.trail = ((0..<27).map { route.go.at(Ease.mix(tail, max(tail, flown - 0.05), Double($0) / 26)) }, (tail * route.go.length).truncatingRemainder(dividingBy: 12), min(1, flown * 5, (1 - flown) * 5))
            }
            if z >= 190 + fly, z < each - 150 { out.flower = route.back.at(Ease.inOut(Ease.span(z, 190 + fly + 90, each - 150))) }
        }

        // 还没解析好：回到纸边，慢慢再看一遍，看完歇一下从头来
        if b >= end {
            let wait = b - end, rest = skills.isEmpty ? last : pt(Self.paper.minX + 2, Self.paper.minY + 500)
            func back(_ from: CGPoint, _ u: Double) -> CGPoint { SketchTrack([from, pt(Self.edge - 14, (from.y + top.y) / 2), top]).at(Ease.inOut(u)) }
            if wait < 900 { out.flower = back(rest, Ease.span(wait, 0, 900)) } else {
                let turn = (wait - 900).truncatingRemainder(dividingBy: pass + 2100)
                out.flower = turn < pass ? read(turn / pass, slow: true) : turn < pass + 1200 ? last : back(last, Ease.span(turn, pass + 1200, pass + 2100))
            }
        }
        return out
    }
}

/// 读到哪了：只在画每一帧时往前推。
@MainActor final class HomeReadingClock {
    private var last: Date?, now = 0.0
    func step(_ date: Date, plan: HomeReadingPlan, ready: Bool, skip: Bool) -> Double {
        let passed = last.map { min(100, max(0, date.timeIntervalSince($0) * 1000)) } ?? 0
        last = date
        // 换了一份文件或刚回到这一屏：读过的直接从“搬完”接着看
        if ready, skip, now < plan.end { now = plan.end } else { now = ready ? now + passed : min(HomeReadingPlan.reach, now + passed) }
        return now
    }
    func reset() { last = nil; now = 0 }
}

/// 铺在纸里面的原文件：从上往下铺开，读到的那一行亮一下，读到的技术留着底色。
struct HomeReadingSheet: View {
    let sheet: HomeResumeSheet?
    let plan: HomeReadingPlan
    let frame: HomeReadingPlan.Frame
    @Environment(\.sketchScale) private var k
    var body: some View {
        ZStack(alignment: .topLeading) {
            if let sheet { Unrolled(sheet: sheet) }
            ForEach(Array(plan.skills.enumerated()), id: \.offset) { i, skill in
                let swept = frame.tiles[i].swept
                glow(CGRect(x: skill.x - 2, y: skill.y - 6.5, width: skill.w + 4, height: 13), swept).opacity(swept > 0 ? 1 : 0)
            }
            if let (row, u) = frame.lit { glow(CGRect(x: row.x - 4, y: row.y - row.size * 0.75, width: row.w + 8, height: row.size * 1.5), u).opacity(0.55) }
        }.accessibilityHidden(true)
    }
    private func glow(_ box: CGRect, _ u: Double) -> some View {
        RoundedRectangle(cornerRadius: 2 * k).fill(SketchTone.amberSoft.color).frame(width: box.width * k, height: box.height * k)
            .scaleEffect(x: max(0.001, u), anchor: .leading).offset(x: box.minX * k, y: box.minY * k).blendMode(.multiply)
    }

    private struct Unrolled: View {
        let sheet: HomeResumeSheet
        @Environment(\.sketchScale) private var k
        @Environment(\.accessibilityReduceMotion) private var still
        @State private var open = false
        var body: some View {
            Image(decorative: sheet.image, scale: 1).resizable().interpolation(.high).frame(width: HomeResumeSheet.width * k, height: sheet.height * k)
                .frame(minHeight: (HomeFigures.paper.height - 4) * k, alignment: .top).background(.white)
                .mask(alignment: .top) { Rectangle().scaleEffect(y: open || still ? 1 : 0, anchor: .top) }
                .onAppear { withAnimation(.timingCurve(0.45, 0, 0.55, 1, duration: 0.65)) { open = true } }
        }
    }
}

/// 左下角的纸块和她飞过的虚线。
struct HomeReadingTiles: View {
    let plan: HomeReadingPlan
    let frame: HomeReadingPlan.Frame
    @Environment(\.sketchScale) private var k
    var body: some View {
        SketchCanvas {
            ForEach(Array(plan.skills.enumerated()), id: \.offset) { HomeTile(index: $0, name: $1.word, move: frame.tiles[$0].move, opacity: frame.tiles[$0].opacity) }
            if let trail = frame.trail {
                Path { $0.addLines(trail.points) }.applying(CGAffineTransform(scaleX: k, y: k))
                    .stroke(SketchTone.ink.color, style: StrokeStyle(lineWidth: 1.5 * k, lineCap: .round, dash: [6 * k, 6 * k], dashPhase: trail.phase * k)).opacity(trail.opacity).allowsHitTesting(false)
            }
        }
    }
}
