import Foundation

/// 投递详情（Figma 07 页，Web `progress/applicationScene.ts`）：只算这条投递现在处于哪个状态、标题和按钮写什么、题单放哪几栏。
/// 取数见 `CareerSheetData`，画图在 App 的 `CareerHills` / `CareerSheetInk`，版面在 `CareerSheetColumns` 和 `CareerApplicationDetailView`。
public struct CareerScene: Sendable {
    public enum Action: String, Sendable {
        case recordApplied, openSource, schedule, enter, openPlace, copyPlace, mock, complete
        case importRecord, retryTranscription, generateReview, openReview, openRecord, editRecord
        case addWritten, openWritten, judgeWritten, openWrittenReview, openBank, acceptOffer, declineOffer, editOffer, backToNow
    }
    public struct Button: Sendable, Equatable, Identifiable {
        public let action: Action
        public let label: String
        public let dark: Bool
        public var disabled = false
        public var id: Action { action }
        init(_ action: Action, _ label: String, dark: Bool = true, disabled: Bool = false) { self.action = action; self.label = label; self.dark = dark; self.disabled = disabled }
    }
    /// 刚导入的记录还在这台电脑上传，或后台正在拆题。
    public enum ImportStep: Sendable { case uploading, structuring }
    /// 面试结束后，这一轮的记录和复盘走到哪一步。
    public enum Phase: Sendable, Equatable {
        case none, importing(ImportStep), transcribing, transcriptionFailed, ready
        case reviewing, reviewed, answersShort, noQuestions, reviewFailed
    }
    public enum Kind: String, Sendable {
        case pending, screening, unscheduled, assessment, written, writtenDone, assessmentDone
        case interview, interviewDay, interviewDone, oral, offer, accepted, ended
        case pastApply, pastRound, pastOral
        var past: Bool { self == .pastApply || self == .pastRound || self == .pastOral }
    }
    /// climb：爬到这座山的几分之几；summit：已经登顶（正式 Offer）；down：投递已结束。
    public enum Pose: Sendable, Hashable { case climb(Double), summit, down }

    public let kind: Kind
    /// 标题分三段，中间那段下面画线。
    public let lead, mark, tail: String
    public let meta: [String]
    public let buttons: [Button]
    public let pose: Pose
    public let phase: Phase?
    public var title: String { lead + mark + tail }

    // MARK: 名称和岗位信息

    /// 山下面和标题里的阶段名；自定义的长名称只留前五个字。
    public static func name(_ station: CareerStation) -> String {
        if station.kind == .oc { return "口头 Offer" }
        if station.kind == .offer { return "正式 Offer" }
        return station.short.count > 6 ? station.short.prefix(5) + "…" : station.short
    }
    /// 按钮和栏目标题放得下「二面」这样的短名时才带上名称。
    public static func isShort(_ station: CareerStation) -> Bool { station.short.count <= 4 }
    static func isAssessment(_ station: CareerStation) -> Bool { station.stage?.text("stage_type") == "assessment" }

    public static func jobCity(_ app: JSONValue) -> String? { app["job_snapshot"]?.text("work_city").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue }

    /// 薪资范围：有原文照原文写，只有区间时拼成 25–40K 或 25000–40000 元。
    public static func jobSalary(_ app: JSONValue) -> String? {
        let job = app["job_snapshot"] ?? .null
        if let text = job.text("salary_text").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue { return text }
        let range = ["salary_min", "salary_max"].compactMap { Double(job.display($0)) }
        guard !range.isEmpty else { return nil }
        if job.text("salary_period") == "month", range.allSatisfy({ $0 >= 1000 && $0.truncatingRemainder(dividingBy: 1000) == 0 }) {
            return range.map { OfferPrefill.plain($0 / 1000) }.joined(separator: "–") + "K"
        }
        return range.map(OfferPrefill.plain).joined(separator: "–") + " 元"
    }

    static func date(_ raw: String) -> Date? { CareerApplication.date(raw) }

    // MARK: 山下的阶段

    public struct Stop: Sendable, Equatable, Identifiable {
        public let id, label: String
        public let date: String?
    }

