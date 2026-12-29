import DrawOfferCore
import SwiftUI

/// 面试复盘（Figma 09 · 08、09；Web `mock-interview/v2/ReportV2.tsx`）：读这一场，给复盘页和完整问答记录接上动作——
/// 回放录音、修改识别稿后重新评分、评分申诉、改进计划打勾、删除本场和录音、再练没达标的题。
struct MockReportV2: View {
    @Environment(SessionStore.self) private var session
    let id: String
    /// 从全部面试记录打开的回全部面试记录，其余回模拟面试首页
    let back: (label: String, action: () -> Void)
    var changed: () -> Void = {}
    /// 「练这 N 道」「练这一处」：带着题目进面试设置（Figma 09 · 02 配置页的练习卡）。
    var practicePlan: (MockPracticePlan) -> Void = { _ in }

    private static let maxReEvaluate = 3
    private enum Removing: String, Identifiable { case recordings, session; var id: String { rawValue } }

    @State private var detail: JSONValue?
    @State private var context: JSONValue?
    @State private var failed: String?
    @State private var question: String?
    @State private var reading: (at: String?, on: Bool) = (nil, false)
    @State private var judging: MockRV.Question?
    @State private var editing: MockRV.Question?
    @State private var rescoring: MockRV.Question?
    @State private var removing: Removing?
    @State private var saving = false
    @State private var notice: MockNotice?
    @State private var player = InterviewerVoice()
    @State private var playing: String?
    /// 准备度现在的数（长期记忆里这个投递的目标），读到哪一键的（投递:练前）
    @State private var readinessAfter: (key: String, value: Double?)?

    private var reportShown: Bool { detail.map { $0["report"] != nil && $0["report"] != .null } ?? false }

