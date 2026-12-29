import DrawOfferCore
import SwiftUI

/// 笔试复盘（Web `written/WrittenReviewPage.tsx` + `writtenReview.css`）：左边答题卡和需要复习的知识点，右边按错题、未作答、全部逐题看答案、错因和解析。
/// 判错的题可以改判为答对，不影响积分。
struct WrittenReviewPage: View {
    let application: JSONValue
    let detail: JSONValue
    let stageName: String
    /// 判题开放时，补过题或改过作答可以再判一次
    let judgeable: Bool
    let api: any APIClient
    let back: () -> Void
    /// 去录题页：给题目 id 时翻到那一题，nil 是新增
    let edit: (String?) -> Void
    let judge: () -> Void
    let practice: ([String]) -> Void
    let changed: () -> Void
    let notice: (String) -> Void

    private enum Tab: String { case wrong, blank, all }
    private struct Goal: Equatable { let id: String; let stamp = UUID() }

    @State private var picked: Tab? = nil
    @State private var marking = false
    /// 改判后接口返回的题：上层重新读到之前先用它，锁版本才是新的
    @State private var marked: [String: JSONValue] = [:]
    @State private var goal: Goal? = nil

    private var sessionID: String { detail["session"]?.display("id") ?? "" }

    private var test: WrittenTest {
        guard !marked.isEmpty, case .object(var root) = detail, case .object(var session) = root["session"] ?? .null else {
            return WrittenTest(session: nil, detail: detail)
        }
        session["written_questions"] = .array((session["written_questions"]?.items ?? []).map { marked[$0.display("id")] ?? $0 })
        root["session"] = .object(session)
        return WrittenTest(session: nil, detail: .object(root))
    }

    var body: some View {
        let test = self.test
        let points = test.points
        let tabs = tabList(test.questions)
        let tab = tabs.first { $0.key == picked } ?? tabs[0]
        ScrollViewReader { proxy in
            WrittenPageScroll { width in
                topBar
                head(test, points: points, width: width)
                WrittenColumns(width: width) {
                    side(test, points: points, items: tab.items)
                } main: {
                    main(test, tabs: tabs, tab: tab, narrow: width < 640)
                }
            }
            // 从答题卡点过来：先换到有这一题的页签，画好以后再滚过去
            .onChange(of: goal) { _, goal in
                guard let goal else { return }
                Task { @MainActor in withAnimation { proxy.scrollTo(goal.id, anchor: .top) } }
            }
        }
        .onChange(of: detail) { _, _ in marked = [:] }
    }

