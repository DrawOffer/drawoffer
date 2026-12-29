import DrawOfferCore
import SwiftUI

/// 更新进度（Figma 07 页 456:5093；Web `progress/AdvanceDialog.tsx`）：标题写这次添加的是哪一步，点开按「面试、笔试和测评、Offer、结束」换成别的；
/// 下面一排是这一步要填的几项。从面试日程新建时先选投递，进展只有面试、笔试和测评，选中的时间直接带入。
/// 接口沿用 `stages`、`interview-sessions`、`answer-plan`、`offer`、`terminate`，失败重试复用同一请求号。
struct CareerAdvanceSheet: View {
    enum Kind: String, CaseIterable { case written, interview, oc, offer, rejected, withdraw }

    private let seed: JSONValue
    let api: any APIClient
    let initialKind: Kind?
    /// 看板拖到测评 / 笔试列时预选的类型。
    let initialWrittenType: String
    /// 看板拖到某一轮面试列时预填的面试名称。
    let initialInterviewLabel: String
    /// 从面试日程新建：先在这些投递里选一个。
    let applicationOptions: [JSONValue]?
    /// 面试日程里选中的时间段，直接带入。
    let initialStart: Date?
    let initialEnd: Date?
    let close: () -> Void
    let completed: (String?) -> Void

    init(application: JSONValue, api: any APIClient, initialKind: Kind? = nil, initialWrittenType: String = "written_test", initialInterviewLabel: String = "",
         applicationOptions: [JSONValue]? = nil, initialStart: Date? = nil, initialEnd: Date? = nil,
         close: @escaping () -> Void, completed: @escaping (String?) -> Void) {
        seed = application; self.api = api; self.initialKind = initialKind; self.initialWrittenType = initialWrittenType
        self.initialInterviewLabel = initialInterviewLabel; self.applicationOptions = applicationOptions
        self.initialStart = initialStart; self.initialEnd = initialEnd; self.close = close; self.completed = completed
    }

    @State private var pickedID: String?
    @State private var picking = false
    private var fromSchedule: Bool { applicationOptions != nil }
    private var application: JSONValue { applicationOptions?.first { $0.text("id") == pickedID } ?? seed }
    /// 从日程新建时不默认绑定投递，必须先选一个。
    private var picked: Bool { !fromSchedule || pickedID != nil }

    private static let writtenLabels: [(String, String)] = [("written_test", "笔试"), ("assessment", "测评"), ("ai_interview", "AI 面试")]
    private static let rounds = ["一面", "二面", "三面"]
    private static let modes: [(id: String, name: String)] = [("video", "视频"), ("onsite", "现场"), ("phone", "电话")]

    @State private var kind: Kind = .interview
    @State private var busy = false
    @State private var error: String?
    @State private var ids = (stage: UUID().uuidString.lowercased(), session: UUID().uuidString.lowercased(), terminate: UUID().uuidString.lowercased())
    @State private var savedStage: JSONValue?
    @State private var savedNotes: JSONValue?
    @State private var prepared = false

    // 笔试 / 测评
    @State private var writtenType = "written_test"
    @State private var windowed = true
    @State private var openAt: Date?
    @State private var deadline: Date?
    @State private var planAt: Date?
    @State private var planMinutes = "60"
    // 面试
    @State private var interviewType = "interview"
    @State private var round = "1"
    @State private var customName = ""
    @State private var mode = "video"
    // 面试与笔试共用
    @State private var startAt: Date?
    @State private var minutes = "60"
    @State private var undecided = false
    @State private var link = ""
    @State private var prepNote = ""
    // 口头和正式 Offer 各一份，换标题时已经填的不丢；正式的带入口头已填的内容
    @State private var oral = OfferForm()
    @State private var formal = OfferForm()
    // 未通过 / 主动结束
    @State private var noticeOn: Date? = Date()
    @State private var note = ""

