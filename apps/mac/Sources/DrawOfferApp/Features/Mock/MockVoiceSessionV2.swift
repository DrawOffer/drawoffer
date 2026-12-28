import AppKit
import Foundation
import DrawOfferCore
import SwiftUI

/// 语音面试（Figma 09 · 03 开始前、05 面试中 05.01–05.07；Web `VoiceSessionV2` + `DeviceCheckStage`）：
/// 准备题目 → 检查设备 → 面试官念题（字幕逐字）→ 开口作答，答完点「说完了」（停顿思考不会被打断，最长 5 分钟自动提交）
/// → 面试官看笔记 → 下一题；没听清时请你再说一遍。录音与识别沿用 `VoiceRecorder`。
struct MockVoiceSession: View {
    @Environment(SessionStore.self) private var session
    let detail: JSONValue
    let changed: () -> Void
    let home: () -> Void
    let pause: (Bool) -> Void

    private enum Phase: Equatable { case prep, asking, listening, submitting, unclear, submitFailed, micLost, closing }
    @State private var local: JSONValue = .null
    @State private var phase: Phase = .prep
    @State private var question: JSONValue?
    @State private var askText = ""
    @State private var shown = 0
    @State private var recordStart = Date()
    @State private var heard = false
    @State private var lastVoice = Date()
    @State private var transcript = ""
    @State private var recognized: VoiceRecorder.Final?
    @State private var audioFailed = false
    @State private var recordingDropped = false
    @State private var feedback: JSONValue?
    @State private var noted = 0
    @State private var dialog: String?
    @State private var busy: String?
    @State private var notice: MockNotice?
    @State private var recorder = VoiceRecorder()
    @State private var voice = InterviewerVoice()
    @State private var history: [Double] = []
    /// 面试官每说一次话加一，字幕从头开始出
    @State private var turn = 0
    /// 这次有没有声音、声音是不是还在取
    @State private var voiced = false
    @State private var fetching = false
    /// 每道题因为服务端换进程自动重新收音的次数
    @State private var restarts: [String: Int] = [:]

    private static let unclearText = "抱歉，刚才这段没听清，可以再说一遍吗？"
    private static let charInterval = Duration.milliseconds(90)
    private static let pauseHint = 1.0, silenceHint = 8.0, maxRecording = 5.0 * 60
    private static let threshold: Float = 0.08

    var body: some View {
        Group {
            switch phase {
            case .prep:
                MockPrepStage(detail: local == .null ? detail : local, changed: changed, home: home,
                              voice: .init(busy: busy != nil, start: start, switchToText: { dialog = "text" }, cancel: { dialog = "abandon" }))
            default: interview
            }
        }
        .overlay { MockNoticeToast(notice: $notice) }
        .modifier(MockSessionDialogs(detail: local, dialog: $dialog, busy: busy, voice: true, skip: skip, end: end))
        .mockDialog($dialog, "text") {
            MockConfirmCard(title: "切换为文字面试？", desc: "面试题保持不变，改为打字作答，也可以使用语音转文字。", confirm: "切换为文字面试",
                            busy: busy == "text", busyLabel: "正在切换…", onConfirm: switchToText, onCancel: { dialog = nil })
        }
        .onAppear {
            if local == .null { local = detail }
            question = MockSession.current(detail)
        }
        .onChange(of: detail) { _, value in
            local = value
            if phase == .prep { question = MockSession.current(value) }
        }
        .onDisappear { recorder.cancel(); voice.stop() }
    }

    // MARK: 作答画面（05.01 面试官在问 / 05.02 轮到你 / 05.03 停顿 / 05.04 看笔记 / 05.05 没听清 / 05.06 提交失败 / 05.07 结束语）