    private func tabList(_ questions: [WrittenQuestion]) -> [(key: Tab, label: String, items: [WrittenQuestion])] {
        [(key: Tab.wrong, label: "错题", items: questions.filter { $0.mark == .wrong }),
         (key: Tab.blank, label: "未作答", items: questions.filter { $0.mark == .blank }),
         (key: Tab.all, label: "全部", items: questions)]
            .filter { $0.key == .all || !$0.items.isEmpty }
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            MockBackCrumb(label: "投递详情", action: back)
            Spacer(minLength: 0)
            WrittenPaperBar(application: application, sessionID: sessionID, version: detail, api: api, notice: notice)
        }
        .frame(minHeight: 32)
    }

    private func head(_ test: WrittenTest, points: [WrittenTest.Point], width: CGFloat) -> some View {
        let phase = test.phase
        let chosen = Array(points.prefix(MockStart.practiceMax))
        let rejudge = judgeable && (phase == .changed || phase == .failed)
        let date = CareerApplication.date(detail["session"]?.text("start_at") ?? "").map { SpokenTime.dateText($0) } ?? ""
        let meta = [application.text("company_name_snapshot"), application.text("job_title_snapshot"), date + stageName].joined(separator: " · ")
        return WrittenHead(lead: "", mark: "笔试复盘", meta: meta, art: "dlg-judge", width: width) {
            if !chosen.isEmpty {
                Button("练习这 \(chosen.count) 个知识点") { practice(chosen.map(\.name)) }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 131))
            }
            if rejudge {
                Button(phase == .failed ? "重新判题" : "再次判题", action: judge)
                    .buttonStyle(V3ButtonStyle(kind: chosen.isEmpty ? .dark : .ghost, height: 36, width: 131))
            }
        }
    }

    // MARK: 答题卡

    private func goTo(_ question: WrittenQuestion, in items: [WrittenQuestion]) {
        if !items.contains(where: { $0.id == question.id }) { picked = .all }
        goal = Goal(id: question.id)
    }

    private func side(_ test: WrittenTest, points: [WrittenTest.Point], items: [WrittenQuestion]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("答题卡").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt)
                Spacer()
                Text("\(test.questions.count) 题").font(V3.sans(14)).foregroundStyle(V3.sub)
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(test.groups) { group in card(group, items: items) }
            }.padding(.top, 21)
            V3TextLink(title: "补充题目 →", chevron: false) { edit(nil) }.padding(.top, 31)
            if !points.isEmpty { review(points, items: items) }
        }
    }

    private func card(_ group: WrittenTest.Group, items: [WrittenQuestion]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(group.kind.name).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                Spacer()
                Text(group.result).font(V3.sans(12)).foregroundStyle(V3.fnt)
            }.frame(height: 22)
            FlowLayout(spacing: 10, lineSpacing: 12) {
                ForEach(group.questions) { question in
                    Button { goTo(question, in: items) } label: {
                        WrittenNumberDot(no: question.no, mark: question.mark).contentShape(Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("第 \(question.no) 题，\(word(question.mark))")
                }
            }
        }
    }

    private func word(_ mark: WrittenQuestion.Mark) -> String {
        switch mark { case .correct: "答对"; case .wrong: "答错"; case .blank: "未作答"; case .none: "待判题" }
    }

    private func review(_ points: [WrittenTest.Point], items: [WrittenQuestion]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(V3.cl).frame(height: 1)
            Text("需要复习").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).frame(height: 24).padding(.top, 23)
            VStack(spacing: 0) {
                ForEach(points) { point in
                    HoverRegion { hovering in
                        Button { goTo(point.questions[0], in: items) } label: {
                            HStack(spacing: 16) {
                                Text(point.name).font(V3.sans(14)).foregroundStyle(hovering ? V3.link : V3.txt).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(point.place).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).fixedSize()
                            }.frame(minHeight: 36).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(point.name)
                    }
                }
            }.padding(.top, 12)
        }.padding(.top, 24)
    }

    // MARK: 逐题解析

    private func main(_ test: WrittenTest, tabs: [(key: Tab, label: String, items: [WrittenQuestion])],
                      tab: (key: Tab, label: String, items: [WrittenQuestion]), narrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                HStack(spacing: 31) {
                    ForEach(tabs, id: \.key) { item in tabButton(item.key, "\(item.label) \(item.items.count)", on: item.key == tab.key) }
                }
                Spacer(minLength: 0)
                if test.tally.judged > 0 { score(test.tally, narrow: narrow) }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(tab.items.enumerated()), id: \.element.id) { index, question in
                    if index > 0 { Rectangle().fill(V3.cl).frame(height: 1) }
                    WrittenReviewQuestion(question: question, narrow: narrow, busy: marking, edit: { edit(question.id) },
                                          mark: { value in Task { await mark(question, value) } })
                        .padding(.top, index == 0 ? 32 : 29).padding(.bottom, 24)
                        .id(question.id)
                }
            }
        }
    }

    private func tabButton(_ key: Tab, _ title: String, on: Bool) -> some View {
        Button { picked = key } label: {
            Text(title).font(V3.sans(14, weight: on ? .medium : .regular)).foregroundStyle(on ? V3.txt : V3.sub)
                .frame(height: 24).padding(.bottom, 9)
                .overlay(alignment: .bottom) { if on { WrittenStroke(name: "written-pick", height: 8) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func score(_ tally: WrittenTest.Tally, narrow: Bool) -> some View {
        Text("\(tally.correct)/\(tally.judged)").font(V3.serif(narrow ? 32 : 40)).monospacedDigit().foregroundStyle(SketchTone.accent.color)
            .frame(minWidth: 96).frame(height: 42).padding(.bottom, 14)
            .overlay(alignment: .bottom) { CareerArt("score-line", width: 96, height: 16) }
            .padding(.top, -9).padding(.trailing, -14)
            .accessibilityLabel("答对 \(tally.correct)/\(tally.judged) 题")
    }

    private func mark(_ question: WrittenQuestion, _ correctness: String) async {
        guard !marking else { return }
        marking = true; defer { marking = false }
        do {
            let updated = try await api.send(WrittenAPI.mark(sessionID, question: question.id, answer: question.raw["answer"] ?? .null,
                                                             correctness: correctness, lockVersion: question.raw["lock_version"] ?? .number(1)))
            if updated != .null { marked[question.id] = updated }
            changed()
            notice(correctness == "correct" ? "第 \(question.no) 题已改判为答对" : "第 \(question.no) 题已恢复原来的判定")
        } catch {
            notice(WrittenErrors.message(error))
            changed()
        }
    }
}

/// 一道题的解析。
private struct WrittenReviewQuestion: View {
    let question: WrittenQuestion
    let narrow: Bool
    let busy: Bool
    let edit: () -> Void
    let mark: (String) -> Void

    private enum Row: Int, Identifiable {
        case answer, unclear, mistake, reference, explanation, point
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .answer: "我的作答"
            case .unclear: "判定"
            case .mistake: "错因"
            case .reference: "参考答案"
            case .explanation: "解析"
            case .point: "知识点"
            }
        }
    }

    private var code: Bool { question.kind == .algorithm }
    private var reference: String? {
        guard !question.kind.choice, let text = question.judge?.reference.nonEmptyValue,
              question.mark != .correct || code || question.kind == .essay else { return nil }
        return text
    }

    private var rows: [Row] {
        let answered = !question.kind.choice && question.answer != nil
        var rows: [Row] = []
        if answered { rows.append(.answer) }
        if question.judge?.outcome == "unclear" { rows.append(.unclear) }
        if question.mark == .wrong && question.judge?.mistake != nil { rows.append(.mistake) }
        // 没作答的题先看答案，作答过的先看解析
        if reference != nil && !answered { rows.append(.reference) }
        if question.judge?.explanation.isEmpty == false { rows.append(.explanation) }
        if reference != nil && answered { rows.append(.reference) }
        if question.judge?.point != nil { rows.append(.point) }
        return rows
    }

    /// 改判为答对 / 撤销改判
    private var action: (title: String, value: String, blue: Bool)? {
        if question.mark == .wrong { return ("改判为答对", "correct", true) }
        return question.overruled ? ("撤销改判", "wrong", false) : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Text("\(question.no)").font(V3.serif(20)).fontWeight(.semibold).frame(width: narrow ? 28 : 40, alignment: .leading)
                Text(question.stem).font(V3.serif(20)).fontWeight(.semibold).lineHeight(20, 28, .serif)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                Text(caption).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 28).padding(.leading, 16).fixedSize()
            }
            .foregroundStyle(V3.txt)
            detail.padding(.leading, narrow ? 0 : 40)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var caption: String {
        [question.kind.name, question.overruled ? "已改判" : question.judge == nil ? "待判题" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    private var detail: some View {
        let rows = self.rows
        return VStack(alignment: .leading, spacing: 0) {
            if question.kind.choice { options.padding(.top, 20).padding(.leading, -4) }
            if !rows.isEmpty || action != nil {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(rows) { row in
                        HStack(alignment: .top, spacing: 0) {
                            Text(row.label).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(width: 64, height: 22, alignment: .leading)
                            value(row).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if question.judge?.point == nil, let action { link(action).frame(maxWidth: .infinity, alignment: .trailing) }
                }.padding(.top, 25)
            }
            if question.mark == .blank || question.judge?.outcome == "unclear" {
                V3TextLink(title: question.mark == .blank ? "填写作答 →" : "补全题目 →", chevron: false, action: edit).padding(.top, 24)
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(question.optionStates.enumerated()), id: \.element.id) { index, option in
                let label = [option.picked ? "我的作答" : nil, option.right == true && !question.overruled ? "正确答案" : nil].compactMap { $0 }.joined(separator: " · ")
                HStack(alignment: .top, spacing: 0) {
                    WrittenPickMark(multiple: question.kind == .multiple, picked: option.picked, seed: question.no * 7 + index + 1, verdict: option.right)
                        .padding(.top, 1).frame(width: 36, alignment: .leading)
                    Text(option.letter).frame(width: 15, height: 22, alignment: .leading)
                    optionText(option.text, label).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(V3.sans(14)).foregroundStyle(V3.txt)
            }
        }
    }

    private func optionText(_ text: String, _ label: String) -> Text {
        label.isEmpty ? Text(text) : Text(text) + Text("      " + label).font(V3.sans(12)).foregroundColor(V3.fnt)
    }

    @ViewBuilder private func value(_ row: Row) -> some View {
        switch row {
        case .answer: passage(question.answer ?? "", quote: question.mark == .wrong ? question.judge?.quote : nil, color: V3.txt)
        case .unclear: paragraph("题目条件不完整，未判对错", color: V3.sub)
        case .mistake: paragraph(question.judge?.mistake ?? "", color: V3.sub)
        case .reference: passage(reference ?? "", quote: nil, color: V3.sub)
        case .explanation: paragraph(question.judge?.explanation ?? "", color: V3.sub)
        case .point:
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                paragraph(question.judge?.point ?? "", color: V3.txt).frame(maxWidth: .infinity, alignment: .leading)
                if let action { link(action) }
            }
        }
    }

    private func paragraph(_ text: String, color: Color) -> some View {
        Text(text).font(V3.sans(14)).foregroundStyle(color).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    /// 作答或参考答案：代码用等宽字，出错的那一段画线。
    private func underlined(_ text: String, _ quote: String?) -> AttributedString {
        var result = AttributedString(text)
        if let quote, let range = result.range(of: quote) { result[range].underlineStyle = Text.LineStyle(pattern: .solid, color: SketchTone.accent.color) }
        return result
    }

    @ViewBuilder private func passage(_ text: String, quote: String?, color: Color) -> some View {
        let marked = underlined(text, quote)
        if code {
            Text(marked).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(V3.txt).lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .padding(.leading, 16).padding(.bottom, 5)
                .overlay(alignment: .leading) { Rectangle().fill(V3.cl).frame(width: 1) }
        } else {
            Text(marked).font(V3.sans(14)).foregroundStyle(color).lineHeight(14, 22).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    private func link(_ action: (title: String, value: String, blue: Bool)) -> some View {
        Button(action.title) { mark(action.value) }
            .buttonStyle(.plain).font(V3.sans(13)).foregroundStyle(action.blue ? V3.link : V3.sub).fixedSize().disabled(busy)
    }
}

// MARK: - 投稿（Web `written/WrittenPaperAction.tsx`）

/// 笔试复盘右上角：把这场的题投给其他人参考。投过以后写审核到哪一步，可以撤回。
private struct WrittenPaperBar: View {
    let application: JSONValue
    let sessionID: String
    /// 题目改过以后重新读能投几题
    let version: JSONValue
    let api: any APIClient
    let notice: (String) -> Void
    @State private var state: WrittenPaperState?
    @State private var submitting = false
    @State private var withdrawing = false
    @State private var busy = false

    var body: some View {
        HStack(spacing: 8) {
            if let state, state.ready { actions(state) }
        }
        // 读不到时不出现投稿，不影响看复盘
        .task(id: version) { await reload() }
        .centeredSheet(isPresented: $submitting) {
            if let state {
                WrittenPaperSubmitSheet(application: application, state: state, api: api, close: { submitting = false }) {
                    self.state = try await api.send(WrittenAPI.submitPaper(sessionID))
                    submitting = false
                    notice("投稿已提交，审核结果会通知你")
                }
            }
        }
        .centeredConfirmation("撤回这份投稿？", isPresented: $withdrawing) {
            Button("撤回投稿", role: .destructive) { Task { await withdraw() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("撤回后其他人不再看到这些题目，这场笔试不能再次投稿。")
        }
    }

    @ViewBuilder private func actions(_ state: WrittenPaperState) -> some View {
        let status = state.paper?.status
        if let label = label(state) { Text(label).font(V3.sans(14)).foregroundStyle(V3.sub).lineLimit(1).frame(maxWidth: 420, alignment: .trailing).help(label) }
        if (status == nil || status == "rejected") && state.questionCount > 0 {
            Button(status == nil ? "投稿笔试题" : "重新投稿") { submitting = true }.buttonStyle(V3ButtonStyle(kind: .ghost)).titleRowControl()
        }
        if status == "pending" || status == "published" {
            Button("撤回投稿") { if status == "published" { withdrawing = true } else { Task { await withdraw() } } }
                .buttonStyle(V3ButtonStyle(kind: .ghost)).disabled(busy).titleRowControl()
        }
    }

    private func label(_ state: WrittenPaperState) -> String? {
        switch state.paper?.status {
        case "pending": "笔试题审核中"
        case "published": state.paper?.open == true ? "笔试题已公开" : "笔试截止后公开"
        case "withdrawn": "投稿已撤回"
        default: state.paper?.resultText?.nonEmptyValue
        }
    }

    private func reload() async {
        if let next = try? await api.send(WrittenAPI.paper(sessionID)) { state = next }
    }

    private func withdraw() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            try await api.send(WrittenAPI.withdrawPaper(sessionID))
            notice("投稿已撤回")
        } catch {
            notice(WrittenErrors.message(error))
        }
        await reload()
    }
}

private struct WrittenPaperSubmitSheet: View {
    let application: JSONValue
    let state: WrittenPaperState
    let api: any APIClient
    let close: () -> Void
    let submit: @MainActor () async throws -> Void
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        FlowDialog(art: .plane, problem: error, busy: busy) {
            FlowJobLine(application: application, api: api)
        } title: {
            FlowTitle(lead: "投稿", mark: "笔试题")
        } fields: {
            FlowFact(label: "题目", value: "\(state.questionCount) 题")
            if state.unreadableCount > 0 { FlowFact(label: "未补全，不投稿", value: "\(state.unreadableCount) 题") }
            FlowFact(label: "公开内容", value: state.answerCount > 0 ? "题目和参考答案" : "仅题目")
            FlowFact(label: "公开时间", value: "审核通过且笔试截止后")
        } foot: {
            Spacer(minLength: 0)
            Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 72)).disabled(busy).keyboardShortcut(.cancelAction)
            Button(busy ? "正在提交…" : "提交投稿") { Task { await send() } }
                .buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 108)).disabled(busy).keyboardShortcut(.defaultAction)
        }
    }

    private func send() async {
        busy = true; error = nil
        do { try await submit() }
        catch { self.error = WrittenErrors.message(error); busy = false }
    }
}

// MARK: - 复盘页和录题页共用

/// 出错时的说法（Web `requestErrorMessage`、`creditErrorMessage` 里和笔试有关的几条）。
enum WrittenErrors {
    private static let messages: [String: String] = [
        "CREDIT_INSUFFICIENT": "积分不足，本次 AI 请求没有发出。",
        "PAID_CREDIT_REQUIRED": "这项功能需要开通会员后使用。",
        "INTERVIEW_EDIT_CONFLICT": "这条面试已在其他页面更新，请刷新后再试。",
        "INTERVIEW_IMPORT_IMAGE_TOO_LARGE": "照片超过 5 MB，请压缩后重新上传。",
        "INTERVIEW_IMPORT_IMAGE_INVALID": "照片无法读取，请更换后重新上传。",
        "INTERVIEW_IMPORT_FAILED": "识别未完成，请重新上传。",
        "INTERVIEW_IMPORT_TIMEOUT": "识别超时，请重新上传。",
        "INTERVIEW_IMPORT_MODEL_NOT_CONFIGURED": "识别服务暂不可用，请稍后重试。",
        "INTERVIEW_WRITTEN_QUESTION_LIMIT": "一场笔试最多保存 100 道题。",
        "INTERVIEW_WRITTEN_QUESTION_INVALID": "题目内容过长或作答与选项不符，请修改后保存。",
        "INTERVIEW_WRITTEN_QUESTION_NOT_FOUND": "部分题目已在其他页面删除，请刷新后重试。",
        "INTERVIEW_WRITTEN_JUDGE_NOTHING": "题目都已判过，没有需要重新判定的内容。",
        "INTERVIEW_WRITTEN_JUDGE_UNAVAILABLE": "判题暂不可用，请稍后重试。",
        "WRITTEN_PAPER_EXISTS": "这场笔试已经投稿过，请刷新后查看。",
        "WRITTEN_PAPER_EMPTY": "没有可以投稿的题目，请先补全题目。",
        "WRITTEN_PAPER_STATE_CONFLICT": "投稿状态已更新，请刷新后重试。",
        "WRITTEN_PAPER_NOT_FOUND": "投稿已撤回，请刷新后查看。",
    ]
    static func message(_ error: Error) -> String {
        if case APIError.server(_, let code) = error, let text = messages[code] { return text }
        return CareerErrors.message(error)
    }
}

/// 整页滚动：左右留白同投递详情；`content` 拿到内容区宽。
struct WrittenPageScroll<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content
    @Environment(\.titleRowTaken) private var taken
    var body: some View {
        GeometryReader { geometry in
            let gutter = V3Page<EmptyView>.gutter(card: geometry.size.width)
            let width = max(0, geometry.size.width - gutter * 2)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content(width) }
                    .frame(width: width, alignment: .leading)
                    .padding(.horizontal, gutter).padding(.top, TitleRow.top(40, taken: taken)).padding(.bottom, 39)
            }
        }
        .background(.white).foregroundStyle(V3.txt)
    }
}

