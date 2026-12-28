import Foundation
import DrawOfferCore
import AppKit
import SwiftUI

/// 面试中全屏画面的共用部件（Figma 09 · 03 开始前 / 05 面试中 / 06 文字面试 / 07 结束；Web `v2/SessionChrome.tsx`）：
/// 顶行、大字题目、底部一行（这场要练的、这段回答）。面试中只露当前这一题和当前说话的一方。

/// 场次画面的外框：没有侧栏，白底铺满；按窗口实际大小等比缩放（`MockSessionLayout`），顶栏不缩放。
struct MockSessionFrame<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { geometry in
            let layout = MockSessionLayout(window: geometry.size)
            ZStack(alignment: .topLeading) { content() }
                .frame(width: layout.width, height: layout.height, alignment: .topLeading)
                .environment(\.mockLayout, layout).environment(\.sketchScale, layout.k)
                .offset(x: MockSessionLayout.inset, y: MockSessionLayout.inset)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .background(.white)
    }
}

/// 画面里的按钮（Web `Pill`）：36 高的胶囊，跟着画面缩放。
extension ButtonStyle where Self == SketchButton {
    static func mock(_ dark: Bool = true) -> SketchButton { SketchButton(dark: dark, height: .lg, minWidth: 0, least: 11) }
}

enum MockSessionText {
    static func who(_ detail: JSONValue) -> String {
        [detail.text("company_name").nonEmptyValue, detail.text("stage_label").nonEmptyValue].compactMap { $0 }.joined(separator: " · ").nonEmptyValue ?? detail.text("resume_title").nonEmptyValue ?? "通用 HR 面"
    }

    private static let source = ["resume": "来自你的简历", "job": "来自岗位要求", "material": "来自你的资料"]

    static func isIntro(_ detail: JSONValue, _ question: JSONValue) -> Bool { question.text("anchor_kind") == "intro" || MockMap.isIntro(detail, question) }

    /// 大字题目上面那一行（`questionEyebrow`）。
    static func eyebrow(_ detail: JSONValue, _ question: JSONValue?) -> String {
        guard let question else { return "" }
        if MockMap.isIntro(detail, question) { return "开场 · 自我介绍" }
        let rounds = MockMap.rounds(detail).filter { !$0.intro }
        let round = MockSession.roundOf(detail, question)
        let index = round.flatMap { r in rounds.firstIndex { $0.main.display("id") == r.main.display("id") } } ?? rounds.count - 1
        if question.text("kind") == "follow_up" {
            let at = round?.turns.firstIndex { $0.display("id") == question.display("id") } ?? 1
            return "第 \(index + 1) 题 · 追问 \(at)"
        }
        return ["第 \(index + 1) 题", "共 \(detail["question_count"]?.integer ?? 0) 题",
                // 接着练的题写真实出处（复测、另一份简历、真实面试），不一律写“来自你的简历”
                question.text("origin").nonEmptyValue ?? source[question.text("anchor_kind")]].compactMap { $0 }.joined(separator: " · ")
    }

    /// 思考界面的眉题：哪一题，加这一题的结果，不再说题目来源。
    static func thinkingEyebrow(_ detail: JSONValue, _ question: JSONValue?, skipped: Bool) -> String {
        let done = skipped ? "已跳过" : "你答完了"
        let asked = eyebrow(detail, question)
        if let question, question.text("kind") == "main", !question.text("anchor_kind").isEmpty, !MockMap.isIntro(detail, question) {
            return asked.components(separatedBy: " · ").prefix(2).joined(separator: " · ") + " · " + done
        }
        return asked.isEmpty ? done : "\(asked) · \(done)"
    }

    /// 把回答切成普通段和被面试官记下的原话段；找不到的原话跳过，重叠的只留先出现的。
    static func quoteSegments(_ text: String, _ quotes: [String]) -> [(text: String, marked: Bool)] {
        let ranges = quotes.compactMap { quote -> Range<String.Index>? in quote.isEmpty ? nil : text.range(of: quote) }.sorted { $0.lowerBound < $1.lowerBound }
        var segments: [(String, Bool)] = []
        var at = text.startIndex
        for range in ranges where range.lowerBound >= at {
            if range.lowerBound > at { segments.append((String(text[at..<range.lowerBound]), false)) }
            segments.append((String(text[range]), true))
            at = range.upperBound
        }
        if at < text.endIndex { segments.append((String(text[at...]), false)) }
        return segments
    }

    static func elapsed(_ detail: JSONValue, now: Date = Date()) -> String {
        guard let started = CareerApplication.date(detail.text("started_at")) else { return "00:00" }
        return MockSession.mmss(now.timeIntervalSince(started))
    }
}

