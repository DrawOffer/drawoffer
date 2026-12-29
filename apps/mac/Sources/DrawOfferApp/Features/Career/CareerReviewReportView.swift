import DrawOfferCore
import SwiftUI

/// 真实面试复盘（Figma 09 · 08；Web `review/ReviewReportPage.tsx`）：和模拟面试同一张复盘页 `MockReviewPage` 与完整问答记录。
/// 这里只管取数、生成、等结果和保存评分；数据由 `RealReviewModel` 整理成复盘页要的样子。
struct CareerReviewReportView: View {
    let sessionID: String
    let api: any APIClient
    let back: () -> Void
    /// 去投递详情里这一轮补记录
    let openRecord: () -> Void
    /// 给这条投递选简历
    let pickResume: () -> Void
    let notice: (String) -> Void

    @State private var session: JSONValue?
    @State private var application: JSONValue = .null
    @State private var context: JSONValue?
    @State private var pastReviews = 0
    @State private var failed = false
    @State private var busy = false
    @State private var confirming = false
    @State private var opened: String?
    /// 完整问答记录盖在复盘上面打开，`at` 是要先定位到的题
    @State private var reading: (at: String?, on: Bool) = (nil, false)
    @State private var judging: MockRV.Question?
    @State private var savingJudge = false
    /// 这次生成的请求号：结果不明时重试沿用，免得扣两次积分
    @State private var attempt: String?
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?

