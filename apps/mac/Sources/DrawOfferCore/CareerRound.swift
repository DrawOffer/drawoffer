import Foundation

/// 投递详情里每一轮留下的东西（Web `progress/roundFacts.ts`、`StationCard.recordState`）：记录到哪一步、复盘里的逐题判断、去哪儿面。
/// 只读数据，不管怎么显示；这条投递现在处于哪个状态见 `CareerScene`。

/// 这一场去哪儿：现场是地点，其他是会议或作答链接。
public struct CareerPlace: Sendable, Equatable {
    public let label: String
    public let url: URL?
    public let onsite: Bool
}

/// 一道题的判断：答到位、待加强、未达标，或者还没评价到。
public enum CareerVerdict: String, Sendable {
    case reached, partial, missed, pending
    public var weak: Bool { self == .partial || self == .missed }
    public init(outcome: String) { self = outcome == "missed" ? .missed : outcome == "one_short" ? .partial : .reached }
}

public enum CareerRound {
    public static func live(_ session: JSONValue?) -> JSONValue? {
        guard let session, session.text("status") != "cancelled" else { return nil }
        return session
    }

    /// 官网投递链接。
    public static func sourceURL(_ app: JSONValue) -> URL? {
        let value = app["job_snapshot"]?.text("source_url") ?? ""
        guard value.hasPrefix("http://") || value.hasPrefix("https://") else { return nil }
        return URL(string: value)
    }

    /// 这一场去哪儿；没填为 nil。
    public static func placeOf(_ session: JSONValue) -> CareerPlace? {
        let location = session.text("location"), meeting = session.text("meeting_url")
        if session.text("mode") == "onsite" {
            guard !location.isEmpty else { return nil }
            let query = location.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.!~*'()"))) ?? ""
            return CareerPlace(label: location, url: URL(string: "https://uri.amap.com/search?keyword=\(query)"), onsite: true)
        }
        return meeting.isEmpty ? nil : CareerPlace(label: meeting, url: URL(string: meeting), onsite: false)
    }

    // MARK: 复盘结论（和报告页同一套判定，含用户改过的层）

    struct GraphQuestion {
        let index: Int
        let key: String
        let kind: String
        let parent: Int?
        let title: String
        let outcome: String
        let layered: Bool
        let depth: Int?
        let expected: Int
        let overridden: Bool
        let source: JSONValue
    }

    static func layered(_ question: JSONValue) -> Bool {
        if case .bool(let value) = question["depth_scored"] ?? .null { return value }
        return !["hr", "behavioral"].contains(question.text("category"))
    }

    static func target(_ question: JSONValue) -> Int {
        question["target_depth"]?.numberValue.map { Int($0) } ?? question["expected_depth"]?.numberValue.map { Int($0) } ?? 3
    }

    /// Web `review/model.ts` 的 `outcomeOf`。
    static func outcome(_ question: JSONValue, userDepth: Int?) -> String {
        let kind = question.text("kind").nonEmptyValue ?? "main"
        if kind == "reverse" { return "not_judged" }
        if userDepth == nil, let value = question.text("outcome").nonEmptyValue { return value }
        if question.text("answer_status") == "missing" { return "unrecorded" }
        if question.text("answer_status") == "declined" && userDepth == nil { return "missed" }
        if !layered(question) && userDepth == nil {
            let verdicts = (question["signals"]?.items ?? []).map { $0.text("verdict") }.filter { $0 != "not_probed" }
            guard !verdicts.isEmpty else { return "unrecorded" }
            let share = verdicts.reduce(0.0) { $0 + ($1 == "hit" ? 1 : $1 == "partial" ? 0.5 : 0) } / Double(verdicts.count)
            return share >= 0.67 ? "reached" : share >= 0.34 ? "one_short" : "missed"
        }
        guard let depth = userDepth ?? question["achieved_depth"]?.numberValue.map({ Int($0) }) else { return "unrecorded" }
        let gap = target(question) - depth
        return gap <= 0 ? "reached" : gap == 1 ? "one_short" : "missed"
    }