/// `.mi3-center`：最宽 1120、居中排的一行。
struct MockCenterLine: View {
    @Environment(\.mockLayout) private var layout
    let text: String
    let top: CGFloat
    var size: CGFloat = 13
    var line: CGFloat = 20
    var color: Color = MockPalette.fnt
    var serif = false
    var body: some View {
        let point = serif ? size * layout.k : layout.font(size)
        Text(verbatim: text).font(serif ? V3.serif(point) : V3.sans(point)).foregroundStyle(color).lineLimit(1).frame(height: line * layout.k)
            .multilineTextAlignment(.center).mockBand(top: top, width: .column)
    }
}

/// 顶行（`SessionHead`，Figma 09 · 05：和红绿灯同一行，左边从 x 92 起，全屏时和右边一样留 48）：没开始或已结束的页面左边是返回；面试进行中左边是这场是谁，中间计时，右边跳过 / 放弃 / 结束。
struct MockSessionHead<Right: View>: View {
    @Environment(\.mockLayout) private var layout
    let detail: JSONValue
    var timer: String? = nil
    var back: (label: String, disabled: Bool, action: () -> Void)? = nil
    @ViewBuilder var right: () -> Right
    var body: some View {
        // 左边不碰到正中的计时
        let left = min(480, layout.center - 136), x: CGFloat = MainWindowState.shared.fullScreen ? 48 : 80
        ZStack(alignment: .topLeading) {
            if let back {
                MockBackCrumb(label: back.label, current: MockSessionText.who(detail), disabled: back.disabled, action: back.action).frame(maxWidth: left, alignment: .leading).offset(x: x, y: 4)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: MockSessionText.who(detail)).font(V3.sans(14, weight: .medium)).foregroundStyle(MockPalette.ink).lineLimit(1)
                    Text(verbatim: detail.text("job_title").nonEmptyValue ?? detail.text("target_role")).font(V3.sans(13)).foregroundStyle(MockPalette.fnt).lineLimit(1)
                }
                .frame(maxWidth: left, alignment: .leading).frame(height: 20).offset(x: x, y: 4)
            }
            if let timer {
                Text(verbatim: timer).font(V3.serif(22)).monospacedDigit().foregroundStyle(MockPalette.ink).frame(width: layout.width, height: 30).offset(y: -1)
                    .accessibilityLabel("用时 \(timer)")
            }
            HStack(spacing: 24) { right() }.titleRowControl().frame(height: 36).frame(width: layout.width - 96, alignment: .trailing).offset(x: 48, y: -4)
        }
        .environment(\.sketchScale, 1)
    }
}

extension MockSessionHead where Right == EmptyView {
    init(detail: JSONValue, timer: String? = nil, back: (label: String, disabled: Bool, action: () -> Void)? = nil) {
        self.init(detail: detail, timer: timer, back: back, right: { EmptyView() })
    }
}

/// `.mi3-question`：题目固定在两行大字的位置（顶 203、最宽 1120、高 160），长了换小一档字号；还没「打」出来的字浅灰。
struct MockBigQuestion: View {
    @Environment(\.mockLayout) private var layout
    let text: String
    var shown = Int.max
    var body: some View {
        let count = text.count
        let (size, line) = layout.question(count: count)
        let typed = String(text.prefix(shown)), rest = shown < count ? String(text.dropFirst(shown)) : ""
        (Text(verbatim: typed).foregroundColor(MockPalette.ink) + Text(verbatim: rest).foregroundColor(MockPalette.faint))
            .font(V3.serif(size)).lineHeight(size, line, .serif).multilineTextAlignment(.center)
            .frame(width: layout.column, height: 160 * layout.k, alignment: .top).clipped().mockBand(top: 203)
            .accessibilityLabel(text)
    }
}

/// 底部一行（`SessionFoot`）：顶上一根细线，左边「这场要练的 …」或一句提示，右边操作。
struct MockSessionFoot<Left: View, Right: View>: View {
    @Environment(\.mockLayout) private var layout
    var goal: String? = nil
    @ViewBuilder var left: () -> Left
    @ViewBuilder var right: () -> Right
    var body: some View {
        let k = layout.k
        ZStack(alignment: .topLeading) {
            Rectangle().fill(MockPalette.line).frame(height: 1)
            // 右边的操作总是完整显示，左边放不下时截短
            HStack(spacing: 24 * k) {
                HStack(spacing: 12 * k) {
                    if Left.self != EmptyView.self { left() } else if let goal = goal?.nonEmptyValue {
                        Text("这场要练的").foregroundStyle(MockPalette.fnt).fixedSize()
                        Text(verbatim: goal).fontWeight(.medium).foregroundStyle(MockPalette.ink)
                    }
                }.font(V3.sans(layout.font(13))).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 20 * k) { right() }.fixedSize(horizontal: true, vertical: false)
            }.frame(height: 38 * k).offset(y: 16 * k)
        }
        .frame(width: layout.window.width - 96 * k, height: 70 * k, alignment: .topLeading).offset(x: 48 * k - MockSessionLayout.inset, y: layout.foot)
    }
}

extension MockSessionFoot where Left == EmptyView {
    init(goal: String?, @ViewBuilder right: @escaping () -> Right) { self.init(goal: goal, left: { EmptyView() }, right: right) }
}