    var body: some View {
        Group {
            if let detail, let view = MockRV.view(detail, context: context) {
                content(detail, view)
            } else if let detail {
                VStack(spacing: 12) {
                    Text("这场还没有评估报告").font(V3.serif(22)).foregroundStyle(MockPalette.ink)
                    Button("刷新") { self.detail = nil; Task { await load() } }.buttonStyle(MockPillStyle(kind: .ghost))
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.white).id(detail.display("id"))
            } else if let failed {
                VStack(spacing: 10) {
                    Text(failed.contains("不存在") ? "找不到这场模拟面试" : "模拟面试没有加载出来").font(V3.serif(22)).foregroundStyle(MockPalette.ink)
                    Text(verbatim: failed).font(V3.sans(13)).foregroundStyle(MockPalette.sub)
                    Button("返回\(back.label)", action: back.action).buttonStyle(MockPillStyle()).padding(.top, 6)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
            } else { V3Loading("正在打开复盘…").frame(maxWidth: .infinity, maxHeight: .infinity).background(.white) }
        }
        .overlay { MockNoticeToast(notice: $notice) }
        .coachMarkHost()
        // 看过任意一份报告后，首页就从“报告好了”换成记忆首页（Web `FIRST_REPORT_SEEN`；与 HomeMemoryView 同一个键）
        .onChange(of: reportShown, initial: true) { _, shown in
            if shown, !session.coachUser.isEmpty { UserDefaults.standard.set(true, forKey: CoachGuide.firstReportSeenKey(session.coachUser)) }
        }
        .task(id: id) { await load() }
        .task(id: "\(id)-\(detail?["report"]?["total_score"]?.numberValue ?? -1)") { await loadContext() }
        .task(id: readinessKey) { await loadReadiness() }
        .onDisappear { player.stop() }
        .centeredSheet(item: $judging) { item in
            MockJudgeDialog(question: item, busy: saving, save: { depth, reason in Task { await saveJudge(item, depth, reason) } }, close: { judging = nil })
        }
        .centeredSheet(item: $editing) { item in
            MockEditDialog(question: item, remaining: remaining(item), busy: saving, save: { drafts in Task { await saveEdit(item, drafts) } }, close: { editing = nil })
        }
        .centeredSheet(item: $rescoring) { item in
            MockConfirmCard(title: "重新评估这一题？", desc: "按同一份回答重新评一次，不另扣积分。这一题还能重新评估 \(remaining(item)) 次。", confirm: "重新评估", busy: saving, busyLabel: "正在评估…",
                            onConfirm: { Task { await rescore(item) } }, onCancel: { rescoring = nil })
        }
        .centeredSheet(item: $removing) { kind in
            if kind == .recordings {
                MockConfirmCard(title: "删除本场录音？", desc: "录音删除后不能恢复，识别文字和评估结果都会保留。", confirm: "删除录音", danger: true, busy: saving, busyLabel: "正在删除…",
                                onConfirm: { Task { await removeRecordings() } }, onCancel: { removing = nil })
            } else {
                MockConfirmCard(title: "删除这场模拟面试？", desc: "删除后这场的问答、录音和复盘都不能恢复。", confirm: "删除", danger: true, busy: saving, busyLabel: "正在删除…",
                                onConfirm: { Task { await removeSession() } }, onCancel: { removing = nil })
            }
        }
    }

    @ViewBuilder private func content(_ detail: JSONValue, _ view: MockRV.View) -> some View {
        let items = MockReviewModel.items(detail, context: context)
        let entry = { (item: MockReviewItem) in view.questions.first { $0.id == item.id } }
        let weak = items.filter { !$0.intro && $0.outcome.weak }.compactMap(entry)
        let anyRecording = detail.text("answer_mode") == "voice" && view.questions.contains { hasRecording($0, detail) }
        // 记录盖在复盘上面，返回时复盘还在原来的位置
        ZStack {
            MockReviewPage(facts: MockReviewModel.facts(detail, items, context: context), items: items, readiness: readiness, current: MockReviewModel.firstOpen(items, question), back: back,
                           open: { question = $0 }, record: { id in stopQuestion(); reading = (id, true) }, remove: { removing = .session },
                           actions: { item in entry(item).map { actions($0, detail, view) } ?? MockReviewActions() },
                           again: weak.isEmpty ? nil : (min(3, weak.count), { start(weak, detail, view) }),
                           toggle: { index, done in Task { await setDone(index, done) } }) {
                if anyRecording {
                    Button { removing = .recordings } label: { Text("删除本场录音").underline() }.buttonStyle(MockLinkStyle(size: 12, color: V3.fnt))
                }
            }
            .opacity(reading.on ? 0 : 1).allowsHitTesting(!reading.on).accessibilityHidden(reading.on)
            if reading.on {
                MockReviewRecordPage(meta: MockReviewModel.recordMeta(detail), mode: detail.text("answer_mode") == "voice" ? .voice : .text, deleted: detail["recordings_deleted"]?.bool == true, items: items, initial: reading.at, back: { reading = (nil, false) }, open: { id in reading = (nil, false); question = id },
                                     load: { await recording($0) }, failed: { notice = MockNotice(title: "这段录音放不了") })
            }
        }
    }

    private func hasRecording(_ q: MockRV.Question, _ detail: JSONValue) -> Bool { detail["recordings_deleted"]?.bool != true && q.turns.contains(where: \.hasRecording) }

    private func actions(_ q: MockRV.Question, _ detail: JSONValue, _ view: MockRV.View) -> MockReviewActions {
        let editable = detail["recordings_deleted"]?.bool != true && q.turns.contains(where: \.editable)
        return MockReviewActions(
            playing: playing == q.id,
            play: detail.text("answer_mode") == "voice" && hasRecording(q, detail) ? { toggle(q) } : nil,
            practice: { start([q], detail, view) },
            judge: q.level != nil ? { judging = q } : nil,
            evaluate: remaining(q) > 0 ? { if editable { editing = q } else { rescoring = q } } : nil)
    }

    // MARK: 准备度

    /// 练前的数在报告里（`report.readiness_before`），现在的数从长期记忆读；没挂投递或报告里没有练前的数就不读。
    private var readinessKey: String {
        guard let detail, let application = detail.display("job_application_id").nonEmptyValue,
              let before = detail["report"]?["readiness_before"]?.numberValue else { return "" }
        return "\(application):\(before)"
    }

    /// 任一边没有就不写（Web `useReadiness`）。
    private var readiness: (before: Double, after: Double)? {
        let key = readinessKey
        guard !key.isEmpty, readinessAfter?.key == key, let before = detail?["report"]?["readiness_before"]?.numberValue, let after = readinessAfter?.value else { return nil }
        return (before, after)
    }

    private func loadReadiness() async {
        let key = readinessKey
        guard !key.isEmpty, let application = key.split(separator: ":").first.map(String.init) else { return }
        guard let json = try? await session.api.careerRequest(path: "/api/memory/summary", method: "GET", query: ["application_id": application], body: nil),
              !Task.isCancelled else { return }
        readinessAfter = (key, MemorySummary(json: json).readinessValue(applicationID: application))
    }

    // MARK: 动作

    private func start(_ questions: [MockRV.Question], _ detail: JSONValue, _ view: MockRV.View) {
        guard !questions.isEmpty else { return }
        practicePlan(MockPracticePlan(back: view.title, items: questions.prefix(3).map { MockRV.practiceItem($0, origin: "mock:\(id)") },
                                      applicationID: detail.display("job_application_id").nonEmptyValue,
                                      interviewType: detail.text("interview_type").nonEmptyValue, difficulty: detail.text("difficulty").nonEmptyValue,
                                      mode: detail.text("answer_mode").nonEmptyValue, resumeID: detail.display("resume_id").nonEmptyValue))
    }

    private func remaining(_ item: MockRV.Question) -> Int { max(0, Self.maxReEvaluate - item.reEvaluated) }

    private func call(_ path: String, _ method: String = "POST", _ body: JSONValue? = nil) async throws -> JSONValue {
        try await session.api.careerRequest(path: "/api/mock-interviews/\(id)\(path)", method: method, query: [:], body: body)
    }

    private func load() async {
        #if DEBUG
        if let file = ProcessInfo.processInfo.environment["DRAWOFFER_MOCK_FIXTURE"], let data = FileManager.default.contents(atPath: file),
           let value = try? JSONValue(data: data) { detail = value["mock_interview"]; return }
        #endif
        do { detail = try await call("", "GET")["mock_interview"]; failed = nil } catch { failed = MockInterviewText.error(error) }
    }

    /// 「和以往比」的数据；拿不到时报告照常，只是不写以往。
    private func loadContext() async {
        guard detail != nil else { return }
        context = try? await session.api.careerRequest(path: "/api/mock-interviews/review-context", method: "GET", query: ["kind": "mock", "id": id], body: nil)
    }

    private func recording(_ turn: String) async -> Data? {
        try? await session.api.mockAudio(path: "/api/mock-interviews/\(id)/questions/\(turn)/recording", method: "GET", body: nil)
    }

    private func stopQuestion() { player.stop(); playing = nil }

    private func toggle(_ item: MockRV.Question) {
        let again = playing == item.id
        stopQuestion()
        if again { return }
        playing = item.id
        Task {
            // 一题的几轮回答按顺序接着放；读不到的那轮跳过
            var played = false
            for part in item.turns where part.hasRecording {
                let audio = await recording(part.id)
                if playing != item.id { return }
                if let audio { player.play(audio); played = true }
            }
            while player.playing && playing == item.id { try? await Task.sleep(for: .milliseconds(250)) }
            guard playing == item.id else { return }
            playing = nil
            if !played { notice = MockNotice(title: "这段录音放不了") }
        }
    }

    /// 改进计划打勾
    private func setDone(_ index: Int, _ done: Bool) async {
        do { if let next = try await call("/actions/\(index)", "PUT", .object(["done": .bool(done)]))["mock_interview"] { detail = next } }
        catch { notice = MockNotice(title: "没有保存", message: MockInterviewText.error(error)) }
    }

    private func reEvaluate(_ item: MockRV.Question) async throws {
        let result = try await call("/questions/\(item.id)/re-evaluate")
        if let next = result["mock_interview"] { detail = next }
        notice = MockNotice(kind: .success, title: "已重新评估这一题", message: "还剩 \(result["remaining"]?.integer ?? 0) 次 · 不另扣积分")
        changed()
    }

    private func rescore(_ item: MockRV.Question) async {
        saving = true
        defer { saving = false }
        do { try await reEvaluate(item); rescoring = nil }
        catch { notice = MockNotice(title: "没有重新评估", message: MockInterviewText.error(error)) }
    }

    private func removeSession() async {
        saving = true
        defer { saving = false }
        do { _ = try await call("", "DELETE"); removing = nil; stopQuestion(); changed(); back.action() }
        catch { notice = MockNotice(title: "没有删除", message: MockInterviewText.error(error)) }
    }

    private func saveJudge(_ item: MockRV.Question, _ depth: Int?, _ reason: String?) async {
        saving = true
        defer { saving = false }
        do {
            let result = try await call("/questions/\(item.id)/judgement", "PUT", .object(["user_depth": depth.map { .number(Double($0)) } ?? .null, "user_reason": reason.map { .string($0) } ?? .null]))
            if let next = result["mock_interview"] { detail = next; changed() }
            judging = nil
        } catch { notice = MockNotice(title: "没有保存", message: MockInterviewText.error(error)) }
    }

    private func saveEdit(_ item: MockRV.Question, _ drafts: [String: String]) async {
        saving = true
        defer { saving = false }
        do {
            var latest: JSONValue?
            for turn in item.turns where turn.editable {
                guard let draft = drafts[turn.id], draft != (turn.answer ?? "") else { continue }
                latest = try await call("/questions/\(turn.id)/transcript", "PUT", .object(["text": .string(draft)]))["mock_interview"]
            }
            if let latest {
                detail = latest
                changed()
                if remaining(item) > 0 { try await reEvaluate(item) }
            }
            editing = nil
        } catch { notice = MockNotice(title: "识别稿没有保存", message: MockInterviewText.error(error)) }
    }

    private func removeRecordings() async {
        saving = true
        defer { saving = false }
        do {
            let result = try await call("/recordings", "DELETE")
            if let next = result["mock_interview"] { detail = next }
            removing = nil; stopQuestion()
            notice = MockNotice(kind: .success, title: "本场录音已删除", message: "识别文字和评估结果都已保留。")
        } catch { notice = MockNotice(title: "录音没有删除", message: MockInterviewText.error(error)) }
    }
}
