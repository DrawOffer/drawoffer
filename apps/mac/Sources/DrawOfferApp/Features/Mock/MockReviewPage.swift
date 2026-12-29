import DrawOfferCore
import SwiftUI

/// 单题下面的动作；给空的就不出现。
struct MockReviewActions {
    var playing = false
    var play: (() -> Void)?
    var practice: (() -> Void)?
    var judge: (() -> Void)?
    var evaluate: (() -> Void)?
}

/// 结论卡上方的一行提醒（真实面试：记录改过了、旧版复盘）。
struct MockReviewNotice {
    let text: String, label: String
    let action: () -> Void
}

/// 面试复盘（Figma 09 · 08；Web `review/MockReview.tsx`）：结论卡 → 逐题评估 → 单题详情和右栏 → 能力评估与简历核对。
/// 模拟面试和真实面试共用，只负责画：数据由 `MockReviewModel`、`RealReviewModel` 整理成 `MockReviewFacts`，动作由外面传进来。
/// 正文不到 900 时右栏落到详情下面。
struct MockReviewPage<Footnote: View>: View {
    let facts: MockReviewFacts
    let items: [MockReviewItem]
    var readiness: (before: Double, after: Double)? = nil
    let current: MockReviewItem?
    let back: (label: String, action: () -> Void)
    let open: (String) -> Void
    let record: (String?) -> Void
    /// 删除这一场；真实面试的复盘不能删
    var remove: (() -> Void)? = nil
    /// 没关联简历时去关联；给空的只说明原因
    var linkResume: (() -> Void)? = nil
    var notice: MockReviewNotice? = nil
    let actions: (MockReviewItem) -> MockReviewActions
    /// 改进计划下面的黑色按钮：没达标的题再练；没有可练的题时为空
    let again: (count: Int, action: () -> Void)?
    var toggle: (Int, Bool) -> Void = { _, _ in }
    @ViewBuilder var footnote: () -> Footnote

    @Environment(SessionStore.self) private var session
    @State private var leading: String?
    @State private var memory = MockMemoryFeed()

    private var layout: MockReviewModel.Layout { facts.layout }
    private var single: Bool { layout == .single }