    private var interview: some View {
        let shownQuestion = question ?? (phase == .closing ? nil : MockSession.lastAsked(local))
        let intro = shownQuestion.map { MockSessionText.isIntro(local, $0) } ?? false
        let follow = shownQuestion?.text("kind") == "follow_up"
        let speaking = heard || !recorder.partial.isEmpty
        let liveText = recorder.partial.isEmpty ? transcript : recorder.partial
        let spoken = phase == .unclear ? Self.unclearText : askText
        let questionText = phase == .unclear ? shownQuestion?.text("content") ?? "" : phase == .asking || phase == .closing ? spoken : shownQuestion?.text("content") ?? spoken
        let skipLocked = busy != nil || question == nil || [.submitting, .closing, .unclear].contains(phase)
        let talking = [.asking, .closing, .unclear].contains(phase)
        return TimelineView(.periodic(from: .now, by: 0.2)) { timeline in
            let recordingMs = phase == .listening ? timeline.date.timeIntervalSince(recordStart) : 0
            let silent = phase == .listening ? timeline.date.timeIntervalSince(lastVoice) : 0
            let pausing = phase == .listening && heard && silent >= Self.pauseHint
            let silentLong = phase == .listening && !speaking && recordingMs >= Self.silenceHint
            let line = status(recordingMs, pausing: pausing, silentLong: silentLong, follow: follow)
            let note: (String, Bool)? = recordingDropped && phase != .closing ? ("音视频空间已满，这些回答的录音没有保存；回答和识别文字照常保存", true)
                : intro && phase == .asking ? ("面试官说完直接开口，答完点「说完了」；停顿思考不会被打断", false)
                : phase == .unclear ? ("没听清不算答错，也不计入追问次数", false) : nil
            let subtitle = [.listening, .submitting, .submitFailed, .micLost].contains(phase) ? liveText : ""
            let retry: (() -> Void)? = audioFailed && phase == .asking ? { replay() } : nil
            MockSessionFrame {
                MockSessionHead(detail: local, timer: MockSessionText.elapsed(local, now: timeline.date)) {
                    Button("跳过此题") { dialog = "skip" }.buttonStyle(MockLinkStyle()).disabled(skipLocked)
                    Button("取消本场") { dialog = "abandon" }.buttonStyle(MockLinkStyle()).disabled(busy != nil || phase == .closing)
                    Button("结束并评估") { dialog = "finish" }.buttonStyle(.mock(false)).disabled(busy != nil || phase == .closing || phase == .submitting)
                }
                MockCenterLine(text: phase == .closing ? "面试结束" : MockSessionText.eyebrow(local, shownQuestion), top: 175)
                MockBigQuestion(text: questionText, shown: phase == .asking && shown < spoken.count ? shown : .max)
                MockLiveVoiceprint(tone: talking ? .interviewer : phase == .listening ? .you : phase == .submitting ? .rest : .flat, values: history)
                    .mockBand(top: 373)
                MockVoiceStatus(text: line.0, warn: line.1, retry: retry).mockBand(top: 499, width: .column)
                if !subtitle.isEmpty {
                    MockCenterLine(text: String(subtitle.suffix(48)), top: 527, size: 17, line: 28, color: phase == .listening && !recorder.partial.isEmpty ? MockPalette.faint : MockPalette.ink)
                }
                actions(speaking: speaking, intro: intro)
                if let note {
                    MockCenterLine(text: note.0, top: 696, color: note.1 ? MockPalette.orange : MockPalette.mute)
                }
                MockSessionFoot(goal: local.text("practice_goal")) { MockAnswerFeedback(feedback: feedback, notes: noted) }
            }
            .task(id: Int(recordingMs)) { if phase == .listening && recordingMs >= Self.maxRecording { stopAndSubmit() } }
        }
        .modifier(MockLevelHistory(level: recorder.level, history: $history))
        .task(id: "\(phase)-\(turn)") { await speak(spoken) }
        .onChange(of: recorder.level) { _, level in
            guard phase == .listening else { return }
            if level > Self.threshold { heard = true; lastVoice = Date() }
        }
        .onChange(of: recorder.partial) { _, value in if phase == .listening && !value.isEmpty { heard = true; lastVoice = Date() } }
        .onChange(of: recorder.phase) { _, value in recorderChanged(value) }
    }

