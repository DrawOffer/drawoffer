import DrawOfferCore
import SwiftUI

// 一级页面骨架（Web `v3/skeletons.tsx` / `skeletons.css`）：侧栏一级页面首次加载、还没有任何数据时，
// 按真实页面的版式画灰色占位块；页头里的静态文字和按钮照常显示，只有要等数据的地方画灰块。
// 二级页面（详情、报告、编辑器等）和整窗用 `V3Loading`（山茶花）；弹窗、面板画占位块或用 `V3Spinner`。
// 占位块本身是 `V3Skeleton`（`.v3-sk`）。

/// 行内文字占位（Web `LoadingText` / `.ui-loading-text`）：高 0.8em、圆角 3、#ECECEA 底 + 同一道扫光。
struct V3LoadingText: View {
    let width: CGFloat
    /// 所在文字的字号，占位高取 0.8 倍。
    var size: CGFloat = 13
    var body: some View { V3Skeleton(width: width, height: (size * 0.8).rounded(), radius: 3) }
}

/// 按所在容器宽度的百分比画一条占位（Web `<Sk w="58%" />`）。
struct V3SkeletonLine: View {
    let fraction: CGFloat
    var height: CGFloat = 12
    var radius: CGFloat = 4
    var color: Color = V3Skeleton.fill
    var body: some View {
        GeometryReader { box in V3Skeleton(width: box.size.width * fraction, height: height, radius: radius, color: color) }
            .frame(height: height)
    }
}

extension View {
    /// 骨架比可视区长时向下渐隐，暗示“后面还有”（Web 各骨架的 `mask-image: linear-gradient(to bottom, #000 N%, transparent)`）。
    func v3SkeletonFade(_ solid: CGFloat) -> some View {
        mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: solid), .init(color: .clear, location: 1)],
                            startPoint: .top, endPoint: .bottom))
    }
}

/// 简历模板网格骨架（稿 466:1683）：每张卡与真实模板卡同尺寸——A4 纸面（版式轮换：单栏 / 侧栏 / 带照片）
/// + 名称行（上 14）+ 标签行（上 4、高 20：两个标签 + 右侧使用次数）。
struct V3SkeletonTemplateGrid: View {
    var count = 10
    private static let papers: [V3SkeletonPaper.Layout] = [.plain, .sidebar, .photo, .plain, .sidebar, .photo, .plain, .sidebar, .plain, .photo]
    var body: some View {
        PaperGrid {
            ForEach(0..<count, id: \.self) { index in
                VStack(alignment: .leading, spacing: 0) {
                    V3SkeletonPaper(layout: Self.papers[index % Self.papers.count])
                    V3SkeletonLine(fraction: [0.59, 0.51, 0.63, 0.55, 0.59][index % 5], height: 13).frame(height: 16).padding(.top, 14)
                    HStack(spacing: 6) {
                        V3Skeleton(width: 40, height: 20, radius: 5)
                        V3Skeleton(width: 40, height: 20, radius: 5)
                        Spacer(minLength: 0)
                        V3Skeleton(width: 44, height: 10)
                    }.frame(height: 20).padding(.top, 4)
                }
            }
        }
        .v3SkeletonFade(0.7)
        .accessibilityElement(children: .ignore).accessibilityLabel("正在加载简历模板…")
    }
}

