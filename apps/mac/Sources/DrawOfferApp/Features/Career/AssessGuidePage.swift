import DrawOfferCore
import SwiftUI

/// 测评经验介绍（Web `guide/AssessGuidePage.tsx` + `assessGuide.css`）：行测五类例题、性格测试、心理测评和作答前准备；内容固定，不读接口。
struct AssessGuidePage: View {
    let meta: String
    /// 现在可以作答时的主按钮
    let action: (label: String, run: () -> Void)?
    let back: () -> Void

    private static let space = "assessGuide"
    @State private var scroll = GuideScroll()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let stacked = geometry.size.width <= 980
            ScrollViewReader { proxy in
                V3Page(top: 40, bottom: 39) {
                    VStack(alignment: .leading, spacing: 0) {
                        WEBackRow(back: back)
                        WEHead(lead: "测评", mark: "经验介绍", meta: meta, action: action) {
                            CareerArt("guide-head", width: 176, height: 139).padding(.top, 20)
                        }.zIndex(1)
                        WESheet(stacked: stacked) {
                            GuideNav(scroll: scroll) { go($0, proxy) }
                                .background { if !stacked { navTracker } }
                        } main: {
                            main(viewport: geometry.size.height, stacked: stacked)
                        }
                    }
                }
                .coordinateSpace(name: Self.space)
                .onChange(of: stacked) { _, now in if now { scroll.navOffset = 0 } }
            }
        }
        .background(.white).foregroundStyle(V3.txt)
    }

    /// 目录跟着往下走（`.ag-nav` 的 sticky）：量它没偏移时的位置。顶行有渐隐，停在 60。
    private var navTracker: some View {
        GuideTracker(space: Self.space) { scroll.navOffset = max(0, 60 - $0.minY) }
    }

    private func go(_ key: String, _ proxy: ScrollViewProxy) {
        scroll.current = key
        if reduceMotion { proxy.scrollTo(key, anchor: .top) }
        else { withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(key, anchor: .top) } }
    }

    private func main(viewport: CGFloat, stacked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            aptitude(viewport)
            part("personality", viewport) { personality }
            part("mind", viewport) { mind }
            part("ready", viewport) { ready }
        }
        .padding(EdgeInsets(top: 35, leading: stacked ? 43 : 44, bottom: 46, trailing: 43))
    }

    /// 记下一节的位置；点目录时停在它上方 60 处。
    private func tracked<Content: View>(_ key: String, _ viewport: CGFloat, _ content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { GuideTracker(space: Self.space) { scroll.report(key, $0, viewport: viewport) } }
            .overlay(alignment: .top) { Color.clear.frame(height: 1).alignmentGuide(.top) { _ in 60 }.id(key).allowsHitTesting(false) }
    }

    /// 后三节：上面一道细线。
    private func part<Content: View>(_ key: String, _ viewport: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        let body = VStack(alignment: .leading, spacing: 0) {
            title(GuideNav.partName(key))
            content()
        }
        .padding(.top, 35)
        .overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
        return tracked(key, viewport, body).padding(.top, 40)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(V3.serif(24)).frame(height: 32).accessibilityAddTraits(.isHeader)
    }

    private func intro(_ text: String) -> some View {
        Text(text).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
    }

    // MARK: 行测

    private func aptitude(_ viewport: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title("行测")
            intro("行测考的是速度，题目往往做不完，平均每题只有一分钟左右。先做有把握的题，一分钟没有思路就先选一个答案往下走。有些测评不能返回上一题，开始前先看清作答说明。")
            ForEach(Array(GuideExample.all.enumerated()), id: \.element.id) { index, item in
                tracked(item.id, viewport, GuideExampleView(item: item, index: index)).padding(.top, 36)
            }
        }
    }

    // MARK: 性格测试、心理测评、作答前准备

    private var personality: some View {
        VStack(alignment: .leading, spacing: 0) {
            intro("性格测试没有标准答案，了解的是你平时怎样做事，按第一反应作答即可。相近的问题会换一种说法再次出现，前后回答差别过大，结果可能无效。")
            pair { scale("我习惯提前做好计划") } right: { scale("出发之前，我会先列好清单") }.padding(.top, 24)
        }
    }

    private var mind: some View {
        intro("心理测评关注近期的情绪、睡眠和压力，常见的问法是“最近两周是否经常感到疲惫”。按实际情况填写，不需要提前准备。如果当天状态不好，可以在截止之前换一个时间作答。")
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 22) {
            pair { need("电脑和稳定的网络", "提前确认测评页面可以打开") } right: { need("草稿纸和笔", "计算和画图时使用") }
            pair { need("摄像头", "部分测评需要全程开启") } right: { need("完整的作答时间", "开始后通常不能暂停") }
        }.padding(.top, 16)
    }

    /// 两列各最宽 290，分靠两边。
    private func pair<Left: View, Right: View>(@ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right) -> some View {
        HStack(alignment: .top, spacing: 0) {
            left().frame(maxWidth: 290, alignment: .leading).layoutPriority(1)
            Spacer(minLength: 24)
            right().frame(maxWidth: 290, alignment: .leading).layoutPriority(1)
        }
    }

    private func scale(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).font(V3.serif(20)).lineHeight(20, 28, .serif).fixedSize(horizontal: false, vertical: true)
            if let image = BundledImage.named("ex-scale", "svg", in: "Career/Sheet") {
                Image(nsImage: image).resizable().aspectRatio(290 / 40, contentMode: .fit).padding(.top, 8).accessibilityHidden(true)
            }
            HStack { Text("非常不符合"); Spacer(minLength: 0); Text("非常符合") }
                .font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18).padding(.top, 4)
        }
    }

    private func need(_ name: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(V3.sans(14, weight: .medium)).frame(minHeight: 22)
            Text(note).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(minHeight: 18)
        }.accessibilityElement(children: .combine)
    }
}

