import DrawOfferCore
import SwiftUI

/// 投递详情题单、笔试页里的手绘图表和标记（Web `progress/scene/charts.ts`、`marks.ts`）。只算笔画，由 `InkFigure` 画出来。
enum CareerInk {
    typealias Layer = (angle: Double, tone: SketchTone, opacity: Double, gap: Double, width: Double, inset: Double)
    /// 几层蜡笔叠着涂。
    static func crayon(_ shape: SketchPoints, _ layers: [Layer], _ seed: Int) -> [SketchMark] {
        let random = SketchRandom(seed)
        return layers.map { SketchMark(path: Sketch.crayon(shape, angle: $0.angle, gap: $0.gap, width: $0.width, inset: $0.inset, random: random), tone: $0.tone, opacity: $0.opacity) }
    }

    /// 按内容记住画好的图，内容不变就不重画。
    @MainActor private static let cache: NSCache<NSString, SketchArt> = { let cache = NSCache<NSString, SketchArt>(); cache.countLimit = 400; return cache }()
    @MainActor static func art(_ key: String, _ draw: () -> [SketchMark]) -> SketchArt {
        if let known = cache.object(forKey: key as NSString) { return known }
        let made = SketchArt(draw())
        cache.setObject(made, forKey: key as NSString)
        return made
    }

    // MARK: 逐题得分

    static let barsWidth = 400.0, barsHeight = 92.0
    /// 每根柱子中线的位置，题号照它摆
    static func barCenters(_ count: Int) -> [Double] {
        let step = count > 1 ? min(50, (barsWidth - 48) / Double(count - 1)) : 0
        return (0..<count).map { 24 + Double($0) * step }
    }
    private static func tones(_ verdict: CareerVerdict) -> (SketchTone, SketchTone) {
        switch verdict { case .missed: (.crayonSoft, .crayon); case .partial: (.amberSoft, .amber); default: (.sandSoft, .sand) }
    }
    static func bars(_ items: [(score: Double?, verdict: CareerVerdict)]) -> [SketchMark] {
        let floor = 88.0, centers = barCenters(items.count), step = centers.count > 1 ? centers[1] - centers[0] : 50, half = min(20, step * 0.64) / 2
        var marks: [SketchMark] = []
        for (index, item) in items.enumerated() {
            // 评价过程中只有判定、没有分数，按判定分三档高；分数再低也留一截，看得出这一题在这里
            let guess: Double = switch item.verdict { case .partial: 54; case .missed: 38; default: 78 }
            let height = max(10, min(100, item.score ?? guess)) * 0.88, x = centers[index], top = floor - height
            if item.verdict == .pending {
                marks.append(.outline(Path { $0.addLines([pt(x - half, floor), pt(x - half, top), pt(x + half, top), pt(x + half, floor)]) }))
                continue
            }
            let random = SketchRandom(411 + index * 13)
            func shake() -> Double { random.next() * 1.6 }
            let shape = [pt(x - half + shake(), floor), pt(x - half + shake(), top + height * 0.5), pt(x - half + shake(), top + shake()),
                         pt(x + half + shake(), top + shake()), pt(x + half + shake(), top + height * 0.5), pt(x + half + shake(), floor)]
            let (soft, deep) = tones(item.verdict)
            marks.append(Sketch.mark(Sketch.area(shape), .init(soft)))
            marks += crayon(shape, [(-62, deep, 0.95, 3.1, 2.7, 0.2)], 700 + index)
        }
        marks.append(Sketch.mark(Sketch.brush(Sketch.curve([pt(0, floor + 0.4), pt(90, floor - 0.3), pt(200, floor + 0.5), pt(310, floor - 0.2), pt(400, floor + 0.3)], 12),
                                              { 1.7 * (0.6 + 0.4 * sin(.pi * $0)) }, SketchRandom(9), 0.18)))
        return marks
    }