    var body: some View {
        GeometryReader { geometry in
            let gutter = V3Page<EmptyView>.gutter(card: geometry.size.width), split = V3Page<EmptyView>.split(card: geometry.size.width)
            let width = max(0, geometry.size.width - gutter * 2), narrow = width < 900
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 20) {
                        MockBackCrumb(label: back.label, action: back.action)
                        Spacer(minLength: 0)
                        Button("完整问答记录") { record(nil) }.buttonStyle(MockLinkStyle(size: 14, color: V3.link)).titleRowControl()
                        if let remove { Button("删除", action: remove).buttonStyle(MockLinkStyle(size: 14, color: V3.txt)).titleRowControl() }
                    }.frame(height: 20)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: facts.meta).font(V3.sans(12)).foregroundStyle(V3.fnt).lineHeight(12, 18)
                        Text(verbatim: facts.title).font(V3.serif(28)).foregroundStyle(V3.txt).lineHeight(28, 36, .serif).accessibilityAddTraits(.isHeader)
                    }.fixedSize(horizontal: false, vertical: true).padding(.top, 28)
                    if let notice {
                        HStack(spacing: 8) {
                            Text(verbatim: notice.text).font(V3.sans(12)).foregroundStyle(V3.sub)
                            Button(notice.label, action: notice.action).buttonStyle(MockLinkStyle(size: 12, color: V3.link))
                        }.padding(.top, 16)
                    }
                    MockConclusionCard(facts: facts, items: items, readiness: readiness, narrow: narrow).padding(.top, 28).padding(.bottom, 8)
                    if !single { strip(narrow) }
                    content(width, split, narrow).padding(.top, 36)
                    MockOverview(facts: facts, split: split, narrow: narrow, linkResume: linkResume)
                    footnote().padding(.top, 32)
                }
                .frame(width: width, alignment: .leading).frame(maxWidth: .infinity).pageTop(38).padding(.bottom, 60)
            }
        }
        .background(.white)
        // 读在整页上做：没有内容时那张卡不占位置，挂在它自己身上就不会开始读
        .task(id: facts.memory.key + facts.memory.id + facts.memory.revision) { await memory.load(facts.memory, api: session.api) }
    }

    @ViewBuilder private func content(_ width: CGFloat, _ split: (side: CGFloat, gap: CGFloat), _ narrow: Bool) -> some View {
        let shown = single ? items.first : current
        let place = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 40)) : AnyLayout(HStackLayout(alignment: .top, spacing: split.gap))
        // 两栏等高，操作行贴着右栏底边
        place {
            Group {
                if let shown { MockReviewDetail(item: shown, single: single, actions: actions(shown), record: { record(shown.id) }).id(shown.id) } else { Color.clear.frame(height: 0) }
            }.frame(maxHeight: narrow ? nil : .infinity, alignment: .top).frame(width: narrow ? width : max(0, width - split.side - split.gap), alignment: .leading)
            side.frame(width: narrow ? width : split.side)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var side: some View {
        VStack(spacing: 20) {
            if memory.shown { MockMemoryCard(feed: memory, first: facts.memory.first) }
            MockPlanCard(plan: facts.plan, single: single, again: again, toggle: facts.planToggle ? toggle : nil)
            switch facts.voice {
            case .hidden: EmptyView()
            case .missing: MockVoiceCard(metrics: nil)
            case .metrics(let value): MockVoiceCard(metrics: value)
            }
        }
    }

    // MARK: 逐题评估

    private func strip(_ narrow: Bool) -> some View {
        let scrolls = layout == .full || narrow
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet").font(.system(size: 13)).foregroundStyle(V3.txt).accessibilityHidden(true)
                Text("逐题评估").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
                Text(verbatim: "共 \(items.count) 题").font(V3.sans(12)).foregroundStyle(V3.fnt)
                Spacer(minLength: 12)
                if !narrow { legend }
                if layout == .full {
                    HStack(spacing: 8) { arrow("chevron.left", "往前看", -2); arrow("chevron.right", "往后看", 2) }.padding(.leading, 4)
                }
            }.frame(height: 28)
            if scrolls {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) { ForEach(items) { card($0).frame(width: 176) } }.scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned).scrollPosition(id: $leading, anchor: .leading)
            } else {
                HStack(spacing: 12) { ForEach(items) { card($0).frame(maxWidth: .infinity) } }
            }
        }
        .padding(.top, 32).accessibilityElement(children: .contain).accessibilityLabel("逐题评估")
    }

    private var legend: some View {
        HStack(spacing: 12) {
            ForEach([MockReviewItem.Outcome.reached, .oneShort, .missed], id: \.self) { outcome in HStack(spacing: 5) { MockDot(tone: outcome.tone); Text(verbatim: outcome.name) } }
            HStack(spacing: 5) { MockErrorDot(); Text("事实错误") }
            Text("色条为作答深度，竖线为本场要求").foregroundStyle(V3.quiet)
        }.font(V3.sans(12)).foregroundStyle(V3.sub).lineLimit(1).fixedSize()
    }

    private func arrow(_ symbol: String, _ label: String, _ step: Int) -> some View {
        Button {
            let at = items.firstIndex { $0.id == leading } ?? 0
            withAnimation(.easeOut(duration: 0.25)) { leading = items[max(0, min(items.count - 1, at + step))].id }
        } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(V3.txt).frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(V3.cl)).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }

    private func card(_ item: MockReviewItem) -> some View { MockQuestionCard(item: item, active: item.id == current?.id) { open(item.id) } }
}

private struct MockQuestionCard: View {
    let item: MockReviewItem
    let active: Bool
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "第 \(item.no) 题 · \(item.label)").font(V3.sans(12)).foregroundStyle(active || item.retest ? V3.blue : V3.fnt).lineLimit(1)
                    Spacer(minLength: 0)
                    if let score = item.score { Text(verbatim: "\(score)").font(V3.number(14, weight: .medium)).foregroundStyle(V3.txt) }
                }.frame(height: 20)
                Text(verbatim: item.title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineSpacing(3).lineLimit(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40, alignment: .topLeading)
                Spacer(minLength: 0)
                Group { if item.intro { Text("开场题不评深度").font(V3.sans(12)).foregroundStyle(V3.quiet) } else { depth } }.frame(height: 18)
                HStack(spacing: 6) {
                    MockDot(tone: item.outcome.tone)
                    Text(verbatim: item.outcome.name).foregroundStyle(V3.sub)
                    if item.errorCount > 0 { MockErrorDot().accessibilityLabel("有事实错误") }
                    Spacer(minLength: 0)
                    Text(verbatim: item.follows > 0 ? "追问 \(item.follows) 次" : "无追问").foregroundStyle(V3.fnt)
                }.font(V3.sans(12)).lineLimit(1).frame(height: 18)
            }
            .padding(14).frame(height: 156).background(.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? V3.txt : hover ? V3.fnt2 : V3.line))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(active ? .isSelected : [])
    }

    /// 五格色条是作答深度，竖线是本场要求
    @ViewBuilder private var depth: some View {
        if let level = item.level, let target = item.target {
            HStack(spacing: 3) { ForEach(1...5, id: \.self) { RoundedRectangle(cornerRadius: 2).fill($0 <= level ? item.outcome.tone.color : V3.line).frame(height: 6) } }
                .overlay { GeometryReader { box in Rectangle().fill(V3.txt).frame(width: 2, height: 12).offset(x: box.size.width * CGFloat(target) / 5 - 1.5, y: -3) } }
                .frame(maxWidth: 147).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement().accessibilityLabel("答到第 \(level) 级，本场要求第 \(target) 级")
        } else { Color.clear }
    }
}