    static func graph(_ session: JSONValue) -> [GraphQuestion]? {
        let report = session["review_report"] ?? .null
        guard CareerReview.isV2(report) else { return nil }
        var notes: [String: Int] = [:]
        for note in session["review_question_notes"]?.items ?? [] {
            if let depth = note["user_depth"]?.numberValue { notes[note.text("question_key")] = Int(depth) }
        }
        return (report["questions"]?.items ?? []).enumerated().map { position, source in
            let kind = source.text("kind").nonEmptyValue ?? "main"
            let raw = source.text("question").trimmingCharacters(in: .whitespacesAndNewlines)
            let clean = raw.replacingOccurrences(of: "[？?。.！!]+$", with: "", options: .regularExpression)
            let short = clean.count > 10 ? String(clean.prefix(10)) + "…" : clean
            let userDepth = notes[source.text("key")]
            return GraphQuestion(index: source["index"]?.numberValue.map { Int($0) } ?? position + 1, key: source.text("key"), kind: kind,
                                 parent: kind == "follow_up" ? source["parent"]?.numberValue.map { Int($0) } : nil,
                                 title: kind == "reverse" ? "反问" : source.text("title").trimmingCharacters(in: .whitespaces).nonEmptyValue ?? short,
                                 outcome: outcome(source, userDepth: userDepth), layered: layered(source),
                                 depth: userDepth ?? source["achieved_depth"]?.numberValue.map { Int($0) },
                                 expected: target(source), overridden: userDepth != nil, source: source)
        }
    }

    /// Web `chartLevel`：图上这一题到了第几层。
    static func chartLevel(_ question: GraphQuestion) -> Int? {
        if question.outcome == "unrecorded" || question.outcome == "not_judged" { return nil }
        if question.layered { return max(0, min(5, question.depth ?? 0)) }
        let drop = question.outcome == "reached" ? 0 : question.outcome == "one_short" ? 1 : 2
        return max(0, min(5, question.expected - drop))
    }

    /// 复盘里的一道主问题（连同它的追问算一题，和报告页同一个数法）。
    public struct ReviewedQuestion: Sendable, Equatable, Identifiable {
        public let id: String
        public let no: Int
        public let title: String
        public let outcome: String
        /// 没答好时是该补的那句，答到位时是亮点。
        public let line: String?
        public let level: Int?
        public let expected: Int
        /// 最后一问的原话，带去模拟面试。
        public let ask: String
        /// 没说到或只说了一半的点。
        public let gaps: [String]
        /// 单题分，0–100。
        public let score: Int?
        /// 追问了几次。
        public let follows: Int
        /// AI 判的级；用户改过判断时和 `level` 不同
        public let aiLevel: Int?
        /// HR、行为题不分层，只看说没说清
        public let layered: Bool
        /// 讲评里要标出来的词：没说到的要点和关键词。
        public let words: [String]
        public var verdict: CareerVerdict { CareerVerdict(outcome: outcome) }
        public var weak: Bool { outcome == "missed" || outcome == "one_short" }
    }

    /// Web `reviewedQuestions`：复盘里的主问题（含用户改过的判定），没记下的不算；没有逐题判断的旧复盘为空。
    public static func reviewedQuestions(_ session: JSONValue?) -> [ReviewedQuestion] { allQuestions(session).filter { $0.outcome != "unrecorded" } }