    /// 站在山下的哪一天：有场次用场次时间，待投递、当前筛选和待安排不写。
    static func stationDate(_ station: CareerStation, deck: CareerDeck) -> String? {
        if station.kind == .apply { return deck.pending ? nil : SpokenTime.dateText(station.start) }
        if station.kind == .screening { return station.end.map { SpokenTime.dateText($0) } }
        if let session = CareerRound.live(station.session) {
            return date(session.text(session.text("schedule_kind") == "open_window" ? "end_at" : "start_at")).map { SpokenTime.dateText($0) }
        }
        if station.current && (station.kind == .written || station.kind == .interview) { return nil }
        return SpokenTime.dateText(station.start)
    }
    public static func stops(_ deck: CareerDeck) -> [Stop] { deck.stations.map { Stop(id: $0.id, label: name($0), date: stationDate($0, deck: deck)) } }

    // MARK: 这一轮的记录

    static func phase(_ session: JSONValue, detail: JSONValue?, importing: ImportStep?) -> Phase {
        if let importing { return .importing(importing) }
        let status = session.text("review_status")
        if status == "generating" { return .reviewing }
        let record = CareerRound.recordState(session, detail)
        var ready = false
        if case .ready = record { ready = true }
        if status == "failed" {
            if session.text("review_error") == "INTERVIEW_REVIEW_ANSWERS_TOO_SHORT" { return .answersShort }
            if session.text("review_error") == "INTERVIEW_REVIEW_NO_QUESTIONS" { return .noQuestions }
            if ready { return .reviewFailed }
        } else if CareerDeck.hasReview(session) { return .reviewed }
        switch record {
        case .ready: return .ready
        case .transcribing: return .transcribing
        case .failed: return .transcriptionFailed
        case .none: return .none
        }
    }

    static func recordButtons(_ phase: Phase, _ station: CareerStation) -> [Button] {
        let name = isShort(station) ? station.short : ""
        let replace = Button(.importRecord, "更换面试记录", dark: false), see = Button(.openRecord, "查看面试记录", dark: false)
        switch phase {
        case .none: return [Button(.importRecord, "导入录音")]
        case .ready: return [Button(.generateReview, "生成\(name)复盘"), see]
        case .reviewed: return [Button(.openReview, "查看\(name)复盘")]
        case .transcriptionFailed: return [Button(.retryTranscription, "重新转写"), replace]
        case .answersShort: return [Button(.editRecord, "补充回答"), replace]
        case .noQuestions: return [Button(.editRecord, "整理面试记录"), replace]
        case .reviewFailed: return [Button(.generateReview, "重新复盘"), see]
        case .importing, .transcribing, .reviewing: return []
        }
    }

    /// 笔试结束后：先记题，再判题，判完看复盘；补过题或改过作答时可以再判一次。`judgeOpen` 为假时不出现判题。
    static func writtenButtons(_ test: WrittenTest, judgeOpen: Bool) -> [Button] {
        func review(dark: Bool) -> Button { Button(.openWrittenReview, "查看笔试复盘", dark: dark) }
        let phase = test.phase
        if phase == .empty { return [Button(.addWritten, "记录笔试题")] }
        if phase == .judging { return [Button(.judgeWritten, "正在判题", disabled: true)] }
        if phase == .ready || (test.judged && !judgeOpen) { return [review(dark: true)] }
        if !judgeOpen { return [Button(.openWritten, "查看笔试题")] }
        let label = phase == .failed ? "重新判题" : phase == .changed ? "再次判题" : "发起判题"
        return [Button(.judgeWritten, label)] + (test.judged ? [review(dark: false)] : [])
    }

    // MARK: 状态

    static func isOver(_ session: JSONValue, now: Date) -> Bool {
        session.text("status") == "completed" || (date(session.text("end_at")).map { $0 <= now } ?? false)
    }

    static func modeText(_ session: JSONValue, written: Bool) -> String {
        if session.text("mode") == "onsite" { return session.text("location").nonEmptyValue ?? (written ? "现场作答" : "现场面试") }
        if written { return "在线作答" }
        return ["video": "视频面试", "phone": "电话面试"][session.text("mode")] ?? "线上面试"
    }

