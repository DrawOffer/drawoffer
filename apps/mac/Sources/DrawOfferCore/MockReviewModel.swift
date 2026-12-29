import Foundation

/// 模拟面试复盘页的数据整理（Figma 09 · 08；Web `mock-interview/review/reviewModel.ts`）：报告 + 题目 → 页面要画的东西。
/// 版式按题数和有没有整场结论选：5 题及以上横向滚动题卡（full）；2–4 题题卡平分一行（few）；
/// 只练指定题不下整场结论（practice）；只有一题的单题复盘（single）。
/// 逐题文字优先用后端写好的复盘字段，更早的报告退回 highlights / weaknesses。
public struct MockReviewItem: Equatable, Identifiable, Sendable {
    public enum Outcome: String, Sendable {
        case reached, oneShort = "one_short", missed, unrecorded
        public var name: String { switch self { case .reached: "达标"; case .oneShort: "待加强"; case .missed: "未达标"; case .unrecorded: "未评估" } }
        public var tone: MockReviewTone { switch self { case .reached: .good; case .oneShort: .warn; case .missed: .bad; case .unrecorded: .mute } }
        public var weak: Bool { self == .oneShort || self == .missed }
    }
    public struct Turn: Equatable, Identifiable, Sendable {
        public var id: String, ask: String
        public var answer: String?
        public var durationMs: Double
        public var hasRecording: Bool
        /// 作答时间，HH:mm
        public var time: String?
        public var skipped: Bool
    }
    /// `quote` 带引号用于展示；`raw` 是逐字原话、`followUp` 是出自第几次追问，完整问答记录按它在原话里标出来
    public struct Good: Equatable, Sendable { public var text: String; public var quote: String?; public var tag: String?; public var raw: String?; public var followUp: Int? }
    public struct Fix: Equatable, Sendable { public var title: String; public var fact: Bool; public var tag: String?; public var quote: String?; public var fix: String?; public var raw: String?; public var followUp: Int? }

    /// 主问题 id
    public var id: String
    /// 页面上的题号（含开场）
    public var no: Int
    /// 报告里的 sequence_no，题号引用用它对应
    public var sequence: Int
    public var intro: Bool
    /// 题卡眉题（复测题写「复测」）；`style` 一直是出题方式
    public var label: String, style: String
    public var retest: Bool
    public var title: String, question: String
    public var score: Int?, previousScore: Int?
    public var outcome: Outcome
    /// 深度条：答到的级、本场要求；开场与不分层的题没有要求
    public var level: Int?, target: Int?
    public var follows: Int
    public var conclusion: String?, conclusionDetail: String?
    public var good: [Good]
    public var fixes: [Fix]
    /// 有没有逐句批注用的复盘字段；更早的报告完整问答记录只放原话
    public var annotated: Bool
    public var probes: String
    public var turns: [Turn]
    public var signalsHit: Int, signalsAsked: Int, errorCount: Int
    /// 参考回答，md
    public var reference: String?
    /// 真实面试：主问题和它的追问在报告里的序号，题号引用落在追问上时也算这一题
    public var refs: [Int] = []
    public var skipped: Bool { !turns.isEmpty && turns.allSatisfy(\.skipped) }
    public var durationMs: Double { turns.reduce(0) { $0 + $1.durationMs } }
}

public enum MockReviewTone: Sendable { case good, warn, bad, info, mute }

/// 整页要画的报告级内容（Web `ReviewFacts`）：模拟面试和真实面试各自整理成这一份，复盘页只认它。
public struct MockReviewFacts: Sendable {
    /// 语音表达卡：真实面试没有这张卡；模拟面试文字作答时留占位
    public enum Voice: Sendable { case hidden, missing, metrics(JSONValue) }
    public struct Check: Equatable, Sendable {
        public struct Item: Equatable, Sendable { public var claim: String, verdict: String; public var note: String? }
        /// not_requested / not_applicable / completed / failed
        public var status: String
        public var items: [Item]
    }
    public struct Source: Equatable, Sendable {
        /// 长期记忆接口认场次用的参数名
        public var key: String, id: String, revision: String
        /// 第一场模拟面试：第一次打开时压暗整页只亮长期记忆那一块
        public var first: Bool
    }
    public var layout: MockReviewModel.Layout
    public var meta: String, title: String
    public var headline: String, summary: String?
    public var score: Int
    public var verdict: MockReviewModel.Tag?
    public var metrics: [MockReviewModel.Metric]
    public var plan: [MockReviewModel.Plan]
    /// 改进计划能不能打勾
    public var planToggle: Bool
    public var abilities: [MockReviewModel.Ability], missing: [String]
    public var voice: Voice
    public var check: Check
    public var memory: Source
}