    /// 同上，连没记下回答的题也在内（Web `realQuestions`）。
    public static func allQuestions(_ session: JSONValue?) -> [ReviewedQuestion] {
        guard let session, let questions = graph(session) else { return [] }
        let charted = questions.filter { $0.kind != "reverse" }
        let mains = charted.filter { ($0.kind == "main" || $0.parent == nil) && $0.source["intro"]?.bool != true }
        return mains.enumerated().map { position, main in
            let unit = [main] + charted.filter { $0.parent == main.index }
            let unitOutcome = main.source.text("unit_outcome").nonEmptyValue ?? main.outcome
            let outcome = main.overridden ? main.outcome : unitOutcome == "not_judged" ? "unrecorded" : unitOutcome
            let weak = outcome == "missed" || outcome == "one_short"
            let improvement = unit.lazy.compactMap { $0.source.text("improvement").nonEmptyValue }.first
            let strength = unit.lazy.compactMap { $0.source.text("strength").nonEmptyValue }.first
            let levels = unit.compactMap(chartLevel)
            var seen = Set<String>(), gaps: [String] = [], words: [String] = []
            for item in unit {
                for signal in item.source["signals"]?.items ?? [] {
                    let label = (signal.text("label").nonEmptyValue ?? signal.text("signal")).trimmingCharacters(in: .whitespaces)
                    guard signal.text("verdict") != "not_probed", !label.isEmpty, seen.insert(label).inserted else { continue }
                    if signal.text("verdict") != "hit" { gaps.append(label); words += [signal.text("name"), label] }
                }
            }
            return ReviewedQuestion(id: String(main.index), no: position + 1, title: main.title, outcome: outcome,
                                    line: weak ? improvement ?? strength : strength ?? improvement,
                                    level: main.overridden ? chartLevel(main) : levels.max(), expected: main.expected,
                                    ask: unit.last?.source.text("question") ?? main.title, gaps: gaps,
                                    score: (main.source["unit_score"]?.numberValue ?? main.source["score"]?.numberValue).map { Int($0.rounded()) }, follows: unit.count - 1,
                                    aiLevel: main.source["achieved_depth"]?.numberValue.map { Int($0) }, layered: main.layered,
                                    words: words + unit.flatMap { ($0.source["keywords"]?.items ?? []).compactMap(\.stringValue) })
        }
    }

    /// 没答好的题，差得多的在前。
    public static func weakestFirst(_ questions: [ReviewedQuestion]) -> [ReviewedQuestion] {
        questions.filter(\.weak).sorted { a, b in
            if (a.outcome == "missed") != (b.outcome == "missed") { return a.outcome == "missed" }
            if (a.score ?? 0) != (b.score ?? 0) { return (a.score ?? 0) < (b.score ?? 0) }
            return a.no < b.no
        }
    }

    /// 离这一站最近的、复盘过而且有题没答好的上一轮面试。
    public static func previousMissed(_ deck: CareerDeck, before station: CareerStation) -> (station: CareerStation, session: JSONValue, questions: [ReviewedQuestion])? {
        for item in deck.stations.reversed() where item.kind == .interview && item.index < station.index {
            guard let session = live(item.session) else { continue }
            let reviewed = reviewedQuestions(session)
            if reviewed.isEmpty { continue }
            let questions = weakestFirst(reviewed)
            return questions.isEmpty ? nil : (item, session, questions)
        }
        return nil
    }

    public struct Tally: Sendable, Identifiable {
        public let station: CareerStation
        public let good, weak: Int
        public let written: Bool
        public var id: String { station.id }
    }

    /// 各轮回顾：笔试按标出的对错，面试按复盘的逐题判断。
    public static func tallies(_ deck: CareerDeck, details: [String: JSONValue]) -> [Tally] {
        deck.stations.compactMap { station in
            guard let session = live(station.session) else { return nil }
            if station.kind == .written {
                let tally = WrittenTest(session: session, detail: details[session.text("id")]).tally
                return tally.judged > 0 ? Tally(station: station, good: tally.correct, weak: tally.wrong, written: true) : nil
            }
            let questions = reviewedQuestions(session), weak = questions.filter(\.weak).count
            return questions.isEmpty ? nil : Tally(station: station, good: questions.count - weak, weak: weak, written: false)
        }
    }