/// 骨架里的简历纸面（稿 466:1507 / 466:1683）：白底细描边，上面用灰条示意姓名、联系方式和分节。
/// 稿按 204 宽画，实际按卡宽等比缩放。
struct V3SkeletonPaper: View {
    enum Layout { case plain, sidebar, photo }
    var layout: Layout = .plain
    private struct Bar { let x, y, w, h: CGFloat; var radius: CGFloat = 2 }
    private static func bars(_ layout: Layout) -> [Bar] {
        // 主栏：侧栏版式整体右移、按比例收窄
        let left: CGFloat = layout == .sidebar ? 78 : 18
        let narrow: CGFloat = layout == .sidebar ? 108.0 / 168 : 1
        let shift: CGFloat = layout == .photo ? 14 : 0
        var bars = [Bar(x: left, y: 24, w: 70.5 * narrow, h: 10, radius: 3), Bar(x: left, y: 42, w: 104 * narrow, h: 5)]
        let sections: [(CGFloat, [CGFloat])] = [(68, [168, 151, 124]), (123, [168, 124]), (169, [168, 151, 124]), (224, [168, 124])]
        for (top, lines) in sections {
            bars.append(Bar(x: left, y: top + shift, w: 44 * narrow, h: 6))
            for (index, width) in lines.enumerated() { bars.append(Bar(x: left, y: top + shift + 14 + CGFloat(index) * 9, w: width * narrow, h: 4)) }
        }
        switch layout {
        case .plain: break
        case .photo: bars.append(Bar(x: 150, y: 22, w: 34, h: 42, radius: 4))
        case .sidebar:
            bars.append(Bar(x: 17, y: 24, w: 30, h: 36, radius: 4))
            for y: CGFloat in [78, 130] { bars += [Bar(x: 12, y: y, w: 28, h: 4), Bar(x: 12, y: y + 12, w: 40, h: 4), Bar(x: 12, y: y + 24, w: 40, h: 4)] }
            bars += [Bar(x: 12, y: 182, w: 28, h: 4), Bar(x: 12, y: 194, w: 40, h: 4)]
        }
        return bars
    }
    var body: some View {
        GeometryReader { box in
            let k = box.size.width / 204
            ZStack(alignment: .topLeading) {
                if layout == .sidebar { Rectangle().fill(V3.field).frame(width: 64 * k) }
                ForEach(Array(Self.bars(layout).enumerated()), id: \.offset) { _, bar in
                    V3Skeleton(width: bar.w * k, height: bar.h * k, radius: bar.radius * k).offset(x: bar.x * k, y: bar.y * k)
                }
            }.frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
        }
        .aspectRatio(210.0 / 297, contentMode: .fit)
        .background(.white).clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(V3.cl))
    }
}

/// 投递看板骨架（稿 466:1859）：列宽、间距与真实看板相同，预留十列、超出裁掉；
/// 每列 #FAFAF8 圆角 12，列头是圆点 + 列名 + 数量，下面是与岗位卡同高的白卡（公司标、两行字、底部两道短条）。
struct V3SkeletonBoard: View {
    private static let counts = [2, 3, 1, 2, 2, 3, 2, 1, 2, 2]
    var label = "正在加载求职数据…"
    var body: some View {
        GeometryReader { box in
            HStack(alignment: .top, spacing: CareerBoardMetrics.gap) {
                ForEach(Array(Self.counts.enumerated()), id: \.offset) { column, count in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            V3Skeleton(width: 13, height: 13, radius: 6.5)
                            V3Skeleton(width: 42, height: 13)
                            Spacer(minLength: 0)
                            V3Skeleton(width: 10, height: 11)
                        }.frame(height: CareerBoardMetrics.heading).padding(.leading, 7).padding(.trailing, 15)
                        ForEach(0..<count, id: \.self) { row in card(column + row) }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 6)
                    .frame(width: CareerBoardMetrics.column, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
                    .background(V3.page, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading).clipped()
            .modifier(CareerBoardFade())
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
    }

    private func card(_ seed: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                V3Skeleton(width: 36, height: 36, radius: 8)
                VStack(alignment: .leading, spacing: 9) {
                    V3Skeleton(width: [92, 104, 80][seed % 3], height: 13)
                    V3Skeleton(width: [64, 56][seed % 2], height: 10)
                }.padding(.top, 3)
            }
            Spacer(minLength: 0)
            HStack { V3Skeleton(width: [78, 66][seed % 2], height: 10); Spacer(); V3Skeleton(width: 44, height: 10) }
        }
        .padding(15).frame(height: CareerBoardMetrics.card)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(V3.cl))
        .padding(.bottom, CareerBoardMetrics.cardGap)
    }
}

