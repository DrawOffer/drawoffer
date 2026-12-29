import Foundation

/// 真实面试复盘接到模拟面试那张复盘页上（Web `interviews/review/realReview.ts`）：一场面试的报告 → 逐题 `MockReviewItem` 和整页 `MockReviewFacts`。
/// 报告的主问题带逐题文字（conclusion / good_points / fixes / probes）时直接用；更早的报告或这题没写出来时，
/// 用要点（signals）、说错处（factual_errors）、表达判断和整题的 strength / improvement 拼。
/// 主问题连同追问算一题，自我介绍不计；判定（含用户改过的）和投递详情用同一套 `CareerRound`。
public enum RealReviewModel {
    private static let category = ["technical": "专业", "project": "项目经历", "behavioral": "行为", "hr": "HR"]
    private static let results = ["hit": "回答到位", "partial": "答到一部分", "miss": "未答出", "reached": "回答到位", "one_short": "答到一部分", "missed": "未答出"]
    private typealias Unit = [CareerRound.GraphQuestion]

    // MARK: 逐题

    public static func items(_ session: JSONValue, context: JSONValue?) -> [MockReviewItem] {
        guard let graph = CareerRound.graph(session) else { return [] }
        let charted = graph.filter { $0.kind != "reverse" }, advice = session["review_report"]?["improvements"]?.items ?? []
        return CareerRound.allQuestions(session).compactMap { view in
            guard let main = charted.first(where: { String($0.index) == view.id }) else { return nil }
            return item(view, [main] + charted.filter { $0.parent == main.index }, advice, context)
        }
    }

    private static func item(_ view: CareerRound.ReviewedQuestion, _ unit: Unit, _ improvements: [JSONValue], _ context: JSONValue?) -> MockReviewItem {
        let source = unit[0].source, refs = unit.map(\.index)
        let strength = unit.lazy.compactMap { $0.source.text("strength").nonEmptyValue }.first
        let advice = improvements.first { ($0["question_indexes"]?.items ?? []).contains { refs.contains($0.integer) } }?.text("detail").nonEmptyValue
        let good = writtenGood(unit) ?? good(unit, strength), fixes = writtenFixes(unit) ?? fixes(unit, view)
        let signals = unit.flatMap { $0.source["signals"]?.items ?? [] }.filter { $0.text("verdict") != "not_probed" }
        let conclusion = source.text("conclusion").nonEmptyValue, style = category[source.text("category")] ?? "专业"
        let previous = (context?["questions"]?.items ?? []).first { $0.display("ref") == view.id }?["previous_score"]?.numberValue
        return MockReviewItem(
            id: view.id, no: view.no, sequence: unit[0].index, intro: false, label: style, style: style, retest: false, title: view.title,
            question: MockReviewModel.askOnly(source.text("question")), score: view.score, previousScore: previous.map(MockReviewModel.round),
            outcome: MockReviewItem.Outcome(rawValue: view.outcome) ?? .unrecorded, level: view.level, target: view.layered && view.level != nil ? view.expected : nil,
            follows: view.follows, conclusion: conclusion ?? (view.weak ? view.line : strength ?? view.line),
            conclusionDetail: conclusion != nil ? source.text("conclusion_detail").nonEmptyValue : advice == view.line ? nil : advice,
            good: good, fixes: fixes, annotated: good.contains { $0.raw != nil } || fixes.contains { $0.raw != nil }, probes: probes(unit),
            turns: unit.map { turn in
                MockReviewItem.Turn(id: String(turn.index), ask: turn.source.text("question"),
                                    answer: turn.source.text("answer_status") == "answered" ? MockReviewModel.clean(turn.source.text("answer")) : nil,
                                    durationMs: 0, hasRecording: false, time: nil, skipped: false)
            },
            signalsHit: signals.filter { $0.text("verdict") != "miss" }.count, signalsAsked: signals.count,
            errorCount: unit.reduce(0) { $0 + ($1.source["factual_errors"]?.items.count ?? 0) },
            // 主问题那份优先；主问题没有（更早的报告、只答了追问）时取追问里第一份
            reference: unit.lazy.compactMap { MockReviewModel.clean($0.source.text("suggested_answer")) }.first, refs: refs)
    }