    public struct ProgressItem: Sendable, Equatable, Identifiable {
        public let id: String
        public let no: Int
        public let title: String
        public let verdict: CareerVerdict
        public init(id: String, no: Int, title: String, verdict: CareerVerdict) { self.id = id; self.no = no; self.title = title; self.verdict = verdict }
    }

    /// 复盘进行中：列出来的主问题和已经评价的结果；还没列出来时为空。
    public static func progressItems(_ session: JSONValue?) -> [ProgressItem] {
        (session?["review_progress"]?["questions"]?.items ?? []).filter { $0.text("kind") == "main" }.enumerated().map { index, item in
            let outcome = item.text("outcome")
            return ProgressItem(id: "progress-\(item.display("index"))", no: index + 1, title: item.text("title"), verdict: outcome.isEmpty ? .pending : CareerVerdict(outcome: outcome))
        }
    }

    /// Web `ReviewBand.reviewHeadline`：结论一句与「差一层 / 答到位 / 没记下各几题」。
    public static func reviewHeadline(_ session: JSONValue) -> (title: String, detail: String) {
        let report = session["review_report"] ?? .null
        guard let questions = graph(session) else {
            let text = report.text("summary").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue
                ?? session.text("review_summary").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue ?? "复盘已生成"
            return (text.count > 22 ? String(text.prefix(22)) + "…" : text, "点开看每道题的分析")
        }
        let marks = questions.map { $0.outcome == "reached" ? "good" : $0.outcome == "one_short" ? "shallow" : $0.outcome == "missed" ? "missed" : "unrecorded" }
        let count = { (kind: String) in marks.filter { $0 == kind }.count }
        let missedIndex = marks.firstIndex(of: "missed"), shallowIndex = marks.firstIndex(of: "shallow")
        let title = missedIndex.map { "\(count("missed")) 题没答上：\(questions[$0].title)" }
            ?? shallowIndex.map { "\(count("shallow")) 题差一层：\(questions[$0].title)" } ?? "每道题都答到了位"
        let detail = [
            count("shallow") > 0 && missedIndex != nil ? "差一层 \(count("shallow"))" : nil,
            count("good") > 0 ? "答到位 \(count("good"))" : nil,
            count("unrecorded") > 0 ? "没记下 \(count("unrecorded"))" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
        return (title, detail.isEmpty ? report.text("headline") : detail)
    }

    // MARK: 面试记录状态（Web `StationCard.recordState`）

    public enum RecordState: Sendable, Equatable {
        case none
        case ready(questions: Int, source: String)
        case transcribing(file: String, minutes: Int?)
        case failed(file: String, datasetID: String)
    }

    public static func markdown(_ session: JSONValue, _ detail: JSONValue?) -> String {
        detail?["session"]?.text("questions_markdown").nonEmptyValue ?? session.text("questions_markdown")
    }

    public static func recordState(_ session: JSONValue, _ detail: JSONValue?) -> RecordState {
        let questions = InterviewRecord.parse(markdown(session, detail))
        let transcriptions = detail?["session"]?["transcriptions"]?.items ?? session["transcriptions"]?.items ?? []
        let assets = detail?["assets"]?.items ?? []
        let name = { (id: String) in assets.first { $0.text("id") == id }?.text("original_file_name").nonEmptyValue ?? "录音" }
        if !questions.isEmpty {
            return .ready(questions: questions.count, source: session.text("transcript_source") == "transcription" ? "录音转写" : "文字整理")
        }
        if let active = transcriptions.first(where: { ["queued", "running"].contains($0.text("status")) }) {
            let id = active.text("dataset_id")
            let duration = assets.first { $0.text("id") == id }?["duration_ms"]?.numberValue
            return .transcribing(file: name(id), minutes: duration.map { max(1, Int(($0 / 600_000).rounded())) })
        }
        if let failed = transcriptions.first(where: { $0.text("status") == "failed" }) {
            return .failed(file: name(failed.text("dataset_id")), datasetID: failed.text("dataset_id"))
        }
        return .none
    }
}