private extension JSONValue {
    /// 字段的值；没有或是 null 都当没有
    func some(_ key: String) -> JSONValue? { self[key].flatMap { $0 == .null ? nil : $0 } }
    func number(_ key: String) -> Double? { some(key)?.numberValue }
}

public enum MockReviewModel {
    public enum Layout: Sendable { case full, few, practice, single }

    // MARK: 逐题

    private static let styles = ["experience": "项目经历", "principle": "原理", "tradeoff": "方案取舍", "scenario": "场景", "design": "开放设计", "behavioral": "行为", "motivation": "动机"]
    private static let probeResult = ["hit": "回答到位", "partial": "答到一部分", "miss": "未答出"]

    static func clean(_ text: String?) -> String? {
        guard let value = text?.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
    static func quoted(_ text: String?) -> String? {
        clean(text.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "“”\"").union(.whitespacesAndNewlines)) }).map { "“\($0)”" }
    }
    static func round(_ value: Double) -> Int { Int((value + 0.5).rounded(.down)) }
    static func followTag(_ no: Int?) -> String? { no.flatMap { $0 > 0 ? "第 \($0) 次追问" : nil } }

    public static func items(_ detail: JSONValue, context: JSONValue?) -> [MockReviewItem] {
        guard let report = detail.some("report") else { return [] }
        return MockMap.rounds(detail).enumerated().map { item(detail, report, $0.element, no: $0.offset + 1, context: context) }
    }

    private static func item(_ detail: JSONValue, _ report: JSONValue, _ round: MockMap.Round, no: Int, context: JSONValue?) -> MockReviewItem {
        let main = round.main, sequence = main["sequence_no"]?.integer ?? 0
        let fromReport = (report["questions"]?.items ?? []).first { $0["sequence_no"]?.integer == sequence }
        var evaluation = fromReport
        if case .object(var base)? = fromReport, case .object(let latest)? = main["evaluation"] {
            for (key, value) in latest where key != "topic" && key != "sequence_no" { base[key] = value }
            evaluation = .object(base)
        }
        let intro = round.intro || fromReport?["is_intro"]?.bool == true
        let target = evaluation?.number("target_depth").map { Int($0) }.flatMap { $0 == 0 ? nil : $0 } ?? Int(MockMap.diffLevel[detail.text("difficulty")] ?? 3)
        let userDepth = main.some("evaluation")?.number("user_depth").map { Int($0) }
        let capped = evaluation?.some("score_basis")?["capped"]?.bool == true && userDepth == nil
        let level: Int? = evaluation.map { value in
            if capped { return 0 }
            return userDepth ?? (value["skipped"]?.bool == true ? 0 : max(0, min(5, value["achieved_depth"]?.integer ?? 0)))
        }
        let layered = !intro && detail.text("interview_type") != "hr" && evaluation?.text("depth_status") != "not_scored"
        let retest = main.some("practised") != nil || main.some("origin") != nil
        let style = intro ? "开场" : styles[main.text("question_style")] ?? (main.text("anchor_kind") == "resume" ? "项目经历" : "专业")
        let signals = (evaluation?["signals"]?.items ?? []).filter { $0.text("verdict") != "not_probed" }
        let errors = evaluation?["factual_errors"]?.items.count ?? 0
        let previous = (context?["questions"]?.items ?? []).first { $0.display("ref") == "\(sequence)" }?.number("previous_score")
        return MockReviewItem(
            id: main.display("id"), no: no, sequence: sequence, intro: intro, label: retest && !intro ? "复测" : style, style: style, retest: retest,
            title: evaluation?.text("title").nonEmptyValue ?? (intro ? "自我介绍" : main.text("topic").nonEmptyValue ?? String(main.text("content").prefix(16))),
            question: askOnly(main.text("content")),
            score: evaluation?.number("score").map(Self.round), previousScore: previous.map(Self.round),
            outcome: userDepth.map { target - $0 <= 0 ? .reached : target - $0 == 1 ? .oneShort : .missed } ?? outcome(evaluation, target),
            level: level, target: layered ? target : nil, follows: round.turns.count - 1,
            conclusion: evaluation?.text("conclusion").nonEmptyValue, conclusionDetail: evaluation?.text("conclusion_detail").nonEmptyValue,
            good: good(evaluation), fixes: fixes(evaluation),
            annotated: evaluation?.some("good_points") != nil || evaluation?.some("improvements") != nil,
            probes: probes(evaluation, round.turns.count - 1),
            turns: round.turns.map { turn in
                MockReviewItem.Turn(id: turn.display("id"), ask: turn.text("content"),
                                    answer: turn.text("answer_status") == "answered" ? clean(turn.text("answer_text")) : nil,
                                    durationMs: turn.number("audio_duration_ms") ?? 0, hasRecording: turn["has_recording"]?.bool == true,
                                    time: CareerApplication.date(turn.text("answered_at")).map { Beijing.text($0, "HH:mm", locale: Beijing.posix) },
                                    skipped: turn.text("answer_status") == "skipped")
            },
            signalsHit: signals.filter { $0.text("verdict") != "miss" }.count, signalsAsked: signals.count, errorCount: errors,
            reference: clean(evaluation?.text("reference_answer")))
    }

    private static func outcome(_ evaluation: JSONValue?, _ target: Int) -> MockReviewItem.Outcome {
        guard let evaluation else { return .unrecorded }
        if let given = evaluation.text("outcome").nonEmptyValue { return MockReviewItem.Outcome(rawValue: given) ?? .unrecorded }
        if evaluation["skipped"]?.bool == true { return .missed }
        let gap = target - max(0, min(5, evaluation["achieved_depth"]?.integer ?? 0))
        return gap <= 0 ? .reached : gap == 1 || evaluation.text("depth_status") == "not_probed" ? .oneShort : .missed
    }

    private static func probes(_ evaluation: JSONValue?, _ follows: Int) -> String {
        guard follows > 0 else { return "本题没有追问。" }
        let probes = evaluation?["probes"]?.items ?? []
        guard probes.count == follows else { return "共 \(follows) 次。" }
        return "共 \(follows) 次：" + probes.enumerated().map { "第 \($0.offset + 1) 次（\($0.element.text("label"))）\(probeResult[$0.element.text("result")] ?? "")" }.joined(separator: "；") + "。"
    }

    private static func good(_ evaluation: JSONValue?) -> [MockReviewItem.Good] {
        guard let evaluation else { return [] }
        if let points = evaluation.some("good_points") {
            return points.items.map { point in
                let follow = point.number("follow_up").map { Int($0) }
                return .init(text: point.text("text"), quote: quoted(point.text("quote")), tag: point["bonus"]?.bool == true ? "加分项" : followTag(follow), raw: clean(point.text("quote")), followUp: follow)
            }
        }
        return (evaluation["highlights"]?.items ?? []).prefix(3).compactMap(\.stringValue).map { .init(text: $0, quote: nil, tag: nil, raw: nil, followUp: nil) }
    }

    private static func fixes(_ evaluation: JSONValue?) -> [MockReviewItem.Fix] {
        guard let evaluation else { return [] }
        if let list = evaluation.some("improvements") {
            return list.items.map { item in
                let kind = item.text("kind"), follow = item.number("follow_up").map { Int($0) }
                return .init(title: item.text("title"), fact: kind == "fact", tag: kind == "fact" ? "事实错误" : kind == "expression" ? "表达" : followTag(follow),
                             quote: quoted(item.text("quote")), fix: item.text("fix").nonEmptyValue, raw: clean(item.text("quote")), followUp: follow)
            }
        }
        // 更早的报告：说错的地方带原话和正确说法，其余只有一句短板
        let errors = (evaluation["error_details"]?.items ?? []).map {
            MockReviewItem.Fix(title: $0.text("description"), fact: true, tag: "事实错误", quote: quoted($0.text("evidence")), fix: $0.text("correction").nonEmptyValue, raw: clean($0.text("evidence")), followUp: nil)
        }
        let weak = (evaluation["weaknesses"]?.items ?? []).compactMap(\.stringValue).map { MockReviewItem.Fix(title: $0, fact: false, tag: nil, quote: nil, fix: nil, raw: nil, followUp: nil) }
        return Array((errors + weak).prefix(4))
    }

    private static let lead = try? NSRegularExpression(pattern: "^\\s*(?:好的?|嗯|行|那好|明白了?|了解了?|OK|ok|面试继续|我们继续|继续|接下来)[^。！？!?]{0,12}[。！!]\\s*(.+[?？][\\s\\S]*)$")

    /// 题头只放问题本身：面试官开场的过渡短句（如“好，我们换个方向。”）去掉，只在后面还有问句时才去。
    public static func askOnly(_ text: String) -> String {
        guard let match = lead?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(match.range(at: 1), in: text) else { return text }
        return text[range].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 整页

    public static func layout(_ detail: JSONValue, _ items: [MockReviewItem]) -> Layout {
        if items.count <= 1 { return .single }
        if MockPracticeResult.isPractice(detail) { return .practice }
        return items.count < 5 ? .few : .full
    }

    /// 先打开哪一题：点过的，否则第一道没达标的非开场题，再否则第一道非开场题
    public static func firstOpen(_ items: [MockReviewItem], _ wanted: String?) -> MockReviewItem? {
        items.first { $0.id == wanted } ?? items.first { !$0.intro && $0.outcome.weak } ?? items.first { !$0.intro } ?? items.first
    }

    public static func duration(_ ms: Double) -> String {
        let seconds = Int((ms / 1000).rounded())
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }

    /// 结论标题按第一个逗号分成两句，后一句（主要问题）画线
    public static func headline(_ text: String) -> (lead: String, stress: String?) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = value.last, "。.".contains(last) { value.removeLast() }
        guard let at = value.firstIndex(where: { "，,".contains($0) }), at > value.startIndex, value.index(after: at) < value.endIndex else { return (value, nil) }
        return (String(value[...at]), String(value[value.index(after: at)...]))
    }

    private static func when(_ detail: JSONValue) -> String? {
        CareerApplication.date(detail.text("finished_at").nonEmptyValue ?? detail.text("created_at")).map { Beijing.text($0, "yyyy 年 M 月 d 日 HH:mm", locale: Beijing.posix) }
    }
    private static func minutes(_ detail: JSONValue) -> String? { MockMap.stats(detail).minutes.map { "\($0) 分钟" } }
    private static func answered(_ detail: JSONValue) -> String { detail.text("answer_mode") == "voice" ? "语音作答" : "文字作答" }
    static func join(_ parts: [String?]) -> String { parts.compactMap { $0?.nonEmptyValue }.joined(separator: " · ") }
    private static func role(_ detail: JSONValue) -> String? { detail.text("job_title").nonEmptyValue ?? detail.text("target_role").nonEmptyValue }
    private static func stage(_ detail: JSONValue) -> String { detail.text("stage_label").nonEmptyValue ?? MockMap.typeName(detail) }

    public static func meta(_ detail: JSONValue, _ items: [MockReviewItem], _ layout: Layout) -> String {
        let focus = detail.some("practice_focus"), experience = focus?.text("mode") == "experience"
        let kind = layout == .single && MockPracticeResult.isPractice(detail) ? "单题练习" : layout == .practice ? "专项练习" : experience ? "练经历" : "模拟面试"
        return join([kind, experience ? focus?.text("label") : nil, when(detail), answered(detail), MockMap.diffName[detail.text("difficulty")], "\(items.count) 题", minutes(detail)])
    }

    /// 完整问答记录页头那一行
    public static func recordMeta(_ detail: JSONValue) -> String {
        join([detail.text("company_name"), role(detail), when(detail), answered(detail), minutes(detail)])
    }

    public static func title(_ detail: JSONValue, _ items: [MockReviewItem], _ layout: Layout) -> String {
        if layout == .single, let first = items.first { return first.question }
        return "\(detail.text("company_name").nonEmptyValue ?? "通用练习") · \(role(detail) ?? stage(detail))"
    }

    public struct Metric: Equatable, Sendable { public let label: String; public let value: String }

    static func signed(_ value: Int) -> String { value >= 0 ? "+\(value) 分" : "\(value) 分" }

    public static func judged(_ items: [MockReviewItem]) -> [MockReviewItem] { items.filter { !$0.intro && $0.outcome != .unrecorded } }

    /// 结论卡底部一行；拿不到数的项不出现
    public static func metrics(_ detail: JSONValue, _ items: [MockReviewItem], _ layout: Layout, context: JSONValue?) -> [Metric] {
        let report = detail.some("report")
        let errors = items.reduce(0) { $0 + $1.errorCount }, hit = items.reduce(0) { $0 + $1.signalsHit }, asked = items.reduce(0) { $0 + $1.signalsAsked }
        let mistakes = Metric(label: "事实错误", value: errors > 0 ? "\(errors) 处" : "无")
        let covered = asked > 0 ? Metric(label: "要点覆盖", value: "\(hit) / \(asked)") : nil
        switch layout {
        case .single:
            let item = items.first
            var depth: Metric?, gain: Metric?
            if let level = item?.level, let target = item?.target { depth = Metric(label: "作答深度", value: "L\(level) / 要求 L\(target)") }
            if let score = item?.score, let before = item?.previousScore { gain = Metric(label: "较上次练习", value: signed(score - before)) }
            return [depth, mistakes, covered, gain].compactMap { $0 }
        case .practice:
            let compared = items.compactMap { item in item.score.flatMap { score in item.previousScore.map { score > $0 } } }
            return [mistakes, covered, compared.isEmpty ? nil : Metric(label: "较上次练这几题", value: "\(compared.filter { $0 }.count) / \(compared.count) 题提升")].compactMap { $0 }
        case .full, .few:
            let judged = judged(items), risks = report?.some("verdict")?["risk_flags"]?.items ?? []
            var nos: [Int] = []
            for flag in risks { if let no = no(items, flag["sequence_no"]?.integer ?? 0), !nos.contains(no) { nos.append(no) } }
            var coverage = covered
            if let value = report?.some("coverage"), let total = value["slots_total"]?.integer, total > 0 { coverage = Metric(label: "考察点覆盖", value: "\(value["slots_asked"]?.integer ?? 0) / \(total)") }
            var gain: Metric?
            if let before = context?.some("previous")?.number("score"), let score = report?.number("total_score") { gain = Metric(label: "较上次同类模拟", value: signed(round(score) - round(before))) }
            return [Metric(label: "达标题数", value: "\(judged.filter { $0.outcome == .reached }.count) / \(judged.count)"),
                    Metric(label: "风险项", value: risks.isEmpty ? "无" : nos.isEmpty ? "\(risks.count)" : "\(risks.count)（\(nos.map { "第 \($0) 题" }.joined(separator: "、"))）"),
                    coverage, gain].compactMap { $0 }
        }
    }

    public struct Tag: Equatable, Sendable { public let text: String; public let tone: MockReviewTone }

    /// 分数下面的小标签。复盘页把「接近目标」写作「有望通过」。
    public static func verdict(_ level: String?) -> Tag? {
        let found: (String, MockReviewTone)? = switch level {
        case "likely_pass": ("达到目标", .good)
        case "meets": ("达标", .good)
        case "promising": ("有望通过", .info)
        case "borderline": ("接近达标", .info)
        case "at_risk": ("还差一些", .warn)
        case "likely_fail": ("差距较大", .bad)
        case "below": ("未达标", .bad)
        default: nil
        }
        return found.map { Tag(text: $0.0, tone: $0.1) }
    }

    static func no(_ items: [MockReviewItem], _ sequence: Int) -> Int? { items.first { $0.sequence == sequence || $0.refs.contains(sequence) }?.no }

    public struct Plan: Equatable, Identifiable, Sendable { public let id: Int; public let title: String; public let ref: String?; public let done: Bool }

    /// 改进计划：最多四项；`ref` 是右侧的「第 N 题」或「简历」
    public static func plan(_ detail: JSONValue, _ items: [MockReviewItem]) -> [Plan] {
        plan(detail.some("report")?["actions"]?.items ?? [], refs: "question_refs", items, done: Set((detail["done_actions"]?.items ?? []).compactMap(\.numberValue).map { Int($0) }))
    }

    static func plan(_ actions: [JSONValue], refs: String, _ items: [MockReviewItem], done: Set<Int> = []) -> [Plan] {
        actions.prefix(4).enumerated().map { index, action in
            let number = (action[refs]?.items ?? []).lazy.compactMap { no(items, $0.integer) }.first
            let ref = action.text("kind") == "resume" ? "简历" : action.text("kind") == "material" ? "资料" : number.map { items.count == 1 ? "本题" : "第 \($0) 题" }
            return Plan(id: index, title: action.text("title"), ref: ref, done: done.contains(index))
        }
    }

    public struct Ability: Equatable, Identifiable, Sendable {
        public enum Level: String, Sendable {
            case strong, solid, weak
            public var name: String { switch self { case .strong: "扎实"; case .solid: "良好"; case .weak: "待加强" } }
            public var tone: MockReviewTone { self == .weak ? .warn : .good }
        }
        public let id: String, label: String
        public let level: Level
        public let comment: String
        /// 「第 N 题」，每道题都用到了写「全部 N 题」
        public let refs: [String]
    }

    public static func abilities(_ detail: JSONValue, _ items: [MockReviewItem]) -> (rows: [Ability], missing: [String]) {
        abilities(detail.some("report")?["competencies"]?.items ?? [], items)
    }

    static func abilities(_ list: [JSONValue], _ items: [MockReviewItem]) -> (rows: [Ability], missing: [String]) {
        let judged = items.filter { $0.outcome != .unrecorded }.count
        let label = { (item: JSONValue) in MockReview.dimensionLabels[item.text("key")] ?? item.text("key") }
        let rows = list.compactMap { item -> Ability? in
            guard item["assessed"]?.bool == true, let level = Ability.Level(rawValue: item.text("level")) else { return nil }
            let nos = Set((item["question_refs"]?.items ?? []).compactMap { no(items, $0.integer) }).sorted()
            let all = nos.count == judged && judged > 2
            return Ability(id: item.text("key"), label: label(item), level: level, comment: item.text("comment"), refs: all ? ["全部 \(judged) 题"] : nos.prefix(3).map { "第 \($0) 题" })
        }
        return (rows, list.filter { $0["assessed"]?.bool != true }.map(label))
    }

    public struct Voice: Equatable, Identifiable, Sendable { public var id: String { label }; public let label: String, value: String, unit: String; public let ref: String?; public let ok: Bool }

    public static func voice(_ metrics: JSONValue) -> [Voice] {
        let range = { (key: String) -> [Double]? in
            let values = metrics.some("reference")?[key]?.items.compactMap(\.numberValue) ?? []
            return values.count == 2 ? values : nil
        }
        let ok = { (value: Double, range: [Double]?) in range.map { value >= $0[0] && value <= $0[1] } ?? true }
        let speed = metrics.number("chars_per_minute") ?? 0, pauses = metrics.number("long_pauses") ?? 0, filler = metrics.number("filler_ratio") ?? 0
        let a = range("chars_per_minute"), b = range("long_pauses"), c = range("filler_ratio")
        return [Voice(label: "语速", value: "\(round(speed))", unit: "字/分", ref: a.map { "参考 \(round($0[0]))–\(round($0[1]))" }, ok: ok(speed, a)),
                Voice(label: "长停顿", value: "\(round(pauses))", unit: "次", ref: b.map { "参考 ≤ \(round($0[1])) 次" }, ok: ok(pauses, b)),
                Voice(label: "口头禅占比", value: String(format: "%.1f%%", filler * 100), unit: "", ref: c.map { "参考 ≤ \(round($0[1] * 100))%" }, ok: ok(filler, c))]
    }

    /// 简历核对的结论
    public static func checkName(_ verdict: String) -> (text: String, bad: Bool) {
        switch verdict {
        case "consistent": ("一致", false)
        case "conflict": ("不一致", true)
        case "stronger_in_material", "material_stronger": ("资料更有力", false)
        case "unsupported": ("无依据", true)
        default: (verdict, false)
        }
    }

    // MARK: 模拟面试 → 整页

    public static func facts(_ detail: JSONValue, _ items: [MockReviewItem], context: JSONValue?) -> MockReviewFacts {
        let report = detail.some("report"), layout = layout(detail, items), able = abilities(detail, items), check = report?.some("fact_check")
        return MockReviewFacts(
            layout: layout, meta: meta(detail, items, layout), title: title(detail, items, layout),
            headline: report?.text("headline") ?? "", summary: report?.text("summary").nonEmptyValue, score: round(report?.number("total_score") ?? 0),
            verdict: verdict(report?["verdict"]?.text("level")), metrics: metrics(detail, items, layout, context: context),
            plan: plan(detail, items), planToggle: true, abilities: able.rows, missing: able.missing,
            voice: report?.some("voice_metrics").map { .metrics($0) } ?? .missing,
            check: .init(status: check?.text("status").nonEmptyValue ?? "not_applicable", items: check?.text("status") == "completed" ? (check?["items"]?.items ?? []).map {
                .init(claim: $0.text("claim"), verdict: $0.text("verdict"), note: $0.text("note").nonEmptyValue ?? $0.text("quote").nonEmptyValue)
            } : []),
            memory: .init(key: "mock_interview_id", id: detail.display("id"), revision: detail.display("lock_version"), first: context?.number("past_count") == 0))
    }

    /// 单题详情的眉题：第 3 题 · 原理 · 复测，上次 38 分
    public static func eyebrow(_ item: MockReviewItem) -> String {
        let last = item.previousScore.map { "上次 \($0) 分" }
        return join(["第 \(item.no) 题", item.style, item.retest ? ["复测", last].compactMap { $0 }.joined(separator: "，") : last])
    }

    /// 题目下面的一句结论
    public static func take(_ item: MockReviewItem) -> String? {
        if item.skipped { return "本题未作答。" }
        guard let text = clean(item.conclusion ?? item.conclusionDetail), let last = text.last else { return nil }
        return "。！？!?".contains(last) ? text : text + "。"
    }

    /// 一处问题合成一段话：你说了什么（灰）接正确的说法；没有原话时只写后半句
    public static func fixText(_ fix: MockReviewItem.Fix) -> (said: String?, fix: String?)? {
        let said = clean(fix.quote.map { String($0.dropFirst().dropLast()).replacingOccurrences(of: "[。．.，,；;]+$", with: "", options: .regularExpression) }).map { "你说“\($0)”。" }
        return said == nil && fix.fix == nil ? nil : (said, fix.fix)
    }

    // MARK: 长期记忆

    public struct Memory: Equatable, Identifiable, Sendable {
        public enum Tone: Sendable { case good, new, fix }
        public let id: String, tag: String, name: String, detail: String
        public let tone: Tone
    }

    /// 已稳固（练稳了的点、升了的等级）/ 新增（第一次记下的）/ 表达优化（说话习惯）、需要加强（降了的等级），每类最多两行。
    public static func memory(points: [JSONValue], levels: [JSONValue]) -> [Memory] {
        let progress = points.filter { $0.text("kind") == "progress" }.map {
            Memory(id: "p:" + $0.text("key"), tag: "已稳固", name: $0.some("target")?.text("label").nonEmptyValue ?? $0["observed"]?.text("text") ?? "", detail: $0["why"]?.text("text") ?? "", tone: .good)
        }
        let insight = points.filter { $0.text("kind") == "insight" }.map {
            Memory(id: "i:" + $0.text("key"), tag: "表达优化", name: $0["observed"]?.text("text") ?? "", detail: $0["next"]?.text("text") ?? "", tone: .fix)
        }
        let level = { (change: String, tag: String, tone: Memory.Tone, line: (JSONValue) -> String) in
            levels.filter { $0.text("change") == change }.map { Memory(id: "\(change):\($0.text("name"))", tag: tag, name: $0.text("name"), detail: line($0), tone: tone) }
        }
        let up = level("up", "已稳固", .good) { "从「\($0.text("before"))」升到「\($0.text("after"))」" }
        let down = level("down", "需要加强", .new) { "从「\($0.text("before"))」降到「\($0.text("after"))」" }
        let new = level("new", "新增", .new) { "第一次记下，目前「\($0.text("after"))」" }
        return Array((progress + up).prefix(2)) + new.prefix(2) + (insight + down).prefix(2)
    }

    /// 只留技术、知识点和题型，前后都说不准的不列；动了的排前面，最多八条。
    public static func levels(_ comparison: JSONValue?) -> [JSONValue] {
        guard let comparison, comparison["enabled"]?.bool == true, comparison["diarized"]?.bool != false else { return [] }
        let order = ["up": 0, "down": 1, "new": 2, "unsettled": 3, "same": 4]
        return Array((comparison["items"]?.items ?? []).filter {
            ["skill", "point", "type"].contains($0.text("kind")) && !($0.text("before") == "证据不足" && $0.text("after") == "证据不足")
        }.enumerated().sorted {
            let a = order[$0.element.text("change")] ?? 9, b = order[$1.element.text("change")] ?? 9
            return a != b ? a < b : $0.offset < $1.offset
        }.map(\.element).prefix(8))
    }
}