    /// 考点出现的次数：一根橙色蜡笔，画在一条细线上；width 是整条线的长度，ratio 是占比
    static func askBar(_ width: Double, _ ratio: Double, _ seed: Int) -> [SketchMark] {
        let length = max(8, width * min(1, ratio)), random = SketchRandom(61 + seed * 7), count = max(5, Int((length / 14).rounded()))
        func line(_ y: Double, _ shake: Double, _ from: Double, _ to: Double) -> SketchPoints {
            Sketch.curve((0..<count).map { pt(from + (to - from) * Double($0) / Double(count - 1), y + random.next() * shake) }, 6)
        }
        return [
            Sketch.mark(Path(CGRect(x: 0, y: 7.2, width: width, height: 1)), .init(.rule)),
            Sketch.mark(Sketch.brush(line(4.2, 0.7, 2.2, length - 2.2), { 6.2 * (1 - 0.18 * pow(abs($0 * 2 - 1), 6)) }, random, 0.35), .init(.crayon)),
            Sketch.mark(Sketch.brush(line(3.1, 0.5, length * 0.1, length * 0.62), { 0.8 * sin(.pi * $0) }, random, 0.1), .init(.paper, 0.55)),
            Sketch.mark(Sketch.brush(line(5.5, 0.5, length * 0.42, length * 0.93), { 0.8 * sin(.pi * $0) }, random, 0.1), .init(.paper, 0.5)),
        ]
    }

    private static func strip(_ from: Double, _ width: Double, _ seed: Int, orange: Bool) -> [SketchMark] {
        let to = from + width, middle = from + width / 2
        let shape = [pt(from, 0.9), pt(middle, 0.5), pt(to, 0.8), pt(to - 0.3, 7.5), pt(to, 14.5), pt(middle, 14.2), pt(from, 14.5), pt(from + 0.3, 7.5)]
        return [Sketch.mark(Sketch.area(shape), .init(orange ? .crayonSoft : .sandSoft))] + crayon(shape, [(-58, orange ? .crayon : .sand, 0.95, 2.9, 2.5, 0.2)], seed)
    }
    private static func emptyStrip(_ from: Double, _ to: Double) -> SketchMark { .outline(Path(CGRect(x: from, y: 1.2, width: to - from, height: 12.6))) }

    /// 一轮的回顾：米色是答好的，橙色是没答好的；unit 是一题的长度
    static func roundStrip(good: Int, weak: Int, unit: Double, seed: Int) -> [SketchMark] {
        (good > 0 ? strip(1, Double(good) * unit, 800 + seed * 3, orange: false) : [])
            + (weak > 0 ? strip(good > 0 ? Double(good) * unit + 2.5 : 1, Double(weak) * unit, 830 + seed * 3, orange: true) : [])
    }

    /// 一种题型的作答：米色是答对或还没判的，橙色是答错的，虚线框是没作答的；unit 是一题的长度
    static func typeStrip(good: Int, wrong: Int, blank: Int, unit: Double, seed: Int) -> [SketchMark] {
        var marks: [SketchMark] = [], x = 1.0
        func next(_ count: Int) -> (Double, Double) { let from = x, width = max(4, Double(count) * unit); x += width + 1.5; return (from, width) }
        if good > 0 { let (from, width) = next(good); marks += strip(from, width, 500 + seed, orange: false) }
        if wrong > 0 { let (from, width) = next(wrong); marks += strip(from, width, 540 + seed, orange: true) }
        if blank > 0 { let (from, width) = next(blank); marks.append(emptyStrip(from + 0.7, from + width - 0.7)) }
        return marks
    }

    /// 收入的一项：米色是工资和年终奖，橙色是其他；没有数字的画一个虚线框
    static func payStrip(_ width: Double?, seed: Int, extra: Bool) -> [SketchMark] {
        guard let width else { return [emptyStrip(1.7, 47.7)] }
        return strip(1, max(5, width), 700 + seed * 3, orange: extra)
    }

    // MARK: 题号圆点、选项圆圈、红笔勾叉（Web `marks.ts`）

