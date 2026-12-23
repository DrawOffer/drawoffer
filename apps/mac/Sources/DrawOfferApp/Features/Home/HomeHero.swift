import DrawOfferCore
import SwiftUI

/// 「左边一段话 + 右边两张纸」：新用户首页、第一场之前的首页、模拟面试开始页共用。
/// 按内容区大小分两档排版（`HomeHeroLayout`），字不缩放。
struct HomeHero<Actions: View, Footer: View, Papers: View>: View {
    let greeting: String
    let title: String
    let intro: [String]
    /// 纸正在落位时文字先淡着
    var dimmed = false
    /// 按钮下面的一句提示（出错时），不挤动上面
    var notice: String? = nil
    @ViewBuilder let actions: (HomeHeroLayout) -> Actions
    @ViewBuilder let footer: () -> Footer
    @ViewBuilder let papers: (HomeHeroLayout) -> Papers

    var body: some View {
        GeometryReader { geometry in
            let layout = HomeHeroLayout(size: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.white
                papers(layout)
                text(layout).frame(width: layout.textWidth, height: geometry.size.height, alignment: .leading)
                    .offset(x: layout.textX, y: layout.textShift).opacity(dimmed ? 0.35 : 1)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }.clipped()
    }

    private func text(_ layout: HomeHeroLayout) -> some View {
        let gaps = layout.gaps
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                BrandMark().frame(width: layout.markSize, height: layout.markSize)
                Text(greeting).font(V3.sans(layout.greetingSize, weight: .medium)).foregroundStyle(V3.txt)
            }
            Text(title).font(V3.serif(layout.titleSize)).fontWeight(.semibold).foregroundStyle(V3.txt).lineLimit(1).fixedSize()
                .frame(height: layout.titleLine).padding(.top, gaps.title)
            Text(intro.joined(separator: "\n")).font(V3.sans(15)).foregroundStyle(V3.sub).lineHeight(15, 26)
                .fixedSize(horizontal: false, vertical: true).padding(.top, gaps.intro)
            HStack(spacing: 24) { actions(layout) }.frame(height: layout.buttonHeight).padding(.top, gaps.buttons)
            if Footer.self != EmptyView.self { footer().padding(.top, gaps.footer) }
        }
        .overlay(alignment: .bottomLeading) {
            if let notice { Text(notice).font(V3.sans(13)).foregroundStyle(V3.sub).fixedSize().offset(y: 34) }
        }
    }
}

extension HomeHero where Footer == EmptyView {
    init(greeting: String, title: String, intro: [String], notice: String? = nil,
         @ViewBuilder actions: @escaping (HomeHeroLayout) -> Actions, @ViewBuilder papers: @escaping (HomeHeroLayout) -> Papers) {
        self.init(greeting: greeting, title: title, intro: intro, notice: notice, actions: actions, footer: { EmptyView() }, papers: papers)
    }
}

/// 首页那几张纸共用的底色和边。
enum HomePaper {
    static let fill = Color(hex: 0xFCFBF8), edge = Color(hex: 0xE7E5DE), rule = Color(hex: 0xEFEEE9)
}

/// 纸下面那行提示。
struct HomePaperHint: View {
    let text: String
    let layout: HomeHeroLayout
    var body: some View {
        Text(text).font(V3.sans(13)).foregroundStyle(V3.fnt).fixedSize().position(x: layout.paperCenterX, y: layout.hintY).allowsHitTesting(false)
    }
}

/// 后面那张纸（顺时针 6°）：真实简历，或一张空白简历的骨架。
struct HomeBackPaper<Content: View>: View {
    let layout: HomeHeroLayout
    /// 刚从编辑器落回来：先摆正放在中间
    var arriving = false
    @ViewBuilder let content: Content
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        content.frame(width: layout.backPaper.width, height: layout.backPaper.height)
            .clipShape(shape).overlay(shape.strokeBorder(HomePaper.edge))
            .shadow(color: .black.opacity(0.09), radius: 24, y: 18)
            .rotationEffect(.degrees(arriving ? 0 : 6), anchor: .topLeading)
            .offset(x: layout.back.x - (arriving ? 210 * layout.paperScale : 0), y: layout.back.y - (arriving ? 90 * layout.paperScale : 0))
    }
}