/// 这段回答（`AnswerFeedback`）：语速、长停顿、口头禅、面试官记下几处；都没有时不显示。
struct MockAnswerFeedback: View {
    @Environment(\.mockLayout) private var layout
    let feedback: JSONValue?
    let notes: Int
    var body: some View {
        let voice = feedback.flatMap { $0 == .null ? nil : $0 }
        if voice != nil || notes > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 22 * layout.k) {
                Text("这段回答").foregroundStyle(MockPalette.fnt)
                if let voice {
                    let pace = voice.text("pace")
                    item(voice["chars_per_minute"]?.integer ?? 0, "字/分", ["slow": "语速偏慢", "ok": "语速合适", "fast": "语速偏快"][pace] ?? "", tone: pace == "ok" ? nil : MockPalette.orange)
                    item(voice["long_pauses"]?.integer ?? 0, "次", "长停顿")
                    if let filler = voice.text("filler").nonEmptyValue, (voice["filler_count"]?.integer ?? 0) > 0 {
                        item(voice["filler_count"]?.integer ?? 0, "次", "“\(filler)”偏多", tone: MockPalette.orange)
                    }
                }
                if notes > 0 { item(notes, "处", "面试官记下", tone: MockPalette.blue) }
            }
            .font(V3.sans(layout.font(13))).lineLimit(1)
        }
    }
    private func item(_ value: Int, _ unit: String, _ label: String, tone: Color? = nil) -> some View {
        (Text(verbatim: "\(value)").font(V3.serif(max(20 * layout.k, 14))).foregroundColor(tone ?? MockPalette.ink) + Text(verbatim: " \(unit)  \(label)").foregroundColor(tone ?? MockPalette.fnt))
    }
}

/// `FinishStats`：结束确认里的三个数（题、次追问、用时），数字在上、单位在下（Figma 09 · 05.16）。
struct MockFinishStats: View {
    let detail: JSONValue
    let elapsed: String
    var body: some View {
        let rounds = MockMap.rounds(detail).filter { !$0.intro }
        let answered = rounds.filter { $0.main.text("answer_status") != "pending" }.count
        let follows = (detail["questions"]?.items ?? []).filter { $0.text("kind") == "follow_up" }.count
        HStack(alignment: .top, spacing: 72) {
            stat("\(answered) / \(detail["question_count"]?.integer ?? 0)", "题"); stat("\(follows)", "次追问"); stat(elapsed, "用时")
        }
    }
    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: value).font(V3.serif(24)).foregroundStyle(MockPalette.ink).frame(height: 32)
            Text(verbatim: label).font(V3.sans(13)).foregroundStyle(MockPalette.fnt).frame(height: 20)
        }
        .lineLimit(1).fixedSize()
    }
}

/// 思考中的三个点：依次闪一下蓝。
struct MockThinkDots: View {
    @Environment(\.mockLayout) private var layout
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 8 * layout.k) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = (t - Double(index) * 0.2).truncatingRemainder(dividingBy: 1.2) / 1.2
                    Circle().fill(phase > 0.1 && phase < 0.3 ? MockPalette.blue : MockPalette.faint).frame(width: 8 * layout.k, height: 8 * layout.k)
                }
            }
        }
        .mockBand(top: 366).accessibilityHidden(true)
    }
}

/// 场次画面里的确认（Web mi3 `ConfirmDialog`）：放进窗口正中的 Sheet。
extension View {
    func mockDialog<C: View>(_ dialog: Binding<String?>, _ name: String, @ViewBuilder content: @escaping () -> C) -> some View {
        centeredSheet(isPresented: Binding(get: { dialog.wrappedValue == name }, set: { if !$0 { dialog.wrappedValue = nil } }), content: content)
    }
}

/// Alert 里竖排整宽的按钮：主操作墨黑（危险操作红色），次操作 6% 黑底。（`CenteredModal` 共用）
struct AlertButtonStyle: ButtonStyle {
    enum Kind { case primary, danger, secondary }
    var kind: Kind
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = kind == .primary ? MI.ink : kind == .danger ? V3.red : .black.opacity(0.06)
        return configuration.label.font(V3.sans(13, weight: .medium)).foregroundStyle(kind == .secondary ? MI.ink : .white)
            .frame(maxWidth: .infinity).frame(height: 28)
            .background(fill.opacity(configuration.isPressed ? 0.85 : 1), in: RoundedRectangle(cornerRadius: 6))
            .opacity(enabled ? 1 : 0.5).contentShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// 应用图标（花标）：Alert 用它，与系统 NSAlert 一致。（`CenteredModal`、首页记忆共用）
struct AppIconImage: View {
    var body: some View {
        if let image = BundledImage.named("AppIcon") {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        } else {
            Image(systemName: "app.fill").resizable().scaledToFit().foregroundStyle(MI.ink)
        }
    }
}