    private var generating: Bool { session?.text("review_status") == "generating" }
    private var company: String { application.text("company_name_snapshot") }
    private var text: String { session?.text("questions_markdown").trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    private var canGenerate: Bool { !text.isEmpty && text.count <= 50_000 }
    private var revision: String { session?["review_report"].map { CareerReview.isV2($0) ? $0.text("generated_at") : "" } ?? "" }

    var body: some View {
        Group {
            if let session { content(session) }
            else if failed {
                GeometryReader { geometry in
                    V3LoadFailed { failed = false; Task { await load() } }.overlay(alignment: .topLeading) { crumb(geometry.size.width) }
                }.background(.white)
            } else { V3Loading("正在打开复盘…").frame(maxWidth: .infinity, maxHeight: .infinity).background(.white) }
        }
        .foregroundStyle(V3.txt)
        .task(id: sessionID) { await load() }
        .task(id: revision) {
            guard !revision.isEmpty else { return }
            async let compared = try? api.send(InterviewSessionAPI.reviewContext(sessionID))
            async let past = try? api.send(InterviewSessionAPI.pastReviews(sessionID))
            let (next, count) = await (compared, past)
            if !Task.isCancelled { context = next; pastReviews = count ?? 0 }
        }
        .task(id: generating) {
            guard generating else { return }
            var tries = 0
            while await Polling.wait(tries, first: 3, cap: 20, topic: "interview_session", ref: sessionID) {
                tries += 1
                await load()
                if !generating { attempt = nil; await api.purgeCache(); return }
            }
        }
        .centeredSheet(item: $judging) { item in
            MockJudgeDialog(question: item, busy: savingJudge, save: { depth, reason in Task { await judge(item.id, depth, reason) } }, close: { judging = nil })
        }
        .centeredSheet(isPresented: $confirming) {
            if let session {
                GenerateReviewSheet(application: application, session: session, markdown: text, stageTitle: session.text("stage_label"), pastReviews: pastReviews, busy: busy,
                                    pickResume: { confirming = false; pickResume() }, close: { confirming = false }, confirm: { Task { await generate() } })
            }
        }
    }

    @ViewBuilder private func content(_ session: JSONValue) -> some View {
        let items = generating ? [] : RealReviewModel.items(session, context: context)
        if !items.isEmpty { report(session, items) }
        else if generating { progress(session) }
        else if session.text("review_status") == "failed" { failure(session) }
        else {
            let old = session["review_report"].map { $0 != .null && !CareerReview.isV2($0) } ?? false
            center(old ? "这是旧版复盘" : text.isEmpty ? "先添加面试记录" : "还没有复盘这场面试",
                   old ? "重新生成后，可以看到每道题答到哪一级、差在哪里，和以往比有没有往前走。" : text.isEmpty ? "录音或回忆笔记都可以，复盘会按每道题来看。" : "看每道题答到哪一级、差在哪里，和以往比有没有往前走。") {
                if text.isEmpty { Button("添加面试记录", action: openRecord).buttonStyle(V3ButtonStyle(kind: .dark, height: 36)) }
                else { FeatureCostLabel(code: "interview_review"); again(old ? "重新生成" : "生成复盘") }
            }
        }
    }

    // MARK: 复盘

    private func report(_ session: JSONValue, _ items: [MockReviewItem]) -> some View {
        let report = session["review_report"] ?? .null, questions = CareerRound.allQuestions(session)
        let entry = { (item: MockReviewItem) in questions.first { $0.id == item.id } }
        let weak = Array(items.filter { $0.outcome.weak }.compactMap(entry).prefix(3))
        // 记录盖在复盘上面，返回时复盘还在原来的位置
        return ZStack {
            MockReviewPage(facts: RealReviewModel.facts(session, application: application, items, context: context), items: items, current: MockReviewModel.firstOpen(items, opened),
                           back: (company, back), open: { opened = $0 }, record: { reading = ($0, true) }, linkResume: pickResume, notice: reminder(session, report),
                           actions: { item in
                               guard let question = entry(item) else { return MockReviewActions() }
                               return MockReviewActions(practice: { practice([question]) }, judge: question.level == nil ? nil : { judging = judged(question) })
                           },
                           again: weak.isEmpty ? nil : (weak.count, { practice(weak) })) {
                HStack(spacing: 0) {
                    Text(verbatim: "依据：" + RealReviewModel.basis(report) + (canGenerate ? " · " : "")).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(2)
                    if canGenerate { Button { confirming = true } label: { Text("重新复盘").underline() }.buttonStyle(MockLinkStyle(size: 12, color: V3.fnt)) }
                }
            }
            .opacity(reading.on ? 0 : 1).allowsHitTesting(!reading.on).accessibilityHidden(reading.on)
            if reading.on {
                MockReviewRecordPage(meta: RealReviewModel.recordMeta(session, application: application), mode: nil, items: items, initial: reading.at,
                                     back: { reading = (nil, false) }, open: { reading = (nil, false); opened = $0 }, load: { _ in nil }, failed: {})
            }
        }
    }

    private func reminder(_ session: JSONValue, _ report: JSONValue) -> MockReviewNotice? {
        let line: (String, String)? = session["review_stale"]?.bool == true ? ("面试记录改过了", "按新记录重新复盘")
            : RealReviewModel.legacy(report) && canGenerate ? ("这份复盘是旧版生成的，没有追问拆分", "重新生成")
            : session.text("review_status") == "failed" ? ("这次重新生成没成功，下面是上一版", "再试一次") : nil
        return line.map { MockReviewNotice(text: $0.0, label: $0.1) { confirming = true } }
    }

    private func practice(_ questions: [CareerRound.ReviewedQuestion]) {
        router?.jump(.mockPractice(MockPracticePlan(back: "\(company) \(session?.text("stage_label") ?? "")", items: questions.map { CareerPractice.item($0, session: sessionID) },
                                                    applicationID: application.display("id").nonEmptyValue)))
    }

    private func judged(_ question: CareerRound.ReviewedQuestion) -> MockRV.Question {
        MockRV.Question(id: question.id, no: question.no, ref: question.id, title: question.title, outcome: MockRV.Outcome(rawValue: question.outcome) ?? .unrecorded, layered: question.layered,
                        level: question.level, aiLevel: question.aiLevel, expected: question.expected, score: question.score, follows: question.follows, turns: [], signals: [], reEvaluated: 0)
    }

    // MARK: 生成中、没生成、失败

    private func center(_ title: String, _ line: String, note: String? = nil, @ViewBuilder actions: () -> some View) -> some View {
        frame {
            Text(verbatim: title).font(V3.serif(22)).padding(.top, 6).accessibilityAddTraits(.isHeader)
            Text(verbatim: line).font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 22).multilineTextAlignment(.center).frame(maxWidth: 460).fixedSize(horizontal: false, vertical: true)
            if let note { Text(verbatim: note).font(V3.sans(12)).foregroundStyle(V3.quiet) }
            HStack(spacing: 10) { actions() }.padding(.top, 8)
        }
    }

    private func crumb(_ width: CGFloat) -> some View {
        MockBackCrumb(label: company.nonEmptyValue ?? "投递详情", current: "面试复盘", action: back).pageTop(38).padding(.leading, V3Page<EmptyView>.gutter(card: width))
    }

