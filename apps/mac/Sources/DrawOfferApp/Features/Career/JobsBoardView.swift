import AppKit
import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

struct JobAction: Identifiable {
    let id = UUID()
    let kind: String
    let application: CareerApplication?
    var stage: String = "interview"
    var label: String = "一面"
    var round: Int? = nil
    var start: Date? = nil
    var end: Date? = nil
}

/// 04.1 投递看板：页头四个数、看板 / 列表、排序筛选、拖动推进和各个弹窗（Web `InterviewCenterPage`）。
/// 列、卡片、列表在 `CareerBoardView`、`CareerBoardList`，工具栏在 `CareerBoardToolbar`。
struct JobsBoardView: View {
    @Environment(SessionStore.self) private var session
    /// 其他页面（岗位广场）要求打开的求职进程；加载完成后进入详情并清空。
    var openApplication: Binding<String?> = .constant(nil)
    /// 跟着 `openApplication` 一起来：进详情后直接打开资料页（铃铛里录音传完点「查看」，"" 为全部场次）。
    var openMaterials: Binding<String?> = .constant(nil)
    /// 从首页「添加岗位」带来：进来就打开导入岗位
    var openImport: Binding<Bool> = .constant(false)
    @State private var materialsTarget: String?
    /// 对话预览等处按 id 打开的岗位详情（不经过某条投递卡片）。
    var openJob: Binding<WorkspaceRouter.JobTarget?> = .constant(nil)
    @State private var standaloneJob: WorkspaceRouter.JobTarget?
    @State private var applications: [CareerApplication] = []
    @State private var loading = false
    /// 已经读到过哪个账号的看板：之后刷新时保留现有内容，只有首次加载才画骨架（Web `loading && !hasLoadedData`）。
    @State private var loadedAccount: String?
    @State private var failure: String?
    @State private var options = CareerBoardOptions()
    @State private var stages = CareerStageVisibility()
    @State private var drag = CareerBoardDrag()
    @State private var selected: CareerApplication?
    @State private var action: JobAction?
    @State private var notice: NoticeToastItem?
    @State private var added: CareerAddedToast.Item?
    @State private var refreshing = UUID()
    @State private var pageGutter: CGFloat = 32

    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private var firstLoad: Bool { loading && loadedAccount != account }
    private var boardCoach: CoachSlot { CoachSlot(id: "board-first", user: session.coachUser) }

    var body: some View {
        Group {
            if let standaloneJob {
                JobDetailView(jobID: standaloneJob.id, application: standaloneJob.applicationID.flatMap { id in applications.first { $0.id == id }?.raw },
                              back: { self.standaloneJob = nil; refreshing = UUID() }, deleted: { self.standaloneJob = nil; refreshing = UUID() })
                    .id(standaloneJob.id + (standaloneJob.applicationID ?? ""))
            } else if let selected {
                CareerApplicationDetailView(application: selected, api: session.api, others: applications, reload: refreshing, back: { self.selected = nil; materialsTarget = nil; refreshing = UUID() }, perform: { kind, app in
                    action = JobAction(kind: kind, application: app,
                        stage: kind == "apply" ? "screening" : kind == "schedule-current" ? app.stage : CareerStage.nextStages(app).first(where: { $0 == "interview" }) ?? CareerStage.nextStages(app).first ?? "screening",
                        label: kind == "stage" ? Self.roundLabel((app.raw["current_round_no"]?.integer ?? 0) + 1) : app.stageLabel,
                        round: kind == "schedule-current" ? app.raw["current_round_no"]?.integer : nil)
                }, initialMaterials: materialsTarget).id(selected.id + (materialsTarget ?? ""))
            } else { page }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .top) { NoticeToast(item: $notice).padding(.top, 20) }
        .overlay(alignment: .bottom) {
            if selected == nil && standaloneJob == nil {
                CareerAddedToast(item: $added, open: { id in selected = applications.first { $0.id == id } }).padding(.bottom, 28).padding(.horizontal, 24)
            }
        }
        .task(id: account + refreshing.uuidString + (openApplication.wrappedValue ?? "") + (openJob.wrappedValue?.id ?? "")) { await load() }
        .task(id: account) { await loadStages() }
        .coachMarkHost()
        .centeredSheet(item: $action) { sheet($0) }
        // 从拖动打开的表单关掉后，收起目标列里的占位
        .onChange(of: action == nil) { _, closed in if closed { drag.pending = nil } }
        .onChange(of: openImport.wrappedValue, initial: true) { _, open in
            guard open else { return }
            openImport.wrappedValue = false
            action = JobAction(kind: "import", application: nil)
        }
        .onChange(of: account) { _, _ in
            applications = []; loadedAccount = nil; options = CareerBoardOptions(); stages = CareerStageVisibility()
            action = nil; selected = nil; notice = nil; added = nil
        }
    }

    // MARK: 页面

    /// 过滤、排序、分列都在这里算一次往下传。
    private var page: some View {
        let sorted = CareerBoard.sorted(applications, by: options.sort)
        let columns = CareerBoard.arranged(CareerBoard.columns(sorted), order: options.order)
        let shown = sorted.filter { CareerBoard.matches($0, status: options.status) && CareerBoard.matches($0, query: options.needle) }
        let empty = applications.isEmpty && !firstLoad
        return VStack(alignment: .leading, spacing: 0) {
            V3PageHead(title: "投递看板") {
                if !empty { CareerFunnelStats(applications: applications, loading: firstLoad) }
                else if !account.isEmpty { CareerImportButton { open("import") } }
            }
            if !empty {
                CareerBoardToolbar(options: $options, applications: applications, columns: columns, hidden: stages.hidden, hiddenReady: stages.ready,
                                   toggleColumn: { id in Task { await toggleStage(id) } }, importJob: { open("import") })
                    .padding(.top, V3PageMetrics.bar).padding(.bottom, 10)
            }
            content(shown, columns: columns)
        }
        .padding(.top, V3PageMetrics.top).padding(.bottom, options.mode == .board ? 24 : 0)
        // 左右留白与 V3Page 相同；看板要撑满高度，所以不套 V3Page 的滚动
        .padding(.horizontal, max(0, pageGutter))
        .onGeometryChange(for: CGFloat.self, of: { V3Page<EmptyView>.gutter(card: $0.size.width) }) { pageGutter = $0 }
    }

