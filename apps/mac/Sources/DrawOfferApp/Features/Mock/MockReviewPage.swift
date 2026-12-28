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

/// 面试复盘（Figma 09 · 08；Web `review/MockReview.tsx`）：结论卡 → 逐题评估 → 单题详情和右栏 → 能力评估。
/// 只负责画：数据由 `MockReviewModel` 整理，动作由外面传进来。正文不到 900 时右栏落到详情下面。
struct MockReviewPage<Footnote: View>: View {
    let detail: JSONValue
    let items: [MockReviewItem]
    let context: JSONValue?
    let readiness: (before: Double, after: Double)?
    let current: MockReviewItem?
    let back: (label: String, action: () -> Void)
    let open: (String) -> Void
    let record: (String?) -> Void
    let remove: () -> Void
    let actions: (MockReviewItem) -> MockReviewActions
    /// 改进计划下面的黑色按钮：没达标的题再练；没有可练的题时为空
    let again: (count: Int, action: () -> Void)?
    let toggle: (Int, Bool) -> Void
    @ViewBuilder var footnote: () -> Footnote

    @State private var leading: String?

    private var layout: MockReviewModel.Layout { MockReviewModel.layout(detail, items) }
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
                        Button("删除", action: remove).buttonStyle(MockLinkStyle(size: 14, color: V3.txt)).titleRowControl()
                    }.frame(height: 20)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: MockReviewModel.meta(detail, items, layout)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineHeight(12, 18)
                        Text(verbatim: MockReviewModel.title(detail, items, layout)).font(V3.serif(28)).foregroundStyle(V3.txt).lineHeight(28, 36, .serif).accessibilityAddTraits(.isHeader)
                    }.fixedSize(horizontal: false, vertical: true).padding(.top, 28)
                    MockConclusionCard(detail: detail, items: items, layout: layout, context: context, readiness: readiness, narrow: narrow).padding(.top, 28).padding(.bottom, 8)
                    if !single { strip(narrow) }
                    content(width, split, narrow).padding(.top, 36)
                    if layout == .full || layout == .few { MockAbilityTable(detail: detail, items: items, few: layout == .few, narrow: narrow) }
                    footnote().padding(.top, 32)
                }
                .frame(width: width, alignment: .leading).frame(maxWidth: .infinity).pageTop(38).padding(.bottom, 60)
            }
        }
        .background(.white)
    }

    @ViewBuilder private func content(_ width: CGFloat, _ split: (side: CGFloat, gap: CGFloat), _ narrow: Bool) -> some View {
        let shown = single ? items.first : current
        let place = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 40)) : AnyLayout(HStackLayout(alignment: .top, spacing: split.gap))
        place {
            Group {
                if let shown { MockReviewDetail(item: shown, single: single, doodle: doodle(shown), actions: actions(shown), record: { record(shown.id) }) } else { Color.clear.frame(height: 0) }
            }.frame(width: narrow ? width : max(0, width - split.side - split.gap), alignment: .leading)
            side.frame(width: narrow ? width : split.side)
        }
    }

    private func doodle(_ item: MockReviewItem) -> String {
        let ids = HomeDoodle.pick(items.map { ($0.title, $0.question) })
        return items.firstIndex { $0.id == item.id }.map { ids[$0] } ?? "g:1"
    }

    private var side: some View {
        VStack(spacing: 20) {
            MockMemoryCard(mockID: detail.display("id"), revision: detail.display("lock_version"), first: context?["past_count"]?.numberValue == 0)
            MockPlanCard(plan: MockReviewModel.plan(detail, items), single: single, again: again, toggle: toggle)
            MockVoiceCard(metrics: detail["report"]?["voice_metrics"].flatMap { $0 == .null ? nil : $0 })
            MockResumeCheckCard(check: detail["report"]?["fact_check"], single: single)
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
        }
    }
}

// MARK: 结论卡

private struct MockConclusionCard: View {
    let detail: JSONValue
    let items: [MockReviewItem]
    let layout: MockReviewModel.Layout
    let context: JSONValue?
    let readiness: (before: Double, after: Double)?
    let narrow: Bool