    /// 声纹下面那一行；第二项是要不要用橙色提醒
    private func status(_ recording: TimeInterval, pausing: Bool, silentLong: Bool, follow: Bool) -> (String, Bool) {
        switch phase {
        case .micLost: return ("麦克风断开了，重新连接后从头再说一遍这道题", true)
        case .submitFailed: return (recognized != nil ? "这段回答没提交成功，录音和文字都还在" : "面试官的回复没生成，你的回答已经保存", true)
        case .submitting: return (busy == "skip" ? "跳过了这道题" : "面试官在看笔记…", false)
        case .unclear: return (Self.unclearText, false)
        case .closing: return ("面试官在说结束语", false)
        case .listening:
            if silentLong { return ("还在想吗？可以先说思路；实在不会，点右上角跳过此题", true) }
            return (pausing ? "停顿中 · 想好了接着说 · \(MockSession.mmss(recording))" : "轮到你 · \(MockSession.mmss(recording))", false)
        case .prep, .asking: return (follow ? "面试官在追问" : "面试官在问", false)
        }
    }

    private func recorderChanged(_ value: VoiceRecorder.Phase) {
        guard phase == .listening else { return }
        switch value {
        case .failed(let message):
            notice = MockNotice(title: "录音没能继续", message: message)
            shown = 0
            phase = .unclear
        case .lost:
            phase = .micLost
        case .restarted:
            // 同一题自动重新收音，最多两次，再断就按没听清处理
            let id = question?.display("id") ?? ""
            let tries = restarts[id] ?? 0
            guard tries < 2 else { shown = 0; phase = .unclear; return }
            restarts[id] = tries + 1
            notice = MockNotice(kind: .queued, title: "连接刚刚切换了", message: "已经重新连上，请把这道题从头再说一遍。")
            beginAnswer()
        default: break
        }
    }

    /// 打断并作答（面试官在问）/ 说完了（作答中）/ 重新回答（没听清）/ 重新提交、重新生成（提交失败）。
    @ViewBuilder private func actions(speaking: Bool, intro: Bool) -> some View {
        Group {
            if phase == .asking && question != nil && !intro {
                Button("打断并作答") { beginAnswer() }.buttonStyle(.mock(false)).mockBand(top: 543)
            } else if phase == .listening && speaking {
                Button("说完了") { stopAndSubmit() }.buttonStyle(.mock()).mockBand(top: 577)
            } else if phase == .unclear {
                Button("重新回答") { beginAnswer() }.buttonStyle(.mock()).mockBand(top: 543)
            } else if phase == .submitFailed {
                Button(recognized != nil ? "重新提交" : "重新生成") { if let recognized { submit(recognized) } else { regenerate() } }.buttonStyle(.mock()).mockBand(top: 577)
            } else if phase == .micLost {
                HStack(spacing: 12) {
                    MockMicPick()
                    Button("重新连接", action: reconnect).buttonStyle(.mock())
                }
                .mockBand(top: 577)
            }
        }
    }

    private func reconnect() {
        Task {
            if await VoiceRecorder.microphoneAllowed(), AudioDevice.system(.input) != nil { beginAnswer() }
            else { notice = MockNotice(title: "麦克风没有连上", message: "确认麦克风已连接并允许使用后再试。") }
        }
    }

    // MARK: 流程

    private func path(_ command: String) -> String { "/api/mock-interviews/\(local.display("id"))/\(command)" }

    private func start() {
        if local["needs_reply"]?.bool == true { regenerate(); return }
        guard let first = MockSession.current(local) else { return }
        ask(first)
    }

    private func ask(_ next: JSONValue) {
        voice.stop()
        question = next; askText = next.text("content"); shown = 0; audioFailed = false; voiced = true; fetching = true; turn += 1; phase = .asking
        let asked = turn
        Task {
            let audio = try? await session.api.mockAudio(path: path("speech/playback"), method: "POST", body: .object(["question_id": next["id"] ?? .null]))
            // 声音没到之前已经打断或换了题，不再放
            guard asked == turn, phase == .asking else { return }
            if let audio { voice.play(audio, chars: next.text("content").count) } else { audioFailed = true }
            fetching = false
        }
    }

    private func replay() {
        guard let question else { return }
        Task {
            do {
                let audio = try await session.api.mockAudio(path: path("speech/playback"), method: "POST", body: .object(["question_id": question["id"] ?? .null]))
                guard phase == .asking else { return }
                voice.play(audio); audioFailed = false
            } catch { notice = MockNotice(title: "面试官的声音还是没放出来", message: MockInterviewText.error(error)) }
        }
    }