    private var currentStageType: String { application["current_stage"]?.text("stage_type").nonEmptyValue ?? application.text("current_stage_type") }
    private var currentLabel: String { application["current_stage"]?.text("stage_label").nonEmptyValue ?? application.text("current_stage_label") }
    private var taken: [(round: Int?, label: String)] { Self.taken(application) }
    private var nextRound: Int { Self.nextRound(application) }
    private static func taken(_ application: JSONValue) -> [(round: Int?, label: String)] {
        var seen = Set<String>()
        return ((application["stages"]?.items ?? []) + [application["current_stage"] ?? .null]).compactMap { stage in
            guard stage.text("stage_type") == "interview", seen.insert(stage.text("id")).inserted else { return nil }
            return (stage["interview_round_no"]?.numberValue.map { Int($0) }, stage.text("stage_label").trimmingCharacters(in: .whitespaces).lowercased())
        }
    }
    private static func nextRound(_ application: JSONValue) -> Int {
        let type = application["current_stage"]?.text("stage_type").nonEmptyValue ?? application.text("current_stage_type")
        return max(0, taken(application).compactMap(\.round).max() ?? 0, type == "interview" ? application["current_round_no"]?.integer ?? 0 : 0) + 1
    }
    /// 口头 Offer 之后只等正式 Offer；有了正式 Offer，自己不去由详情页的「婉拒」处理。
    private var nextKinds: [Kind] { fromSchedule ? [.written, .interview] : currentStageType == "oc" ? [.offer] : [.written, .interview, .oc, .offer] }
    private var endKinds: [Kind] { fromSchedule ? [] : OfferForm.isFresh(application) ? [.rejected, .withdraw] : [.rejected] }
    /// 只有还在筛选时下一步先选笔试；旧记录的笔试、测评也归在筛选类型下，按看板分栏的结果认。
    private var suggested: Kind { currentStageType == "oc" ? .offer : CareerApplication(application).stage == "screening" ? .written : .interview }
    /// 自定义名称能看出轮次（如「第 4 面」）时以名称为准。
    private var roundNo: Int { round == "custom" ? Self.inferRound(customName) ?? nextRound : Int(round) ?? nextRound }
    private var interviewLabel: String {
        interviewType == "hr" ? "HR 面" : round == "custom" ? customName.trimmingCharacters(in: .whitespaces) : Self.rounds[max(0, min(2, (Int(round) ?? 1) - 1))]
    }
    private var nameTaken: Bool {
        kind == .interview && savedStage == nil && interviewType == "interview" && taken.contains { $0.round == roundNo || $0.label == interviewLabel.lowercased() }
    }
    private var writtenName: String { Self.writtenLabels.first { $0.0 == writtenType }?.1 ?? "笔试" }
    private var waitable: Bool { kind == .written || kind == .interview }
    private var onsite: Bool { mode == "onsite" }

    var body: some View {
        FlowDialog(art: art, grid: kind == .oc || kind == .offer, note: noteText, noteLimit: kind == .oc || kind == .offer ? 500 : 2000,
                   problem: error ?? (nameTaken ? "这一轮已经加过了" : nil), busy: busy) {
            if fromSchedule { picker } else { FlowJobLine(application: application, api: api) }
        } title: { title } fields: { fields.disabled(busy) } foot: {
            if waitable && !fromSchedule {
                Toggle(isOn: $undecided) { Text("时间还没定").font(V3.sans(13)).foregroundStyle(V3.sub) }
                    .toggleStyle(.switch).controlSize(.mini).tint(V3.txt).disabled(busy)
            }
            FlowFootButtons(label: submitLabel, busy: busy, disabled: !picked || nameTaken,
                            // 已经存了一部分再取消：关掉的同时把页面刷新到最新
                            close: { if savedStage == nil && savedNotes == nil { close() } else { completed(nil) } }) { Task { await save() } }
        }
        .onAppear(perform: prepare)
    }