/// 滚动时变得很频繁的两个量，只让目录重画。
@MainActor @Observable private final class GuideScroll {
    var current = "shape"
    var navOffset: CGFloat = 0
    @ObservationIgnored private var frames: [String: CGRect] = [:]

    /// 目录标出正在看的一节：按页面顺序，第一个落在视口 8%–40% 这条带里的小节。
    func report(_ key: String, _ frame: CGRect, viewport: CGFloat) {
        frames[key] = frame
        let top = viewport * 0.08, bottom = viewport * 0.4
        let order = GuideExample.all.map(\.id) + GuideNav.parts
        let first = order.first { id in frames[id].map { $0.maxY > top && $0.minY < bottom } ?? false }
        if let first, first != current { current = first }
    }
}

private struct GuideTracker: View {
    let space: String
    let change: (CGRect) -> Void
    var body: some View {
        GeometryReader { geometry in
            Color.clear.onChange(of: geometry.frame(in: .named(space)), initial: true) { _, frame in change(frame) }
        }
    }
}

private struct GuideNav: View {
    static let parts = ["personality", "mind", "ready"]
    static func partName(_ key: String) -> String {
        switch key { case "personality": "性格测试"; case "mind": "心理测评"; default: "作答前准备" }
    }
    let scroll: GuideScroll
    let go: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("行测").font(V3.sans(16, weight: .medium)).frame(height: 24)
            VStack(spacing: 0) {
                ForEach(GuideExample.all) { item in
                    WEListRow(title: item.name, on: scroll.current == item.id) { go(item.id) }
                }
            }.padding(.top, 13)
            Rectangle().fill(V3.line).frame(height: 1).padding(.top, 20)
            VStack(spacing: 0) {
                ForEach(Self.parts, id: \.self) { key in
                    WEListRow(title: Self.partName(key), on: scroll.current == key, large: true) { go(key) }
                }
            }.padding(.top, 16)
        }
        .offset(y: scroll.navOffset)
        .accessibilityElement(children: .contain).accessibilityLabel("目录")
    }
}

/// 行测五类题各一道例题。
private struct GuideExample: Identifiable, Sendable {
    let id, name, question: String
    var options: [String] = []
    let right: Int
    var stacked = false
    let explanation: String

    static let all: [GuideExample] = [
        GuideExample(id: "shape", name: "图形推理", question: "问号处应该是哪个图形？", right: 1,
                     explanation: "橙色方块每次沿顺时针移动一个角，前三格依次在左上、右上、右下，下一格在左下，选 B。这类题先看位置，再看数量和对称。"),
        GuideExample(id: "number", name: "数量关系", question: "按规律填出下一个数。", options: ["28", "30", "32", "34"], right: 1,
                     explanation: "相邻两个数依次相差 4、6、8，差值每次加 2，所以下一个差是 10，20 加 10 等于 30。看不出规律时，先把相邻两个数的差写在草稿纸上。"),
        GuideExample(id: "data", name: "资料分析", question: "某市 2026 年的新能源汽车销量比上一年增长了多少？单位：万辆。", options: ["15%", "20%", "25%", "30%"], right: 2,
                     explanation: "题目只比较 2026 年和 2025 年，用 30 减 24，再除以 24，等于 25%。先读题再找数据，其他年份不用逐个看。"),
        GuideExample(id: "verbal", name: "言语理解", question: "他不仅文章写得好，____讲得也很清楚。", options: ["而且", "但是", "因此", "或者"], right: 0,
                     explanation: "“不仅”和“而且”搭配，表示后一句更进一层。先找关联词，再判断两句话之间是递进、转折还是因果。"),
        GuideExample(id: "logic", name: "逻辑判断", question: "所有参加培训的人都通过了考试，小林没有通过考试。由此可以推出哪一项？",
                     options: ["小林参加了培训", "没有参加培训的人都没有通过考试", "小林没有参加培训", "通过考试的人都参加了培训"], right: 2, stacked: true,
                     explanation: "参加培训就一定通过考试，反过来，没有通过考试就一定没有参加培训。其余三项都无法从题目推出。"),
    ]
}