    /// 字幕跟着声音念到的位置出字；没有声音（放不出来、没听清提示）时按固定节奏逐字出。念完 0.5 秒后自动开始收音；
    /// 结束语念完 1.5 秒交给结束页；没听清 2.6 秒后重新收音。
    private func speak(_ spoken: String) async {
        guard [.asking, .closing, .unclear].contains(phase) else { return }
        let count = spoken.count, began = Date()
        while shown < count && !Task.isCancelled {
            if phase == .unclear || audioFailed || !voiced {
                try? await Task.sleep(for: Self.charInterval)
                if !Task.isCancelled { shown += 1 }
            } else {
                try? await Task.sleep(for: .milliseconds(50))
                // 声音播完，剩下的字（句间空白、没合成的尾巴）一次补齐
                if !Task.isCancelled { shown = max(shown, min(count, !fetching && !voice.playing ? count : voice.progress)) }
            }
        }
        if phase == .unclear {
            try? await Task.sleep(for: .seconds(max(0, 2.6 - Date().timeIntervalSince(began))))
            if !Task.isCancelled && phase == .unclear { beginAnswer() }
            return
        }
        if phase == .asking && question == nil { return }
        while voice.playing && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(150)) }
        try? await Task.sleep(for: .milliseconds(phase == .asking ? 500 : 1500))
        guard !Task.isCancelled else { return }
        if phase == .asking { beginAnswer() } else if phase == .closing { pause(false); changed() }
    }

    private func beginAnswer() {
        guard let question else { return }
        voice.stop()
        recognized = nil; transcript = ""; heard = false; recordStart = Date(); lastVoice = Date(); history = []
        phase = .listening
        Task { await recorder.start(api: session.api, interviewID: local.display("id"), questionID: question.display("id")) }
    }

    private func stopAndSubmit() {
        guard phase == .listening else { return }
        phase = .submitting
        Task {
            do {
                let result = try await recorder.stop()
                guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !result.sessionID.isEmpty else { shown = 0; phase = .unclear; return }
                recognized = result; transcript = result.text
                submit(result)
            } catch { shown = 0; phase = .unclear }
        }
    }

    private func submit(_ result: VoiceRecorder.Final) {
        guard let question else { return }
        phase = .submitting
        Task {
            do {
                try await consume("answers", body: .object(["question_id": question["id"] ?? .null, "speech_session_id": .string(result.sessionID), "__idempotency_key": .string(UUID().uuidString.lowercased())]))
            } catch { phase = .submitFailed; notice = MockNotice(title: "回答没有提交成功", message: MockInterviewText.error(error)) }
        }
    }

    private func regenerate() {
        phase = .submitting
        Task {
            do { try await consume("reply:retry", body: nil) }
            catch { phase = .submitFailed; notice = MockNotice(title: "面试官的回复没有生成出来", message: MockInterviewText.error(error)) }
        }
    }

    private func skip() {
        guard let question, busy == nil else { return }
        busy = "skip"; dialog = nil; recorder.cancel(); voice.stop(); transcript = ""; phase = .submitting
        Task {
            do { try await consume("skip", body: .object(["question_id": question["id"] ?? .null, "__idempotency_key": .string(UUID().uuidString.lowercased())])) }
            catch { notice = MockNotice(title: "没有跳过这道题", message: MockInterviewText.error(error)); beginAnswer() }
            busy = nil
        }
    }

    /// 读完一个回合：笔记先到，面试官的话按序念（语音片段随回合返回），最后的 turn 带下一题。
    private func consume(_ command: String, body: JSONValue?) async throws {
        audioFailed = false
        pause(true)
        defer { if phase != .closing { pause(false) } }
        let result = try await session.api.careerRequest(path: path(command), method: "POST", query: [:], body: body)
        let events = result["events"]?.items ?? []
        var end: JSONValue?
        var spoken = ""
        for event in events {
            let data = event["data"] ?? .null
            switch event.text("event") {
            case "interviewer.notes":
                let id = data.display("question_id"), notes = data["notes"] ?? .array([])
                noted = notes.items.count
                if case .object(var fields) = local {
                    fields["questions"] = .array((local["questions"]?.items ?? []).map { item in
                        guard item.display("id") == id, case .object(var q) = item else { return item }
                        q["notes"] = notes; return .object(q)
                    })
                    local = .object(fields)
                }
            case "interviewer.delta": spoken += data.text("content")
            case "interviewer.audio_failed": audioFailed = true
            case "answer.accepted":
                if data["recording_dropped"]?.bool == true { recordingDropped = true }
                feedback = data["feedback"]; noted = 0
            case "interviewer.turn": end = data
            default: break
            }
        }
        guard let end else { throw APIError.server(status: 502, code: "MOCK_INTERVIEW_TURN_FAILED") }
        if let fresh = try? await session.api.careerRequest(path: "/api/mock-interviews/\(local.display("id"))", method: "GET", query: [:], body: nil)["mock_interview"] { local = fresh }
        voiced = events.contains { $0.text("event") == "interviewer.audio" }
        fetching = false; turn += 1
        if voiced { voice.enqueue(events: events) }
        if end.text("action") == "finish" || end["question"] == nil || end["question"] == .null {
            question = nil; askText = spoken.nonEmptyValue ?? end.text("closing_message").nonEmptyValue ?? "今天的面试就到这里，感谢你的时间。"; shown = 0; phase = .closing
            return
        }
        let next = end["question"]!
        question = next; askText = spoken.nonEmptyValue ?? next.text("content"); shown = 0; phase = .asking
    }

    private func end(_ kind: String) {
        busy = kind
        Task {
            do {
                _ = try await session.api.careerRequest(path: path(kind), method: "POST", query: [:], body: nil)
                recorder.cancel(); voice.stop(); dialog = nil; changed()
            } catch { notice = MockNotice(title: kind == "finish" ? "没有结束面试" : "没有取消本场", message: MockInterviewText.error(error)) }
            busy = nil
        }
    }

    /// 检查设备阶段改为文字面试：沿用同一份题目（`POST answer-mode`）。
    private func switchToText() {
        busy = "text"
        Task {
            do {
                _ = try await session.api.careerRequest(path: path("answer-mode"), method: "POST", query: [:], body: .object(["answer_mode": .string("text")]))
                dialog = nil; changed()
            } catch { notice = MockNotice(title: "操作没有完成", message: MockInterviewText.error(error)) }
            busy = nil
        }
    }
}

