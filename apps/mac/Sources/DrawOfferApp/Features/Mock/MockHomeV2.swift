import DrawOfferCore
import SwiftUI

/// 模拟面试首页（Web `v2/MockHome.tsx`，Figma 09 页 01）：面试官坐在对面，白板上列着可以练的内容。还没有简历时先导入一份，面试官看完直接开始第一场
/// （`MockFirstResume`）；其余状态都在 `MockRoomView`。开始前统一弹出确认弹窗（`MockStartDialog`）。
struct MockHomeV2: View {
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    /// 后台导入推进了一步就重读（Web `subscribeMockInterviews`）。
    @Environment(RecordImports.self) private var recordImports: RecordImports?
    /// 从别处带进来直接开始：打开确认弹窗，关掉后清空
    @Binding var request: MockStartRequest?
    let open: (String) -> Void
    let openReal: (_ id: String, _ application: String?) -> Void
    let showRecords: () -> Void
    let showSchedule: () -> Void

    struct HomeData { var overview: JSONValue; var list: [JSONValue]; var resumes: [JSONValue]; var board: MockBoard; var applications: [JSONValue] = []; var sessions: [JSONValue] = [] }

    @State private var data: HomeData?
    @State private var failed = false
    @State private var tick = 0
    @State private var notice: MockNotice?
    @State private var waitingID: String?
    @State private var writing = false
    @State private var drawn = false
    @State private var intake = ResumeIntake()
    /// 还没有简历、也没有练过：先给面试官看简历，看完的画面放完才换成平常的样子
    @State private var reading = false
    @State private var justRead = false
    /// 弹窗里换的场次：nil 是默认最近一场，"general" 是通用练习
    @State private var picked: String?
    @State private var dialog: MockStartRequest?

    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private func get(_ path: String, query: [String: String] = [:]) async throws -> JSONValue {
        try await session.api.careerRequest(path: path, method: "GET", query: query, body: nil)
    }

    private var pending: MockPending? { data.flatMap { MockPending($0.list) } }
    private var finished: Int { (data?.overview["counts"]?["mock"]?.integer ?? 0) + (data?.overview["counts"]?["real"]?.integer ?? 0) }
    private var records: [JSONValue] { data?.overview["records"]?.items ?? [] }
    private var upcoming: [JSONValue] { data.map { MockHome.upcomingSessions($0.sessions, applications: $0.applications, now: Date()) } ?? [] }