/// 衬线标题（画线的那一段）、一行说明、按钮，右上角一张插画（Web `.we-head`）。
struct WrittenHead<Actions: View>: View {
    let lead: String
    let mark: String
    let meta: String
    let art: String
    let width: CGFloat
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        let narrow = width < 640
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(lead)
                Text(mark).overlay(alignment: .bottom) { WrittenStroke(name: "title-line", directory: "Branding/Flow", height: 14).offset(y: 9) }
            }
            .font(V3.serif(narrow ? 30 : 36)).lineLimit(1).frame(height: 46).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Text(meta).font(V3.sans(14)).foregroundStyle(V3.sub).lineLimit(narrow ? nil : 1).frame(minHeight: 22).padding(.top, 14)
            HStack(spacing: 12) { actions() }.frame(minHeight: 36).padding(.top, 18)
        }
        .padding(.trailing, narrow ? 0 : 200).padding(.top, 20).padding(.bottom, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if !narrow { CareerArt(art, width: 176, height: 139).padding(.top, 20).allowsHitTesting(false) }
        }
    }
}

/// 纸面分两栏（Web `.we-sheet`）：左 372，右边占满；内容区不到 980 时上下排。
struct WrittenColumns<Side: View, Main: View>: View {
    let width: CGFloat
    @ViewBuilder let side: () -> Side
    @ViewBuilder let main: () -> Main