    static func sessionMeta(_ session: JSONValue, written: Bool) -> [String] {
        guard let start = date(session.text("start_at")), let end = date(session.text("end_at")) else { return [modeText(session, written: written)] }
        return [SpokenTime.range(start, end, openWindow: session.text("schedule_kind") == "open_window"), modeText(session, written: written)]
    }

    /// 这条投递现在的状态（没有在回看时）。
    static func currentPose(_ deck: CareerDeck, now: Date) -> Pose {
        if let ended = deck.ended { return ended.kind == .accepted ? .summit : .down }
        let station = deck.now
        switch station.kind {
        case .apply: return .climb(0.1)
        case .screening: return .climb(0.52)
        case .oc: return .climb(0.62)
        case .offer: return .summit
        case .written, .interview: break
        }
        guard let session = CareerRound.live(station.session) else { return .climb(deck.stageState == "awaiting_result" ? 0.79 : 0.5) }
        if isOver(session, now: now) { return .climb(0.79) }
        let start = date(session.text("start_at")) ?? now
        return .climb(station.kind == .interview && SpokenTime.dayDistance(start, now) <= 0 ? 0.72 : 0.5)
    }

    init(_ kind: Kind, _ title: (String, String, String), _ meta: [String?], _ buttons: [Button?] = [], pose: Pose, phase: Phase? = nil) {
        self.kind = kind; (lead, mark, tail) = title
        self.meta = meta.compactMap { $0?.nonEmptyValue }; self.buttons = buttons.compactMap { $0 }; self.pose = pose; self.phase = phase
    }