    var body: some View {
        let report = detail["report"], one = layout == .single ? items.first : nil, practice = layout == .practice
        let line = MockReviewModel.headline(one?.conclusion ?? report?.text("headline") ?? "")
        let summary = one?.conclusionDetail ?? report?.text("summary").nonEmptyValue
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
        let value = practice ? judged.filter { $0.outcome == .reached }.count : one?.score ?? Int((detail["report"]?["total_score"]?.numberValue ?? 0).rounded())
        let tag: (text: String, tone: MockReviewTone)? = one.map { $0.outcome == .unrecorded ? nil : ($0.outcome.name, $0.outcome.tone) } ?? (practice ? nil : MockReviewModel.verdict(detail["report"]?["verdict"]?.text("level")))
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
        let list = MockReviewModel.metrics(detail, items, layout, context: context)
        let cells = ForEach(list, id: \.label) { metric in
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
    let doodle: String
    let actions: MockReviewActions
    let record: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            if !single { head; take }
            if !item.good.isEmpty { good }
            if !item.fixes.isEmpty { fixes }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 11)).foregroundStyle(V3.fnt).accessibilityHidden(true)
                Text("追问记录").foregroundStyle(V3.fnt).fixedSize().padding(.trailing, 6)
                Text(verbatim: item.probes).foregroundStyle(V3.sub).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Button("本题原话与批注 ›", action: record).buttonStyle(MockLinkStyle(size: 13, color: V3.link))
            }.font(V3.sans(13))
            buttons
        }.accessibilityElement(children: .contain).accessibilityLabel("第 \(item.no) 题")
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text(verbatim: "第 \(item.no) 题 · \(item.style)").foregroundStyle(V3.fnt)
                    if item.retest { Text(verbatim: item.previousScore.map { "复测题 · 上次 \($0) 分" } ?? "复测题").foregroundStyle(V3.blue) }
                }.font(V3.sans(12)).frame(height: 18)
                Text(verbatim: item.question).font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).lineHeight(16, 24).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let score = item.score {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    if let before = item.previousScore { Text(verbatim: "\(before) → ").font(V3.number(14, weight: .regular)).foregroundStyle(V3.quiet) }
                    Text(verbatim: "\(score) 分").font(V3.number(16, weight: .medium)).foregroundStyle(V3.txt)
                }.fixedSize()
            }
            HomeDoodleView(id: doodle, size: 64).padding(.top, -6)
        }
    }

    @ViewBuilder private var take: some View {
        if item.conclusion != nil || item.conclusionDetail != nil {
            VStack(alignment: .leading, spacing: 6) {
                if let text = item.conclusion { Text(verbatim: text).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineHeight(14, 22) }
                if let text = item.conclusionDetail { Text(verbatim: text).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22) }
            }
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.leading, 16)
            .overlay(alignment: .leading) { Rectangle().fill(V3.txt).frame(width: 2) }
        }
    }

    private func heading(_ symbol: String, _ tone: MockReviewTone, _ title: String, _ note: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12.5)).foregroundStyle(tone.color).accessibilityHidden(true)
            Text(verbatim: title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
            Text(verbatim: note).font(V3.sans(12)).foregroundStyle(V3.fnt).padding(.leading, 2)
        }.frame(height: 22).padding(.bottom, 18)
    }

    /// 一句话后面跟小标签；放不下时标签落到下一行
    private func titled(_ text: String, _ tag: String?, bad: Bool, weight: Font.Weight) -> some View {
        let line = Text(verbatim: text).font(V3.sans(14, weight: weight)).foregroundStyle(V3.txt)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { line.fixedSize(); if let tag { MockChip(text: tag, tone: bad ? .bad : .mute) } }.frame(minHeight: 22)
            VStack(alignment: .leading, spacing: 4) { line.lineHeight(14, 22).fixedSize(horizontal: false, vertical: true); if let tag { MockChip(text: tag, tone: bad ? .bad : .mute) } }
        }
    }

    private var good: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("checkmark.circle", .good, "表现较好", "\(item.good.count) 项")
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Array(item.good.enumerated()), id: \.offset) { _, point in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark").font(.system(size: 10.5, weight: .medium)).foregroundStyle(MockReviewTone.good.color).frame(width: 14, height: 22).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            titled(point.text, point.tag, bad: false, weight: .regular)
                            if let quote = point.quote { Text(verbatim: quote).font(V3.sans(13)).foregroundStyle(V3.fnt).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
            }
        }
    }

    private var fixes: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("exclamationmark.circle", .warn, "待改进", "\(item.fixes.count) 项 · 按影响程度排序")
            VStack(alignment: .leading, spacing: 32) {
                ForEach(Array(item.fixes.enumerated()), id: \.offset) { index, fix in
                    HStack(alignment: .top, spacing: 12) {
                        Text(verbatim: String(format: "%02d", index + 1)).font(V3.number(14, weight: .regular)).foregroundStyle(V3.quiet).frame(width: 20, height: 22, alignment: .leading)
                        VStack(alignment: .leading, spacing: 10) {
                            titled(fix.title, fix.tag, bad: fix.fact, weight: .medium)
                            if let quote = fix.quote {
                                Text(verbatim: quote).font(V3.sans(13)).foregroundStyle(V3.fnt).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true)
                                    .padding(.bottom, 4).overlay(alignment: .bottom) { MockStroke.quote.padding(.horizontal, -2) }
                            }
                            if let text = fix.fix {
                                HStack(alignment: .top, spacing: 8) {
                                    MockStroke.arrow.padding(.top, -2)
                                    Text(verbatim: text).font(V3.sans(14)).foregroundStyle(V3.txt).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func button(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 6) { Image(systemName: symbol).font(.system(size: 11)); Text(verbatim: title) } }.buttonStyle(SketchButton(dark: false, minWidth: 0))
    }
    private func link(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 4) { Image(systemName: symbol).font(.system(size: 11)); Text(verbatim: title) } }.buttonStyle(MockLinkStyle(size: 13, color: V3.sub))
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if let play = actions.play {
                button(actions.playing ? "stop.fill" : "play.fill", actions.playing ? "停止播放" : "播放本题录音" + (item.durationMs > 0 ? " \(MockReviewModel.duration(item.durationMs))" : ""), play)
            }
            if let practice = actions.practice { button("target", single ? "再练一次" : "单题练习", practice) }
            Spacer(minLength: 0)
            if let judge = actions.judge { link("pencil", "评分申诉", judge) }
            if let evaluate = actions.evaluate { link("arrow.clockwise", "重新评估", evaluate) }
        }
    }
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

