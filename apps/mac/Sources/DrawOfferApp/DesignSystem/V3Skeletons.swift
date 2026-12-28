import SwiftUI

// 一级页面骨架（Web `v3/skeletons.tsx` / `skeletons.css`）：侧栏一级页面首次加载、还没有任何数据时，
// 按真实页面的版式画灰色占位块；页头里的静态文字和按钮照常显示，只有要等数据的地方画灰块。
// 二级页面（详情、报告、编辑器等）仍用 `V3Loading`（Web `PageLoader`）。占位块本身是 `V3Skeleton`（`.v3-sk`）。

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

/// 简历模板网格骨架（Web `SkeletonGrid`）：每张卡与真实模板卡同尺寸——A4 纸面（纸上几道细灰条示意姓名、联系方式与分节）
/// + 名称行（上 14）+ 标签行（上 4、高 20：两个标签 + 右侧使用次数）。纸面沿用 Mac 模板卡的白纸、圆角 10 与轻阴影。
struct V3SkeletonTemplateGrid: View {
    var count = 8
    var body: some View {
        PaperGrid {
            ForEach(0..<count, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 0) {
                    V3SkeletonTemplatePaper().shadow(color: .black.opacity(0.07), radius: 6, y: 2)
                    V3SkeletonLine(fraction: 0.58, height: 12, radius: 3).frame(height: 16).padding(.top, 14)
                    HStack(spacing: 6) {
                        V3Skeleton(width: 40, height: 22, radius: 5)
                        V3Skeleton(width: 40, height: 22, radius: 5)
                        Spacer(minLength: 0)
                        V3Skeleton(width: 44, height: 10, radius: 3)
                    }.frame(height: 20).padding(.top, 4)
                }
            }
        }
        .v3SkeletonFade(0.7)
        .accessibilityElement(children: .ignore).accessibilityLabel("正在加载简历模板…")
    }
}

/// 模板卡里的纸面（Web `SkeletonTemplatePaper`）：尺寸按卡宽百分比（cqw）缩放，纸上的灰条用 #F0F0EE。
private struct V3SkeletonTemplatePaper: View {
    private static let sections: [[CGFloat]] = [[84, 78, 64], [84, 72], [80, 84, 58], [84, 70]]
    private static let ink = Color(hex: 0xF0F0EE)
    var body: some View {
        GeometryReader { box in
            let q = box.size.width / 100
            VStack(alignment: .leading, spacing: 0) {
                V3Skeleton(width: 36 * q, height: 4.6 * q, radius: 2, color: Self.ink)
                V3Skeleton(width: 58 * q, height: 2.2 * q, radius: 2, color: Self.ink).padding(.top, 3.4 * q)
                ForEach(Array(Self.sections.enumerated()), id: \.offset) { _, lines in
                    VStack(alignment: .leading, spacing: 0) {
                        V3Skeleton(width: 22 * q, height: 2.8 * q, radius: 2, color: Self.ink)
                        ForEach(Array(lines.enumerated()), id: \.offset) { line, width in
                            V3Skeleton(width: width * q, height: 2 * q, radius: 2, color: Self.ink).padding(.top, (line > 0 ? 2.4 : 3.2) * q)
                        }
                    }.padding(.top, 8 * q)
                }
            }
            .padding(.top, 10 * q).padding(.horizontal, 9 * q)
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
        }
        .aspectRatio(210.0 / 297, contentMode: .fit)
        .background(.white).clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// 投递看板骨架（Web `SkeletonBoard`）：列宽、间距与真实看板相同，预留十列、超出裁掉；
/// 每列 #FAFAF8 圆角 10，列头一条 64×11，下面是与岗位卡同高的白卡。
struct V3SkeletonBoard: View {
    private static let counts = [3, 2, 2, 1, 2, 3, 2, 2, 1, 2]
    var label = "正在加载求职数据…"
    var body: some View {
        GeometryReader { box in
            HStack(alignment: .top, spacing: CareerBoardMetrics.gap) {
                ForEach(Array(Self.counts.enumerated()), id: \.offset) { _, count in
                    VStack(alignment: .leading, spacing: 0) {
                        V3Skeleton(width: 64, height: 11).padding(.top, 14).padding(.horizontal, 6).padding(.bottom, 15)
                        ForEach(0..<count, id: \.self) { _ in
                            V3Skeleton(height: CareerBoardMetrics.card, radius: 10, color: .white)
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(V3.line))
                                .padding(.bottom, 8)
                        }
                    }
                    .padding(.horizontal, 6).padding(.bottom, 6)
                    .frame(width: CareerBoardMetrics.column, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
                    .background(V3.page, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading).clipped()
            .modifier(CareerBoardFade())
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

/// 日历骨架（Web `SkeletonCalendar bar={false}`）：7 列 × 5 行格子，行高至少 88、平分剩余高度；
/// 每格左上一条日期占位，隔几格有一条日程占位；格线 #ECECEA。
struct V3SkeletonCalendar: View {
    var label = "正在加载日程…"
    var body: some View {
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
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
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

/// 列表行骨架（Web `SkeletonRows header={false}`）：1px #E4E4E0 圆角 14 的框，行高 56、左右 18；
/// 每行 32 方块 + 两行文字 + 两列短值，行间 #ECECEA 细线，越往下越淡。
struct V3SkeletonRows: View {
    var rows = 4
    var label = "正在加载…"
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                HStack(spacing: 14) {
                    V3Skeleton(width: 32, height: 32, radius: 8)
                    VStack(alignment: .leading, spacing: 0) {
                        V3SkeletonLine(fraction: (58 - CGFloat(index % 3) * 9) / 100, height: 13)
                        V3SkeletonLine(fraction: 0.32, height: 10).padding(.top, 7)
                    }.frame(maxWidth: .infinity)
                    V3Skeleton(width: 72, height: 11).frame(width: 96, alignment: .leading)
                    V3Skeleton(width: 56, height: 11).frame(width: 72, alignment: .leading)
                }
                .padding(.horizontal, 18).frame(height: 56)
                .overlay(alignment: .top) { if index > 0 { Rectangle().fill(V3.line).frame(height: 1) } }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(V3.cl))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .v3SkeletonFade(0.55)
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}