    /// `viewing`：正在回看过去的一站；`judgeOpen`：笔试判题已经开放。
    public static func build(application app: JSONValue, deck: CareerDeck, station: CareerStation, viewing: Bool, now: Date, detail: JSONValue?,
                             importing: ImportStep? = nil, judgeOpen: Bool = false) -> CareerScene {
        let pose = currentPose(deck, now: now)
        func make(_ kind: Kind, _ title: (String, String, String), _ meta: [String?], _ buttons: [Button?] = [], phase: Phase? = nil) -> CareerScene {
            CareerScene(kind, title, meta, buttons, pose: pose, phase: phase)
        }
        if viewing { return past(app, deck, station, detail: detail, importing: importing, judgeOpen: judgeOpen, pose: pose) }
        let resume = app.text("resume_title_snapshot").nonEmptyValue

        if let ended = deck.ended {
            let last = deck.stations[deck.stations.count - 1], lasted = "历时 \(deck.days) 天", at = SpokenTime.dateWithWeekday(ended.at)
            switch ended.kind {
            case .accepted:
                let start = CareerFormat.offerDate(app.text("offer_start_on"))
                return make(.accepted, ("", "已接受", " Offer"), [at + "接受", start.map { SpokenTime.dateText($0) + "入职" }])
            case .declined:
                let reason = OfferForm.declineReasons.first { $0.0 == app.text("offer_decline_reason") }?.1
                return make(.ended, ("", "已婉拒", " Offer"), [at + "婉拒", reason, lasted])
            case .rejected: return make(.ended, (last.kind == .apply ? "投递" : name(last), "未通过", ""), [at + "收到通知", lasted])
            case .withdrew, .other: return make(.ended, ("已", ended.kind == .withdrew ? "主动结束" : "结束", ""), [at + "结束", lasted])
            }
        }

        let name = name(station)
        switch station.kind {
        case .apply:
            let online = CareerRound.sourceURL(app) != nil
            return make(.pending, ("岗位已保存，", "等待投递", ""), [SpokenTime.dateText(date(app.text("created_at")) ?? station.start) + "保存", jobCity(app), jobSalary(app)],
                        [online ? Button(.openSource, "前往官网投递") : nil, Button(.recordApplied, "记录投递", dark: !online)])
        case .screening:
            return make(.screening, ("已投递，", "等待筛选", ""), [SpokenTime.dateText(date(app.text("applied_at")) ?? station.start) + "投递", CareerDeck.source(app), resume])
        case .oc:
            return make(.oral, ("已收到", "口头 Offer", ""), [SpokenTime.dateWithWeekday(date(app.text("oc_communicated_at")) ?? station.start)])
        case .offer:
            let received = SpokenTime.dateWithWeekday(CareerFormat.offerDate(app.text("offer_received_on")) ?? station.start) + "收到"
            if OfferForm.isFresh(app) { return make(.offer, ("已收到", "正式 Offer", ""), [received], [Button(.editOffer, "填写 Offer 内容")]) }
            let due = CareerFormat.offerDate(app.text("offer_reply_due_on"))
            let title: (String, String, String) = due.map { due in
                let left = SpokenTime.dayDistance(due, now)
                return left < 0 ? ("Offer，", "已过答复日期", "") : left == 0 ? ("Offer，", "今天", "答复") : ("Offer，", SpokenTime.dateText(due) + "前", "答复")
            } ?? ("Offer，", "等待答复", "")
            return make(.offer, title, [received, "正式 Offer"], [Button(.acceptOffer, "接受 Offer"), Button(.declineOffer, "婉拒", dark: false)])
        case .written, .interview: break
        }

        // 笔试、测评和面试
        let written = station.kind == .written, assessment = isAssessment(station)
        let comma = name + "，", finished = name + "已结束，"
        guard let session = CareerRound.live(station.session) else {
            let told = SpokenTime.dateWithWeekday(station.start) + "收到通知"
            if deck.stageState == "awaiting_result" {
                return make(!written ? .interviewDone : assessment ? .assessmentDone : .writtenDone, (finished, written ? "等待结果" : "等待通知", ""), [told], phase: written ? nil : Phase.none)
            }
            // 笔试和测评还没定时间时，题单就是笔试前、测评前的那一份
            return make(!written ? .unscheduled : assessment ? .assessment : .written, (comma, "时间待安排", ""), [told],
                        [Button(.schedule, isShort(station) ? "安排\(name)时间" : "安排时间")])
        }
        let meta = sessionMeta(session, written: written)
        if !isOver(session, now: now) {
            let start = date(session.text("start_at")) ?? now, end = date(session.text("end_at")) ?? now
            let place = CareerRound.placeOf(session), open = session.text("schedule_kind") == "open_window"
            let today = SpokenTime.dayDistance(start, now) <= 0, running = start <= now
            let due = SpokenTime.deadline(end, now: now) + "截止", when = running ? "正在进行" : SpokenTime.time(start, now: now)
            if written {
                let plan = open ? date(session.text("answer_plan_start_at")) : nil
                let enter: Button? = place.flatMap { place in
                    place.onsite ? Button(.openPlace, "查看地图") : running || today ? Button(.enter, assessment ? "进入测评" : "进入笔试") : nil
                }
                let done = running ? Button(.complete, assessment ? "我已完成测评" : "我已完成笔试", dark: false) : nil
                let copy = place.map { Button(.copyPlace, $0.onsite ? "复制地址" : assessment ? "复制测评链接" : "复制笔试链接", dark: false) }
                return make(assessment ? .assessment : .written, (comma, open ? due : when, ""),
                            meta + [plan.map { "计划 \(SpokenTime.dateText($0)) \(CareerDeckFormat.clock($0)) 作答" }], [enter, done ?? copy])
            }
            let mock = Button(.mock, isShort(station) ? "模拟\(name)" : "开始模拟")
            // AI 面试可以在一段时间内自己选时候做，做完要说一声才能添加下一步
            if open {
                return make(.interview, (comma, due, ""), meta, [
                    running && place?.onsite == false ? Button(.enter, "进入 AI 面试") : mock,
                    running ? Button(.complete, "我已完成 AI 面试", dark: false) : place.map { _ in Button(.copyPlace, "复制面试链接", dark: false) },
                ])
            }
            if today {
                let buttons: [Button?] = place.map { place in
                    place.onsite ? [Button(.openPlace, "查看地图"), Button(.copyPlace, "复制地址", dark: false)] : [Button(.enter, "进入会议"), Button(.copyPlace, "复制会议链接", dark: false)]
                } ?? [running ? nil : mock]
                return make(.interviewDay, (comma, when, ""), meta, buttons)
            }
            return make(.interview, (comma, when, ""), meta, [mock, place.map { Button(.copyPlace, $0.onsite ? "复制面试地点" : "复制会议链接", dark: false) }])
        }

        if written {
            if assessment { return make(.assessmentDone, (name + "已完成，", "等待结果", ""), meta) }
            return make(.writtenDone, (finished, "等待结果", ""), meta, writtenButtons(WrittenTest(session: session, detail: detail), judgeOpen: judgeOpen))
        }
        let phase = phase(session, detail: detail, importing: importing)
        let title: (String, String, String) = switch phase {
        case .reviewing: (finished, "正在复盘", "")
        case .transcribing: (finished, "正在转写", "")
        case .importing(let step): (finished, step == .uploading ? "正在上传" : "正在整理", "")
        case .transcriptionFailed: (name + "录音", "转写失败", "")
        case .answersShort, .noQuestions, .reviewFailed: (name + "复盘", "未生成", "")
        case .none, .ready, .reviewed: (finished, "等待通知", "")
        }
        return make(.interviewDone, title, meta, recordButtons(phase, station), phase: phase)
    }