/// 声纹下面的一行：谁在说话；声音放不出来时可以重试。
private struct MockVoiceStatus: View {
    let text: String
    let warn: Bool
    let retry: (() -> Void)?
    @Environment(\.mockLayout) private var layout
    var body: some View {
        HStack(spacing: 12 * layout.k) {
            Text(verbatim: text + (retry == nil ? "" : "，先看字幕作答")).foregroundStyle(warn ? MockPalette.orange : MockPalette.sub)
            if let retry { Button("重试声音", action: retry).buttonStyle(MockLinkStyle(blue: true, size: layout.font(14))) }
        }
        .font(V3.sans(layout.font(14))).lineLimit(1).frame(height: 22 * layout.k)
    }
}

/// 麦克风断开时换一个麦克风。
private struct MockMicPick: View {
    @Environment(\.mockLayout) private var layout
    @State private var devices = AudioDevice.list(.input)
    @State private var chosen = AudioRoute.input
    var body: some View {
        let system = AudioDevice.system(.input)?.id
        if let current = devices.first(where: { $0.id == chosen }) ?? devices.first(where: { $0.id == system }) ?? devices.first {
            Menu {
                Picker("选择麦克风", selection: Binding(get: { current.id }, set: { chosen = $0; AudioRoute.input = $0 })) { ForEach(devices) { Text(verbatim: $0.name).tag($0.id) } }
                    .pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: current.name).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .medium))
                }
                .font(V3.sans(layout.font(13))).foregroundStyle(MockPalette.fnt).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("选择麦克风，\(current.name)")
        }
    }
}