    var body: some View {
        Group {
            if failed, data == nil {
                V3Page { VStack(alignment: .leading, spacing: 24) { V3PageHead(title: "模拟面试") { EmptyView() }; V3LoadFailed { failed = false; tick += 1 } } }
            } else {
                SketchStage(size: RoomFigures.stage) {
                    // 人和桌椅不等数据：先画出来，数据到了只换气泡和白板上的字
                    if drawn {
                        if reading, data != nil {
                            MockFirstResume(intake: intake, ready: data?.resumes.isEmpty == false, creating: writing, choose: { if let url = intake.pick() { importFile(url) } }, drop: importFile,
                                            create: writeResume, start: { begin(MockBoard.first.plan, nil) }, settled: { intake.release(); reading = false; justRead = true })
                        } else {
                            MockRoomScene()
                            if let data {
                                MockRoomView(board: data.board, hasResume: !data.resumes.isEmpty, first: finished == 0, recorded: !records.isEmpty, justRead: justRead, pending: pending,
                                             start: begin, resume: { if let pending { open(pending.id) } }, follow: follow, showNotes: { router?.jump(.note(nil)) }, showRecords: showRecords)
                            } else {
                                V3SkeletonMockHome()
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white)
        .overlay { MockNoticeToast(notice: $notice) }
        .task { await RoomArt.warm(); drawn = true }
        .task(id: "\(account):\(tick)") { await load() }
        .task(id: intake.taskID) { await intake.watch(session.api) }
        .task(id: intake.parsed && data?.resumes.isEmpty == true) {
            // 解析好了，首页数据还没取到：隔 5 秒再取一次
            guard intake.parsed else { return }
            while !Task.isCancelled, data?.resumes.isEmpty == true { await session.api.purgeCache(); tick += 1; try? await Task.sleep(for: .seconds(5)) }
        }
        .onChange(of: recordImports?.changed) { _, _ in tick += 1 }
        .onChange(of: intake.problem) { _, text in if let text { notice = MockNotice(title: "没有导入简历", message: text); intake.problem = nil } }
        .task(id: pending?.state == .evaluating ? pending?.id ?? "" : "") { await waitReview() }
        .onChange(of: data?.list.map { $0.text("id") + $0.text("status") } ?? []) { _, _ in reviewReady() }
        .onChange(of: request == nil || data == nil, initial: true) { _, _ in takeRequest() }
        .centeredPanel(item: $dialog) { pending in
            MockStartDialog(request: pending, target: target(pending), sessions: upcoming, records: records, resumes: data?.resumes ?? [], list: data?.list ?? [],
                            pickTarget: { picked = $0 == .general ? "general" : $0.session?.display("id") },
                            open: { id in dialog = nil; open(id) }, addInterview: { dialog = nil; showSchedule() }, close: { dialog = nil })
        }
        .centeredSheet(isPresented: Binding(get: { intake.fallback != nil }, set: { if !$0 { intake.fallback = nil } })) {
            ResumeImportSheet(initialFile: intake.fallback?.url, close: { intake.fallback = nil }, accepted: { _ in
                intake.fallback = nil
                Task { await intake.refresh(session.api) }
            })
        }
    }

    // MARK: 开始一场

    /// 带了投递就按它接下来的一场，否则按最近要面的一场；还没练过、也没带投递时是通用练习。
    private func target(_ pending: MockStartRequest) -> MockHome.Target {
        if picked == "general" { return .general }
        let session = upcoming.first { $0.display("id") == picked } ?? (pending.applicationID != nil ? upcoming.first { $0.display("application_id") == pending.applicationID } : finished > 0 ? upcoming.first : nil)
        guard let session else { return .general }
        return .session(session, application: data?.applications.first { $0.display("id") == session.display("application_id") })
    }

    private func takeRequest() {
        guard let pending = request, data != nil else { return }
        request = nil; picked = nil
        dialog = pending
    }

    private func begin(_ plan: MockStart.Plan, _ resumeID: String?) { picked = nil; dialog = MockStartRequest(resumeID: resumeID, plan: plan) }

    private func follow(_ link: MockBoard.Link) {
        switch link {
        case .mock(let id): open(id)
        case .real(let id, let application): openReal(id, application)
        case .resume(let id): router?.jump(.editResume(id))
        case .note(let id): router?.jump(.note(id))
        }
    }

    // MARK: 第一份简历

    private func importFile(_ url: URL) { Task { await intake.upload(url, api: session.api) } }

    /// 「新建一份」：用默认模板新建（固定名字，重名加序号）并进编辑器引导（Web `startGuidedResume`）。
    private func writeResume() {
        guard !writing else { return }
        writing = true
        Task {
            defer { writing = false }
            do throws(ResumeIntake.CreateFailure) { if let id = try await ResumeIntake.create(session.api) { router?.jump(.editResume(id)) } }
            catch { notice = MockNotice(title: "没有新建简历", message: error.message) }
        }
    }

    // MARK: 读取

    private func load() async {
        guard !account.isEmpty else { return }
        do {
            let api = session.api
            async let overview = get("/api/mock-interviews/overview")
            async let list = get("/api/mock-interviews", query: ["limit": "100"])
            async let resumes = get("/api/resumes")
            // 面经和简历经历读不到时那两栏空着，不挡首页
            async let board = try? api.send(MockInterviewAPI.board())
            // “下一场按哪场面试准备”：读不到岗位和日程时按通用练习
            let since = ISO8601DateFormatter().string(from: ReadCache.floor(Date(), minutes: 5).addingTimeInterval(-6 * 3600))
            async let applications = try? get("/api/job-applications", query: ["lifecycle_status": "active", "limit": "200"])
            async let sessions = try? get("/api/interview-sessions", query: ["status": "scheduled", "start_at": since, "limit": "500"])
            let read = try await overview
            var next = HomeData(overview: read, list: try await list["items"]?.items ?? [], resumes: try await resumes["resumes"]?.items ?? [], board: MockBoard(overview: read, data: await board ?? MockBoardData()))
            next.applications = await applications?["items"]?.items ?? []
            next.sessions = await sessions?["items"]?.items ?? []
            if Task.isCancelled { return }
            if next.resumes.isEmpty, (read["counts"]?["mock"]?.integer ?? 0) + (read["counts"]?["real"]?.integer ?? 0) == 0 {
                if !reading { await intake.refresh(api) }
                reading = true
            } else if reading, !intake.active { reading = false } // 在别处新建了简历：不用再读
            data = next; failed = false
        } catch { if !Task.isCancelled, data == nil { failed = true } }
    }

    /// 复盘还在出：5 秒起逐步放慢到 30 秒查一次这一场，好了才作废缓存、整页重取。
    private func waitReview() async {
        guard let pending, pending.state == .evaluating else { return }
        waitingID = pending.id
        var attempt = 0
        while await Polling.wait(attempt, first: 5, cap: 30, topic: "mock_interview", ref: pending.id) {
            attempt += 1
            guard let value = try? await get("/api/mock-interviews/\(pending.id)")["mock_interview"], value.text("status") != "evaluating" else { continue }
            await session.api.purgeCache(); tick += 1; return
        }
    }

    private func reviewReady() {
        guard let id = waitingID, data?.list.contains(where: { $0.display("id") == id && $0.text("status") == "completed" }) == true else { return }
        waitingID = nil
        // 一题都没答的没有复盘，不提示
        if records.first(where: { $0.display("id") == id })?["answered"] == .bool(false) { return }
        notice = MockNotice(kind: .success, title: "复盘已生成", message: "这一场的分数和没有答好的题已经更新")
    }
}

/// 模拟面试错误文案（Web `MOCK_INTERVIEW_ERROR_MESSAGES`）。
enum MockInterviewText {
    static let messages = [
        "CREDIT_INSUFFICIENT": "积分已用完，本次 AI 请求没有发出。",
        "PAID_CREDIT_REQUIRED": "当前额度不能使用这项功能。",
        "MOCK_INTERVIEW_NOT_FOUND": "这场模拟面试不存在或已被删除。",
        "MOCK_INTERVIEW_IN_PROGRESS": "已有一场进行中的模拟面试，请先完成或放弃它。",
        "MOCK_INTERVIEW_QUESTION_MISMATCH": "题目已经变化，请刷新后再作答。",
        "MOCK_INTERVIEW_STATE_INVALID": "当前状态不能执行这个操作，请刷新后重试。",
        "MOCK_INTERVIEW_RESUME_REQUIRED": "这条求职记录没有关联简历，请另选一份简历。",
        "MOCK_INTERVIEW_RESUME_INVALID": "这份简历暂时无法用于模拟面试，请换一份或重新保存后再试。",
        "MOCK_INTERVIEW_MATERIAL_INVALID": "参考资料不可用：最多选择 10 份已解析成功的文字资料。",
        "MOCK_INTERVIEW_SOURCE_NOT_FOUND": "选择的简历、岗位或求职记录不存在。",
        "MOCK_INTERVIEW_CURSOR_INVALID": "列表翻页失败，请刷新后重试。",
        "MOCK_INTERVIEW_TURN_FAILED": "面试官没能生成回复，回答已保存，请重新生成。",
        "MOCK_INTERVIEW_SPEECH_UNAVAILABLE": "语音面试暂不可用，请改用文字面试。",
        "MOCK_INTERVIEW_SPEECH_SESSION_INVALID": "语音识别已过期，请重新录音。",
        "MOCK_INTERVIEW_SPEECH_EMPTY": "没有识别到文字，请重新录音或改用打字。",
        "MOCK_INTERVIEW_SPEECH_FAILED": "语音识别失败，请重录或改用文字。",
        "DATASET_MEDIA_STORAGE_LIMIT_REACHED": "音视频空间已满，录音无法保存。请改用文字作答，或删除不用的录音录像。",
        "MOCK_INTERVIEW_RECORDING_STORE_FAILED": "录音保存失败，请稍后重试提交。",
        "MOCK_INTERVIEW_RECORDING_DELETE_FAILED": "录音删除失败，请稍后重试。",
        "MOCK_INTERVIEW_TRANSCRIPT_ALREADY_CORRECTED": "本场识别稿已经修正过一次。",
        "MOCK_INTERVIEW_TRANSCRIPT_CORRECTION_REJECTED": "修改幅度超过原识别稿的 15%，只能修正错字和术语。",
        "MOCK_INTERVIEW_RECORDING_NOT_FOUND": "录音已删除或不存在。",
        "MOCK_INTERVIEW_RE_EVALUATE_LIMIT": "每道题最多重新评估 3 次。",
        "MOCK_INTERVIEW_ACTION_NOT_FOUND": "这条建议已经不在报告里了，请刷新后重试。",
        "MOCK_INTERVIEW_PLAN_INCOMPLETE": "面试题目没有准备完整，请重试。",
        "MOCK_INTERVIEW_TASK_INTERRUPTED": "后台任务被中断，请重试。",
        "LLM_MODEL_NOT_CONFIGURED": "AI 模型暂未配置，请稍后再试。",
        "LLM_RESPONSE_INVALID": "AI 返回的内容无法使用，请重试。",
        "VALIDATION_ERROR": "提交的内容不符合要求，请检查后重试。",
        "UNAUTHORIZED": "登录已过期，请重新登录。",
        "INTERVIEW_QUESTIONS_NOT_FOUND": "没找到面试问题，换一份文字稿试试。",
    ]
    static func error(_ error: Error) -> String {
        if case APIError.unauthorized = error { return messages["UNAUTHORIZED"]! }
        if case APIError.server(_, let code) = error, let message = messages[code] { return message }
        return "操作没有完成，请稍后重试。"
    }
}