    private func frame(@ViewBuilder _ content: () -> some View) -> some View {
        let inner = VStack(spacing: 10) { content() }
        return GeometryReader { geometry in
            inner.padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) { crumb(geometry.size.width) }
        }.background(.white)
    }

    private func again(_ label: String, dark: Bool = true) -> some View {
        Button(label) { confirming = true }.buttonStyle(V3ButtonStyle(kind: dark ? .dark : .ghost, height: 36)).disabled(!canGenerate)
    }

    private func failure(_ session: JSONValue) -> some View {
        let copy = RealReviewModel.failure(session.text("review_error"), short: session["review_progress"]?["short_answers"]?.numberValue.map { Int($0) })
        return center("这次没生成出来", copy.text, note: "面试记录和资料都还在。") {
            switch copy.action {
            case .record: again("再试一次", dark: false); Button("去补充回答", action: openRecord).buttonStyle(V3ButtonStyle(kind: .dark, height: 36))
            case .retry: again("再试一次")
            case .later: again("稍后再试")
            case .new: again("按新记录再复盘")
            }
        }
    }

    private func progress(_ session: JSONValue) -> some View {
        let found = session["review_progress"]?["questions"]?.items ?? []
        return frame {
            CareerReviewSpinner()
            Text("正在复盘").font(V3.serif(22)).padding(.top, 6).accessibilityAddTraits(.isHeader)
            Text(verbatim: found.isEmpty ? "先把面试记录里的题目找出来，再一题一题判到哪一级。可以先离开，好了铃铛会提示。" : "正在按提问顺序整理 · 已画出 \(found.filter { !$0.text("outcome").isEmpty }.count) 题")
                .font(V3.sans(13)).foregroundStyle(V3.sub).lineHeight(13, 22).multilineTextAlignment(.center).frame(maxWidth: 460).fixedSize(horizontal: false, vertical: true)
            if !found.isEmpty {
                MockFlow(spacing: 16, lineSpacing: 8) {
                    ForEach(Array(found.filter { $0.text("kind") != "reverse" }.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 6) { mark(item.text("outcome")); Text(verbatim: item.text("title")).font(V3.sans(12.5)).foregroundStyle(V3.sub).lineLimit(1) }
                    }
                }.frame(maxWidth: 560).padding(.top, 10)
            }
        }
    }

    @ViewBuilder private func mark(_ outcome: String) -> some View {
        Group {
            switch outcome {
            case "reached": Circle().fill(V3.blue)
            case "one_short": Circle().strokeBorder(V3.orange, lineWidth: 2)
            case "missed": Circle().fill(V3.orange)
            default: Circle().strokeBorder(V3.fnt2)
            }
        }.frame(width: 8, height: 8).accessibilityHidden(true)
    }

    // MARK: 请求

    /// 读到了最新内容才返回 true
    @discardableResult private func load() async -> Bool {
        do {
            let detail = try await api.send(InterviewSessionAPI.detail(sessionID))
            guard !Task.isCancelled else { return false }
            guard let loaded = detail["session"], !loaded.text("id").isEmpty else { throw APIError.invalidResponse }
            session = loaded; application = detail["application"] ?? .null; failed = false
            return true
        } catch { if session == nil, !Task.isCancelled { failed = true }; return false }
    }

    private func generate() async {
        guard !busy, canGenerate, !generating, let current = session else { return }
        let request = attempt ?? UUID().uuidString.lowercased()
        attempt = request
        busy = true; defer { busy = false }
        var accepted = false
        do {
            try await api.send(InterviewSessionAPI.generateReview(current, requestID: request))
            accepted = true; opened = nil
        } catch {
            var line = "复盘生成失败，原记录和已有报告已保留。"
            if case APIError.server(let status, let code) = error {
                // 被明确拒绝的换一个请求号；结果不明的沿用
                if [400, 402, 403, 404, 409].contains(status) { attempt = nil }
                if code == "LLM_MODEL_NOT_CONFIGURED" { line = CareerErrors.message(error) } else if let credit = CareerErrors.credit(code) { line = credit }
            }
            if case APIError.unauthorized = error { attempt = nil }
            notice(line)
        }
        // 已经有结果了，下次是新的一次；没读到最新状态时留着，免得重复扣积分
        if await load(), accepted, !generating { attempt = nil }
        confirming = false
    }

    private func judge(_ id: String, _ depth: Int?, _ reason: String?) async {
        guard !savingJudge, let current = session, let question = RealReviewModel.question(current, id) else { return }
        savingJudge = true; defer { savingJudge = false }
        do {
            let note = try await api.send(InterviewSessionAPI.judge(current, question: question, depth: depth, reason: reason))
            session = RealReviewModel.replacing(session ?? current, note: note, key: question.text("key"))
            judging = nil
        } catch {
            if case APIError.server(409, _) = error { notice("这题在别的页面改过了，请刷新后再试。") } else { notice("保存失败，请稍后重试。") }
        }
    }
}

/// 复盘生成中的转圈（Web `.rv-spin`）。
private struct CareerReviewSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
            ZStack {
                Circle().stroke(V3.blueSoft, lineWidth: 2)
                Circle().trim(from: 0, to: 0.25).stroke(V3.blue, lineWidth: 2)
                    .rotationEffect(.degrees(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360))
            }
        }.frame(width: 26, height: 26).accessibilityHidden(true)
    }
}
