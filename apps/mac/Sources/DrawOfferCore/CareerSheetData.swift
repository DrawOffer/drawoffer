import Foundation

/// 投递详情题单的数据（Web `progress/sheetData.ts`、`SheetColumns.tsx`）：当前状态要读哪几份、哪几栏有内容可放、简单的几栏列什么。
public struct CareerSheetNeeds: Equatable, Hashable, Sendable {
    public enum Resumes: Sendable { case choices, sent }
    public let round: StudyRound?
    public let weak, similar, written: Bool
    public let resumes: Resumes?

    public init(_ scene: CareerScene, round: StudyRound?) {
        let kind = scene.kind, quiet = [.assessment, .oral, .accepted].contains(kind) || kind.past
        self.round = quiet ? nil : round
        // 笔试前看公司考过的题，不列用户自己的薄弱考点
        weak = !quiet && kind != .offer && kind != .written
        written = kind == .written
        similar = kind == .pending || kind == .ended
        resumes = kind == .pending ? .choices : quiet && kind != .pastApply || kind == .offer || kind == .ended ? nil : .sent
    }
}

public struct CareerSheetData: Equatable, Sendable {
    public struct Weak: Equatable, Sendable, Identifiable {
        public let topic: MemorySummary.Topic
        public let unmastered: Bool
        /// 真实面试和模拟面试一共问过几次。
        public let asked: Int
        public var id: String { topic.ref }
    }
    public struct Fit: Equatable, Sendable, Identifiable {
        public let id, title: String
        public let match: JobMatch?
        public init(id: String, title: String, match: JobMatch?) { self.id = id; self.title = title; self.match = match }
        public var score: String? { match?.score.map { "匹配度 \($0)" } }
    }
    public var study: StudySheet?
    public var written: WrittenSheet?
    public var weak: [Weak] = []
    public var similar: [PoolJob] = []
    /// nil 是没读到，不能当成「还没有简历」。
    public var resumes: [Fit]?
    public init() {}

    // MARK: 读取

    /// 每一份只在当前状态用得到时才读；读不到或超过 3 秒按没有处理，不留半张空纸。
    public static func load(_ needs: CareerSheetNeeds, application app: JSONValue, api: any APIClient) async -> CareerSheetData {
        let id = app.display("id"), job = app.display("job_description_id").nonEmptyValue
        async let study: StudySheet? = needs.round == nil ? nil : timed(3) { try await api.send(StudySheetAPI.study(id, round: needs.round!)) }
        async let written: WrittenSheet? = needs.written ? timed(3) { try await api.send(StudySheetAPI.written(id)) } : nil
        async let weak: [Weak]? = needs.weak ? timed(3) { try await loadWeak(id, api: api) } : nil
        async let similar: [PoolJob]? = needs.similar && job != nil ? timed(3) {
            guard let pool = try await api.send(StudySheetAPI.poolJobID(of: job!)) else { return [] }
            return try await api.send(JobPoolAPI.similar(pool, limit: 3)).items
        } : nil
        async let resumes: [Fit]? = needs.resumes == nil ? nil : timed(3) {
            needs.resumes == .choices ? try await loadChoices(app, job: job, api: api) : try await loadSent(app, job: job, api: api)
        }
        var data = CareerSheetData()
        data.study = await study; data.written = await written; data.weak = await weak ?? []; data.similar = await similar ?? []; data.resumes = await resumes
        return data
    }