/// 日历骨架。周视图（稿 466:2035，日程页默认就是它）：星期与日期照常显示，全天行和时间格里放几块灰色日程；
/// 月视图：7 列 × 5 行格子，行高至少 88、平分剩余高度，每格左上一条日期占位。格线 #ECECEA。
struct V3SkeletonCalendar: View {
    var label = "正在加载日程…"
    var week = true
    /// 周视图的尺寸与真实日程页一致：时间刻度栏 55、每小时 64、网格顶部留 6。
    private static let gutter: CGFloat = 55, hour: CGFloat = 64, inset: CGFloat = 6, firstHour = 8
    private struct Block { let day: Int; let start, length: CGFloat; var lane = 0, lanes = 1 }
    private static let blocks = [
        Block(day: 0, start: 10, length: 1), Block(day: 1, start: 14, length: 0.5), Block(day: 2, start: 10, length: 1),
        Block(day: 3, start: 14, length: 1.5), Block(day: 3, start: 16, length: 1), Block(day: 4, start: 10, length: 1.5, lanes: 2),
        Block(day: 4, start: 10.5, length: 1, lane: 1, lanes: 2), Block(day: 5, start: 9.5, length: 2),
    ]
    var body: some View {
        Group { if week { weekGrid } else { monthGrid } }
            .accessibilityElement(children: .ignore).accessibilityLabel(label)
    }

    private var weekGrid: some View {
        let calendar = Beijing.calendar
        let start = ScheduleCalendar.weekStart(Date())
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.gutter, height: 1)
                ForEach(0..<7, id: \.self) { index in
                    let day = calendar.date(byAdding: .day, value: index, to: start) ?? start
                    let today = calendar.isDateInToday(day)
                    VStack(spacing: 0) {
                        Text(ScheduleInk.format(day, "EEE")).font(V3.sans(12, weight: today ? .medium : .regular)).foregroundStyle(today ? V3.txt : ScheduleInk.faint).frame(height: 18)
                        Text("\(calendar.component(.day, from: day))").font(.system(size: 14, weight: today ? .semibold : .medium).monospacedDigit())
                            .foregroundStyle(today ? .white : V3.txt).frame(width: 30, height: 30).background(today ? V3.blue : .clear, in: Circle()).padding(.top, 2)
                        Spacer(minLength: 0)
                    }.frame(maxWidth: .infinity).frame(height: 62)
                }
            }.overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
            HStack(spacing: 0) {
                Text("全天").font(V3.sans(12)).foregroundStyle(ScheduleInk.faint).frame(width: Self.gutter, alignment: .leading)
                GeometryReader { box in
                    let column = box.size.width / 7
                    block(width: column * 4 - 6, height: 24, bars: [0.4]).offset(x: column + 3, y: 4)
                }.frame(height: 32)
            }.overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
            GeometryReader { box in
                let column = (box.size.width - Self.gutter) / 7
                ZStack(alignment: .topLeading) {
                    ForEach(0..<Int(box.size.height / Self.hour) + 1, id: \.self) { index in
                        let y = Self.inset + CGFloat(index) * Self.hour
                        Rectangle().fill(V3.line).frame(width: box.size.width - Self.gutter, height: 1).offset(x: Self.gutter, y: y)
                        Text(String(format: "%02d:00", Self.firstHour + index)).font(V3.number(12, weight: .regular))
                            .foregroundStyle(ScheduleInk.faint).frame(height: 16).offset(y: y - 8)
                    }
                    ForEach(0..<7, id: \.self) { index in
                        Rectangle().fill(V3.line).frame(width: 1, height: box.size.height).offset(x: Self.gutter + CGFloat(index) * column)
                    }
                    ForEach(Array(Self.blocks.enumerated()), id: \.offset) { _, item in
                        let height = item.length * Self.hour - 4
                        block(width: column / CGFloat(item.lanes) - 6, height: height,
                              bars: Array([0.6, 0.78, 0.44].prefix(height < 40 ? 1 : 3)))
                            .offset(x: Self.gutter + (CGFloat(item.day) + CGFloat(item.lane) / CGFloat(item.lanes)) * column + 3,
                                    y: Self.inset + (item.start - CGFloat(Self.firstHour)) * Self.hour + 2)
                    }
                }.frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            }.clipped()
        }
    }

    /// 一块日程占位：浅灰底上几道短条。
    private func block(width: CGFloat, height: CGFloat, bars: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, fraction in V3Skeleton(width: max(0, width - 16) * fraction, height: 6, radius: 3) }
        }
        .padding(.horizontal, 8).padding(.vertical, height < 40 ? 9 : 10)
        .frame(width: max(0, width), height: max(0, height), alignment: .topLeading)
        .background(V3.field, in: RoundedRectangle(cornerRadius: 6))
    }

    private var monthGrid: some View {
        GeometryReader { box in
            let row = max(88, box.size.height / 5)
            VStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { line in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            VStack(alignment: .leading, spacing: 0) {
                                V3Skeleton(width: 16, height: 10)
                                if (line * 7 + column) % 5 == 1 { V3SkeletonLine(fraction: 0.8, height: 14, radius: 4).padding(.top, 10) }
                            }
                            .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .overlay(alignment: .trailing) { Rectangle().fill(V3.line).frame(width: 1) }
                            .overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
                        }
                    }.frame(height: row)
                }
            }
            .overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
            .overlay(alignment: .leading) { Rectangle().fill(V3.line).frame(width: 1) }
            .frame(width: box.size.width, height: box.size.height, alignment: .top).clipped()
        }
    }
}