    private var art: FlowArt {
        switch kind {
        case .written: .exam
        case .interview: .talk
        case .oc, .offer: .offer
        case .rejected, .withdraw: .end
        }
    }
    private var noteText: Binding<String> {
        switch kind {
        case .written, .interview: $prepNote
        case .oc: $oral.note
        case .offer: $formal.note
        case .rejected, .withdraw: $note
        }
    }
    private var submitLabel: String {
        switch kind {
        case .written: "添加" + writtenName
        case .interview: "添加" + (picked ? interviewLabel.nonEmptyValue ?? "面试" : "面试")
        case .oc: "添加口头 Offer"
        case .offer: "添加正式 Offer"
        case .rejected: "确认未通过"
        case .withdraw: "确认结束"
        }
    }

    // MARK: 选择投递

    private var picker: some View {
        Button { picking.toggle() } label: {
            HStack(spacing: 8) {
                if picked { FlowJobLine(application: application, api: api) } else {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(V3.fnt2, style: StrokeStyle(lineWidth: 1, dash: [3, 2])).frame(width: 28, height: 28)
                        Text("选择投递").font(V3.sans(14)).foregroundStyle(V3.fnt)
                    }
                }
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(V3.fnt)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(savedStage != nil || busy).accessibilityLabel("选择投递")
        .popover(isPresented: $picking, arrowEdge: .bottom) {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(applicationOptions ?? [], id: \.self) { option in
                        HoverRegion { hovering in
                            Button { picking = false; pick(option) } label: {
                                HStack(spacing: 12) {
                                    Text([option.text("company_name_snapshot"), option.text("job_title_snapshot")].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.tail)
                                    Spacer(minLength: 0)
                                    Text(Self.hint(option)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).fixedSize()
                                }
                                .padding(.horizontal, 10).frame(height: 34)
                                .background(option.text("id") == pickedID ? V3.field : hovering ? V3.page : .clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(option.text("id") == pickedID ? .isSelected : [])
                        }
                    }
                }.padding(8)
            }.frame(width: 420, height: min(320, CGFloat(applicationOptions?.count ?? 0) * 36 + 14))
        }
    }

    /// 「二面 · 等待安排 · 3 天前更新」。
    private static func hint(_ option: JSONValue) -> String {
        let state = ["awaiting_schedule": "等待安排", "scheduled": "已安排", "awaiting_result": "等待结果", "negotiating": "沟通中"][option.text("stage_state")]
        let updated = CareerApplication.date(option.text("updated_at")).map { date -> String in
            let days = CareerFormat.days(from: date, to: Date())
            return days <= 0 ? "今天更新" : days == 1 ? "昨天更新" : days < 7 ? "\(days) 天前更新" : Beijing.text(date, "MM-dd", locale: Beijing.posix) + " 更新"
        }
        return [option.text("current_stage_label").nonEmptyValue, state, updated].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: 标题

    @ViewBuilder private var title: some View {
        let groups = savedStage == nil ? self.groups : nil
        switch kind {
        case .written: FlowTitle(lead: "添加", mark: writtenName, groups: groups)
        case .interview:
            FlowTitle(lead: "添加", mark: picked ? interviewLabel.nonEmptyValue ?? "面试" : "面试",
                      name: picked && savedStage == nil && interviewType == "interview" && round == "custom" ? $customName : nil, groups: groups)
        case .oc: FlowTitle(lead: "添加", mark: "口头 Offer", groups: groups)
        case .offer: FlowTitle(lead: "添加", mark: "正式 Offer", groups: groups)
        case .rejected: FlowTitle(lead: currentLabel, mark: "未通过", groups: groups)
        case .withdraw: FlowTitle(mark: "主动结束", groups: groups)
        }
    }

    /// 面试写下一轮的名称；看板拖到更后面的一轮时，那一轮也列出来。
    private var groups: [FlowStageGroup] {
        let next = nextKinds
        var result: [FlowStageGroup] = []
        if next.contains(.interview) {
            let selected = kind == .interview ? (interviewType == "hr" ? "hr" : round) : ""
            let open = Set([nextRound, Int(round) ?? 0]).filter { number in
                (1...3).contains(number) && !taken.contains { $0.round == number || $0.label == Self.rounds[number - 1] }
            }.sorted()
            result.append(FlowStageGroup(label: "面试", items: open.map { number in
                .init(id: "round-\(number)", label: Self.rounds[number - 1], checked: selected == String(number)) { pickRound(String(number)) }
            } + [.init(id: "hr", label: "HR 面", checked: selected == "hr") { pickRound("hr") },
                 .init(id: "custom", label: "其他面试", checked: selected == "custom") { pickRound("custom") }]))
        }
        if next.contains(.written) {
            result.append(FlowStageGroup(label: "笔试和测评", items: Self.writtenLabels.map { item in
                .init(id: item.0, label: item.1, checked: kind == .written && writtenType == item.0) { choose(.written); writtenType = item.0 }
            }))
        }
        let offers = next.filter { $0 == .oc || $0 == .offer }
        if !offers.isEmpty {
            result.append(FlowStageGroup(label: "Offer", items: offers.map { item in
                .init(id: item.rawValue, label: item == .oc ? "口头 Offer" : "正式 Offer", checked: kind == item) { choose(item) }
            }))
        }
        if !endKinds.isEmpty {
            result.append(FlowStageGroup(label: "结束", items: endKinds.map { item in
                .init(id: item.rawValue, label: item == .rejected ? "\(currentLabel)未通过" : "主动结束", checked: kind == item) { choose(item) }
            }))
        }
        return result
    }

    // MARK: 字段

    @ViewBuilder private var fields: some View {
        switch kind {
        case .written:
            FlowPopField(label: "时间", value: undecided ? "待安排" : windowed ? deadline.map { FlowText.span(openAt ?? Date(), $0) } : startAt.map(FlowText.time),
                         placeholder: windowed ? "选择日期" : "选择时间") { _ in
                CareerTimePop(join: $windowed, slots: windowed
                              ? [CareerTimeSlot(key: "open", label: "开始", value: $openAt, placeholder: "今天"),
                                 CareerTimeSlot(key: "deadline", label: "截止", value: $deadline, clearable: true)]
                              : [CareerTimeSlot(key: "start", label: "开始", value: $startAt)],
                              duration: windowed ? nil : ("时长", $minutes))
            }.disabled(undecided)
            if windowed {
                FlowPopField(label: "作答计划", value: undecided ? nil : planAt.map(FlowText.time)) { _ in
                    CareerTimePop(slots: [CareerTimeSlot(key: "plan", label: "开始", value: $planAt, clearable: true)], duration: ("用时", $planMinutes))
                }.disabled(undecided)
            } else { FlowDurationField(minutes: $minutes).disabled(undecided) }
            FlowTextField(label: "\(writtenName)链接", text: $link, placeholder: "粘贴链接", limit: 2048)
        case .interview:
            FlowPopField(label: "时间", value: undecided ? "待安排" : startAt.map(FlowText.time), placeholder: "选择时间") { _ in
                CareerTimePop(slots: [CareerTimeSlot(key: "start", label: "开始", value: $startAt)], duration: ("时长", $minutes))
            }.disabled(undecided)
            FlowDurationField(minutes: $minutes).disabled(undecided)
            FlowSelectField(label: "方式", value: Self.modes.first { $0.id == mode }?.name, options: Self.modes, selected: mode) { mode = $0 }
            FlowTextField(label: onsite ? "面试地点" : "会议链接", text: $link, placeholder: onsite ? "例如：北京市海淀区示例大厦" : "粘贴腾讯会议 / 飞书 / Zoom 链接", limit: onsite ? 500 : 2048)
        case .oc: OfferFields(kind: .oral, form: $oral, internship: OfferForm.isInternship(application), spokenPay: OfferForm.spokenPay(application))
        case .offer: OfferFields(kind: .formal, form: $formal, internship: OfferForm.isInternship(application))
        case .rejected: FlowDateField(label: "收到通知", value: $noticeOn)
        case .withdraw: EmptyView()
        }
    }

    static func inferRound(_ label: String) -> Int? {
        let text = label.trimmingCharacters(in: .whitespaces)
        if let range = text.range(of: "\\d+(?=\\s*(轮|面))", options: .regularExpression), let value = Int(text[range]), value > 0 { return value }
        let numerals: [Character: Int] = ["一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let body = text.hasPrefix("第") ? text.dropFirst().trimmingCharacters(in: .whitespaces) : text
        guard let first = body.first, let value = numerals[first], body.dropFirst().first.map({ $0 == "面" || $0 == "轮" }) == true else { return nil }
        return value
    }

    // MARK: 状态

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        let preset = initialInterviewLabel.trimmingCharacters(in: .whitespaces)
        kind = initialKind ?? suggested
        if fromSchedule && kind != .written { kind = .interview }
        if !nextKinds.contains(kind) && !endKinds.contains(kind) { kind = suggested }
        if fromSchedule {
            windowed = initialStart == nil
            openAt = initialEnd != nil ? initialStart : nil
            deadline = initialEnd
            startAt = initialStart
            if let initialStart, let initialEnd, initialEnd > initialStart { minutes = String(Int((initialEnd.timeIntervalSince(initialStart) / 60).rounded())) }
        }
        writtenType = Self.writtenLabels.contains { $0.0 == initialWrittenType } ? initialWrittenType : "written_test"
        let presetRound = (Self.rounds.firstIndex(of: preset) ?? -1) + 1
        interviewType = preset == "HR 面" ? "hr" : "interview"
        round = presetRound > 0 ? String(presetRound) : !preset.isEmpty && preset != "HR 面" ? "custom" : nextRound <= 3 ? String(nextRound) : "custom"
        customName = !preset.isEmpty && presetRound == 0 && preset != "HR 面" ? preset : "第 \(nextRound) 面"
        oral = OfferForm(oral: application); formal = OfferForm(formal: application)
    }

    private func choose(_ item: Kind) { kind = item; undecided = false; error = nil }
    private func pickRound(_ value: String) {
        choose(.interview)
        interviewType = value == "hr" ? "hr" : "interview"
        if value != "hr" { round = value }
    }

    /// 换投递：轮次按新的投递重排，并换请求号，避免把上一个岗位的重试合到这个岗位上。
    private func pick(_ option: JSONValue) {
        guard option.text("id") != pickedID else { return }
        pickedID = option.text("id")
        ids.stage = UUID().uuidString.lowercased(); ids.session = UUID().uuidString.lowercased()
        let next = Self.nextRound(option)
        round = next <= 3 ? String(next) : "custom"
        customName = "第 \(next) 面"
        error = nil
    }

    // MARK: 保存

    private func lock(_ value: JSONValue?) -> JSONValue { .number(Double(value?["lock_version"]?.integer ?? application["lock_version"]?.integer ?? 0)) }
    private func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
    private func trimmed(_ text: String) -> JSONValue { text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue.map(JSONValue.string) ?? .null }
    private var appID: String { application.text("id") }

    private func addStage(_ fields: [String: JSONValue]) async throws -> JSONValue {
        if let savedStage { return savedStage }
        var body = fields
        body["client_request_id"] = .string(ids.stage)
        body["base_lock_version"] = lock(nil)
        let result = try await api.careerRequest(path: "/api/job-applications/\(appID)/stages", method: "POST", query: [:], body: .object(body))
        let stage = result["application"] ?? .null
        savedStage = stage
        return stage
    }

    private func schedule(_ stage: JSONValue, type: String, roundNo: Int?, label: String, start: Date, end: Date, kind scheduleKind: String, mode: String) async throws -> JSONValue {
        let place = link.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: JSONValue] = [
            "client_request_id": .string(ids.session), "application_stage_id": stage["current_stage"]?["id"] ?? .null,
            "stage_type": .string(type), "round_no": roundNo.map { .number(Double($0)) } ?? .null, "stage_label": .string(label),
            "start_at": .string(iso(start)), "end_at": .string(iso(end)), "schedule_kind": .string(scheduleKind), "timezone": .string(Beijing.identifier),
            "mode": .string(mode), "meeting_url": mode == "onsite" || place.isEmpty ? .null : .string(place), "location": mode == "onsite" && !place.isEmpty ? .string(place) : .null,
            "preparation_note": trimmed(prepNote),
        ]
        return try await api.careerRequest(path: "/api/job-applications/\(appID)/interview-sessions", method: "POST", query: [:], body: .object(body))
    }

    private func save() async {
        guard !busy, picked else { return }
        error = nil; busy = true; defer { busy = false }
        do {
            switch kind {
            case .written: try await saveWritten()
            case .interview: try await saveInterview()
            case .oc: try await saveOral()
            case .offer: try await saveFormal()
            case .rejected, .withdraw: try await saveEnd()
            }
        } catch {
            if case APIError.server(let status, _) = error, [400, 409, 422].contains(status), savedStage == nil {
                ids.stage = UUID().uuidString.lowercased()
            }
            self.error = CareerErrors.message(error)
        }
    }

    private func saveWritten() async throws {
        let duration = Int(minutes) ?? 0
        if !undecided {
            if windowed && deadline == nil { error = "请选择截止时间。"; return }
            if windowed, let deadline, deadline <= (openAt ?? Date()) { error = "截止时间必须晚于可开始作答时间。"; return }
            if !windowed && startAt == nil { error = "请选择开始时间。"; return }
            if !windowed && duration <= 0 { error = "持续时长必须大于 0 分钟。"; return }
            if windowed, let planAt, let deadline, planAt < (openAt ?? .distantPast) || planAt.addingTimeInterval(Double(Int(planMinutes) ?? 0) * 60) > deadline {
                error = "作答计划必须完整落在官方作答时段内。"; return
            }
        }
        let stage = try await addStage(["stage_type": .string(writtenType)])
        if undecided { completed(nil); return }
        do {
            let start = windowed ? openAt ?? Date() : startAt!
            let created = try await schedule(stage, type: "other", roundNo: nil, label: stage["current_stage"]?.text("stage_label").nonEmptyValue ?? writtenName, start: start,
                                             end: windowed ? deadline! : start.addingTimeInterval(Double(duration) * 60), kind: windowed ? "open_window" : "fixed_slot", mode: "video")
            if windowed, let planAt, let session = created["session"] {
                do {
                    _ = try await api.careerRequest(path: "/api/interview-sessions/\(session.text("id"))/answer-plan", method: "PUT", query: [:],
                                                    body: .object(["answer_plan_start_at": .string(iso(planAt)), "answer_plan_end_at": .string(iso(planAt.addingTimeInterval(Double(Int(planMinutes) ?? 60) * 60))),
                                                                   "base_lock_version": session["lock_version"] ?? .number(1)]))
                } catch {
                    completed(ScheduleOverlap.message(error).map { "阶段与排期已保存，作答计划没有保存：\($0)" } ?? "阶段与排期已保存，但作答计划保存失败，可在安排详情中重试。")
                    return
                }
            }
        } catch { completed(scheduleFailedNotice(error)); return }
        completed(nil)
    }

    private func saveInterview() async throws {
        let duration = Int(minutes) ?? 0
        if interviewType == "interview" && interviewLabel.isEmpty { error = "请填写面试名称。"; return }
        if nameTaken { error = "这一轮已经加过了。"; return }
        if !undecided && startAt == nil { error = "请选择开始时间。"; return }
        if !undecided && duration <= 0 { error = "持续时长必须大于 0 分钟。"; return }
        let stage = try await addStage(interviewType == "hr" ? ["stage_type": .string("hr")]
                                       : ["stage_type": .string("interview"), "stage_label": .string(interviewLabel), "interview_round_no": .number(Double(roundNo))])
        if undecided { completed(nil); return }
        do {
            _ = try await schedule(stage, type: interviewType, roundNo: interviewType == "interview" ? roundNo : nil,
                                   label: interviewType == "hr" ? stage["current_stage"]?.text("stage_label").nonEmptyValue ?? "HR 面" : interviewLabel,
                                   start: startAt!, end: startAt!.addingTimeInterval(Double(duration) * 60), kind: "fixed_slot", mode: mode)
        } catch { completed(scheduleFailedNotice(error)); return }
        completed(nil)
    }

    /// 阶段已经加上、只是时间撞了别的安排时，说清楚撞上了哪一场，再让用户从「安排时间」换个时间（Web `scheduleFailedNotice`）。
    private func scheduleFailedNotice(_ error: Error) -> String {
        ScheduleOverlap.message(error).map { "阶段已添加，时间还没排上：\($0)" } ?? "阶段已添加，但排期保存失败，可从安排时间入口重试"
    }

    private func saveOral() async throws {
        if let problem = oral.problem { error = problem; return }
        _ = try await addStage(["stage_type": .string("oc")].merging(oral.oralFields(application)) { $1 })
        completed(nil)
    }

    private func saveFormal() async throws {
        if let problem = formal.problem { error = problem; return }
        let again = savedStage != nil
        let stage = try await addStage(["stage_type": .string("offer")])
        do {
            // 再点一次时版本可能已经变了（上次其实存上了，或在别处改过），先读最新的
            let latest = again ? try await api.careerRequest(path: "/api/job-applications/\(appID)", method: "GET", query: [:], body: nil)["application"] : stage
            var body = formal.formalFields()
            body["base_lock_version"] = lock(latest)
            _ = try await api.careerRequest(path: "/api/job-applications/\(appID)/offer", method: "POST", query: [:], body: .object(body))
        } catch {
            // 阶段已经加上：弹窗留着，填的内容不丢，再点一次只保存内容
            self.error = "正式 Offer 已添加，填写的内容没有保存：\(CareerErrors.message(error))"; return
        }
        completed(nil)
    }

    private func saveEnd() async throws {
        // 备注和收到通知的日期写进这条投递的备注，再结束；结束的那天就是今天，只有补记以前收到的通知才另写日期
        var version = lock(savedNotes)
        let earlier = kind == .rejected ? noticeOn.flatMap { Beijing.calendar.isDate($0, inSameDayAs: Date()) ? nil : OfferForm.day($0).stringValue } : nil
        let extra = note.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue
        if savedNotes == nil && (extra != nil || earlier != nil) {
            let line = [kind == .rejected ? "未通过" : "主动结束", earlier.map { "\($0) 收到通知" }, extra].compactMap { $0 }.joined(separator: " · ")
            let notes = [application.text("notes").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue, line].compactMap { $0 }.joined(separator: "\n")
            let result = try await api.careerRequest(path: "/api/job-applications/\(appID)", method: "PUT", query: [:], body: .object(["notes": .string(notes), "base_lock_version": lock(nil)]))
            savedNotes = result["application"]
            version = lock(savedNotes)
        }
        _ = try await api.careerRequest(path: "/api/job-applications/\(appID)/terminate", method: "POST", query: [:], body: .object([
            "client_request_id": .string(ids.terminate), "reason": .string(kind == .rejected ? "company_rejected" : "user_withdrew"), "base_lock_version": version,
        ]))
        completed(nil)
    }
}