private struct GuideExampleView: View {
    let item: GuideExample
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.name).font(V3.sans(16, weight: .medium)).frame(height: 24).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 16) {
                row("例题") {
                    VStack(alignment: .leading, spacing: 0) {
                        question
                        figure
                        if !item.options.isEmpty { options.padding(.top, 14).padding(.leading, -2) }
                    }
                }
                row("解析") { text(item.explanation, V3.sub) }
            }.padding(.top, 14)
        }
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(width: 64, height: 22, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func text(_ value: String, _ color: Color) -> some View {
        Text(value).font(V3.sans(14)).foregroundStyle(color).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var question: some View {
        if item.id == "verbal" {
            // 空格处画一笔（`.ag-gap`）
            HStack(spacing: 3) {
                text("他不仅文章写得好，", V3.txt)
                WEPickLine().frame(width: 64)
                text("讲得也很清楚。", V3.txt)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(item.question)
        } else {
            text(item.question, V3.txt)
        }
    }

    @ViewBuilder private var figure: some View {
        switch item.id {
        case "shape":
            CareerArt("guide-shape", width: 300, height: 64).padding(.top, 12).padding(.leading, -4)
            GuideFigure(art: "guide-shape-options", width: 420, height: 60,
                        words: ["A", "B", "C", "D"].enumerated().map { GuideWord(x: 12 + Double($0.offset) * 104, y: 34, text: $0.element) })
                .padding(.top, 8).padding(.leading, -8)
        case "number":
            GuideFigure(art: "guide-number", width: 330, height: 70, top: 16, artHeight: 28, words: GuideWord.numbers, label: "2, 6, 12, 20, ?")
                .padding(.top, 12).padding(.leading, -8)
        case "data":
            GuideFigure(art: "guide-chart", width: 320, height: 140, top: 8, artHeight: 114, words: GuideWord.chart,
                        label: "2022: 12, 2023: 18, 2024: 15, 2025: 24, 2026: 30")
                .padding(.top, 12)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var options: some View {
        if item.stacked {
            VStack(alignment: .leading, spacing: 10) { ForEach(item.options.indices, id: \.self) { option($0) } }
        } else {
            FlowLayout(spacing: 0, lineSpacing: 10) { ForEach(item.options.indices, id: \.self) { option($0) } }
        }
    }

    private func option(_ at: Int) -> some View {
        HStack(spacing: 6) {
            WrittenPickMark(multiple: false, picked: false, seed: index * 9 + at + 1, verdict: at == item.right ? true : nil)
            Text(item.options[at]).font(V3.sans(14)).fixedSize()
        }
        .padding(.trailing, 16).frame(minWidth: 104, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(item.options[at] + (at == item.right ? "，正确答案" : ""))
    }
}

private struct GuideWord: Sendable {
    enum Tone { case normal, quiet, small, number }
    let x, y: Double
    let text: String
    var tone: Tone = .normal

    static let numbers: [GuideWord] = ["+4", "+6", "+8", "+10"].enumerated().map { GuideWord(x: 58 + Double($0.offset) * 72, y: 10, text: $0.element, tone: .quiet) }
        + ["2", "6", "12", "20", "?"].enumerated().map { GuideWord(x: 22 + Double($0.offset) * 72, y: 56, text: $0.element, tone: .number) }
    static let chart: [GuideWord] = {
        let bars: [(value: Int, y: Double)] = [(12, 66), (18, 47), (15, 57), (24, 29), (30, 10)]
        var words: [GuideWord] = []
        for (index, bar) in bars.enumerated() {
            let tone: Tone = index < 3 ? .quiet : .small
            let x = 31 + Double(index) * 62
            words.append(GuideWord(x: x, y: bar.y, text: "\(bar.value)", tone: tone))
            words.append(GuideWord(x: x, y: 131, text: "\(2022 + index)", tone: tone))
        }
        return words
    }()
}

/// 手绘图上的字由页面来写；坐标是字的中心。
private struct GuideFigure: View {
    let art: String
    let width, height: CGFloat
    var top: CGFloat = 0
    var artHeight: CGFloat? = nil
    let words: [GuideWord]
    var label: String? = nil

    var body: some View {
        ZStack(alignment: .topLeading) {
            CareerArt(art, width: width, height: artHeight ?? height).offset(y: top)
            ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                Text(verbatim: word.text).font(font(word.tone))
                    .foregroundStyle(word.tone == .quiet ? V3.fnt : V3.txt).fixedSize()
                    .position(x: word.x, y: word.y)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .accessibilityElement(children: .ignore).accessibilityLabel(label ?? "").accessibilityHidden(label == nil)
    }

    private func font(_ tone: GuideWord.Tone) -> Font {
        switch tone {
        case .normal: V3.sans(14)
        case .quiet, .small: V3.sans(12)
        case .number: V3.serif(20)
        }
    }
}