// MARK: 结论卡

private struct MockConclusionCard: View {
    let facts: MockReviewFacts
    let items: [MockReviewItem]
    let readiness: (before: Double, after: Double)?
    let narrow: Bool

    var body: some View {
        let one = facts.layout == .single ? items.first : nil, practice = facts.layout == .practice
        let line = MockReviewModel.headline(one?.conclusion ?? facts.headline)
        let summary = one?.conclusionDetail ?? facts.summary
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 40) {
                score(one, practice)
                VStack(alignment: .leading, spacing: 12) {
                    label(one != nil ? "本题结论" : practice ? "练习结论" : "评估结论")
                    headline(line.lead, line.stress)
                    if let summary { Text(verbatim: summary).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 22) {
                Rectangle().fill(V3.line).frame(height: 1)
                metrics(practice || one != nil)
            }
        }
        .padding(.top, 28).padding(.horizontal, 32).padding(.bottom, 24)
        .background { RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xFAF9F5)).shadow(color: .black.opacity(0.07), radius: 12, y: 18).shadow(color: .black.opacity(0.04), radius: 0.75, y: 1) }
        .accessibilityElement(children: .contain).accessibilityLabel("评估结论")
    }

    private func label(_ text: String) -> some View { Text(verbatim: text).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18) }

    private func score(_ one: MockReviewItem?, _ practice: Bool) -> some View {
        let judged = MockReviewModel.judged(items)
        let value = practice ? judged.filter { $0.outcome == .reached }.count : one?.score ?? facts.score
        let tag: (text: String, tone: MockReviewTone)?
        if let one { tag = one.outcome == .unrecorded ? nil : (one.outcome.name, one.outcome.tone) } else { tag = practice ? nil : facts.verdict.map { ($0.text, $0.tone) } }
        return ZStack(alignment: .topLeading) {
            label(one != nil ? "本题得分" : practice ? "达标题数" : "综合得分")
            MockStroke.ring.frame(width: 75, height: 58).offset(x: 10, y: 34)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: "\(value)").font(V3.serif(36)).foregroundStyle(V3.txt)
                Text(verbatim: practice ? "/ \(judged.count)" : "/ 100").font(V3.sans(13)).foregroundStyle(V3.quiet)
            }.fixedSize().frame(height: 44).offset(x: 26, y: 40)
            if let tag {
                Text(verbatim: tag.text).font(V3.sans(12, weight: .medium)).foregroundStyle(tag.tone.soft.text).fixedSize().padding(.horizontal, 10).frame(height: 22)
                    .background(tag.tone.soft.fill, in: Capsule()).offset(x: 28, y: 96)
            }
        }.frame(width: 128, height: 120, alignment: .topLeading).accessibilityElement(children: .combine)
    }

    /// 后半句是主要问题，下面画线；一行放不下时后半句另起一行。
    private func headline(_ lead: String, _ stress: String?) -> some View {
        let text = { (value: String) in Text(verbatim: value).font(V3.serif(22)).foregroundStyle(V3.txt) }
        let tail = { (value: String) in text(value).overlay(alignment: .bottom) { MockStroke.headline.padding(.horizontal, -2).offset(y: 4) } }
        return Group {
            if let stress {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { text(lead).fixedSize(); tail(stress).fixedSize() }
                    VStack(alignment: .leading, spacing: 4) { text(lead); tail(stress) }
                }
            } else { text(lead) }
        }.lineHeight(22, 32, .serif).fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }

    private func metrics(_ hideReadiness: Bool) -> some View {
        let cells = ForEach(facts.metrics, id: \.label) { metric in
            VStack(alignment: .leading, spacing: 6) { label(metric.label); Text(verbatim: metric.value).font(V3.number(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22) }.fixedSize()
        }
        return Group {
            if narrow {
                MockFlow(spacing: 32, lineSpacing: 20) { cells; if !hideReadiness { readinessBar } }
            } else {
                HStack(alignment: .bottom, spacing: 40) { cells; Spacer(minLength: 0); if !hideReadiness { readinessBar } }
            }
        }
    }

    @ViewBuilder private var readinessBar: some View {
        if let readiness {
            let pct = { (value: Double) in "\(Int((value * 100).rounded()))%" }
            VStack(alignment: .leading, spacing: 6) {
                label("该投递准备度")
                HStack(spacing: 12) {
                    (Text(verbatim: pct(readiness.before)).foregroundColor(V3.fnt).fontWeight(.regular) + Text(verbatim: " → \(pct(readiness.after))").foregroundColor(V3.txt)).font(V3.number(14, weight: .medium)).fixedSize()
                    ZStack(alignment: .leading) {
                        V3.line
                        if readiness.after > readiness.before { V3.blue.frame(width: 120 * min(1, readiness.after)) }
                        V3.fnt2.frame(width: 120 * min(1, min(readiness.before, readiness.after)))
                    }.frame(width: 120, height: 4).clipShape(Capsule())
                }.frame(height: 22)
            }.fixedSize()
        }
    }
}