    var body: some View {
        Group {
            if width < 980 {
                VStack(alignment: .leading, spacing: 0) {
                    padded(side(), top: 39, leading: 44, bottom: 40, trailing: 44)
                    Rectangle().fill(V3.cl).frame(height: 1)
                    padded(main(), top: 39, leading: 43, bottom: 46, trailing: 43)
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    padded(side(), top: 39, leading: 44, bottom: 40, trailing: 44)
                        .frame(width: 372).frame(minHeight: 600, maxHeight: .infinity, alignment: .top)
                    padded(main(), top: 39, leading: 44, bottom: 46, trailing: 43)
                        .frame(maxWidth: .infinity, minHeight: 600, maxHeight: .infinity, alignment: .topLeading)
                        .overlay(alignment: .leading) { Rectangle().fill(V3.cl).frame(width: 1).padding(.top, 47).padding(.bottom, 48) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(RoundedRectangle(cornerRadius: 4).fill(.white).shadow(color: .black.opacity(0.06), radius: 12, y: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(V3.line).allowsHitTesting(false))
    }

    private func padded(_ content: some View, top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) -> some View {
        let narrow = width < 640
        return content
            .padding(EdgeInsets(top: narrow ? 24 : top, leading: narrow ? 20 : leading, bottom: narrow ? 24 : bottom, trailing: narrow ? 20 : trailing))
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// 拉伸着画的一笔（标题下的线、选中项下的线、没认出来的黄底）。
struct WrittenStroke: View {
    let name: String
    var directory = "Career/Sheet"
    let height: CGFloat
    var body: some View {
        if let image = BundledImage.named(name, "svg", in: directory) {
            Image(nsImage: image).resizable().frame(height: height).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