    private static func fill(_ center: Double, _ radius: Double, orange: Bool, _ opacity: Double, _ seed: Int) -> [SketchMark] {
        let shape = (0..<28).map { index -> CGPoint in let angle = Double(index) / 28 * 2 * .pi; return pt(center + radius * cos(angle), center + radius * sin(angle)) }
        return [Sketch.mark(Sketch.area(shape), .init(orange ? .crayonSoft : .sandSoft, opacity))] + crayon(shape, [(-58, orange ? .crayon : .sand, 0.95 * opacity, 2.9, 2.5, 0.2)], seed)
    }
    private static func ring(_ center: Double, _ radius: Double, _ width: Double, _ seed: Int) -> SketchMark {
        let random = SketchRandom(seed), start = -1.9 + random.next() * 0.6
        let points = (0..<23).map { index -> CGPoint in
            let angle = start + Double(index) / 20 * 2 * .pi
            return pt(center + (radius + random.next() * radius * 0.07) * cos(angle), center + (radius + random.next() * radius * 0.07) * sin(angle))
        }
        return Sketch.mark(Sketch.brush(Sketch.curve(points, 4), { width * (0.75 + 0.4 * sin(.pi * $0)) }, random, 0.08))
    }
    /// 28×28 的题号圆点；current 是正在看的那一题
    static func numberDot(_ seed: Int, current: Bool) -> [SketchMark] { fill(14, 11.6, orange: current, current ? 0.78 : 1, 500 + seed) + [ring(14, 12.2, 1.5, 520 + seed)] }
    /// 20×20 的单选圆圈
    static func radio(_ seed: Int, picked: Bool) -> [SketchMark] { (picked ? fill(10, 7, orange: true, 1, 40 + seed) : []) + [ring(10, 7.6, 1.5, 40 + seed * 5)] }
    /// 还没作答的题：28×28 的虚线圆
    static func blankDot() -> [SketchMark] { [.outline(Path(ellipseIn: CGRect(x: 2, y: 2, width: 24, height: 24)))] }

    /// 红笔的勾和叉：x、y 是落笔的位置（叉是中心），size 是大小
    static func verdict(_ right: Bool, _ x: Double, _ y: Double, _ size: Double, _ seed: Int) -> [SketchMark] {
        func one(_ points: [(Double, Double)], _ seed: Int) -> SketchMark {
            Sketch.mark(Sketch.brush(Sketch.curve(points.map { pt(x + $0.0 * size, y + $0.1 * size) }, 6), { _ in 2 }, SketchRandom(seed), 0.08), .accent)
        }
        if right { return [one([(0, 0), (2.6, 2.7), (5.6, 7), (9.6, 0.4), (18.6, -9)], seed)] }
        return [one([(-6, -6.4), (0.2, 0.4), (6.4, 6)], seed), one([(6, -6.6), (0, 0.4), (-6.2, 6.4)], seed + 1)]
    }
    /// 一组圆点下面的细线
    static func groupLine(_ width: Double, _ seed: Int) -> [SketchMark] {
        [Sketch.mark(Sketch.brush(Sketch.curve([pt(1, 2.2), pt(width * 0.3, 1.5), pt(width * 0.7, 1.6), pt(width - 1, 2.1)], 8), { _ in 1.2 }, SketchRandom(seed), 0.1), .init(.stone))]
    }
}