    /// 回看过去的一站：标题写那一站的结果，按钮回到现在。
    private static func past(_ app: JSONValue, _ deck: CareerDeck, _ station: CareerStation, detail: JSONValue?, importing: ImportStep?, judgeOpen: Bool, pose: Pose) -> CareerScene {
        let now = deck.now, name = name(station)
        let back = Button(.backToNow, isShort(now) || now.kind == .oc || now.kind == .offer ? "返回\(Self.name(now))" : "返回当前阶段", dark: false)
        let title = (name + "，", station.result == "rejected" ? "未通过" : "已通过", ""), resume = app.text("resume_title_snapshot")
        func make(_ kind: Kind, _ title: (String, String, String), _ meta: [String?], _ buttons: [Button?], phase: Phase? = nil) -> CareerScene {
            CareerScene(kind, title, meta, buttons, pose: pose, phase: phase)
        }
        switch station.kind {
        case .apply: return make(.pastApply, ("", "已投递", ""), [SpokenTime.dateText(station.start), CareerDeck.source(app), resume], [back])
        case .screening: return make(.pastApply, title, [SpokenTime.dateWithWeekday(station.end ?? station.start), CareerDeck.source(app), resume], [back])
        case .oc, .offer:
            let at = station.kind == .oc ? date(app.text("oc_communicated_at")) : CareerFormat.offerDate(app.text("offer_received_on"))
            return make(.pastOral, ("已收到", name, ""), [SpokenTime.dateWithWeekday(at ?? station.start)], [back])
        case .written, .interview: break
        }
        guard let session = CareerRound.live(station.session) else { return make(.pastRound, title, [SpokenTime.dateWithWeekday(station.start)], [back]) }
        if station.kind == .written {
            // 题目和复盘从栏目里打开，按钮只留还没做完的那一步
            let act = isAssessment(station) ? nil : writtenButtons(WrittenTest(session: session, detail: detail), judgeOpen: judgeOpen).first { [.addWritten, .judgeWritten].contains($0.action) }
            return make(.pastRound, title, sessionMeta(session, written: true), [act, back])
        }
        let phase = phase(session, detail: detail, importing: importing)
        // 复盘过的一轮从栏目里进复盘，按钮只留「返回」
        let act = phase == .reviewed ? nil : recordButtons(phase, station).first(where: \.dark)
        return make(.pastRound, title, sessionMeta(session, written: false), [act, back], phase: phase)
    }

    /// 笔试还没到时间时，主按钮是看这家公司考过的题；已经有黑色按钮（进入笔试、查看地图）时不加。
    public func buttons(bank company: String?) -> [Button] {
        guard kind == .written, let company, !buttons.contains(where: \.dark) else { return buttons }
        return [Button(.openBank, company.count <= 8 ? "查看\(company)笔试题" : "查看公司笔试题")] + buttons
    }

    // MARK: 题单放哪几栏

    public enum Column: String, Sendable, CaseIterable {
        case resumes, resume, fit, stages, asked, requirements, missed, notes, weak, similar
        case companyExam, otherExams, skills
        case arrange, delivery, job, types, personality, ready, written, points, record, review
        case rounds, answered, files, offer, work, confirm, others
    }