    private static let blank = CharacterSet(charactersIn: "，。！？、,.!?：:“”\"'（）()").union(.whitespacesAndNewlines)

    /// 原话在回答里的位置：评分引的原话可能和回答差几个标点（Web `quoteIn`）。
    static func quote(_ quote: String, in answer: String) -> String? {
        if answer.contains(quote) { return quote }
        let skip = { (char: Character) in char.unicodeScalars.allSatisfy { blank.contains($0) } }
        let wanted = quote.filter { !skip($0) }
        guard wanted.count >= 4 else { return nil }
        let places = answer.indices.filter { !skip(answer[$0]) }
        guard places.count >= wanted.count else { return nil }
        let clean = places.map { answer[$0] }, target = Array(wanted)
        guard let at = (0...(clean.count - target.count)).first(where: { clean[$0..<($0 + target.count)].elementsEqual(target) }) else { return nil }
        return String(answer[places[at]...places[at + target.count - 1]])
    }

    /// 原话要能在回答里找到才在完整问答记录里画线；找不到时复盘页照样显示引文。
    private static func raw(_ unit: Unit, _ text: String?, _ prefer: Int) -> (raw: String?, followUp: Int?) {
        guard let text = MockReviewModel.clean(text) else { return (nil, nil) }
        for position in [prefer] + unit.indices.filter({ $0 != prefer }) where unit.indices.contains(position) {
            // 记录页按去掉首尾空白的回答标位置
            guard let answer = MockReviewModel.clean(unit[position].source.text("answer")), let found = quote(text, in: answer) else { continue }
            return (found, position > 0 ? position : nil)
        }
        return (nil, nil)
    }

