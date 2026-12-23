import DrawOfferCore
import SwiftUI

/// 日常首页（Figma 02A1 · 01.06 起，Web `assistant/home/DigestHome.tsx` + `digestHome.css`）。
/// 左栏：开场句、当前优先补强的一个知识点（唯一的墨黑按钮）、后续待加强的小纸片、下一场面试可能考察；
/// 右栏：知识图谱、知识点掌握情况前几行；右上角是小绘。画什么、排第几都由后端 `digest` 给出，这里只画和跳转。
struct DigestHomeView: View {
    let graph: HomeGraph
    let digest: HomeDigest
    /// 带着知识点进模拟面试设置；nil 是普通新建
    let practice: (PracticeFocus?) -> Void
    let addJob: () -> Void
    /// 进知识图谱：先打开的技术或知识点，nil 是总览
    let openGraph: (String?) -> Void
    /// 点小绘：有话时带上那句话
    let talk: (HomeNudge?) -> Void

    @Environment(XiaohuiFlight.self) private var flight
    @State private var tip = DigestTip()
    /// 开场句的实际宽度：小绘的气泡放在它右边，放不下时改到花的下面，不盖住标题
    @State private var greetingWidth: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let layout = HomeDigestLayout(width: geometry.size.width)
            ScrollView {
                page(layout).padding(.horizontal, layout.gutter).padding(.top, layout.top).padding(.bottom, layout.bottom)
                    .overlay(alignment: .topTrailing) {
                        // 花和开场两行竖向居中：52 + 64 / 2 - 20
                        XiaohuiSpot(given: graph.nudge, pending: graph.nudgePending, room: layout.body - 40 - greetingWidth - 16, talk: talk).padding(.top, layout.top + 12).padding(.trailing, layout.gutter)
                    }
                    .overlay(alignment: .topLeading) { DigestTipLayer(tip: tip) }
                    .coordinateSpace(.named(DigestTip.space))
            }
            // 点小绘进入对话：首页以她为中心略缩小、变模糊、淡出
            .modifier(HomeLeaving(leaving: flight.leaving, anchor: UnitPoint(x: (geometry.size.width - layout.gutter - 20) / max(1, geometry.size.width),
                                                                             y: (layout.top + 32) / max(1, geometry.size.height))))
        }
        .background(.white)
    }

    private func page(_ layout: HomeDigestLayout) -> some View {
        let greeting = HomeDigestText.greeting(digest)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(Self.trimmed(greeting, size: 26)).font(V3.serif(26)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 38)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { greetingWidth = $0 }
                    .padding(.leading, HomeDigestText.quoted(greeting) ? -13 : 0).padding(.trailing, 64)
                    .accessibilityAddTraits(.isHeader)
                if let basis = HomeDigestText.basis(digest.basis) { Text(basis).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 18) }
            }
            grid(layout).padding(.top, 18)
        }.frame(width: layout.body, alignment: .leading)
    }

    /// “，「”连在一起时浏览器会把逗号后半个字的空白收掉（`text-spacing-trim`），系统排版不收，这里照着收。
    private static func trimmed(_ text: String, size: CGFloat) -> AttributedString {
        var out = AttributedString(text)
        if let pair = out.range(of: "，「") { out[pair.lowerBound..<out.characters.index(after: pair.lowerBound)].kern = -size / 2 }
        return out
    }

    @ViewBuilder private func grid(_ layout: HomeDigestLayout) -> some View {
        if layout.single {
            VStack(alignment: .leading, spacing: HomeDigestLayout.gap) { left(layout); knowledge(layout); likely; mastery }
        } else {
            VStack(alignment: .leading, spacing: HomeDigestLayout.gap) {
                // 左栏和右边图谱同高，纸片占满剩下的高度
                HStack(alignment: .top, spacing: HomeDigestLayout.gap) {
                    left(layout).frame(width: layout.left).frame(maxHeight: .infinity, alignment: .top)
                    knowledge(layout).frame(width: layout.right)
                }.fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: HomeDigestLayout.gap) { likely.frame(width: layout.left); mastery.frame(width: layout.right) }
            }
        }
    }

    private func left(_ layout: HomeDigestLayout) -> some View {
        // 主卡和纸片一起选插画，同屏不重复；没有主卡时纸片从第一个开始选
        let doodles = HomeDoodle.pick(((digest.focus.map { [$0] } ?? []) + digest.next).map { ($0.name, $0.tech) })
        return VStack(alignment: .leading, spacing: 0) {
            DigestFocusCard(digest: digest, doodle: digest.focus == nil ? nil : doodles.first, practice: practice)
            if !digest.next.isEmpty {
                DigestNextCards(cards: digest.next, doodles: Array(doodles.suffix(digest.next.count)), columns: layout.cardColumns, stretch: !layout.single, practice: practice)
                    .padding(.top, 37)
            }
        }
    }

    private func knowledge(_ layout: HomeDigestLayout) -> some View { DigestGraphSection(digest: digest, height: layout.graphHeight, open: openGraph) }
    private var likely: some View { DigestLikelySection(likely: digest.likely, practice: practice, addJob: addJob) }
    private var mastery: some View { DigestMasterySection(rows: digest.mastery.rows, tip: tip, open: openGraph) }
}