    /// 首栏和旁边两栏：按先后取有内容的；都没有时用岗位描述和投递信息补齐（投递信息总有内容）。
    /// 已经放了岗位要求的原文时不再放岗位描述，首栏是原文时旁边放它的考点。
    private static func three(_ has: (Column) -> Bool, _ wide: [Column], _ side: [Column]) -> [Column] {
        let first = (wide + [.job]).first(where: has) ?? .delivery
        var rest: [Column] = []
        for key in side + (first == .requirements ? [.skills] : []) + [.job, .delivery] where key != first && !rest.contains(key) && has(key) { rest.append(key) }
        let quoted = ([first] + rest.prefix(2)).contains(.requirements)
        return [first] + (quoted ? rest.filter { $0 != .job } : rest).prefix(2)
    }

    /// `available`：哪几栏有内容可放。没有岗位描述时 `.job` 不在里面。
    public func columns(_ available: Set<Column>) -> [Column] {
        let has = { (key: Column) in key == .delivery || available.contains(key) }
        func pick(_ wide: [Column], _ side: [Column]) -> [Column] { Self.three(has, wide, side) }
        switch kind {
        case .pending: return pick([.resumes, .requirements], [.notes, .similar, .asked, .requirements, .weak])
        case .screening: return pick([.stages, .asked, .requirements], [.notes, .weak, .fit, .delivery])
        case .assessment: return [.types, .personality, .ready]
        case .assessmentDone: return pick([.asked, .requirements], [.notes, .weak, .fit, .arrange])
        // 先看这家公司考过的题，没有就看同方向其他公司的，再没有看岗位要求的技能
        case .written:
            let first = [Column.companyExam, .otherExams, .requirements].filter(has)
            return pick(first, first.first == .requirements ? [.arrange, .fit] : [.otherExams, .skills, .arrange, .fit])
        case .writtenDone: return pick([.written], [.notes, .points, .weak, .asked, .requirements, .arrange])
        case .unscheduled, .interview:
            let four: [Column] = [.missed, .weak, .notes, .asked]
            if four.allSatisfy(has) { return four }
            let wide = [Column.missed, .asked, .requirements].first(where: has)
            return pick(wide.map { [$0] } ?? [], wide == .requirements ? [.notes, .weak, .fit, .skills, .arrange] : [.notes, .weak, .arrange, .fit, .requirements])
        case .interviewDay: return pick([.missed, .asked, .requirements], [.notes, .arrange, .weak, .fit])
        case .interviewDone: return pick([.review, .record], [.notes, .weak, .asked, .requirements, .arrange])
        case .oral: return pick([.offer], [.work, .confirm, .others, .delivery])
        case .offer, .accepted, .pastOral: return pick([.offer], [.work, .others, .delivery])
        case .pastApply: return pick([.resume], [.job, .delivery])
        case .pastRound: return pick([.review, .record, .written], [.points, .answered, .files, .arrange])
        case .ended: return pick([.rounds, .asked, .requirements], [.similar, .weak])
        }
    }

    // MARK: 从哪一轮的面经和常考里取

    public static func isHR(_ station: CareerStation) -> Bool { station.stage?.text("stage_type") == "hr" || station.short.uppercased().contains("HR") }

    /// 第几轮面试；自定义轮次没有轮次号，按它是第几场面试算。
    public static func roundNumber(_ deck: CareerDeck, _ station: CareerStation) -> Int {
        if let recorded = station.stage?["interview_round_no"]?.numberValue, recorded > 0 { return Int(recorded) }
        return max(1, deck.stations.filter { $0.kind == .interview && $0.stage?.text("stage_type") != "ai_interview" && $0.index <= station.index }.count)
    }

    /// 面试结束后看下一轮，没有下一轮时为空。
    public func studyRound(_ deck: CareerDeck) -> StudyRound? {
        if [.oral, .offer, .accepted].contains(kind) || kind.past { return nil }
        let current = deck.now
        if current.kind != .interview { return .early }
        let hr = Self.isHR(current), round = Self.roundNumber(deck, current)
        if kind == .interviewDone { return hr ? nil : round >= 2 ? .late : .early }
        return hr ? .hr : round >= 3 ? .late : .early
    }
}

extension CareerDeck {
    /// 现在所在的一站；已经结束时是最后一站。
    public var now: CareerStation { current ?? stations[stations.count - 1] }
}