// MARK: 单题详情

private struct MockReviewDetail: View {
    let item: MockReviewItem
    let single: Bool
    let actions: MockReviewActions
    let record: () -> Void
    @State private var menu = false
    @State private var reference: MockRecordText?

    /// 正文一行最多这么宽
    private static let measure: CGFloat = 680

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 单题复盘的题目、结论和得分已经写在页头和结论卡里
            if !single { head.padding(.bottom, 32) }
            VStack(alignment: .leading, spacing: 48) {
                if !item.fixes.isEmpty { fixes }
                if let reference {
                    VStack(alignment: .leading, spacing: 10) {
                        heading("参考回答")
                        MockRecordTextView(text: reference, hot: nil) { _ in }
                    }.frame(maxWidth: Self.measure, alignment: .leading)
                }
            }
            Spacer(minLength: 44)
            buttons
        }
        .padding(.top, 12)
        .onChange(of: item.reference, initial: true) { _, text in reference = text.map { MockRecordText($0, notes: [], size: 16, line: 28) } }
        .accessibilityElement(children: .contain).accessibilityLabel("第 \(item.no) 题")
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Text(verbatim: MockReviewModel.eyebrow(item)).foregroundStyle(V3.fnt).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) { MockDot(tone: item.outcome.tone); Text(verbatim: item.outcome.name).foregroundStyle(V3.sub) }.fixedSize()
                if let score = item.score { Text(verbatim: "\(score) 分").font(V3.number(16, weight: .medium)).foregroundStyle(V3.txt).fixedSize() }
            }.font(V3.sans(13)).frame(height: 24)
            Text(verbatim: item.question).font(V3.serif(24)).foregroundStyle(V3.txt).lineHeight(24, 32, .serif).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if let take = MockReviewModel.take(item) {
                Text(verbatim: take).font(V3.sans(16)).foregroundStyle(V3.txt).lineHeight(16, 28).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .frame(maxWidth: Self.measure, alignment: .leading)
            }
        }
    }

    private func heading(_ title: String, _ note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.sub)
            if let note { Text(verbatim: note).font(V3.sans(13)).foregroundStyle(V3.fnt) }
        }.frame(height: 22)
    }

    private var fixes: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("需要改进", "\(item.fixes.count) 处")
            VStack(alignment: .leading, spacing: 28) {
                ForEach(Array(item.fixes.enumerated()), id: \.offset) { index, fix in
                    HStack(alignment: .top, spacing: 0) {
                        // 只有一处时不写序号
                        if item.fixes.count > 1 { Text(verbatim: "\(index + 1)").font(V3.number(16, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 24, height: 24, alignment: .leading).accessibilityHidden(true) }
                        VStack(alignment: .leading, spacing: 4) {
                            titled(fix)
                            if let text = MockReviewModel.fixText(fix) {
                                (Text(verbatim: text.said ?? "").foregroundColor(V3.fnt) + Text(verbatim: text.fix ?? "").foregroundColor(V3.txt)).font(V3.sans(16))
                                    .lineHeight(16, 28).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }.frame(maxWidth: Self.measure, alignment: .leading)
    }

    /// 说错的地方后面跟「事实错误」；放不下时落到下一行
    private func titled(_ fix: MockReviewItem.Fix) -> some View {
        let line = Text(verbatim: fix.title).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
        let wrong = HStack(spacing: 6) { MockDot(tone: .bad); Text("事实错误").font(V3.sans(13)).foregroundStyle(V3.sub) }.fixedSize().frame(height: 20)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { line.fixedSize(); if fix.fact { wrong } }.frame(minHeight: 24)
            VStack(alignment: .leading, spacing: 0) { line.lineHeight(16, 24).fixedSize(horizontal: false, vertical: true); if fix.fact { wrong } }
        }
    }

    private var buttons: some View {
        HStack(spacing: 16) {
            if let practice = actions.practice, !item.intro {
                Button(action: practice) { HStack(spacing: 6) { Image(systemName: "target").font(.system(size: 12)); Text(verbatim: single ? "再练一次" : "单题练习") } }.buttonStyle(V3ButtonStyle(kind: .ghost))
            }
            if let play = actions.play {
                Button(action: play) {
                    HStack(spacing: 4) {
                        Image(systemName: actions.playing ? "stop.fill" : "play.fill").font(.system(size: 10))
                        Text(verbatim: actions.playing ? "停止播放" : "播放录音" + (item.durationMs > 0 ? " \(MockReviewModel.duration(item.durationMs))" : ""))
                    }
                }.buttonStyle(MockLinkStyle(size: 13, color: V3.link))
            }
            Spacer(minLength: 0)
            Button("本题原话与批注 ›", action: record).buttonStyle(MockLinkStyle(size: 13, color: V3.link))
            if actions.judge != nil || actions.evaluate != nil {
                Button { menu.toggle() } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).foregroundStyle(V3.sub).frame(width: 32, height: 32).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("更多操作")
                    .anchoredPanel(isPresented: $menu, placement: .above, trailing: true, width: 160, corner: 12) { _ in
                        VStack(spacing: 0) {
                            if let judge = actions.judge { row("评分申诉", judge) }
                            if let evaluate = actions.evaluate { row("重新评估", evaluate) }
                        }.padding(6)
                    }
            }
        }.frame(minHeight: 32)
    }

    private func row(_ title: String, _ action: @escaping () -> Void) -> some View { MockJumpRow(text: title, on: false) { menu = false; action() } }
}

// MARK: 右栏

struct MockSideCard<Art: View, Trailing: View, Content: View>: View {
    let title: String
    var sub: String?
    @ViewBuilder var art: () -> Art
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
                    if let sub { Text(verbatim: sub).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18) }
                }
                Spacer(minLength: 0)
                art(); trailing()
            }
            content()
        }
        .padding(.horizontal, 20).padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(V3.line))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