    static func timed<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { try? await work() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    private static func loadWeak(_ id: String, api: any APIClient) async throws -> [Weak] {
        async let topics = api.send(StudySheetAPI.weakTopics(id))
        async let atlas = api.send(StudySheetAPI.atlas())
        return weak(try await topics, atlas: try await atlas)
    }

    static func weak(_ topics: [MemorySummary.Topic], atlas: MemoryAtlas) -> [Weak] {
        let nodes = Dictionary(atlas.nodes.map { ($0.key, $0) }) { first, _ in first }
        return topics.map { topic in
            let node = nodes[topic.ref]
            return Weak(topic: topic, unmastered: node.map { $0.grade == "none" || ($0.level.map { $0 <= 1 } ?? false) } ?? false, asked: node.map { $0.realCount + $0.mockCount } ?? 0)
        }
    }

    /// 待投递：投递记录里的、默认的和最近改过的几份简历，按匹配度从高到低。匹配度逐份现算，慢的那份先不写，不耽误整栏。
    private static func loadChoices(_ app: JSONValue, job: String?, api: any APIClient) async throws -> [Fit] {
        let list = try await api.send(StudySheetAPI.resumes()), bound = app.display("resume_id")
        let rank = { (id: String) in id == bound ? 0 : id == list.preferred ? 1 : 2 }
        let picked = Array(list.items.sorted { rank($0.id) != rank($1.id) ? rank($0.id) < rank($1.id) : $0.updatedAt > $1.updatedAt }.prefix(6))
        let matches = await withTaskGroup(of: (Int, JobMatch?).self) { group in
            for (index, item) in picked.enumerated() {
                group.addTask {
                    guard let job else { return (index, nil) }
                    return (index, await timed(2) { try await api.send(StudySheetAPI.match(job: job, resume: item.id)) } ?? nil)
                }
            }
            return await group.reduce(into: [Int: JobMatch]()) { if let match = $1.1 { $0[$1.0] = match } }
        }
        let fits = picked.enumerated().map { Fit(id: $1.id, title: $1.title, match: matches[$0]) }
        return fits.enumerated().sorted { a, b in
            let (x, y) = (a.element.match?.score ?? -1, b.element.match?.score ?? -1)
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
    }

    private static func loadSent(_ app: JSONValue, job: String?, api: any APIClient) async throws -> [Fit] {
        guard let id = app.display("resume_id").nonEmptyValue, let job else { return [] }
        return [Fit(id: id, title: app.text("resume_title_snapshot"), match: try await api.send(StudySheetAPI.match(job: job, resume: id)))]
    }
}

/// 栏目要的数据：当前状态、这一站和读回来的几份内容。
public struct CareerSheetContext: Sendable {
    public let application: JSONValue
    public let deck: CareerDeck
    public let station: CareerStation
    public let scene: CareerScene
    public let session: JSONValue?
    public let detail: JSONValue?
    public let details: [String: JSONValue]
    public let data: CareerSheetData
    /// 其他还在进行的投递。
    public let others: [JSONValue]
    public let now: Date

    public init(application: JSONValue, deck: CareerDeck, station: CareerStation, scene: CareerScene, details: [String: JSONValue], data: CareerSheetData, others: [JSONValue], now: Date) {
        self.application = application; self.deck = deck; self.station = station; self.scene = scene; self.details = details
        self.data = data; self.others = others; self.now = now
        session = CareerRound.live(station.session)
        detail = session.flatMap { details[$0.text("id")] }
    }

    /// 上面一行内容、下面一行来源。
    public struct Row: Equatable, Sendable, Identifiable {
        public let id, title: String
        public let note: String?
    }
    private static func rows(_ list: [(String, String?)], limit: Int) -> [Row] {
        Array(list.compactMap { note, title in title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue.map { Row(id: note, title: $0, note: note) } }.prefix(limit))
    }
    private var resumeTitle: String? { application.text("resume_title_snapshot").nonEmptyValue }
    private static func firstLine(_ text: String) -> String? { text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first.map(String.init) }

    // MARK: 复盘、笔试

    public var test: WrittenTest { WrittenTest(session: session, detail: detail) }
    public var previousMissed: (station: CareerStation, session: JSONValue, questions: [CareerRound.ReviewedQuestion])? { CareerRound.previousMissed(deck, before: station) }
    public var answeredWell: [CareerRound.ReviewedQuestion] { CareerRound.reviewedQuestions(session).filter { $0.outcome == "reached" } }
    public var tallies: [CareerRound.Tally] { CareerRound.tallies(deck, details: details) }
    public var recorded: [RecordQuestion] { session.map { InterviewRecord.parse(CareerRound.markdown($0, detail)) } ?? [] }

    /// 面经栏的名称：面试或笔试结束后写下一轮，其他时候写同岗位面经。
    public var notesTitle: String {
        if scene.kind == .writtenDone || scene.kind == .assessmentDone { return "一面面经" }
        if scene.kind != .interviewDone || CareerScene.isHR(station) { return "同岗位面经" }
        return [2: "二面面经", 3: "三面面经"][CareerScene.roundNumber(deck, station) + 1] ?? "同岗位面经"
    }

    // MARK: 岗位和投递信息

    public struct JobSection: Equatable, Sendable { public let title, body: String }
    /// 岗位描述按小标题分段，每段连成一句；没有小标题时整段放在「岗位描述」下。
    public static func describe(_ text: String) -> [JobSection] {
        let heading = /^\s*[【\[]?(团队介绍|部门介绍|工作职责|岗位职责|职位描述|岗位描述|工作内容|任职要求|岗位要求|职位要求|任职资格|加分项)[】\]]?\s*[:：]?\s*(.*)$/
        let point = /^\s*(?:\d{1,2}\s*[.、．)）]|[-•·*])\s*/
        var sections: [(String, [String])] = []
        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            if let match = line.wholeMatch(of: heading) { sections.append((String(match.1), match.2.isEmpty ? [] : [String(match.2)])) }
            else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                if sections.isEmpty { sections.append(("岗位描述", [])) }
                sections[sections.count - 1].1.append(line.replacing(point, with: "", maxReplacements: 1).trimmingCharacters(in: .whitespaces))
            }
        }
        return sections.compactMap { title, lines in
            let body = lines.joined(separator: " ").replacing(#/([，。；：、！？])\x20/#) { String($0.1) }
            return body.isEmpty ? nil : JobSection(title: title, body: body)
        }
    }
    public var job: [JobSection] { Self.describe(application["job_snapshot"]?.text("description") ?? "") }