/// 前面那张可点的纸（逆时针 3°）：悬停时抬起一点。
struct HomeFrontPaper<Label: View>: View {
    let layout: HomeHeroLayout
    let action: () -> Void
    @ViewBuilder let label: Label
    var body: some View {
        Button(action: action) { label }.buttonStyle(HomeFrontPaperStyle(layout: layout))
            .rotationEffect(.degrees(-3), anchor: .topLeading)
            .offset(x: layout.front.x, y: layout.front.y)
    }
}

private struct HomeFrontPaperStyle: ButtonStyle {
    let layout: HomeHeroLayout
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        HoverRegion { hovering in
            configuration.label
                .frame(width: layout.paper.width, height: layout.paper.height)
                .background(HomePaper.fill)
                .clipShape(shape).overlay(shape.strokeBorder(HomePaper.edge))
                .shadow(color: .black.opacity(hovering ? 0.12 : 0.09), radius: hovering ? 28 : 24, y: hovering ? 22 : 18)
                .offset(y: hovering ? -2 : 0)
                .contentShape(shape)
                .animation(.easeOut(duration: 0.16), value: hovering)
        }
    }
}

/// 面试纸：第 1 题、声波、一句状态，下面是第 2、3 题，最底下一行是这场的概况。
/// 从上往下排，题目长了往下推；放不下时先去掉第 3 题，再收短题目，不会叠在一起。
struct HomeInterviewPaper: View {
    let layout: HomeHeroLayout
    let first: (label: String, text: String)
    /// 答过的内容；没答时是 nil，显示 `cue`
    var answer: String? = nil
    let cue: String
    let second: (label: String, text: String)
    var secondMuted = false
    var third: String? = nil
    let status: String

    var body: some View {
        let large = layout.large, inset: CGFloat = large ? 32 : 26
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .vertical) {
                questions(third: third, lines: (4, 2))
                questions(third: nil, lines: (4, 2))
                questions(third: nil, lines: (3, 1))
                questions(third: nil, lines: (2, 1))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
            Text(status).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 16).padding(.top, 12)
        }
        .padding(.horizontal, inset).padding(.top, large ? 34 : 26).padding(.bottom, large ? 30 : 24)
        .frame(width: layout.paper.width, height: layout.paper.height, alignment: .topLeading)
    }

    private func questions(third: String?, lines: (Int, Int)) -> some View {
        let large = layout.large
        return VStack(alignment: .leading, spacing: 0) {
            label(first.label)
            Text(first.text).font(V3.serif(large ? 21 : 18)).fontWeight(.semibold).foregroundStyle(V3.txt).lineLimit(lines.0)
                .lineHeight(large ? 21 : 18, large ? 31 : 27, .serif).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            HomeWave(live: answer != nil).padding(.top, large ? 18 : 14)
            VStack(alignment: .leading, spacing: 0) {
                if let answer {
                    label("你答")
                    Text(answer).font(V3.sans(13)).foregroundStyle(V3.txt).lineLimit(2).lineHeight(13, 19).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                } else { label(cue) }
            }.padding(.top, large ? 18 : 12)
            Rectangle().fill(HomePaper.rule).frame(height: 1).padding(.top, large ? 24 : 16)
            label(second.label).padding(.top, large ? 22 : 16)
            Text(second.text).font(V3.serif(15)).fontWeight(.semibold).foregroundStyle(secondMuted ? V3.fnt : V3.sub).lineLimit(lines.1)
                .lineHeight(15, 23, .serif).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if let third { label(third).padding(.top, large ? 16 : 14) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 16)
    }
}

/// 面试纸上的声波：竖条撑满纸宽，答过后变蓝。
private struct HomeWave: View {
    let live: Bool
    var body: some View {
        Canvas { context, size in
            let count = Int(size.width / 5.3), step = (size.width - 2.2) / CGFloat(max(1, count - 1))
            for index in 0..<count {
                let envelope = sin(Double.pi * Double(index) / Double(max(1, count - 1)))
                let height = max(2, 26 * envelope * (0.45 + 0.55 * abs(sin(Double(index) * 0.9 + 1.3) * cos(Double(index) * 0.7))))
                context.fill(Path(roundedRect: CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: 2.2, height: height), cornerRadius: 1.1),
                             with: .color(live ? V3.blue : Color(hex: 0xCCC9C2)))
            }
        }.frame(height: 28).accessibilityHidden(true)
    }
}