extension MockSideCard where Trailing == EmptyView {
    init(title: String, sub: String?, @ViewBuilder art: @escaping () -> Art, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, sub: sub, art: art, trailing: { EmptyView() }, content: content)
    }
}

private struct MockCardNote: View {
    let text: String
    var body: some View { Text(verbatim: text).font(V3.sans(12)).foregroundStyle(V3.fnt).lineHeight(12, 18).fixedSize(horizontal: false, vertical: true) }
}

/// 占位：灰条代替内容，底下一句原因
private struct MockCardPlaceholder: View {
    let rows: [CGFloat]
    var boxes = false
    let reason: String
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, width in
                HStack(spacing: 10) {
                    if boxes { RoundedRectangle(cornerRadius: 4).strokeBorder(V3.fnt2, style: StrokeStyle(lineWidth: 1, dash: [3, 2])).frame(width: 14, height: 14) }
                    Capsule().fill(V3.line).frame(width: width, height: 8)
                }
            }.accessibilityHidden(true)
            MockCardNote(text: reason)
        }
    }
}

/// 这一场给长期记忆带来的变化；还在记入时按预计时间再读（Web `useMemoryFeedback`）。
@MainActor @Observable
private final class MockMemoryFeed {
    private(set) var points: [JSONValue]?
    private(set) var pending: JSONValue?
    private(set) var levels: [JSONValue] = []
    /// 记忆没开或读不到时整张卡不出现
    var shown: Bool { pending != nil || points != nil || !levels.isEmpty }