/// 长期记忆更新：读到前和没开时不出现；还在记入时按预计时间再读（Web `useMemoryFeedback`）。
private struct MockMemoryCard: View {
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    @Environment(\.accessibilityReduceMotion) private var still
    let mockID: String
    let revision: String
    /// 第一场模拟面试：第一次打开时压暗整页只亮这一块
    let first: Bool
    @State private var points: [JSONValue]?
    @State private var pending: JSONValue?
    @State private var levels: [JSONValue] = []
    private var coach: CoachSlot { CoachSlot(id: "report-first", user: session.coachUser) }

    var body: some View {
        let rows = MockReviewModel.memory(points: points ?? [], levels: levels)
        Group {
            if let pending { waiting(pending) }
            else if points == nil && levels.isEmpty { EmptyView() }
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
        .task(id: "\(mockID):\(revision)") { await load() }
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

    private func load() async {
        let api = session.api, id = mockID
        guard !id.isEmpty else { return }
        var tries = 0
        while !Task.isCancelled {
            // 两类分开读，互不依赖，一起发；没答好的知识点在单题里，不在这里告知
            async let progress = try? api.careerRequest(path: "/api/memory/feedback", method: "GET", query: ["mock_interview_id": id, "kinds": "progress"], body: nil)
            async let insight = try? api.careerRequest(path: "/api/memory/feedback", method: "GET", query: ["mock_interview_id": id, "kinds": "insight"], body: nil)
            var found: [JSONValue]?, wait: JSONValue?
            for value in [await progress, await insight] {
                guard let value, value["enabled"]?.bool == true, let card = value["card"], card != .null else { continue }
                if card.text("status") == "pending" { wait = card } else { found = (found ?? []) + (card["points"]?.items ?? []) }
            }
            if Task.isCancelled { return }
            if wait == nil {
                let comparison = try? await api.careerRequest(path: "/api/memory/review-comparison", method: "GET", query: ["mock_interview_id": id], body: nil)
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

private struct MockPlanCard: View {
    let plan: [MockReviewModel.Plan]
    let single: Bool
    let again: (count: Int, action: () -> Void)?
    let toggle: (Int, Bool) -> Void
    var body: some View {
        MockSideCard(title: "改进计划", sub: plan.isEmpty ? "暂无改进项" : "已完成 \(plan.filter(\.done).count) / \(plan.count)", art: { HomeDoodleView(id: "g:4", size: 48).opacity(plan.isEmpty ? 0.35 : 1) }) {
            if plan.isEmpty { MockCardPlaceholder(rows: [150, 120, 170], boxes: true, reason: "本场有效回答较少，未能生成改进计划。") }
            else { VStack(spacing: 0) { ForEach(plan) { row($0) } }.padding(.top, -4) }
            if let again {
                VStack(spacing: 8) {
                    Button(action: again.action) {
                        Text(verbatim: single ? "针对本题再练一次" : "针对以上问题再练一场").font(V3.sans(14, weight: .medium)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 36).background(V3.txt, in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain)
                    MockCardNote(text: "\(again.count) 题 · 约 \(again.count * MockHome.minutesPerQuestion) 分钟")
                }.frame(maxWidth: .infinity)
            }
        }
    }

    private func row(_ item: MockReviewModel.Plan) -> some View {
        HStack(spacing: 8) {
            Button { toggle(item.id, !item.done) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        if item.done { RoundedRectangle(cornerRadius: 4).fill(V3.fnt2); Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
                        else { RoundedRectangle(cornerRadius: 4).strokeBorder(V3.fnt2) }
                    }.frame(width: 14, height: 14)
                    Text(verbatim: item.title).font(V3.sans(14)).foregroundStyle(item.done ? V3.quiet : V3.txt).lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.title).accessibilityLabel(item.title).accessibilityValue(item.done ? "已完成" : "未完成")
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

private struct MockResumeCheckCard: View {
    let check: JSONValue?
    let single: Bool
    var body: some View {
        let status = check?.text("status"), items = status == "completed" ? check?["items"]?.items ?? [] : []
        MockSideCard(title: "简历一致性核对", sub: items.isEmpty ? (status == "not_requested" ? "未关联" : "本场未涉及") : "对照项目资料 · \(items.count) 处表述",
                     art: { HomeDoodleView(id: "g:5", size: 48).opacity(items.isEmpty ? 0.35 : 1) }) {
            if items.isEmpty {
                MockCardPlaceholder(rows: [150, 180], boxes: true, reason: status == "not_requested" ? "本场未关联简历或项目资料，暂无法核对经历表述。"
                                    : status == "failed" ? "这次核对没有完成，复盘内容不受影响。" : single ? "本题没有讲到简历里的经历，无需核对。" : "本场没有讲到需要核对的经历表述。")
            } else {
                VStack(alignment: .leading, spacing: 18) { ForEach(Array(items.enumerated()), id: \.offset) { _, item in row(item) } }
            }
        }
    }

    private func row(_ item: JSONValue) -> some View {
        let name = MockReviewModel.checkName(item.text("verdict"))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                MockChip(text: name.text, tone: name.bad ? .bad : .mute).frame(height: 22)
                Text(verbatim: "“\(item.text("claim"))”").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true)
            }
            if let note = item.text("note").nonEmptyValue ?? item.text("quote").nonEmptyValue {
                Text(verbatim: note).font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: 能力评估

private struct MockAbilityTable: View {
    let detail: JSONValue
    let items: [MockReviewItem]
    let few: Bool
    let narrow: Bool

    var body: some View {
        let (rows, missing) = MockReviewModel.abilities(detail, items)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                rule.padding(.bottom, 32)
                HStack(spacing: 8) {
                    Image(systemName: "speedometer").font(.system(size: 13)).accessibilityHidden(true)
                    Text("能力评估").font(V3.sans(16, weight: .medium))
                    Spacer(minLength: 12)
                    Text(verbatim: few ? "\(rows.count) 项有依据 · 题少时只列有依据的能力项" : "\(rows.count) 项 · 由各题评分点汇总，不单独计分").font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
                }.foregroundStyle(V3.txt).frame(height: 24).padding(.bottom, 14)
                rule
                line(Text("能力维度"), Text("表现"), Text("依据"), Text("相关题目")).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 40)
                ForEach(rows) { row in
                    rule
                    line(Text(verbatim: row.label).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt), meter(row.level),
                         Text(verbatim: row.comment).font(V3.sans(14)).foregroundStyle(V3.sub).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true), refs(row))
                        .padding(.vertical, 6).frame(minHeight: 55).accessibilityElement(children: .combine)
                }
                if !missing.isEmpty {
                    rule
                    MockFlow { Text("本场未涉及").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 20).padding(.trailing, 4); ForEach(missing, id: \.self) { tag($0, dashed: true) } }.padding(.top, 14)
                }
            }.padding(.top, 32)
        }
    }

    private var rule: some View { Rectangle().fill(V3.line).frame(height: 1) }

    private func line(_ name: some View, _ level: some View, _ why: some View, _ refs: some View) -> some View {
        HStack(spacing: 0) {
            name.frame(width: 156, alignment: .leading)
            level.frame(width: narrow ? 130 : 174, alignment: .leading)
            if narrow { Spacer(minLength: 0) } else { why.padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .leading) }
            refs.fixedSize()
        }
    }

    private func meter(_ level: MockReviewModel.Ability.Level) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 3) { ForEach(0..<3, id: \.self) { RoundedRectangle(cornerRadius: 2).fill($0 < level.bars ? (level == .weak ? MockReviewTone.warn : .good).color : V3.line).frame(width: 16, height: 6) } }
            Text(verbatim: level.name).font(V3.sans(13)).foregroundStyle(V3.sub)
        }
    }

    private func refs(_ row: MockReviewModel.Ability) -> some View {
        HStack(spacing: 6) { ForEach(row.refs, id: \.self) { if row.all { Text(verbatim: $0).font(V3.sans(12)).foregroundStyle(V3.fnt) } else { tag($0, dashed: false) } } }
    }

    private func tag(_ text: String, dashed: Bool) -> some View {
        Text(verbatim: text).font(V3.sans(12)).foregroundStyle(dashed ? V3.quiet : V3.sub).fixedSize().padding(.horizontal, 6).frame(height: 20)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(V3.cl, style: StrokeStyle(lineWidth: 1, dash: dashed ? [3, 2] : [])))
    }
}