/// 模拟面试首页骨架（Web `SkeletonMockHome`）：房间照常画出来，只有气泡和白板上的字换成灰条。
struct V3SkeletonMockHome: View {
    var label = "正在加载模拟面试…"
    @Environment(\.sketchScale) private var k
    // x、y、宽、高、圆角（画布坐标）
    private static let bars: [(Double, Double, Double, Double, Double)] = [
        (1037, 38, 106, 13, 4), (92, 128, 182, 12, 4), (92, 160, 370, 30, 6), (92, 206, 446, 30, 6), (92, 258, 140, 36, 18), (244, 258, 116, 36, 18), (376, 270, 151, 12, 4),
        (688, 183, 137, 11, 4), (688, 209, 154, 13, 4), (688, 237, 182, 13, 4), (688, 279, 105, 11, 4), (878, 279, 48, 11, 4),
        (827, 393, 84, 14, 4), (937, 393, 28, 14, 4), (991, 393, 56, 14, 4), (827, 647, 116, 32, 16),
    ] + zip([98.0, 84, 58, 126, 84], [82.0, 72, 72, 82, 72]).enumerated().flatMap { i, row in
        let y = RoomFigures.Row.at(i)
        return [(RoomFigures.Row.x, y, 14.0, 14.0, 3.0), (RoomFigures.Row.text, y, row.0, 13.0, 4.0), (RoomFigures.Row.right - row.1, y + 1, row.1, 11.0, 4.0)]
    }
    var body: some View {
        SketchCanvas {
            SketchLayer(RoomArt.askQuestion)
            SketchLayer(RoomArt.sayQuote)
            SketchLayer(RoomArt.tangle)
            ForEach(Array(Self.bars.enumerated()), id: \.offset) { _, bar in
                V3Skeleton(width: bar.2 * k, height: bar.3 * k, radius: bar.4 * k).sketchTop(bar.0, bar.1)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

/// 工作区首页骨架（Web `SkeletonHome`）：位置和日常首页一致，放在首页的画布里。
struct V3SkeletonHome: View {
    var label = "正在加载首页…"
    @Environment(\.sketchScale) private var k
    // x、y、宽、高、圆角（画布坐标）
    private typealias Bar = (Double, Double, Double, Double, Double)
    private static let bars: [Bar] = {
        // 当前情况两行、台历、现在要做的一件事；图谱中间的技术和三个分支；掌握情况
        var bars: [Bar] = [(56, 74, 236, 32, 6), (56, 120, 292, 32, 6), (60, 204, 92, 104, 10), (184, 206, 128, 15, 4), (184, 234, 138, 11, 4), (184, 266, 132, 36, 18),
                           (748, 130, 96, 96, 48), (769, 240, 54, 13, 4), (622, 128, 36, 38, 6), (618, 186, 44, 12, 4), (596, 207, 88, 10, 4),
                           (921, 84, 38, 38, 8), (919, 138, 42, 12, 4), (893, 159, 94, 10, 4), (914, 238, 40, 34, 8), (913, 295, 42, 12, 4), (888, 316, 92, 10, 4),
                           (56, 412, 112, 15, 4), (182, 414, 226, 11, 4)]
        let leaves: [(Double, Double, Double)] = [(548, 118, -50), (548, 180, -46), (1040, 84, 84), (1040, 140, 58), (1040, 228, 60), (1040, 284, 56)]
        for (x, y, w) in leaves { bars += [(x - 6, y - 6, 12, 12, 6), (w < 0 ? x - 11 + w : x + 11, y - 5, abs(w), 10, 4)] }
        for i in 0..<4 { let x = 57 + Double(i) * 84; bars += [(x, 444, 14, 14, 4), (x + 22, 446, 38, 11, 4)] }
        let stacks: [(Double, Double, Int)] = [(56, 40, 11), (172, 40, 11), (288, 40, 9), (404, 40, 10), (520, 40, 5), (636, 40, 6), (868, 48, 10)]
        for (x, size, count) in stacks {
            for i in 0..<count { bars.append((x + Double(i % 2) * (size + 3), HomeFigures.base - Double(i / 2 + 1) * (size + 3) + 1, size, size, 6)) }
            bars.append((x + size + 1.5 - 19, 789, 38, 12, 4))
        }
        // 优先练习
        bars += [(992, 538, 56, 14, 4), (992, 717, 116, 36, 18)]
        for (i, w) in [104.0, 84, 116, 92, 120].enumerated() { let y = 568 + Double(i) * 29; bars += [(992, y, 14, 14, 4), (1014, y + 2, w, 10, 4)] }
        return bars
    }()
    private static let lines = "M676 156L742 170M844 150L912 118M844 206L902 236M563 120L604 138M563 178L604 162M970 98L1022 86M970 114L1022 138M970 248L1022 230M970 262L1022 282M0 \(Int(HomeFigures.base) + 1)L\(Int(HomeFigures.stage.width)) \(Int(HomeFigures.base) + 1)"
    var body: some View {
        SketchCanvas {
            SVGPath.parse(Self.lines).applying(CGAffineTransform(scaleX: k, y: k)).stroke(SketchTone.rule.color, lineWidth: 1.5 * k)
            ForEach(Array(Self.bars.enumerated()), id: \.offset) { _, bar in V3Skeleton(width: bar.2 * k, height: bar.3 * k, radius: bar.4 * k).sketchTop(bar.0, bar.1) }
        }.accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

/// 小地方唯一的转圈（稿 461:861）：浅灰圆环上一段深色弧，一秒一圈；「减少动态效果」时静止。
struct V3Spinner: View {
    var size: CGFloat = 14
    /// 放在深色按钮上时传白色。
    var tint: Color = V3.sub
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let turn = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
            ZStack {
                Circle().stroke(tint.opacity(0.2), lineWidth: 1.5)
                Circle().trim(from: 0, to: 0.25).stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(turn * 360 - 90))
            }
        }
        .padding(0.75).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// 弹窗、面板、列表底部的等待：小转圈 + 一行灰字。
struct V3SpinnerLine: View {
    let label: String
    var body: some View {
        HStack(spacing: 8) {
            V3Spinner()
            Text(label).font(V3.sans(13)).foregroundStyle(V3.fnt)
        }.accessibilityElement(children: .combine)
    }
}

/// 面板里读正文时的占位（稿 466:4906 对话预览）：一个标题、几段长短不一的行，列表项带圆点。
struct V3SkeletonDocument: View {
    var label = "正在加载预览…"
    /// 上边距、占栏宽的比例、是否列表项
    private static let lines: [(CGFloat, CGFloat, Bool)] = [
        (0, 0.35, false), (23, 0.74, false), (29, 0.25, false), (23, 0.84, false), (13, 0.67, false), (32, 0.37, false),
        (23, 0.55, true), (22, 0.52, true), (22, 0.46, true), (32, 0.29, false), (23, 0.51, true), (22, 0.31, true),
    ]
    var body: some View {
        GeometryReader { box in
            let width = max(0, box.size.width - 40)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Self.lines.enumerated()), id: \.offset) { _, line in
                    HStack(spacing: 10) {
                        if line.2 { V3Skeleton(width: 8, height: 8, radius: 4) }
                        V3Skeleton(width: width * line.1, height: 10, radius: 5)
                    }.padding(.top, line.0)
                }
            }.padding(20).padding(.top, 16).frame(width: box.size.width, height: box.size.height, alignment: .topLeading).clipped()
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}