    private static func follow(_ value: JSONValue) -> Int? { value["follow_up"]?.numberValue.map { Int($0) } }
    private static func list(_ value: JSONValue, _ key: String) -> [JSONValue]? { if case .array(let items) = value[key] ?? .null { return items }; return nil }
    /// 要点的叫法：短名、标签、整句，取第一个有的
    private static func name(_ signal: JSONValue) -> String {
        (signal.text("name").nonEmptyValue ?? signal.text("label").nonEmptyValue ?? signal.text("signal")).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func writtenGood(_ unit: Unit) -> [MockReviewItem.Good]? {
        list(unit[0].source, "good_points")?.map { point in
            let at = follow(point)
            return .init(text: point.text("text"), quote: MockReviewModel.quoted(point.text("quote")), tag: point["bonus"]?.bool == true ? "加分项" : MockReviewModel.followTag(at),
                         raw: raw(unit, point.text("quote"), at ?? 0).raw, followUp: at)
        }
    }

    private static func writtenFixes(_ unit: Unit) -> [MockReviewItem.Fix]? {
        list(unit[0].source, "fixes")?.map { item in
            let at = follow(item), kind = item.text("kind")
            return .init(title: item.text("title"), fact: kind == "fact", tag: kind == "fact" ? "事实错误" : kind == "expression" ? "表达" : MockReviewModel.followTag(at),
                         quote: MockReviewModel.quoted(item.text("quote")), fix: item.text("fix").nonEmptyValue, raw: raw(unit, item.text("quote"), at ?? 0).raw, followUp: at)
        }
    }

    private static func good(_ unit: Unit, _ strength: String?) -> [MockReviewItem.Good] {
        var seen = Set<String>(), points: [MockReviewItem.Good] = []
        for (position, turn) in unit.enumerated() {
            for signal in turn.source["signals"]?.items ?? [] where signal.text("verdict") == "hit" {
                let text = name(signal)
                guard !text.isEmpty, seen.insert(text).inserted else { continue }
                let at = raw(unit, signal.text("quote"), position)
                points.append(.init(text: text, quote: MockReviewModel.quoted(signal.text("quote")), tag: MockReviewModel.followTag(position), raw: at.raw, followUp: at.followUp))
            }
            for extra in turn.source["extra_points"]?.items ?? [] {
                guard let text = extra.text("text").nonEmptyValue, seen.insert(text).inserted else { continue }
                let at = raw(unit, extra.text("evidence"), position)
                points.append(.init(text: text, quote: MockReviewModel.quoted(extra.text("evidence")), tag: "加分项", raw: at.raw, followUp: at.followUp))
            }
        }
        if points.isEmpty, let strength { points.append(.init(text: strength, quote: nil, tag: nil, raw: nil, followUp: nil)) }
        return Array(points.prefix(3))
    }

    private static func fixes(_ unit: Unit, _ view: CareerRound.ReviewedQuestion) -> [MockReviewItem.Fix] {
        var seen = Set<String>(), found: [(rank: Int, fix: MockReviewItem.Fix)] = []
        for (position, turn) in unit.enumerated() {
            for error in turn.source["factual_errors"]?.items ?? [] {
                // 更早的报告只有一句话
                let evidence = error.text("evidence"), at = raw(unit, evidence, position)
                found.append((error.text("severity") == "major" ? 0 : 1, .init(title: error.stringValue ?? error.text("description"), fact: true, tag: "事实错误",
                              quote: MockReviewModel.quoted(evidence), fix: error.text("correction").nonEmptyValue, raw: at.raw, followUp: at.followUp)))
            }
            for signal in turn.source["signals"]?.items ?? [] where ["miss", "partial"].contains(signal.text("verdict")) {
                let title = name(signal), partial = signal.text("verdict") == "partial"
                guard !title.isEmpty, seen.insert(title).inserted else { continue }
                let at = raw(unit, partial ? signal.text("quote") : nil, position)
                found.append((signal["core"]?.bool == true ? 2 : 3, .init(title: partial ? "\(title)只答到一部分" : "没有讲到\(title)", fact: false, tag: MockReviewModel.followTag(position),
                              quote: partial ? MockReviewModel.quoted(signal.text("quote")) : nil,
                              fix: (partial ? signal.text("gap").nonEmptyValue : nil) ?? signal.text("explain").nonEmptyValue, raw: at.raw, followUp: at.followUp)))
            }
            if let expression = turn.source["expression"], let note = expression.text("note").nonEmptyValue, expression.text("verdict") != "hit" {
                let at = raw(unit, expression.text("evidence"), position)
                found.append((4, .init(title: note, fact: false, tag: "表达", quote: MockReviewModel.quoted(expression.text("evidence")), fix: nil, raw: at.raw, followUp: at.followUp)))
            }
        }
        // 同一级的保持提问顺序
        let sorted = found.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.prefix(4).map(\.element.fix)
        if sorted.isEmpty, view.weak, let line = view.line {
            let better = unit.lazy.compactMap { $0.source.text("suggested_answer").nonEmptyValue }.first
            return [.init(title: line, fact: false, tag: nil, quote: nil, fix: better == line ? nil : better, raw: nil, followUp: nil)]
        }
        return Array(sorted)
    }

    private static func probes(_ unit: Unit) -> String {
        let follows = unit.dropFirst()
        guard !follows.isEmpty else { return "本题没有追问。" }
        let written = list(unit[0].source, "probes").flatMap { $0.count == follows.count ? $0 : nil }
        let parts = follows.enumerated().map { index, turn -> String in
            if let probe = written?[index] { return "第 \(index + 1) 次（\(probe.text("label"))）\(results[probe.text("result")] ?? "")" }
            return "第 \(index + 1) 次（\(turn.title)）\(results[turn.source.text("outcome")] ?? "")"
        }
        return "共 \(follows.count) 次：" + parts.joined(separator: "；") + "。"
    }

    // MARK: 整页

    public static func layout(_ items: [MockReviewItem]) -> MockReviewModel.Layout { items.count <= 1 ? .single : items.count < 5 ? .few : .full }

    private static func stamp(_ session: JSONValue) -> String? { CareerApplication.date(session.text("start_at")).map { Beijing.text($0, "yyyy 年 M 月 d 日 HH:mm", locale: Beijing.posix) } }

    /// 时长只用录音转写的实际长度；文字记录没有可靠的时长，不写。
    private static func minutes(_ session: JSONValue) -> String? {
        guard session.text("transcript_source") == "transcription" else { return nil }
        let ms = (session["transcriptions"]?.items ?? []).filter { $0.text("status") == "succeeded" }.reduce(0.0) { $0 + ($1["result_duration_ms"]?.numberValue ?? 0) }
        return ms >= 60_000 ? "录音 \(Int((ms / 60_000).rounded())) 分钟" : nil
    }

    private static func meta(_ session: JSONValue, _ items: [MockReviewItem]) -> String {
        let follows = items.reduce(0) { $0 + $1.follows }
        return MockReviewModel.join(["真实面试", session.text("stage_label"), stamp(session), minutes(session), "\(items.count) 题", follows > 0 ? "追问 \(follows) 次" : nil])
    }

    /// 完整问答记录页头那一行
    public static func recordMeta(_ session: JSONValue, application: JSONValue) -> String {
        MockReviewModel.join([application.text("company_name_snapshot"), application.text("job_title_snapshot"), "真实面试", session.text("stage_label"), stamp(session), minutes(session)])
    }

    public static func facts(_ session: JSONValue, application: JSONValue, _ items: [MockReviewItem], context: JSONValue?) -> MockReviewFacts {
        let report = session["review_report"] ?? .null, layout = layout(items), able = MockReviewModel.abilities(report["competencies"]?.items ?? [], items)
        let company = application.text("company_name_snapshot")
        return MockReviewFacts(
            layout: layout, meta: meta(session, items),
            title: layout == .single ? items.first?.question ?? "" : "\(company) · \(application.text("job_title_snapshot").nonEmptyValue ?? session.text("stage_label"))",
            headline: report.text("headline"), summary: report.text("summary").nonEmptyValue, score: MockReviewModel.round(report["total_score"]?.numberValue ?? 0),
            verdict: MockReviewModel.verdict(report["verdict"]?.text("level")), metrics: metrics(report, items, layout, context),
            plan: MockReviewModel.plan(report["improvements"]?.items ?? [], refs: "question_indexes", items), planToggle: false,
            abilities: able.rows, missing: able.missing, voice: .hidden, check: check(session, report, items),
            memory: .init(key: "interview_session_id", id: session.display("id"), revision: report.text("generated_at"), first: false))
    }

    private static func metrics(_ report: JSONValue, _ items: [MockReviewItem], _ layout: MockReviewModel.Layout, _ context: JSONValue?) -> [MockReviewModel.Metric] {
        typealias Metric = MockReviewModel.Metric
        let hit = items.reduce(0) { $0 + $1.signalsHit }, asked = items.reduce(0) { $0 + $1.signalsAsked }
        let covered = asked > 0 ? Metric(label: "要点覆盖", value: "\(hit) / \(asked)") : nil
        if layout == .single {
            let errors = items.first?.errorCount ?? 0
            var depth: Metric?
            if let level = items.first?.level, let target = items.first?.target { depth = Metric(label: "作答深度", value: "L\(level) / 要求 L\(target)") }
            return [depth, Metric(label: "事实错误", value: errors > 0 ? "\(errors) 处" : "无"), covered].compactMap { $0 }
        }
        let judged = items.filter { $0.outcome != .unrecorded }, risks = report["verdict"]?["risk_flags"]?.items ?? []
        var nos: [Int] = []
        for flag in risks { if let no = MockReviewModel.no(items, flag["question_index"]?.integer ?? 0), !nos.contains(no) { nos.append(no) } }
        var gain: Metric?
        if let before = context?["previous"]?["score"]?.numberValue, let score = report["total_score"]?.numberValue {
            gain = Metric(label: "较上次面试", value: MockReviewModel.signed(MockReviewModel.round(score) - MockReviewModel.round(before)))
        }
        return [Metric(label: "达标题数", value: "\(judged.filter { $0.outcome == .reached }.count) / \(judged.count)"),
                Metric(label: "风险项", value: risks.isEmpty ? "无" : nos.isEmpty ? "\(risks.count)" : "\(risks.count)（\(nos.map { "第 \($0) 题" }.joined(separator: "、"))）"),
                covered, gain].compactMap { $0 }
    }

    /// 简历一致性：逐题记下和简历对不上的说法；没有投递简历时算未关联。
    private static func check(_ session: JSONValue, _ report: JSONValue, _ items: [MockReviewItem]) -> MockReviewFacts.Check {
        let conflicts = (CareerRound.graph(session) ?? []).compactMap { question -> MockReviewFacts.Check.Item? in
            guard question.kind != "reverse", let text = question.source.text("resume_conflict").nonEmptyValue else { return nil }
            return .init(claim: question.title, verdict: "conflict", note: MockReviewModel.no(items, question.index).map { "第 \($0) 题 · \(text)" } ?? text)
        }
        if !conflicts.isEmpty { return .init(status: "completed", items: conflicts) }
        let basis = report["basis"]
        return .init(status: basis?.text("resume_title").nonEmptyValue != nil || (basis?["material_snippets"]?.integer ?? 0) > 0 ? "not_applicable" : "not_requested", items: [])
    }

    /// 页脚那行依据
    public static func basis(_ report: JSONValue) -> String {
        let basis = report["basis"] ?? .null, snippets = basis["material_snippets"]?.integer ?? 0
        return MockReviewModel.join([basis.text("transcript_source") == "transcription" ? "录音转写" : "文字记录",
                                     basis.text("resume_title").nonEmptyValue.map { "投递简历《\($0)》" }, basis["has_job"]?.bool == true ? "岗位要求" : nil,
                                     snippets > 0 ? "\(snippets) 段资料" : nil,
                                     CareerApplication.date(report.text("generated_at")).map { Beijing.text($0, "MM.dd HH:mm", locale: Beijing.posix) }])
    }

    /// 报告里的这道题（`MockReviewItem.id` 是它在报告里的序号）
    public static func question(_ session: JSONValue, _ id: String) -> JSONValue? {
        CareerRound.graph(session)?.first { String($0.index) == id }?.source
    }

    /// 换掉一道题的笔记后的场次；`note` 为空是删掉
    public static func replacing(_ session: JSONValue, note: JSONValue?, key: String) -> JSONValue {
        guard case .object(var fields) = session else { return session }
        fields["review_question_notes"] = .array((session["review_question_notes"]?.items ?? []).filter { $0.text("question_key") != key } + (note.map { [$0] } ?? []))
        return .object(fields)
    }

    /// 旧版报告：没有追问拆分、知识点短名和题间关联。
    public static func legacy(_ report: JSONValue) -> Bool {
        !(report["questions"]?.items ?? []).contains { question in
            question.text("kind").nonEmptyValue != nil || question.text("topic").nonEmptyValue != nil || (question["signals"]?.items ?? []).contains { $0.text("label").nonEmptyValue != nil }
        }
    }

    /// 没生成出来时怎么写、下一步去哪（Web `failureCopy`）
    public enum FailureAction: Sendable { case retry, record, later, new }
    public static func failure(_ code: String, short: Int?) -> (text: String, action: FailureAction) {
        switch code {
        case "INTERVIEW_REVIEW_ANSWERS_TOO_SHORT": ("有 \(short.map(String.init) ?? "几") 道题的回答只有一句话，AI 判断不了你答得怎样。每题补上 2–3 句你当时怎么答的，再试一次。", .record)
        case "INTERVIEW_REVIEW_NO_QUESTIONS": ("没从面试记录里找到面试官的问题。按“面试官 / 我”整理一下记录，再试一次。", .record)
        case "INTERVIEW_REVIEW_SOURCE_CHANGED": ("你刚改过面试记录。", .new)
        case "INTERVIEW_REVIEW_INTERRUPTED", "INTERVIEW_REVIEW_TIMEOUT": ("这次中断了。", .retry)
        default: ("AI 现在有点忙。", .later)
        }
    }
}