    func load(_ source: MockReviewFacts.Source, api: any APIClient) async {
        let key = source.key, id = source.id
        guard !id.isEmpty else { return }
        var tries = 0
        while !Task.isCancelled {
            // 两类分开读，互不依赖，一起发；没答好的知识点在单题里，不在这里告知
            async let progress = try? api.careerRequest(path: "/api/memory/feedback", method: "GET", query: [key: id, "kinds": "progress"], body: nil)
            async let insight = try? api.careerRequest(path: "/api/memory/feedback", method: "GET", query: [key: id, "kinds": "insight"], body: nil)
            var found: [JSONValue]?, wait: JSONValue?
            for value in [await progress, await insight] {
                guard let value, value["enabled"]?.bool == true, let card = value["card"], card != .null else { continue }
                if card.text("status") == "pending" { wait = card } else { found = (found ?? []) + (card["points"]?.items ?? []) }
            }
            if Task.isCancelled { return }
            if wait == nil {
                let comparison = try? await api.careerRequest(path: "/api/memory/review-comparison", method: "GET", query: [key: id], body: nil)
                if Task.isCancelled { return }
                levels = MockReviewModel.levels(comparison); points = found; pending = nil
                return
            }
            pending = wait; tries += 1
            if tries >= 8 { return }
            let left = CareerApplication.date(wait?.text("expected_at") ?? "")?.timeIntervalSinceNow ?? 15
            try? await Task.sleep(for: .seconds(min(120, max(15, left))))
        }
    }
}

/// 长期记忆更新：读到了但这场没带来变化时留占位。
private struct MockMemoryCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    @Environment(\.accessibilityReduceMotion) private var still
    let feed: MockMemoryFeed
    /// 第一场模拟面试：第一次打开时压暗整页只亮这一块
    let first: Bool
    private var coach: CoachSlot { CoachSlot(id: "report-first", user: session.coachUser) }

    var body: some View {
        let rows = MockReviewModel.memory(points: feed.points ?? [], levels: feed.levels)
        Group {
            if let pending = feed.pending { waiting(pending) }
            else if rows.isEmpty {
                MockSideCard(title: "长期记忆更新", sub: "本场未更新", art: { HomeDoodleView(id: "g:0", size: 48).opacity(0.35) }) {
                    MockCardPlaceholder(rows: [180, 120], reason: "本场没有新的变化写入长期记忆，复盘内容不受影响。")
                }
            } else {
                MockSideCard(title: "长期记忆更新", sub: "已写入个人能力档案", art: { HomeDoodleView(id: "g:0", size: 48) }) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(rows) { row in
                            HStack(alignment: .top, spacing: 10) {
                                MockChip(text: row.tag, tone: row.tone == .good ? .good : row.tone == .new ? .info : .mute)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: row.name).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineHeight(13, 20)
                                    MockCardNote(text: row.detail)
                                }.fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .coachTarget(first && coach.open, label: "第一份报告引导", message: "这些已经记进你的长期记忆。\n以后改简历、出题，都会按这里来。",
                             actions: [CoachAction(label: "回首页看看") { router?.jump(.section(.home)) }, CoachAction(label: "先看完报告")]) { coach.dismiss() }
            }
        }
    }

    private func waiting(_ card: JSONValue) -> some View {
        let left = CareerApplication.date(card.text("expected_at"))?.timeIntervalSinceNow
        let wait = left.map { $0 > 0 ? "预计 \(Int(ceil($0 / 60))) 分钟内完成，" : "比预计久一些，" } ?? ""
        return MockSideCard(title: "长期记忆更新", sub: nil, art: { EmptyView() }, trailing: {
            HStack(spacing: 6) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
                    Circle().trim(from: 0, to: 0.75).stroke(V3.blue, lineWidth: 2).frame(width: 8, height: 8)
                        .rotationEffect(.degrees(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360))
                }
                Text("更新中").font(V3.sans(12)).foregroundStyle(V3.blue)
            }.frame(height: 22)
        }) {
            HStack(alignment: .top, spacing: 14) {
                HomeDoodleView(id: "g:0", size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("正在整理本场表现").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 22)
                    MockCardNote(text: "将更新已掌握的知识点、表达习惯与复习安排。")
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(0..<3, id: \.self) { _ in VStack(alignment: .leading, spacing: 6) { Capsule().fill(V3.line).frame(maxWidth: 220).frame(height: 10); Capsule().fill(V3.line).frame(width: 150, height: 10) } }
            }.accessibilityHidden(true)
            MockCardNote(text: wait + "完成后自动显示，无需刷新页面。")
        }
    }
}