    @ViewBuilder private func content(_ shown: [CareerApplication], columns: [CareerBoardColumn]) -> some View {
        let logo = CareerLogoSource(api: session.api, refresh: refreshing.uuidString)
        if firstLoad { V3SkeletonBoard() }
        else if let failure {
            VStack(spacing: 16) {
                Text(failure).font(V3.sans(13)).foregroundStyle(V3.red)
                Button("重试") { refreshing = UUID() }.buttonStyle(V3ButtonStyle(kind: .ghost))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if shown.isEmpty {
            CareerBoardBlank(query: options.needle, toolbar: !applications.isEmpty, installPlugin: { open("plugin") }, createFirst: { open("arranged") })
        } else if options.mode == .list {
            CareerBoardList(shown: shown, options: $options, logo: logo, act: act)
        } else {
            // K5（Figma 02A · 61:3082）：加入第一个岗位后第一次打开看板，压暗整页只亮这张卡
            let coached = shown.count == 1 && boardCoach.open && !loading ? shown.first : nil
            CareerBoardView(shown: shown, columns: columns, hidden: stages.hidden, options: $options, drag: drag,
                            coach: coached.map { CareerBoardCoach(card: $0.id, dismiss: boardCoach.dismiss) }, logo: logo,
                            actions: CareerBoardActions(card: act, drop: { drop($0, on: $1, columns: columns) },
                                                        hide: stages.ready ? { id in Task { await toggleStage(id) } } : nil, importJob: { open("import") }))
        }
    }

    // MARK: 操作

    private func open(_ kind: String) { action = JobAction(kind: kind, application: nil) }

    private func act(_ kind: CareerBoardActions.Card, _ item: CareerApplication) {
        switch kind {
        case .open: selected = item
        case .category: action = JobAction(kind: "category", application: item)
        case .terminate: action = JobAction(kind: "terminate", application: item)
        case .delete: action = JobAction(kind: "delete", application: item)
        // 待投递的先记录投递；其余打开推进弹窗，由用户自己选进展
        case .advance:
            action = CareerBoard.projection(item.raw).column == "pending" ? JobAction(kind: "apply", application: item, stage: "screening", label: "筛选中")
                : JobAction(kind: "advance", application: item)
        }
    }

    private func drop(_ item: CareerApplication, on column: CareerBoardColumn, columns: [CareerBoardColumn]) -> Bool {
        switch CareerBoard.drop(item, on: column, columns: columns) {
        case .blocked(let reason): notice = .failed("无法更新求职阶段", reason); return false
        case .terminate: action = JobAction(kind: "terminate", application: item)
        case .apply(let stage, let label): action = JobAction(kind: "apply", application: item, stage: stage, label: label)
        case .advance(let stage, let label): action = JobAction(kind: "stage", application: item, stage: stage, label: label)
        }
        return true
    }

    /// 看板目标列对应的推进进展。
    static func advanceKind(_ stage: String) -> CareerAdvanceSheet.Kind? {
        switch stage {
        case "written_test", "assessment", "ai_interview": return .written
        case "interview", "hr": return .interview
        case "oc": return .oc
        case "offer": return .offer
        default: return nil
        }
    }
    static func roundLabel(_ round: Int) -> String { round <= 1 ? "一面" : round == 2 ? "二面" : "第 \(round) 轮" }

    // MARK: 弹窗

    @ViewBuilder private func sheet(_ item: JobAction) -> some View {
        let close = { action = nil }
        let finished = { action = nil; refreshing = UUID() }
        let reported: (String?) -> Void = { message in finished(); if let message { notice = .partial(message) } }
        if let app = item.application, ["stage", "advance", "advance-offer"].contains(item.kind) {
            // 11 · 推进流程：从详情打开时按进度预选，从看板拖动 / 推进时带上目标列
            let preset = item.kind == "stage"
            CareerAdvanceSheet(application: app.raw, api: session.api,
                               initialKind: item.kind == "advance-offer" ? .offer : preset ? Self.advanceKind(item.stage) : nil,
                               initialWrittenType: ["written_test", "assessment", "ai_interview"].contains(item.stage) ? item.stage : "written_test",
                               initialInterviewLabel: preset && item.stage == "interview" ? item.label : preset && item.stage == "hr" ? "HR 面" : "",
                               close: close, completed: reported)
        } else if let app = item.application, item.kind == "apply" {
            // 08.10 · 记录投递：从看板拖到测评 / 笔试 / 面试列时预选那一步
            CareerRecordAppliedSheet(application: app.raw, api: session.api, initialStage: item.stage, initialLabel: item.label, close: close, completed: reported)
        } else if let app = item.application, item.kind == "offer" {
            CareerOfferSheet(application: app.raw, api: session.api, close: close, done: finished)
        } else if let app = item.application, item.kind == "category" {
            CareerCategorySheet(application: app, api: session.api, close: close, saved: finished)
        } else if let app = item.application, item.kind == "terminate" {
            CareerTerminateSheet(application: app, api: session.api, close: close, done: finished)
        } else if let app = item.application, item.kind == "delete" {
            CareerDeleteSheet(application: app, api: session.api, close: close, done: { selected = nil; finished() })
        } else if item.kind == "import" {
            // 03A · 导入岗位：创建后留在看板，底部提示放进了「待投递」
            CareerJobImportSheet(api: session.api, close: close, installPlugin: { open("plugin") }, created: { job in
                if let id = job.applicationID { added = .init(application: id, text: "已放进「待投递」：" + [job.company, job.title].filter { !$0.isEmpty }.joined(separator: " · ")) }
                finished()
            })
        } else if item.kind == "plugin" {
            CareerPluginSheet(api: session.api, close: close)
        } else {
            CareerForm(action: item, applications: applications, api: session.api, completed: finished, close: close).modalFrame(width: 840, height: 780)
        }
    }

    // MARK: 数据

    private func load() async {
        guard !account.isEmpty else { loading = false; failure = nil; return }
        loading = true; failure = nil
        let api = session.api
        do {
            // Web `loadData`：求职进程与排期两张分页表一起读（`Promise.all`），每张表内部按 cursor 一页接一页
            async let listed = ConcurrentLoad.pages(base: ["limit": "200"]) {
                try await api.careerRequest(path: "/api/job-applications", method: "GET", query: $0, body: nil)
            }
            async let listedSessions = ConcurrentLoad.pages(base: ["limit": "500"]) {
                try await api.careerRequest(path: "/api/interview-sessions", method: "GET", query: $0, body: nil)
            }
            let result = try await listed.map { CareerApplication($0) }
            let grouped = Dictionary(grouping: try await listedSessions) { $0.text("application_id") }
            try Task.checkCancellation()
            applications = result.map { $0.includingSessions(grouped[$0.id] ?? []) }
            loadedAccount = account
            if let target = openApplication.wrappedValue {
                selected = applications.first { $0.id == target }; openApplication.wrappedValue = nil
                materialsTarget = selected == nil ? nil : openMaterials.wrappedValue; openMaterials.wrappedValue = nil
            }
            if let target = openJob.wrappedValue { selected = nil; standaloneJob = target; openJob.wrappedValue = nil }
        } catch is CancellationError { return }
        catch APIError.unauthorized { failure = "登录已失效，请重新登录。" }
        catch { failure = "岗位加载失败，请检查服务连接后重试。" }
        loading = false
    }

    private func loadStages() async {
        guard !account.isEmpty else { return }
        do {
            let hidden = try await session.api.send(CareerAPI.hiddenColumns())
            guard !Task.isCancelled else { return }
            stages.loaded(hidden)
        } catch {
            guard !Task.isCancelled else { return }
            notice = .failed("无法读取展示阶段设置", "请稍后重新打开投递看板。")
        }
    }

    /// 先改界面再存。上一次还没存完时只记下，存完接着存最后的结果；存不上就退回上次保存的。
    private func toggleStage(_ id: String) async {
        guard stages.toggle(id) else { return }
        let api = session.api, owner = account
        while let ids = stages.next() {
            do {
                let value = try await api.send(CareerAPI.setHiddenColumns(ids))
                guard owner == account else { return }
                stages.saved(value)
            } catch {
                guard owner == account else { return }
                if stages.failed() { notice = .failed("展示阶段设置保存失败", "已恢复上次保存的选择。") }
            }
        }
    }
}

/// 「显示的列」：账号上存的是隐藏了哪些列。
struct CareerStageVisibility {
    private(set) var hidden = Set<String>()
    /// 从账号读到之前不能改，免得把别处存的覆盖掉
    private(set) var ready = false
    private var confirmed = Set<String>(), saving = false, dirty = false

    mutating func loaded(_ value: Set<String>) { hidden = value; confirmed = value; ready = true }
    /// 返回 true 表示现在没有正在存的，要开始存
    mutating func toggle(_ id: String) -> Bool {
        guard ready else { return false }
        hidden.formSymmetricDifference([id]); dirty = true
        return !saving
    }
    /// 下一份要存的；没有新的改动时返回 nil
    mutating func next() -> Set<String>? {
        saving = dirty; dirty = false
        return saving ? hidden : nil
    }
    mutating func saved(_ value: Set<String>) { confirmed = value; if !dirty { hidden = value } }
    /// 返回 true 表示界面已经退回上次保存的；存的过程中又改过就接着存新的
    mutating func failed() -> Bool {
        if dirty { return false }
        hidden = confirmed
        return true
    }
}

struct CareerForm: View {
    let action: JobAction
    let applications: [CareerApplication]
    let api: any APIClient
    let completed: () -> Void
    let close: () -> Void
    @State private var kind = ""
    @State private var current: CareerApplication?
    @State private var selectedExisting = ""
    @State private var appliedAt = Date()
    @State private var resumes: [JSONValue] = []
    @State private var selectedResume = ""
    @State private var company = ""
    @State private var role = ""
    @State private var description = ""
    @State private var category = ""
    @State private var city = ""
    @State private var stage = "interview"
    @State private var label = "一面"
    @State private var round = 1
    @State private var slotSet = false
    @State private var deadlineSet = false
    @State private var duration = 60
    @State private var planDuration = 60
    @State private var interviewer = ""
    @State private var prepNote = ""
    @State private var ocAt = Date()
    @State private var ocAtSet = false
    @State private var ocStartText = ""
    @State private var ocNote = ""
    @State private var reuseCurrentStage = false
    @State private var interviewMode = "video"
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var window = false
    @State private var planSet = false
    @State private var planStart = Date()
    @State private var createdSession: JSONValue?
    @State private var savedPlan = false
    @State private var frozenPlan: JSONValue?
    @State private var meeting = ""
    @State private var location = ""
    @State private var reason = "user_withdrew"
    @State private var offerReceived = Date()
    @State private var replySet = false
    @State private var replyDate = Date()
    @State private var startSet = false
    @State private var startDate = Date()
    @State private var ocContact = ""
    @State private var probation = ""
    @State private var offerMaterials = ""
    @State private var salaryDescription = ""
    @State private var channel = ""
    @State private var oralSalary = ""
    @State private var offerIntent = "none"
    @State private var offerSalary = ""
    @State private var offerBase = ""
    @State private var payMonths: Double?
    @State private var currency = "CNY"
    @State private var salaryPeriod = "month"
    @State private var benefits = ""
    @State private var notes = ""
    @State private var busy = false
    @State private var error: String?
    @State private var creationUnknown = false
    @State private var createdApplicationID: String?
    @State private var savedSession = false
    @State private var savedStage: JSONValue?
    @State private var staged = false
    @State private var frozenStage: JSONValue?
    @State private var frozenOffer: JSONValue?
    @State private var frozenSession: JSONValue?
    @State private var sessions: [JSONValue] = []
    @State private var editingSession: JSONValue?
    @State private var sessionCommand = ""
    @State private var commandPayload: JSONValue?

    private var heading: String { ["import": "导入岗位", "arranged": "已有面试安排", "stage": "添加求职阶段", "category": "修改求职分类", "terminate": "终止求职", "delete": "删除岗位", "detail": "求职详情", "plugin": "安装浏览器插件", "offer": "记录正式 Offer", "apply": "记录投递", "schedule-current": "安排时间", "accept": "接受 Offer", "decline": "婉拒 Offer", "notes": "编辑备注"][kind] ?? "岗位" }
    private var needsStage: Bool { ["stage", "apply", "schedule-current", "arranged"].contains(kind) }
    private var creation: Bool { kind == "import" || (kind == "arranged" && selectedExisting.isEmpty) }
    private var showSchedule: Bool { ["assessment", "written_test", "ai_interview", "interview"].contains(stage) }
    private var startsPending: Bool { current?.stage == "pending" || creation }
    private var isHR: Bool { stage == "interview" && label == "HR 面" }
    private var isWindow: Bool { stage == "assessment" || (stage == "written_test" && window) }
    /// Web saves a session only when the user gave any schedule detail; schedule-only entries require one.
    private var hasScheduleDetails: Bool { slotSet || deadlineSet || ![meeting, prepNote, interviewer].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    private var scheduleRequired: Bool { ["schedule-current", "arranged"].contains(kind) }
    private var planFinish: Date { planStart.addingTimeInterval(Double(planDuration) * 60) }

    var body: some View {
        Group {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(dialogTitle).font(V3.serif(20)).foregroundStyle(V3.txt).frame(height: 29)
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 22, height: 22) }
                        .buttonStyle(.plain).accessibilityLabel("关闭").disabled(busy)
                }
                if let current {
                    Text([current.company, current.title, "现在：" + CareerBoard.projection(current.raw).stageLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(V3.sans(12.5)).foregroundStyle(V3.sub).lineLimit(1)
                } else if needsStage {
                    Text(startsPending ? "选择当前实际进度，可直接补录已经发生的阶段。" : "选择下一阶段，也可以直接补录已发生的阶段。").font(V3.sans(12.5)).foregroundStyle(V3.sub)
                }
            }.padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 14)
            HStack(alignment: .top, spacing: 28) {
                formSummary.frame(minWidth: 232, maxWidth: 272).frame(minHeight: 0, idealHeight: 550)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if kind == "plugin" {
                        Text("浏览器插件在 Chrome / Edge 中采集岗位，保存后刷新客户端即可查看。")
                        Text("在网页版的投递看板选择安装浏览器插件，下载并解压 ZIP；打开浏览器扩展管理，启用开发者模式后加载已解压的扩展。")
                    }
                    if kind == "arranged" {
                        Picker("岗位", selection: $selectedExisting) {
                            Text("创建新岗位").tag("")
                            ForEach(applications.filter { $0.movable }) { item in Text(item.company + " · " + item.title).tag(item.id) }
                        }.disabled(current != nil || frozenStage != nil)
                    }
                    if creation {
                        Text("填写岗位信息，保存到你的云端账号。").font(.system(size: 13)).foregroundStyle(Color(hex: 0x96968F))
                        HStack { field("公司", text: $company); field("岗位名称", text: $role) }
                        categoryPicker
                        field("工作城市", text: $city)
                        Text("岗位描述 / JD").font(.system(size: 13, weight: .medium))
                        TextEditor(text: $description).frame(height: 140).padding(8).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0xE4E4E0)))
                        Button("选择岗位截图") { chooseImage() }.disabled(busy || current != nil)
                        Button("智能提取岗位信息") { Task { await parseDraft() } }.disabled(busy || description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || current != nil)
                    }
                    if kind == "category" { categoryPicker }
                    if needsStage {
                        VStack(alignment: .leading, spacing: 0) {
                            if !(reuseCurrentStage || kind == "schedule-current") { stageTiles }
                            if startsPending { pendingFields }
                            if stage == "offer" {
                                if offerIntent == "none" { ocFields } else { formalOfferFields.padding(.top, 24) }
                            } else if stage == "screening" {
                                if !startsPending { Text("保存后进入筛选中，等待公司筛选结果。").font(V3.sans(13)).foregroundStyle(V3.sub).padding(.top, 28) }
                            } else {
                                if stage == "interview" && !isHR { roundFields }
                                CareerStageScheduleFields(stage: stage, isHR: isHR, window: $window, startSet: $slotSet, start: $start, endSet: $deadlineSet, end: $end, duration: $duration,
                                    planSet: $planSet, planStart: $planStart, planDuration: $planDuration, mode: $interviewMode, link: $meeting,
                                    interviewer: $interviewer, note: $prepNote)
                            }
                            if staged { Text("阶段已保存，剩余排期或 Offer 信息尚待确认。重试将复用原请求。").font(V3.sans(12)).foregroundStyle(V3.orange).padding(.top, 16) }
                        }
                    }
                    if kind == "notes" { field("备注", text: $notes) }
                    if ["accept", "decline"].contains(kind) { Text(kind == "accept" ? "确认接受这份正式 Offer？本次求职流程将结束，阶段记录会保留。" : "确认婉拒这份正式 Offer？本次求职流程将结束，阶段记录会保留。") }
                    if kind == "offer" { stageTiles; formalOfferFields }
                    if kind == "terminate" {
                        Text("终止后会保留岗位、阶段与排期历史。")
                        Picker("结束原因", selection: $reason) { Text("主动结束").tag("user_withdrew"); Text("公司拒绝").tag("company_rejected"); Text("已完成").tag("completed"); Text("其他原因").tag("other") }
                    }
                    if kind == "delete" { Text("确定永久删除这个岗位及其求职进程、阶段、排期和复盘？已关联的资料会保留在资料库。此操作不能撤销。").foregroundStyle(.red) }
                    if kind == "detail", let current {
                        HStack { Text(current.categoryLabel); Text(current.statusLabel).foregroundStyle(.secondary); Spacer() }
                        if !description.isEmpty { Text("岗位描述").font(.headline); Text(description).font(.system(size: 13)).textSelection(.enabled) }
                        Text("求职阶段").font(.headline)
                        ForEach(Array((current.raw["stages"]?.items ?? []).enumerated()), id: \.offset) { _, entry in
                            HStack { Circle().fill(Color(hex: 0x3976CF)).frame(width: 7, height: 7); Text(entry.text("stage_label")); Spacer(); Text(entry.text("entered_at").prefix(10)).foregroundStyle(.secondary) }.font(.system(size: 13))
                        }
                        if !sessions.isEmpty { Text("排期").font(.headline) }
                        ForEach(Array(sessions.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.text("stage_label") + " · " + (["scheduled": "已安排", "completed": "已完成", "cancelled": "已取消"][item.text("status")] ?? item.text("status")))
                                Text(item.text("start_at") + " — " + item.text("end_at")).font(.system(size: 12)).foregroundStyle(.secondary)
                                if item.text("status") == "scheduled" {
                                    HStack {
                                        ForEach(["reschedule", "answer-plan", "complete", "cancel"], id: \.self) { command in
                                            Button(["reschedule": "改期", "answer-plan": "个人作答计划", "complete": "标记完成", "cancel": "取消安排"][command]!) {
                                                editingSession = item; sessionCommand = command; commandPayload = nil
                                                start = CareerApplication.date(item.text("start_at")) ?? Date()
                                                end = CareerApplication.date(item.text("end_at")) ?? start.addingTimeInterval(3600)
                                            }.disabled(busy)
                                        }
                                    }
                                }
                            }
                        }
                        if let editingSession {
                            Text(["reschedule": "确认改期", "answer-plan": "个人作答计划", "complete": "确认标记为完成", "cancel": "确认取消安排"][sessionCommand] ?? "")
                                .font(.headline)
                            if ["reschedule", "answer-plan"].contains(sessionCommand) {
                                DatePicker("开始时间", selection: $start).disabled(commandPayload != nil)
                                DatePicker("结束时间", selection: $end).disabled(commandPayload != nil)
                            }
                            HStack {
                                Button("确认") { Task { await saveSession(editingSession) } }.disabled(busy)
                                Button("返回") { self.editingSession = nil; commandPayload = nil }.disabled(busy)
                            }
                        }
                        field("备注", text: $notes)
                        HStack {
                            Button("保存备注") { Task { await saveNotes() } }.disabled(busy)
                            Spacer()
                            if current.movable { Button("推进流程") { kind = "stage" } }
                            if !current.ended { Button("终止求职") { kind = "terminate" } }
                            if current.ended { Button("删除岗位", role: .destructive) { kind = "delete" } }
                        }
                    }
                    if let error { Text(error).font(.system(size: 13)).foregroundStyle(.red).textSelection(.enabled) }
                }.disabled(busy || frozenStage != nil && !staged || frozenSession != nil || frozenOffer != nil)
            }.frame(maxWidth: 516).layoutPriority(1) } .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 32)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Text(current != nil && creation ? "岗位已保存；后续步骤可继续重试。" : footerHint).font(V3.sans(11.5)).foregroundStyle(V3.fnt).lineLimit(1)
                Spacer()
                Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36)).frame(minWidth: 80).disabled(busy)
                if !["detail", "plugin"].contains(kind) {
                    Button(busy ? "保存中…" : submitLabel) { Task { await save() } }
                        .buttonStyle(V3ButtonStyle(kind: kind == "delete" ? .danger : .dark, height: 36)).frame(minWidth: 108).disabled(busy || creationUnknown)
                }
            }.padding(.horizontal, 32).frame(height: 88)
            .overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
        } }.font(LibraryTypography.sans(13)).interactiveDismissDisabled(busy).task {
            kind = action.kind; current = action.application; stage = action.stage; label = action.label
            round = max(1, action.round ?? max(1, (action.application?.raw["current_round_no"]?.integer ?? 0) + 1))
            if ["stage", "apply"].contains(kind), !["interview", "ai_interview"].contains(current?.stage ?? "") { label = "一面" }
            // 正式 Offer 的表单带入口头说过的条件；在「添加求职阶段」里选正式 Offer 也走同一份初值
            let offer = OfferPrefill(current?.raw ?? .null)
            if kind == "offer" { stage = "offer"; offerIntent = "received" }
            if current != nil {
                offerBase = offer.location; offerSalary = offer.salary; currency = offer.currency; salaryPeriod = offer.period
                benefits = offer.benefits; payMonths = offer.payMonths
            }
            // Structured fields first; older records kept these values as note lines.
            let noteSource = current?.raw.text("notes") ?? ""
            let raw = current?.raw ?? .null
            channel = raw.text("applied_channel").nonEmptyOr(CareerNotes.value("投递渠道", in: noteSource))
            oralSalary = raw.text("oc_salary_text").nonEmptyOr(CareerNotes.value("口头薪酬", in: noteSource))
            ocContact = raw.text("oc_contact")
            probation = offer.probation.nonEmptyOr(CareerNotes.value("试用期", in: noteSource))
            offerMaterials = CareerNotes.value("Offer 材料", in: noteSource); salaryDescription = CareerNotes.value("薪酬说明", in: noteSource)
            if let parsed = CareerFormat.offerDate(raw.text("offer_received_on")) { offerReceived = parsed }
            if let parsed = CareerFormat.offerDate(raw.text("offer_reply_due_on")) { replySet = true; replyDate = parsed }
            if let parsed = CareerFormat.offerDate(raw.text("offer_start_on")) { startSet = true; startDate = parsed }
            category = action.application?.category ?? ""
            if let seed = action.start { start = seed; slotSet = true }
            if let seed = action.end { end = seed; if let begin = action.start, seed > begin { duration = max(1, Int(seed.timeIntervalSince(begin) / 60)) } }
            ocStartText = raw.text("oc_start_text"); ocNote = raw.text("oc_note")
            if let parsed = CareerApplication.date(raw.text("oc_communicated_at")) { ocAt = parsed; ocAtSet = true }
            if kind == "schedule-current", let current { reuseCurrentStage = true; stage = current.stage; label = current.stageLabel }
            window = stage == "assessment"
            if kind == "notes" { notes = current?.raw.text("notes") ?? "" }
            if kind == "detail" { await loadDetail() }
            else if needsStage {
                do { resumes = try await request("/api/resumes")["resumes"]?.items ?? [] }
                catch { self.error = "简历列表暂不可用，仍可不关联简历继续。 " + explain(error) }
            }
        }
    }
    /// Only the values without their own column stay in notes; stale date lines from older records are dropped.
    private var offerNotes: String { CareerNotes.merging(["收到日期": "", "回复截止": "", "预计入职": "", "试用期": "", "Offer 材料": offerMaterials, "薪酬说明": salaryDescription], into: current?.raw.text("notes") ?? "") }
    private func calendarDay(_ date: Date) -> String { Beijing.text(date, "yyyy-MM-dd", locale: Beijing.posix) }
    /// The stage type sent to the API: HR 面 and OC have their own types.
    private var stageType: String { stage == "interview" && label == "HR 面" ? "hr" : stage == "offer" && offerIntent == "none" ? "oc" : stage }
    private var formalOfferFields: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 16) {
                DatePicker("收到日期", selection: $offerReceived, displayedComponents: .date).frame(maxWidth: .infinity)
                HStack { Toggle("回复截止", isOn: $replySet); if replySet { DatePicker("", selection: $replyDate, displayedComponents: .date).labelsHidden() } }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 16) { field("薪酬说明（如 35K × 16 薪）", text: $salaryDescription); field("工作地点", text: $offerBase) }
            HStack(spacing: 16) {
                HStack { Toggle("预计入职", isOn: $startSet); if startSet { DatePicker("", selection: $startDate, displayedComponents: .date).labelsHidden() } }.frame(maxWidth: .infinity, alignment: .leading)
                field("试用期（可选）", text: $probation)
            }
            field("Offer 材料（资料库文件名或备注，可选）", text: $offerMaterials)
            DisclosureGroup("结构化薪资与福利（可选）") {
                VStack(spacing: 12) { field("薪资数额", text: $offerSalary); HStack { Picker("币种", selection: $currency) { ForEach(OfferPrefill.currencies(including: currency), id: \.self) { Text(OfferPrefill.currencyLabel($0)).tag($0) } }; Picker("计薪周期", selection: $salaryPeriod) { Text("月").tag("month"); Text("年").tag("year"); Text("天").tag("day"); Text("时").tag("hour") } }; field("福利待遇", text: $benefits) }.padding(.top, 12)
            }
        }
    }
    /// `.cd3-stage-choices`: one row of eight stage tiles. Like Web, earlier stages can be back-filled.
    private var stageTiles: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind == "offer" ? "阶段" : startsPending ? "当前进度" : "阶段").font(V3.sans(12, weight: .medium)).foregroundStyle(V3.txt).frame(height: 14)
            HStack(spacing: 8) {
                ForEach(["screening", "assessment", "written_test", "ai_interview", "interview", "hr", "oc", "formal"], id: \.self) { choice in
                    let key = ["hr": "interview", "oc": "offer", "formal": "offer"][choice] ?? choice
                    let chosen = stage == key && (key != "offer" || offerIntent == (choice == "formal" ? "received" : "none")) && (key != "interview" || (choice == "hr") == (label == "HR 面"))
                    let allowed = kind == "offer" ? choice == "formal"
                        : startsPending || choice != "screening"
                    Button {
                        stage = key; window = key == "assessment"
                        if choice == "hr" { label = "HR 面" } else if choice == "interview" && label == "HR 面" { label = Self.defaultRound(current) }
                        if key == "offer" { offerIntent = choice == "formal" ? "received" : "none" }
                        error = nil
                    } label: {
                        VStack(spacing: 6) {
                            CareerIcon(name: ["screening":"filter", "assessment":"text", "written_test":"edit", "ai_interview":"spark", "interview":"user", "hr":"brief", "oc":"phone", "formal":"mail"][choice]!, size: 16, template: true)
                            Text(["hr":"HR 面", "oc":"OC", "formal":"Offer", "interview":"面试", "screening":"筛选"][choice] ?? CareerStage.label(key)).font(V3.sans(12)).lineLimit(1)
                        }
                        .foregroundStyle(chosen ? V3.txt : V3.sub)
                        .frame(maxWidth: .infinity).frame(height: 58)
                        .background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(chosen ? V3.txt : V3.cl, lineWidth: chosen ? 1.5 : 1))
                        .overlay(alignment: .topTrailing) {
                            if chosen { Image(systemName: "checkmark").font(.system(size: 7, weight: .bold)).foregroundStyle(.white).frame(width: 14, height: 14).background(V3.txt, in: Circle()).padding(6) }
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).opacity(allowed ? 1 : 0.38).disabled(!allowed || staged || frozenStage != nil || reuseCurrentStage)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        }
    }
    static func defaultRound(_ app: CareerApplication?) -> String {
        guard let app, app.raw.text("current_stage_type") == "interview" else { return "一面" }
        return JobsBoardView.roundLabel((app.raw["current_round_no"]?.integer ?? 0) + 1)
    }
    /// `.cd3-pending-fields`: date, channel and resume for the first application record.
    private var pendingFields: some View {
        VStack(alignment: .leading, spacing: 22) {
            formField("投递日期", hint: "选填") {
                DatePicker("", selection: $appliedAt, displayedComponents: .date).labelsHidden().datePickerStyle(.field).frame(height: 40)
            }
            formField("投递渠道", hint: "选填") { iconInput("link", "例如：同事内推、官网、招聘平台", text: $channel) }
            formField("关联简历", hint: "选填") {
                Picker("", selection: $selectedResume) {
                    Text(resumes.isEmpty ? "还没有简历" : "不关联简历").tag("")
                    ForEach(Array(resumes.enumerated()), id: \.offset) { _, resume in Text(resume.text("title")).tag(resume.text("id")) }
                }.labelsHidden().frame(height: 40).disabled(frozenStage != nil)
            }
        }.padding(.top, 22)
    }
    /// `.cd3-oc-fields`: the verbal offer is recorded as an OC stage with its own columns.
    private var ocFields: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 16) {
                formField("沟通时间", required: true) {
                    DatePicker("", selection: Binding(get: { ocAt }, set: { ocAt = $0; ocAtSet = true })).labelsHidden().datePickerStyle(.field).frame(height: 40)
                }
                formField("沟通方式") { iconInput(nil, "例如：电话 · HR", text: $ocContact) }
            }
            HStack(alignment: .top, spacing: 16) {
                formField("口头薪酬") { iconInput(nil, "例如：35K × 16 薪", text: $oralSalary) }
                formField("预计到岗") { iconInput(nil, "例如：11 月上旬", text: $ocStartText) }
            }
            formField("补充说明", hint: "可选 · 只提醒自己") { iconInput(nil, "口头意向不等于正式 Offer，等书面确认后再更新结果", text: $ocNote) }
        }.padding(.top, 24)
    }
    /// `.cd3-interview-round`: 一面 / 二面 / 三面 or a custom name.
    private var roundFields: some View {
        let presets = ["一面", "二面", "三面"]
        let choice = Binding<String>(
            get: { presets.contains(label) ? label : label.isEmpty ? "" : "custom" },
            set: { value in
                label = value == "custom" ? "自定义面试" : value
                if let index = presets.firstIndex(of: value) { round = index + 1 }
            })
        return HStack(alignment: .top, spacing: 16) {
            formField("面试轮次") {
                Picker("", selection: choice) {
                    if !presets.contains(label) && label.isEmpty { Text("选择轮次").tag("") }
                    ForEach(presets, id: \.self) { Text($0).tag($0) }
                    Text("自定义").tag("custom")
                }.labelsHidden().frame(height: 40)
            }
            if presets.contains(label) { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            else { formField("面试名称") { iconInput(nil, "例如：技术终面", text: $label) } }
        }.padding(.top, 22).disabled(frozenStage != nil || reuseCurrentStage)
    }
    private func formField<Content: View>(_ title: String, required: Bool = false, hint: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 2) {
                Text(title).font(V3.sans(11)).foregroundStyle(V3.sub)
                if required { Text("*").font(V3.sans(11)).foregroundStyle(V3.red) }
                Spacer(minLength: 4)
                if let hint { Text(hint).font(V3.sans(10.5)).foregroundStyle(V3.fnt) }
            }.frame(height: 13)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func iconInput(_ icon: String?, _ placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            if let icon { CareerIcon(name: icon, size: 14, template: true).foregroundStyle(V3.fnt) }
            TextField("", text: text, prompt: Text(placeholder).foregroundStyle(V3.fnt2)).textFieldStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.txt)
        }
        .padding(.horizontal, 12).frame(height: 40)
        .background(.white, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(V3.cl))
    }
    private var sessionStart: Date { isWindow && !slotSet ? Date() : start }
    private var dialogTitle: String {
        if kind == "stage" { return "添加下一阶段" }
        if kind == "apply" { return startsPending ? "记录投递" : heading }
        return heading
    }
    private var stageName: String {
        if stage == "offer" { return offerIntent == "none" ? "OC" : "Offer" }
        if stage == "interview" { return isHR ? "HR 面" : "面试" }
        return stage == "screening" ? "筛选" : CareerStage.label(stage)
    }
    private var currentName: String { stage == "interview" && !isHR ? (label.isEmpty ? "面试" : label) : stageName }
    private var submitLabel: String {
        if kind == "delete" { return "确认删除" }
        if staged { return "重试剩余步骤" }
        if let fixed = ["offer": "记录 Offer", "accept": "确认接受", "decline": "确认婉拒", "schedule-current": "保存安排", "terminate": "终止求职", "category": "保存分类"][kind] { return fixed }
        guard needsStage else { return "保存" }
        if startsPending { return "确认投递" }
        if stage == "offer" { return offerIntent == "none" ? "记录 OC" : "记录 Offer" }
        return "添加" + stageName
    }
    private var footerHint: String {
        guard needsStage else { return "" }
        if ["offer", "screening"].contains(stage) { return "" }
        return isWindow ? "快速选择从现在开始算" : "保存后可在面试日程中调整"
    }
    private func shortDay(_ date: Date?) -> String? {
        guard let date else { return nil }
        return Beijing.text(date, "MM-dd")
    }
    private func listDateTime(_ date: Date) -> String {
        Beijing.text(date, "M月d日 HH:mm", locale: Beijing.chinese)
    }
    private struct TrackRow { let key: String; let label: String; let status: String; let current: Bool }
    private struct SummaryRow { let icon: String; let title: String; let text: String; let muted: Bool }
    private var trackRows: [TrackRow] {
        if startsPending {
            return [TrackRow(key: "applied", label: "提交投递 · " + (shortDay(appliedAt) ?? "今天"), status: "本次", current: true),
                    TrackRow(key: "next", label: stageName + " · 投递后", status: "待开始", current: false)]
        }
        let schedulingOnly = kind == "schedule-current" || reuseCurrentStage
        let currentID = current?.raw["current_stage"]?.text("id") ?? ""
        let stages = (current?.raw["stages"]?.items ?? [])
            .sorted { ($0["sequence_no"]?.integer ?? 0) < ($1["sequence_no"]?.integer ?? 0) }
            .filter { !schedulingOnly || $0.text("id") != currentID }
            .suffix(3)
        var rows = stages.map { entry -> TrackRow in
            let type = entry.text("stage_type")
            let name = type == "screening" ? "简历筛选" : type == "oc" ? "OC · 口头意向" : entry.text("stage_label")
            let day = shortDay(CareerApplication.date(entry.text("completed_at").isEmpty ? entry.text("entered_at") : entry.text("completed_at")))
            let status = entry.text("stage_result") == "rejected" ? "未通过" : type == "oc" ? "已沟通" : (entry.text("stage_status") == "completed" || !schedulingOnly) ? "已通过" : "进行中"
            return TrackRow(key: entry.text("id"), label: [name, day].compactMap { $0 }.joined(separator: " · "), status: status, current: false)
        }
        let thisDay = stage == "offer" ? (offerIntent == "none" ? (ocAtSet ? shortDay(ocAt) : nil) : shortDay(offerReceived))
            : isWindow ? (deadlineSet ? shortDay(end) : nil) : (slotSet ? shortDay(start) : nil)
        rows.append(TrackRow(key: "this", label: [currentName, thisDay].compactMap { $0 }.joined(separator: " · "), status: "本次", current: true))
        return rows
    }
    private var summaryRows: [SummaryRow] {
        var rows = [SummaryRow(icon: "flag", title: "阶段", text: (kind == "schedule-current" || reuseCurrentStage ? "当前" : "进入") + "「\(currentName)」", muted: false)]
        if startsPending {
            let channelText = channel.trimmingCharacters(in: .whitespaces)
            let resumeTitle = resumes.first { $0.text("id") == selectedResume }?.text("title")
            rows.append(SummaryRow(icon: "link", title: "投递渠道", text: channelText.isEmpty ? "还没填 · 可选" : channelText + " · 可选", muted: channelText.isEmpty))
            rows.append(SummaryRow(icon: "text", title: "关联简历", text: resumeTitle.map { $0 + " · 可选" } ?? "还没选 · 可选", muted: resumeTitle == nil))
        } else if stage == "offer" && offerIntent == "none" {
            rows.append(SummaryRow(icon: "clock", title: "沟通时间", text: ocAtSet ? listDateTime(ocAt) : "选择沟通时间", muted: !ocAtSet))
            let salary = oralSalary.trimmingCharacters(in: .whitespaces)
            rows.append(SummaryRow(icon: "text", title: "口头薪酬", text: salary.isEmpty ? "可以之后补充" : salary, muted: salary.isEmpty))
        } else if stage == "offer" {
            rows.append(SummaryRow(icon: "calendar", title: "回复截止", text: replySet ? (shortDay(replyDate) ?? "") : "还没填", muted: !replySet))
            let terms = [salaryDescription, offerBase].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
            rows.append(SummaryRow(icon: "text", title: "薪酬与地点", text: terms.isEmpty ? "可以之后补充" : terms, muted: terms.isEmpty))
        } else if stage == "screening" {
        } else if isWindow {
            rows.append(SummaryRow(icon: "calendar", title: "开放与截止", text: (slotSet ? listDateTime(start) : "现在") + " 至 " + (deadlineSet ? listDateTime(end) : "待选择截止时间"), muted: false))
            rows.append(SummaryRow(icon: "check", title: "我的计划", text: planSet ? listDateTime(planStart) : "还没定，之后随时可以补", muted: !planSet))
        } else {
            rows.append(SummaryRow(icon: "clock", title: isHR ? "沟通时间" : "官方时间", text: slotSet ? listDateTime(start) + " · \(duration) 分钟" : "选择开始时间和时长", muted: !slotSet))
            let note = prepNote.trimmingCharacters(in: .whitespacesAndNewlines)
            rows.append(SummaryRow(icon: "check", title: isHR ? "沟通准备" : "我的准备", text: note.isEmpty ? "面试准备与复盘" : note, muted: note.isEmpty))
        }
        return rows
    }
    private var summaryNote: String? {
        if startsPending || stage == "screening" { return nil }
        if stage == "offer" { return offerIntent == "none" ? "OC 只是口头意向\n收到书面 Offer 后再记录正式 Offer" : "接受或婉拒后流程结束\n阶段记录和复盘都会保留" }
        if isWindow { return "截止时间过后自动进入「等待结果」\n无需手动标记完成" }
        if isHR { return "沟通结束后自动进入「等待结果」\n无需手动标记完成" }
        return "\(stage == "interview" ? "面试" : stageName)结束后自动进入「等待结果」\n无需手动标记完成"
    }
    private var summaryTitle: String {
        if startsPending { return "这次投递怎么记" }
        if stage == "offer" { return offerIntent == "none" ? "这次意向怎么记" : "这份 Offer 怎么记" }
        return "这一场怎么安排"
    }
    /// `.cd3-stage-summary`: dotted panel with the stage track, what will be saved and an automatic-status note.
    private var formSummary: some View {
        let stageForm = needsStage || kind == "offer"
        let rows: [SummaryRow] = stageForm ? summaryRows : [
            SummaryRow(icon: "flag", title: "阶段", text: ["accept", "decline"].contains(kind) ? "本次求职将结束，历史会保留" : heading, muted: false),
            SummaryRow(icon: "text", title: "记录", text: "保留已有阶段与面试记录", muted: false),
        ]
        let track: [TrackRow] = stageForm ? trackRows : []
        return VStack(alignment: .leading, spacing: 0) {
            Text(stageForm ? summaryTitle : heading).font(V3.sans(11)).foregroundStyle(V3.fnt)
            if !track.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(track, id: \.key) { row in
                        HStack(spacing: 10) {
                            Circle().fill(row.current ? V3.txt : V3.green).frame(width: 7, height: 7)
                                .overlay(Circle().stroke(row.current ? V3.stage : .clear, lineWidth: 2).frame(width: 11, height: 11))
                            Text(row.label).font(V3.sans(11.5)).foregroundStyle(row.current ? V3.txt : V3.sub).lineLimit(1)
                            Spacer(minLength: 4)
                            if row.current {
                                Text(row.status).font(V3.sans(10.5, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 2).background(V3.txt, in: Capsule())
                            } else {
                                Text(row.status).font(V3.sans(11.5, weight: ["已通过", "已沟通"].contains(row.status) ? .medium : .regular))
                                    .foregroundStyle(["已通过", "已沟通"].contains(row.status) ? V3.green : V3.fnt)
                            }
                        }.frame(minHeight: 22)
                    }
                }
                .background(alignment: .leading) { Rectangle().fill(V3.sk2).frame(width: 1).padding(.top, 10).padding(.bottom, 10).padding(.leading, 3) }
                .padding(.top, 16).padding(.bottom, 18)
                .overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
            }
            if !rows.isEmpty {
                Text(stageForm ? "点「\(submitLabel)」后保存" : "确认后会更新").font(V3.sans(11)).foregroundStyle(V3.fnt).padding(.top, 18)
                ForEach(rows, id: \.title) { row in
                    HStack(alignment: .top, spacing: 12) {
                        CareerIcon(name: row.icon, size: 14, template: true).foregroundStyle(V3.sub)
                            .frame(width: 28, height: 28).background(.white, in: Circle()).overlay(Circle().stroke(V3.cl))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(row.title).font(V3.sans(12.5, weight: .medium)).foregroundStyle(row.muted ? V3.fnt : V3.txt)
                            Text(row.text).font(V3.sans(11.5)).foregroundStyle(V3.sub).lineSpacing(3).lineLimit(3)
                        }
                    }.padding(.top, 18)
                }
            }
            Spacer(minLength: 24)
            if stageForm, let note = summaryNote {
                HStack(alignment: .top, spacing: 6) {
                    CareerIcon(name: "clock", size: 14, template: true).foregroundStyle(V3.fnt)
                    Text(note).font(V3.sans(11)).foregroundStyle(V3.fnt).lineSpacing(4)
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { V3DotStage(height: nil) { EmptyView() } }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    private var categoryPicker: some View {
        Picker("求职分类", selection: $category) { Text("未分类").tag(""); Text("实习").tag("internship"); Text("校招").tag("campus"); Text("正式").tag("full_time") }
    }
    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.system(size: 12)).foregroundStyle(.secondary); TextField(title, text: text).textFieldStyle(.roundedBorder) }
    }
    private func request(_ path: String, _ method: String = "GET", _ fields: [String: JSONValue]? = nil, query: [String: String] = [:]) async throws -> JSONValue {
        try await api.careerRequest(path: path, method: method, query: query, body: fields.map(JSONValue.object))
    }
    private func loadDetail() async {
        guard let current else { return }; busy = true
        do {
            let detail = try await request("/api/job-applications/\(current.id)")
            self.current = CareerApplication(detail["application"] ?? .null)
            notes = detail["application"]?.text("notes") ?? ""
            if let jobID = detail["application"]?["job_description_id"]?.stringValue {
                let job = try await request("/api/job-descriptions/\(jobID)")
                description = job["job_description"]?.text("description") ?? ""
            }
            let page = try await request("/api/interview-sessions", query: ["application_id": current.id, "limit": "500"])
            sessions = page["items"]?.items ?? []
        } catch { self.error = explain(error) }
        busy = false
    }
    private func saveSession(_ item: JSONValue) async {
        if ["reschedule", "answer-plan"].contains(sessionCommand) && end <= start { error = "结束时间须晚于开始时间。"; return }
        busy = true; error = nil
        do {
            if commandPayload == nil {
                var fields: [String: JSONValue] = ["base_lock_version": item["lock_version"] ?? .number(1)]
                let formatter = ISO8601DateFormatter()
                if sessionCommand == "reschedule" {
                    fields["start_at"] = .string(formatter.string(from: start)); fields["end_at"] = .string(formatter.string(from: end)); fields["timezone"] = .string(Beijing.identifier)
                } else if sessionCommand == "answer-plan" {
                    fields["answer_plan_start_at"] = .string(formatter.string(from: start)); fields["answer_plan_end_at"] = .string(formatter.string(from: end))
                }
                commandPayload = .object(fields)
            }
            _ = try await api.careerRequest(path: "/api/interview-sessions/\(item.text("id"))/\(sessionCommand)", method: sessionCommand == "answer-plan" ? "PUT" : "POST", query: [:], body: commandPayload)
            editingSession = nil; commandPayload = nil
            await loadDetail()
        } catch { self.error = explain(error) }
        busy = false
    }
    private func chooseImage() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.png, .jpeg]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            guard let size = values.fileSize, size <= 10 * 1024 * 1024 else { throw APIError.invalidResponse }
            let data = try Data(contentsOf: url)
            Task { await parseDraft(image: data, type: url.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg") }
        } catch { self.error = "截图读取失败，仅支持 10 MiB 以内的 PNG/JPEG。" }
    }
    private func parseDraft(image: Data? = nil, type: String = "image/png") async {
        busy = true; error = nil
        do {
            let result = try await request("/api/job-descriptions/parse-draft", "POST", image.map { ["image_base64": .string($0.base64EncodedString()), "content_type": .string(type)] } ?? ["text": .string(description)])
            let draft = result["draft"] ?? result["job_description"] ?? result
            company = draft.text("company_name"); role = draft.text("job_title"); city = draft.text("work_city"); category = draft.text("employment_type")
            if !draft.text("description").isEmpty { description = draft.text("description") }
        } catch { self.error = explain(error) }
        busy = false
    }
    private func saveOffer(_ app: CareerApplication) async throws {
        let months = OfferPrefill.payMonths(period: salaryPeriod, salary: Double(offerSalary), spoken: payMonths)
        if frozenOffer == nil { frozenOffer = .object((["base_lock_version": .number(Double(app.lockVersion)), "received_on": .string(calendarDay(offerReceived)), "reply_due_on": replySet ? .string(calendarDay(replyDate)) : .null, "start_on": startSet ? .string(calendarDay(startDate)) : .null, "probation": probation.trimmingCharacters(in: .whitespaces).isEmpty ? .null : .string(probation.trimmingCharacters(in: .whitespaces)), "base_location": offerBase.isEmpty ? .null : .string(offerBase), "salary": offerSalary.isEmpty ? .null : .number(Double(offerSalary)!), "salary_currency": offerSalary.isEmpty ? .null : .string(currency), "salary_period": offerSalary.isEmpty ? .null : .string(salaryPeriod), "benefits_description": benefits.isEmpty ? .null : .string(benefits), "notes": .string(offerNotes)] as [String: JSONValue]).merging(months) { $1 }) }
        let result = try await api.careerRequest(path: "/api/job-applications/\(app.id)/offer", method: "POST", query: [:], body: frozenOffer)
        self.current = CareerApplication(result["application"] ?? .null)
    }
    private func saveNotes() async {
        guard let current else { return }; busy = true; error = nil
        do {
            let result = try await request("/api/job-applications/\(current.id)", "PUT", ["base_lock_version": .number(Double(current.lockVersion)), "notes": .string(notes)])
            self.current = CareerApplication(result["application"] ?? .null)
        } catch { self.error = explain(error) }
        busy = false
    }
    private func save() async {
        guard !busy else { return }; error = nil
        if creation && current == nil && (company.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { error = "请填写公司和岗位名称。"; return }
        if needsStage && stage == "interview" && label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { error = "请填写面试名称。"; return }
        if needsStage && stageType == "oc" && !ocAtSet { error = "请填写沟通时间。"; return }
        if needsStage && showSchedule {
            if scheduleRequired && !hasScheduleDetails { error = "请选择开始时间或截止时间。"; return }
            if stage == "assessment" && !deadlineSet && !scheduleRequired && hasScheduleDetails { error = "截止时间必须晚于开放时间。"; return }
            if hasScheduleDetails {
                if isWindow {
                    if !deadlineSet || end <= sessionStart { error = "截止时间必须晚于开放时间。"; return }
                } else if !slotSet {
                    error = stage == "written_test" ? "请填写有效的笔试开始时间。" : "请填写有效的\(isHR ? "HR 面" : CareerStage.label(stage))开始时间。"; return
                }
            }
        }
        if stage == "offer" && !offerSalary.isEmpty && (Double(offerSalary) == nil || Double(offerSalary)! < 0) { error = "请填写有效薪资。"; return }
        if needsStage && isWindow && planSet && (planStart < sessionStart || planFinish > end) { error = "作答计划必须完整落在官方作答时段内。"; return }
        busy = true
        var creating = false
        do {
            if kind == "arranged" && !selectedExisting.isEmpty && current == nil {
                let detail = try await request("/api/job-applications/\(selectedExisting)")
                current = CareerApplication(detail["application"] ?? .null)
            }
            if creation && current == nil {
                if createdApplicationID == nil {
                creating = true
                let result = try await request("/api/job-descriptions", "POST", ["company_name": .string(company.trimmingCharacters(in: .whitespacesAndNewlines)), "job_title": .string(role.trimmingCharacters(in: .whitespacesAndNewlines)), "description": .string(description), "source_type": .string("manual"), "employment_type": category.isEmpty ? .null : .string(category), "work_city": city.isEmpty ? .null : .string(city)])
                guard let id = result["application"]?["id"]?.stringValue else { creationUnknown = true; throw APIError.invalidResponse }
                createdApplicationID = id; creating = false
                }
                let detail = try await request("/api/job-applications/\(createdApplicationID!)")
                current = CareerApplication(detail["application"] ?? .null)
            }
            guard let current else { throw APIError.invalidResponse }
            if kind == "offer" {
                var target = current
                if current.raw["current_stage"]?.text("stage_type") == "oc" && !staged {
                    if frozenStage == nil { frozenStage = .object(["client_request_id": .string(UUID().uuidString), "base_lock_version": .number(Double(current.lockVersion)), "stage_type": .string("offer")]) }
                    let result = try await api.careerRequest(path: "/api/job-applications/\(current.id)/stages", method: "POST", query: [:], body: frozenStage)
                    target = CareerApplication(result["application"] ?? .null); self.current = target; staged = true
                }
                try await saveOffer(target)
            } else if ["accept", "decline"].contains(kind) {
                _ = try await request("/api/job-applications/\(current.id)/close", "POST", ["base_lock_version": .number(Double(current.lockVersion)), "status": .string("closed"), "offer_status": .string(kind == "accept" ? "accepted" : "declined")])
            } else if kind == "notes" {
                _ = try await request("/api/job-applications/\(current.id)", "PUT", ["base_lock_version": .number(Double(current.lockVersion)), "notes": .string(notes)])
            } else if kind == "category" {
                _ = try await request("/api/job-applications/\(current.id)", "PUT", ["base_lock_version": .number(Double(current.lockVersion)), "employment_type": category.isEmpty ? .null : .string(category)])
            } else if kind == "delete" { _ = try await request("/api/job-applications/\(current.id)", "DELETE") }
            else if kind == "terminate" {
                if frozenStage == nil { frozenStage = .object(["client_request_id": .string(UUID().uuidString), "base_lock_version": .number(Double(current.lockVersion)), "reason": .string(reason)]) }
                _ = try await api.careerRequest(path: "/api/job-applications/\(current.id)/terminate", method: "POST", query: [:], body: frozenStage)
            } else if needsStage {
                if reuseCurrentStage && !staged { savedStage = current.raw; staged = true }
                if !staged {
                    if frozenStage == nil {
                        let pending = current.stage == "pending"
                        var fields: [String: JSONValue] = ["client_request_id": .string(UUID().uuidString), "base_lock_version": .number(Double(current.lockVersion)), "stage_type": .string(stageType),
                                                           "applied_at": pending ? .string(ISO8601DateFormatter().string(from: appliedAt)) : .null, "resume_id": selectedResume.isEmpty ? .null : .string(selectedResume)]
                        if stageType == "interview" { fields["stage_label"] = .string(label); fields["interview_round_no"] = .number(Double(round)) }
                        if pending && !channel.trimmingCharacters(in: .whitespaces).isEmpty { fields["applied_channel"] = .string(channel.trimmingCharacters(in: .whitespaces)) }
                        if stageType == "oc" {
                            fields["oc_communicated_at"] = .string(ISO8601DateFormatter().string(from: ocAt))
                            fields["oc_start_text"] = ocStartText.trimmingCharacters(in: .whitespaces).isEmpty ? .null : .string(ocStartText.trimmingCharacters(in: .whitespaces))
                            fields["oc_note"] = ocNote.trimmingCharacters(in: .whitespaces).isEmpty ? .null : .string(ocNote.trimmingCharacters(in: .whitespaces))
                            fields["oc_salary_text"] = oralSalary.trimmingCharacters(in: .whitespaces).isEmpty ? .null : .string(oralSalary.trimmingCharacters(in: .whitespaces))
                            fields["oc_contact"] = ocContact.trimmingCharacters(in: .whitespaces).isEmpty ? .null : .string(ocContact.trimmingCharacters(in: .whitespaces))
                        }
                        frozenStage = .object(fields)
                    }
                    let result = try await api.careerRequest(path: "/api/job-applications/\(current.id)/stages", method: "POST", query: [:], body: frozenStage)
                    savedStage = result["application"]; self.current = CareerApplication(savedStage ?? .null); staged = true
                }
                if hasScheduleDetails && showSchedule && !savedSession {
                    if frozenSession == nil {
                        let formatter = ISO8601DateFormatter()
                        let begin = sessionStart
                        let finish = isWindow ? end : begin.addingTimeInterval(Double(duration) * 60)
                        let mode = stage == "interview" || (stage == "written_test" && !isWindow) ? interviewMode : "video"
                        let place = meeting.trimmingCharacters(in: .whitespacesAndNewlines)
                        let note = prepNote.trimmingCharacters(in: .whitespacesAndNewlines)
                        let person = interviewer.trimmingCharacters(in: .whitespacesAndNewlines)
                        var fields: [String: JSONValue] = ["client_request_id": .string(UUID().uuidString), "application_stage_id": savedStage?["current_stage"]?["id"] ?? .null,
                            "stage_type": .string(isHR ? "hr" : stage == "interview" ? "interview" : "other"),
                            "stage_label": .string(reuseCurrentStage ? (current.raw["current_stage"]?.text("stage_label") ?? label) : stage == "interview" ? label : CareerStage.label(stage)),
                            "round_no": stage == "interview" && !isHR ? .number(Double(round)) : .null,
                            "start_at": .string(formatter.string(from: begin)), "end_at": .string(formatter.string(from: finish)),
                            "schedule_kind": .string(isWindow ? "open_window" : "fixed_slot"), "timezone": .string(Beijing.identifier), "mode": .string(mode),
                            "meeting_url": ["video", "phone"].contains(mode) && !place.isEmpty ? .string(place) : .null,
                            "location": ["onsite", "other"].contains(mode) && !place.isEmpty ? .string(place) : .null,
                            "preparation_note": note.isEmpty ? .null : .string(note)]
                        if stage == "interview" && !person.isEmpty { fields["interviewer_name"] = .string(person) }
                        frozenSession = .object(fields)
                    }
                    let result = try await api.careerRequest(path: "/api/job-applications/\(current.id)/interview-sessions", method: "POST", query: [:], body: frozenSession)
                    createdSession = result["session"]
                    savedSession = true
                }
                if savedSession && isWindow && planSet && !savedPlan {
                    guard let createdSession, !createdSession.text("id").isEmpty else { throw APIError.invalidResponse }
                    if frozenPlan == nil {
                        let f = ISO8601DateFormatter()
                        frozenPlan = .object(["base_lock_version": createdSession["lock_version"] ?? .number(1), "answer_plan_start_at": .string(f.string(from: planStart)), "answer_plan_end_at": .string(f.string(from: planFinish))])
                    }
                    do {
                        let result = try await api.careerRequest(path: "/api/interview-sessions/\(createdSession.text("id"))/answer-plan", method: "PUT", query: [:], body: frozenPlan)
                        self.createdSession = result["session"] ?? createdSession; savedPlan = true
                    } catch {
                        // A lost response must not make a successful plan look unsaved or overwrite a newer plan.
                        let originalError = error
                        let result = try? await request("/api/interview-sessions/\(createdSession.text("id"))")
                        let remote = result?["session"]
                        let desiredStart = CareerApplication.date(frozenPlan?.text("answer_plan_start_at") ?? "")
                        let desiredEnd = CareerApplication.date(frozenPlan?.text("answer_plan_end_at") ?? "")
                        if let remote, let desiredStart, let desiredEnd,
                           CareerApplication.date(remote.text("answer_plan_start_at")) == desiredStart,
                           CareerApplication.date(remote.text("answer_plan_end_at")) == desiredEnd {
                            self.createdSession = remote; savedPlan = true
                        } else { throw originalError }
                    }
                }
                if stage == "offer" && offerIntent == "received" {
                    let app = self.current!
                    try await saveOffer(app)
                }
            }
            completed()
        } catch {
            // 时间撞上另一场（409 INTERVIEW_SCHEDULE_OVERLAP）与其他 4xx 一样解冻，改了时间再提交。
            if error is ScheduleOverlapError {
                if !savedSession { frozenSession = nil }; frozenOffer = nil
            }
            if case APIError.server(let status, let code) = error, [400, 422, 409].contains(status), code != "INTERVIEW_EDIT_CONFLICT" {
                if !staged { frozenStage = nil }; if !savedSession { frozenSession = nil }; frozenOffer = nil
            }
            if creating {
                if error is ScheduleOverlapError { creationUnknown = false }
                else if case APIError.server(let status, _) = error, (400..<500).contains(status) { creationUnknown = false }
                else { creationUnknown = true }
            }
            self.error = creationUnknown ? "创建结果尚未确认。请关闭后刷新岗位列表确认，避免重复创建。" : explain(error)
        }
        busy = false
    }
    private func explain(_ error: Error) -> String {
        if error is CancellationError { return "操作已取消。" }
        if case APIError.unauthorized = error { return "登录已失效，请关闭并重新登录。" }
        if let overlap = ScheduleOverlap.message(error) { return overlap }
        if case APIError.server(let status, let code) = error {
            if let text = CareerErrors.progress(code) { return text }
            if status == 409 { return "服务端状态发生变化或操作冲突（\(code)）。请刷新后重试；已保存步骤不会回滚。" }
            if status == 403 { return "当前服务尚未开放桌面岗位权限，请更新服务端后重试。" }
            return "操作失败（\(code)），你的输入已保留。"
        }
        return "连接失败，输入已保留。可重试；如已保存部分步骤，请先确认服务端状态。"
    }
}