    public var delivery: [Row] {
        Self.rows([("投递渠道", CareerDeck.source(application)), ("投递日期", CareerApplication.date(application.text("applied_at")).map { SpokenTime.dateText($0) }),
                   ("工作地点", CareerScene.jobCity(application)), ("薪资范围", CareerScene.jobSalary(application)), ("投递的简历", resumeTitle)], limit: 4)
    }

    // MARK: 这一轮的安排和资料

    public var arrange: [Row] {
        guard let session else { return [] }
        let written = station.kind == .written, meeting = session.text("meeting_url")
        let minutes = CareerApplication.date(session.text("start_at")).flatMap { start in CareerApplication.date(session.text("end_at")).map { Int(($0.timeIntervalSince(start) / 60).rounded()) } } ?? 0
        let host = URL(string: meeting).flatMap { url in url.host.map { host in url.port.map { "\(host):\($0)" } ?? host } }
        return Self.rows([
            session.text("mode") == "onsite" ? (written ? "作答地点" : "面试地点", session.text("location")) : (written ? "作答链接" : "会议链接", host ?? meeting),
            ("时长", session.text("schedule_kind") == "fixed_slot" && minutes > 0 ? "\(minutes) 分钟" : nil),
            ("面试官", [session.text("interviewer_name"), session.text("interviewer_title")].filter { !$0.isEmpty }.joined(separator: " · ")),
            ("投递的简历", resumeTitle), ("备注", Self.firstLine(session.text("preparation_note"))),
        ], limit: 4)
    }
    public var arrangeTitle: String { station.kind != .written ? "面试安排" : CareerScene.isAssessment(station) ? "测评安排" : "笔试安排" }