/// 一张手绘图，占 width×height（设计稿里从 x、y 起的一块），笔画可以画到外面。
struct InkFigure: View {
    let art: SketchArt
    let width: CGFloat, height: CGFloat
    var x: CGFloat = 0, y: CGFloat = 0
    var scale: CGFloat = 1
    var body: some View {
        SketchInk(art: art, k: scale).equatable()
            .frame(width: art.box.width * scale, height: art.box.height * scale)
            .offset(x: (art.box.minX - x) * scale, y: (art.box.minY - y) * scale)
            .frame(width: width * scale, height: height * scale, alignment: .topLeading)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// 投递详情和笔试页的插画（Web `progress/art/*.svg`，放在 `Resources/Career/Sheet`）。
struct CareerArt: View {
    let name: String
    let width: CGFloat, height: CGFloat
    init(_ name: String, width: CGFloat, height: CGFloat) { self.name = name; self.width = width; self.height = height }
    var body: some View {
        if let image = BundledImage.named(name, "svg", in: "Career/Sheet") {
            Image(nsImage: image).resizable().frame(width: width, height: height).accessibilityHidden(true)
        }
    }
}

// MARK: 笔试题的标记（Web `written/WrittenMarks.tsx`）

/// 题号圆点：判过的右上角有勾叉，没作答的是虚线圆；warm 是正在看的那一题。
struct WrittenNumberDot: View {
    let no: Int
    var warm = false
    var mark: WrittenQuestion.Mark = .none
    var body: some View {
        let art = CareerInk.art("dot \(no) \(warm) \(mark)") {
            (mark == .blank ? CareerInk.blankDot() : CareerInk.numberDot(no, current: warm || mark == .wrong))
                + (mark == .correct ? CareerInk.verdict(true, 15.6, -3, 0.72, 300 + no) : mark == .wrong ? CareerInk.verdict(false, 23, -3, 0.86, 300 + no) : [])
        }
        InkFigure(art: art, width: 28, height: 28).overlay { Text(verbatim: "\(no)").font(V3.sans(12)).foregroundStyle(V3.txt) }
    }
}

/// 选项前面的圆圈或方框；verdict 是红笔在右上角画的勾叉。
struct WrittenPickMark: View {
    let multiple: Bool
    let picked: Bool
    let seed: Int
    var verdict: Bool? = nil
    var body: some View {
        Group {
            if multiple { CareerArt(picked ? "mark-square-on" : "mark-square", width: 20, height: 20) }
            else { InkFigure(art: CareerInk.art("radio \(seed) \(picked)") { CareerInk.radio(seed, picked: picked) }, width: 20, height: 20) }
        }
        .overlay {
            if let verdict {
                InkFigure(art: CareerInk.art("pick \(seed) \(verdict)") { CareerInk.verdict(verdict, verdict ? 11 : 18, verdict ? 3 : 2, verdict ? 0.72 : 0.78, 60 + seed) }, width: 20, height: 20)
            }
        }
    }
}

/// 每种题型一张小图，下面写名称和题数。
struct WrittenTypeCards: View {
    let counts: [(kind: WrittenQuestion.Kind, count: Int)]
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            ForEach(counts, id: \.kind) { item in
                VStack(spacing: 0) {
                    // 六种题型画在同一张图上，每张往右 82
                    CareerArt("written-types", width: 400, height: 56).offset(x: -4 - CGFloat(WrittenQuestion.Kind.allCases.firstIndex(of: item.kind) ?? 0) * 82)
                        .frame(width: 64, height: 56, alignment: .topLeading).clipped()
                    Text(item.kind.name).font(V3.sans(14, weight: .medium)).frame(height: 22).padding(.top, 5)
                    Text("\(item.count) 题").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18)
                }.frame(width: 64)
            }
        }
    }
}

/// 整份卷子按题型排开：放得下时一题一个圆点，题多时换成每种题型一条。
struct WrittenOverview: View {
    let test: WrittenTest
    private static func width(_ count: Int) -> CGFloat { CGFloat(count) * 29.4 - 1.4 }
    var body: some View {
        let groups = test.groups
        if groups.reduce(-13.6, { $0 + Self.width($1.questions.count) + 13.6 }) <= 402 {
            HStack(alignment: .top, spacing: 13.6) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    let width = Self.width(group.questions.count)
                    VStack(spacing: 0) {
                        HStack(spacing: 1.4) { ForEach(group.questions) { WrittenNumberDot(no: $0.no, mark: $0.mark) } }.padding(.bottom, 5)
                        InkFigure(art: CareerInk.art("line \(width) \(index)") { CareerInk.groupLine(width, 90 + index) }, width: width, height: 4)
                        Text(group.kind.name).font(V3.sans(14, weight: .medium)).fixedSize().frame(width: width, height: 22).padding(.top, 6)
                        Text(group.result).font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize().frame(width: width, height: 18)
                    }
                }
            }.padding(.top, 15)
        } else {
            let unit = 290 / Double(max(1, groups.map(\.questions.count).max() ?? 1))
            VStack(spacing: 6) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    let tally = group.tally
                    HStack(spacing: 0) {
                        Text(group.kind.name).font(V3.sans(14, weight: .medium)).frame(width: 47, alignment: .leading)
                        InkFigure(art: CareerInk.art("type \(tally.correct + tally.none) \(tally.wrong) \(tally.blank) \(unit) \(index)") {
                            CareerInk.typeStrip(good: tally.correct + tally.none, wrong: tally.wrong, blank: tally.blank, unit: unit, seed: index)
                        }, width: 298, height: 16)
                        Spacer(minLength: 0)
                        Text(group.result).font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize()
                    }.frame(height: 22).help(tally.blank > 0 ? "\(tally.blank) 题未作答" : "")
                }
            }.frame(maxWidth: 400).padding(.top, -3)
        }
    }
}