private struct MockPlanCard: View {
    let plan: [MockReviewModel.Plan]
    let single: Bool
    let again: (count: Int, action: () -> Void)?
    /// 给空的只列出来，不能打勾（真实面试）
    let toggle: ((Int, Bool) -> Void)?
    var body: some View {
        MockSideCard(title: "改进计划", sub: plan.isEmpty ? "暂无改进项" : toggle == nil ? "共 \(plan.count) 项" : "已完成 \(plan.filter(\.done).count) / \(plan.count)", art: { HomeDoodleView(id: "g:4", size: 48).opacity(plan.isEmpty ? 0.35 : 1) }) {
            if plan.isEmpty { MockCardPlaceholder(rows: [150, 120, 170], boxes: true, reason: "本场有效回答较少，未能生成改进计划。") }
            else { VStack(spacing: 0) { ForEach(plan) { row($0) } }.padding(.top, -4) }
            if let again {
                VStack(spacing: 8) {
                    Button(action: again.action) {
                        Text(verbatim: single ? "针对本题再练一次" : "针对以上问题再练一场").font(V3.sans(14, weight: .medium)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 36).glass(.dark)
                    }.buttonStyle(.plain)
                    MockCardNote(text: "\(again.count) 题 · 约 \(again.count * MockHome.minutesPerQuestion) 分钟")
                }.frame(maxWidth: .infinity)
            }
        }
    }

    private func row(_ item: MockReviewModel.Plan) -> some View {
        HStack(spacing: 8) {
            if let toggle { Button { toggle(item.id, !item.done) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        if item.done { RoundedRectangle(cornerRadius: 4).fill(V3.fnt2); Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
                        else { RoundedRectangle(cornerRadius: 4).strokeBorder(V3.fnt2) }
                    }.frame(width: 14, height: 14)
                    Text(verbatim: item.title).font(V3.sans(14)).foregroundStyle(item.done ? V3.quiet : V3.txt).lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.title).accessibilityLabel(item.title).accessibilityValue(item.done ? "已完成" : "未完成") } else {
                HStack(spacing: 10) {
                    Text(verbatim: String(format: "%02d", item.id + 1)).font(V3.number(12, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 18, alignment: .leading).accessibilityHidden(true)
                    Text(verbatim: item.title).font(V3.sans(14)).foregroundStyle(V3.txt).lineLimit(1)
                    Spacer(minLength: 0)
                }.help(item.title)
            }
            if let ref = item.ref { Text(verbatim: ref).font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize() }
        }.frame(height: 36)
    }
}

private struct MockVoiceCard: View {
    let metrics: JSONValue?
    var body: some View {
        MockSideCard(title: "语音表达", sub: "仅语音作答", art: { MockMicDoodle().opacity(metrics == nil ? 0.35 : 1) }) {
            if let metrics {
                VStack(spacing: 0) {
                    ForEach(MockReviewModel.voice(metrics)) { row in
                        HStack(spacing: 8) {
                            MockDot(tone: row.ok ? .good : .warn)
                            Text(verbatim: row.label).font(V3.sans(13)).foregroundStyle(V3.txt)
                            Spacer(minLength: 0)
                            Text(verbatim: row.value).font(V3.number(14, weight: .medium)).foregroundStyle(V3.txt)
                            Text(verbatim: row.unit).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(minWidth: 24, alignment: .leading)
                            if let ref = row.ref { Text(verbatim: ref).font(V3.sans(12)).foregroundStyle(V3.quiet).frame(minWidth: 76, alignment: .trailing) }
                        }.lineLimit(1).frame(height: 42).accessibilityElement(children: .combine)
                    }
                }.padding(.top, -4)
                if let tip = metrics.text("tip").nonEmptyValue { MockCardNote(text: tip).padding(.top, -4) }
            } else { MockCardPlaceholder(rows: [170, 140, 160], reason: "本场为文字作答，没有语音数据。") }
        }
    }
}

// MARK: 整场评估

/// 左能力、右简历核对，和上面的单题详情、右栏对齐成同样两栏。
/// 没有整场结论的练习不评能力，只在核对出内容时才有这一块。
private struct MockOverview: View {
    let facts: MockReviewFacts
    let split: (side: CGFloat, gap: CGFloat)
    let narrow: Bool
    let linkResume: (() -> Void)?