    public var files: [Row] {
        guard let session else { return [] }
        let assets = detail?["assets"]?.items ?? []
        var rows: [Row] = []
        if let media = assets.first(where: { $0.text("asset_type") != "document" }) {
            let length = media["duration_ms"]?.numberValue ?? 0
            rows.append(Row(id: media.text("id"), title: CareerScene.name(station) + (media.text("asset_type") == "video" ? "录像" : "录音"),
                            note: length > 0 ? "\(max(1, Int((length / 60_000).rounded()))) 分钟" : media.text("original_file_name")))
        }
        if station.kind == .interview, !CareerRound.markdown(session, detail).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rows.append(Row(id: "text", title: "面试文字稿", note: session.text("transcript_source") == "transcription" ? "转写自录音" : "文字整理"))
        }
        if let document = assets.first(where: { $0.text("asset_type") == "document" }) { rows.append(Row(id: document.text("id"), title: document.text("original_file_name"), note: "文件")) }
        if let resumeTitle { rows.append(Row(id: "resume", title: resumeTitle, note: "投递的简历")) }
        if let note = Self.firstLine(session.text("preparation_note")) { rows.append(Row(id: "note", title: note, note: "备注")) }
        return Array(rows.prefix(4))
    }

    // MARK: Offer

    /// 看的是口头 Offer。
    public var oral: Bool { scene.kind == .oral || (scene.kind == .pastOral && station.kind == .oc) }
    public var pay: OfferPay? { oral ? .oral(application, spoken: scene.kind == .oral) : .formal(application) }
    public var work: [Row] {
        let app = application, city = CareerScene.jobCity(app)
        func text(_ key: String) -> String? { app.display(key).nonEmptyValue }
        let start = CareerFormat.offerDate(app.text("offer_start_on"))
        return Self.rows(oral
            ? [("工作地点", text("oc_base_location") ?? city), ("工作时间", text("oc_working_hours")), ("五险一金", text("oc_insurance")), ("入职时间", text("oc_start_text")),
               ("试用期", text("oc_probation")), ("联系人", text("oc_contact"))]
            : [("工作地点", text("offer_base_location") ?? city), ("工作时间", text("offer_working_hours")), ("五险一金", text("offer_insurance")),
               ("入职时间", start.map { SpokenTime.dateText($0, year: true) } ?? text("oc_start_text")), ("试用期", text("offer_probation")),
               ("其他福利", Self.firstLine(app.text("offer_benefits_description")))], limit: 5)
    }

    public static func otherNote(_ app: JSONValue, now: Date) -> String {
        if CareerDetailModel.column(app) == "pending" { return "待投递" }
        let stage = app.text("current_stage_label").trimmingCharacters(in: .whitespaces).nonEmptyValue ?? CareerBoard.stageLabel(app)
        if let next = CareerApplication.date(app.text("next_session_start_at")), SpokenTime.dayDistance(next, now) >= 0 { return "\(stage) · \(SpokenTime.dateText(next))" }
        let type = app.text("current_stage_type")
        if type == "screening" { return "等待筛选" }
        return [stage, app.text("stage_state") == "awaiting_schedule" ? "时间待安排" : type == "offer" ? nil : "等待通知"].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: 哪几栏有内容可放

    public var available: Set<CareerScene.Column> {
        let study = data.study, match = data.resumes?.first?.match, stages = study?.asked?.stages ?? []
        let reviewed = [.reviewed, .reviewing, .reviewFailed].contains(scene.phase)
        let interview = station.kind == .interview && session != nil, written = station.kind == .written
        let rules: [(CareerScene.Column, Bool)] = [
            (.resumes, scene.kind == .pending && data.resumes != nil), (.resume, resumeTitle != nil),
            (.fit, scene.kind != .pending && match.map { !$0.covered.isEmpty || !$0.missing.isEmpty } ?? false),
            (.stages, stages.count == 3 && stages.allSatisfy { !$0.points.isEmpty || !$0.questions.isEmpty }),
            (.asked, (study?.asked?.points.count ?? 0) >= 3),
            (.requirements, study?.requirements.map { !$0.lines.isEmpty && !$0.points.isEmpty } ?? false),
            (.companyExam, data.written?.company != nil), (.otherExams, data.written?.others.items.isEmpty == false),
            (.skills, study?.requirements?.points.isEmpty == false), (.missed, previousMissed != nil),
            (.notes, study?.notes.items.isEmpty == false), (.weak, !data.weak.isEmpty), (.similar, !data.similar.isEmpty),
            (.arrange, !arrange.isEmpty), (.delivery, true), (.job, !job.isEmpty),
            (.written, written && !CareerScene.isAssessment(station) && session != nil), (.points, written && !test.points.isEmpty),
            (.record, interview && !reviewed), (.review, interview && reviewed), (.rounds, !tallies.isEmpty), (.answered, !answeredWell.isEmpty),
            (.files, !files.isEmpty), (.offer, pay != nil), (.work, !work.isEmpty),
            (.confirm, scene.kind == .oral && !OfferPay.missing(application).isEmpty), (.others, !others.isEmpty),
        ]
        return Set(rules.compactMap { $1 ? $0 : nil })
    }
}

/// 讲评、岗位要求里用荧光笔标出来的词（Web `SheetColumns.Marked`）。
public enum CareerMarks {
    /// 英文词按整词标，不标到别的词里面；长的词先标。
    public static func ranges(in text: String, words: [String]) -> [NSRange] {
        let trimmed: [String] = words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let present = Set(trimmed.filter { $0.count > 1 && text.contains($0) })
        let found: [String] = present.sorted { a, b in a.count == b.count ? a < b : a.count > b.count }
        guard !found.isEmpty else { return [] }
        func latin(_ character: Character?) -> Bool {
            guard let character, character.isASCII else { return false }
            return character.isLetter || character.isNumber
        }
        var parts: [String] = []
        for word in found {
            let before = latin(word.first) ? "(?<![A-Za-z0-9])" : ""
            let after = latin(word.last) && word.last?.isNumber != true ? "(?![A-Za-z])" : ""
            parts.append(before + NSRegularExpression.escapedPattern(for: word) + after)
        }
        let pattern = parts.joined(separator: "|")
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range)
    }
}