/// 接口没有 `digest`（记忆未开启、还没读到）：同 Web 图谱的空状态 `.hm-pending`。
struct HomePendingView: View {
    let start: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Text("图谱里还没有内容").font(V3.serif(26)).foregroundStyle(V3.txt).frame(height: 36)
            Text("简历里的经历和技术、练过的面试，都会画在这里。").font(V3.sans(14)).foregroundStyle(V3.sub).frame(height: 22)
            Button("练一场模拟面试", action: start).buttonStyle(HomePillStyle(height: 42, font: 14, leading: 22, trailing: 22)).padding(.top, 12)
        }
        .padding(.bottom, 64).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
    }
}

// MARK: 区块标题

/// 区块标题前的 16 号线性图标（Web `DigestHome.tsx` ICONS，圆弧改写成曲线）。
enum DigestIcon {
    case trend, grid, mic, graph

    fileprivate var line: String {
        switch self {
        case .trend: "M2 11L6 7L9 10L14 5M10 5H14V9"
        case .grid: "M2.5 2.5H13.5V13.5H2.5ZM2.5 6.5H13.5M6.5 6.5V13.5"
        case .mic: "M8 2C9.105 2 10 2.895 10 4V8C10 9.105 9.105 10 8 10C6.895 10 6 9.105 6 8V4C6 2.895 6.895 2 8 2ZM4 8C4 10.209 5.791 12 8 12C10.209 12 12 10.209 12 8M8 12V14"
        case .graph: "M5.6 7.2L10.4 4.8M5.6 8.8L10.4 11.2"
        }
    }
    fileprivate var dots: [CGPoint] { self == .graph ? [CGPoint(x: 5.75, y: 8), CGPoint(x: 13.75, y: 4), CGPoint(x: 13.75, y: 12)] : [] }
}

private struct DigestIconShape: Shape {
    let icon: DigestIcon
    func path(in rect: CGRect) -> Path {
        var path = SVGPath.parse(icon.line)
        for dot in icon.dots { path.addEllipse(in: CGRect(x: dot.x - 1.75, y: dot.y - 1.75, width: 3.5, height: 3.5)) }
        return path
    }
}

struct DigestHeading: View {
    let icon: DigestIcon
    let title: String
    var serif = false
    var body: some View {
        HStack(spacing: 8) {
            DigestIconShape(icon: icon).stroke(V3.sub, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)).frame(width: 16, height: 16)
            Text(title).font(serif ? V3.serif(20) : V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).frame(height: serif ? 28 : 24)
                // 苹方比 Web 用的思源黑体字面高 1，往下补齐
                .offset(y: serif ? 0 : 1)
        }.fixedSize().accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

/// 一句灰字说明（Web `.hd-empty`）。
struct DigestEmpty: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(V3.sans(12)).foregroundStyle(V3.fnt).digestLines(12, 18).padding(.top, 10)
    }
}

/// 首页的状态色（Figma 变量 掌握/*），和全站的红绿不同。
extension HomeMastery {
    var tint: Color {
        switch self {
        case .held: Color(hex: 0x2F6B4A)
        case .partial: Color(hex: 0xD9A23A)
        case .weak: Color(hex: 0xB5462F)
        case .none, .unknown: Color(hex: 0x8A8A83)
        }
    }
}

struct DigestDot: View {
    let status: HomeMastery
    var body: some View { RoundedRectangle(cornerRadius: 2, style: .circular).fill(status.tint).frame(width: 8, height: 8).accessibilityHidden(true) }
}

extension View {
    /// 可能折行的正文：按 CSS 行高补行距。系统字体这几档的自然行高是整点（12→15、13→16、14→17），按 1.2 倍估会每行多出零点几。
    func digestLines(_ size: CGFloat, _ height: CGFloat) -> some View {
        let extra = height - (size + 3)
        return lineSpacing(extra).fixedSize(horizontal: false, vertical: true).padding(.vertical, extra / 2)
    }
}

// MARK: 纸张与按钮

enum DigestPaper {
    static let fill = Color(hex: 0xFCFBF8)
    /// 主卡、纸片同一种纸：CSS `drop-shadow` 的模糊值就是标准差，和 SwiftUI 的 radius 一致
    static func sheet(tilt: Double = 0) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .circular).fill(fill)
            .shadow(color: .black.opacity(0.04), radius: 1.5, y: 1).shadow(color: .black.opacity(0.09), radius: 24, y: 18)
            .rotationEffect(.degrees(tilt))
    }
}

/// 墨黑胶囊（全页唯一）：高 34、左右 16、14 中粗。
struct DigestDarkButton: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(14, weight: .medium)).foregroundStyle(.white).lineLimit(1).fixedSize()
            .padding(.horizontal, 16).frame(height: 34)
            .background(hovering || configuration.isPressed ? Color(hex: 0x2F2F2C) : V3.txt, in: Capsule(style: .circular)).contentShape(Capsule(style: .circular))
            .onHover { hovering = $0 }
    }
}

/// 描边胶囊：高 30、左右 15（含 1 描边）、12 中粗。
struct DigestLineButton: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(12, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).fixedSize()
            .padding(.horizontal, 15).frame(height: 30)
            .background(hovering || configuration.isPressed ? V3.field : .clear, in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(V3.line)).contentShape(Capsule(style: .circular))
            .onHover { hovering = $0 }
    }
}

/// 文字按钮：悬停加下划线或变深。
struct DigestTextButton: ButtonStyle {
    var size: CGFloat = 12
    var weight: Font.Weight = .regular
    var color: Color = V3.fnt
    var hover: Color? = nil
    var underline = false
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(V3.sans(size, weight: weight)).foregroundStyle(hovering ? hover ?? color : color)
            .underline(underline && hovering).lineLimit(1).contentShape(Rectangle()).onHover { hovering = $0 }
    }
}