    var body: some View {
        let whole = facts.layout == .full || facts.layout == .few, rows = whole ? facts.abilities : []
        let checked = whole || facts.check.status == "failed" || facts.check.status == "completed" && !facts.check.items.isEmpty
        if !rows.isEmpty || checked {
            let place = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: split.gap)) : AnyLayout(HStackLayout(alignment: .top, spacing: split.gap))
            VStack(alignment: .leading, spacing: 40) {
                Rectangle().fill(V3.line).frame(height: 1)
                place {
                    if !rows.isEmpty { abilities(rows).frame(maxWidth: .infinity, alignment: .leading) }
                    if checked { check.frame(width: narrow || rows.isEmpty ? nil : split.side, alignment: .leading).frame(maxWidth: narrow || rows.isEmpty ? .infinity : nil, alignment: .leading) }
                }
            }.padding(.top, 48)
        }
    }

    private func heading(_ symbol: String, _ title: String, _ note: String?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13)).accessibilityHidden(true)
            Text(verbatim: title).font(V3.sans(16, weight: .medium)).fixedSize()
            if let note { Text(verbatim: note).font(V3.sans(13)).foregroundStyle(V3.fnt).lineLimit(1).padding(.leading, 4) }
        }.foregroundStyle(V3.txt).frame(height: 24).padding(.bottom, 12).accessibilityAddTraits(.isHeader)
    }

    private func abilities(_ rows: [MockReviewModel.Ability]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("speedometer", "能力评估", facts.layout == .few ? "\(rows.count) 项有依据 · 题少时只列有依据的能力项" : "\(rows.count) 项 · 由各题评分点汇总，不单独计分")
            ForEach(rows) { row in
                let name = Text(verbatim: row.label).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true)
                let level = HStack(spacing: 8) { MockDot(tone: row.level.tone); Text(verbatim: row.level.name).font(V3.sans(14)).foregroundStyle(V3.txt) }.fixedSize().frame(height: 22)
                let comment = Text(verbatim: row.comment).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true)
                Group {
                    if narrow {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .top, spacing: 0) { name.frame(width: 116, alignment: .leading); level; Spacer(minLength: 12); refs(row.refs) }
                            comment
                        }
                    } else {
                        HStack(alignment: .top, spacing: 0) {
                            name.frame(width: 116, alignment: .leading); level.frame(width: 84, alignment: .leading)
                            comment.padding(.trailing, 16).frame(maxWidth: .infinity, alignment: .leading)
                            refs(row.refs).frame(width: 156, alignment: .trailing)
                        }
                    }
                }.padding(.vertical, 10).accessibilityElement(children: .combine)
            }
            if !facts.missing.isEmpty {
                Text(verbatim: "本场未涉及：" + facts.missing.joined(separator: "、")).font(V3.sans(13)).foregroundStyle(V3.fnt).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("能力评估")
    }

    /// 「第 N 题」一行放不下时最后一个折下去
    private func refs(_ list: [String]) -> some View {
        let line = { (list: ArraySlice<String>) in HStack(spacing: 10) { ForEach(list, id: \.self) { Text(verbatim: $0).fixedSize() } }.frame(height: 22) }
        return ViewThatFits(in: .horizontal) {
            line(list[...])
            VStack(alignment: .trailing, spacing: 0) { line(list.prefix(2)); line(list.dropFirst(2)) }
        }.font(V3.sans(13)).foregroundStyle(V3.fnt)
    }

    private var check: some View {
        let items = facts.check.status == "completed" ? facts.check.items : [], unlinked = facts.check.status == "not_requested"
        return VStack(alignment: .leading, spacing: 0) {
            heading("checkmark.circle", "简历一致性核对", items.isEmpty ? nil : "\(items.count) 处表述")
            if items.isEmpty {
                Text(verbatim: unlinked ? linkResume == nil ? "本场未关联简历或项目资料，暂无法核对经历表述。" : "本场未关联简历或项目资料，关联后可核对面试中的表述是否与资料一致。"
                     : facts.check.status == "failed" ? "这次核对没有完成，复盘内容不受影响。" : "本场没有讲到需要核对的经历表述。")
                    .font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                if unlinked, let linkResume { Button("关联简历 ›", action: linkResume).buttonStyle(MockLinkStyle(size: 13, color: V3.link)).padding(.top, 8) }
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 12) {
                            Text(verbatim: item.claim).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            if item.verdict != "consistent" { let name = MockReviewModel.checkName(item.verdict); MockChip(text: name.text, tone: name.bad ? .bad : .mute).frame(height: 22) }
                        }
                        if let note = item.note { Text(verbatim: note).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true) }
                    }.padding(.vertical, 10)
                }
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("简历一致性核对")
    }
}
