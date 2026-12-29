import Foundation

/// 笔试复盘的数据（Web `progress/written/writtenReview.ts`）：每题的判定、按题型分组、错因一句话、需要复习的知识点、判题走到哪一步。
public struct WrittenQuestion: Equatable, Sendable, Identifiable {
    /// 分题型之前存的题没有题型，归到「其他」。
    public enum Kind: String, Sendable, CaseIterable {
        case single, multiple, blank, essay, algorithm, other
        public init(_ raw: String?) { self = raw.flatMap(Kind.init(rawValue:)) ?? .other }
        public var name: String {
            switch self {
            case .single: "单选"
            case .multiple: "多选"
            case .blank: "填空"
            case .essay: "解答"
            case .algorithm: "算法"
            case .other: "其他"
            }
        }
        public var choice: Bool { self == .single || self == .multiple }
    }
    /// none：作答了但还没有判定。
    public enum Mark: Sendable { case correct, wrong, blank, none }
    public struct Judge: Equatable, Sendable {
        public let outcome, reference, explanation: String
        public let mistake, quote, brief, briefKey, point: String?
    }
    public struct Option: Equatable, Sendable, Identifiable {
        public var id: String { letter }
        public let letter, text: String
        public let picked: Bool
        /// 判过之后：这个选项对、错；和判定无关的为 nil。
        public let right: Bool?
    }

    public static let letters = (0..<26).map { String(UnicodeScalar(65 + $0)!) }

    public let raw: JSONValue
    public let id: String
    public let no: Int
    public let kind: Kind
    public let stem: String
    public let options: [String]
    public let answer: String?
    public let correctness: String
    public let judge: Judge?
    public let outdated: Bool

    public init(_ raw: JSONValue) {
        self.raw = raw
        id = raw.display("id"); no = raw["question_no"]?.integer ?? 0
        kind = Kind(raw["question_type"]?.stringValue)
        let text = raw.text("question_text")
        stem = kind == .other ? text : raw["question_stem"]?.stringValue ?? text
        options = (raw["options"]?.items ?? []).compactMap(\.stringValue)
        answer = raw.text("answer").trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue
        correctness = raw.text("correctness")
        outdated = raw["judge_outdated"]?.bool ?? false
        judge = raw["judge"].flatMap { value in
            guard case .object = value else { return nil }
            func words(_ key: String) -> String? { value.text(key).trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue }
            return Judge(outcome: value.text("outcome"), reference: value.text("reference_answer"), explanation: value.text("explanation"),
                         mistake: words("mistake"), quote: words("mistake_quote"), brief: words("brief"), briefKey: words("brief_key"), point: words("point"))
        }
    }

    public var mark: Mark { correctness == "correct" ? .correct : correctness == "wrong" ? .wrong : answer == nil ? .blank : .none }

    static func letters(in value: String?) -> [String] { (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    /// 我的作答写成一行：选择题写选项内容。
    public var answerLine: String? {
        guard let answer else { return nil }
        guard kind.choice else { return answer.split(separator: "\n").first.map(String.init) }
        return Self.letters(in: answer).map { letter in
            Self.letters.firstIndex(of: letter).flatMap { options.indices.contains($0) ? options[$0].nonEmptyValue : nil } ?? letter
        }.joined(separator: "、")
    }

    /// 改判成答对的题：判定以用户的为准，模型写的错因不再显示。
    public var overruled: Bool {
        guard correctness == "correct", raw.text("mark_source") == "user", let judge, judge.outcome == "answered" else { return false }
        return judge.mistake != nil || (kind.choice && answer != judge.reference)
    }

    public var optionStates: [Option] {
        let picked = Self.letters(in: answer)
        let right = correctness == "correct" && !picked.isEmpty ? picked : Self.letters(in: judge?.reference)
        let size = max(options.count, (picked + right).compactMap { Self.letters.firstIndex(of: $0) }.map { $0 + 1 }.max() ?? 0)
        return (0..<min(size, 26)).map { index in
            let letter = Self.letters[index], mine = picked.contains(letter)
            return Option(letter: letter, text: options.indices.contains(index) ? options[index] : "", picked: mine,
                          right: right.contains(letter) ? true : mine && !right.isEmpty ? false : nil)
        }
    }

    /// 一句话错因，`key` 是里面的正确答案。
    public var mistakeLine: (text: String, key: String)? {
        guard let judge, mark == .wrong else { return nil }
        if kind.choice {
            let states = optionStates
            func names(_ list: [Option]) -> String { list.map { $0.text.nonEmptyValue ?? $0.letter }.joined(separator: "、") }
            let extra = names(states.filter { $0.picked && $0.right == false }), missed = names(states.filter { !$0.picked && $0.right == true })
            if !extra.isEmpty && !missed.isEmpty { return ("误选“\(extra)”，\(kind == .single ? "应为" : "漏选")“\(missed)”。", missed) }
            if !missed.isEmpty { return ("漏选“\(missed)”。", missed) }
            if !extra.isEmpty { return ("误选“\(extra)”。", "") }
        }
        return (judge.brief ?? judge.mistake).map { ($0, judge.briefKey ?? "") }
    }
}

public struct WrittenTest: Equatable, Sendable {
    public struct Progress: Equatable, Sendable { public let status: String; public let total, done: Int }
    public struct Tally: Equatable, Sendable {
        public var correct = 0, wrong = 0, blank = 0, none = 0
        public var judged: Int { correct + wrong }
    }
    public struct Group: Sendable, Identifiable {
        public let kind: WrittenQuestion.Kind
        public let questions: [WrittenQuestion]
        public let tally: Tally
        public var id: String { kind.rawValue }
        /// 一种题型右边写的结果：判过的写答对几题，没判过的写题数。
        public var result: String {
            tally.judged > 0 ? "\(tally.correct)/\(tally.judged)" : tally.blank == questions.count ? "未作答" : "\(questions.count) 题"
        }
    }
    public struct Point: Sendable, Identifiable {
        public let name: String
        public var questions: [WrittenQuestion]
        public var id: String { name.lowercased() }
        /// 第 3 题；同一个知识点错了几题时写第 3、7 题。
        public var place: String { "第 \(questions.map { String($0.no) }.joined(separator: "、")) 题" }
    }
    /// changed：判过之后又补了题或改了作答。
    public enum Phase: Sendable { case empty, new, judging, failed, changed, ready }

    public let questions: [WrittenQuestion]
    public let state: Progress?

    /// 场次列表和详情先后读回来，详情在时以详情为准。
    public init(session: JSONValue?, detail: JSONValue?) {
        questions = (detail?["session"]?["written_questions"]?.items ?? session?["written_questions"]?.items ?? []).map(WrittenQuestion.init)
        let judge = detail != nil ? detail?["session"]?["written_judge"] : session?["written_judge"]
        state = judge.flatMap { value in
            guard case .object = value else { return nil }
            return Progress(status: value.text("status"), total: value["total"]?.integer ?? 0, done: value["done"]?.integer ?? 0)
        }
    }

    public var unjudged: [WrittenQuestion] { questions.filter { $0.judge == nil } }
    public var judged: Bool { questions.contains { $0.judge != nil } }
    public var phase: Phase {
        if questions.isEmpty { return .empty }
        if state?.status == "judging" { return .judging }
        if unjudged.isEmpty { return .ready }
        if state?.status == "failed" { return .failed }
        return questions.contains { $0.judge != nil || $0.outdated } ? .changed : .new
    }

    public static func tally(_ questions: [WrittenQuestion]) -> Tally {
        questions.reduce(into: Tally()) { sum, item in
            switch item.mark { case .correct: sum.correct += 1; case .wrong: sum.wrong += 1; case .blank: sum.blank += 1; case .none: sum.none += 1 }
        }
    }
    public var tally: Tally { Self.tally(questions) }

    public var groups: [Group] {
        WrittenQuestion.Kind.allCases.compactMap { kind in
            let own = questions.filter { $0.kind == kind }
            return own.isEmpty ? nil : Group(kind: kind, questions: own, tally: Self.tally(own))
        }
    }

    /// 需要复习的知识点：答错的题考的那些，错得多的在前。
    public var points: [Point] {
        var list: [Point] = []
        for item in questions where item.mark == .wrong {
            guard let name = item.judge?.point else { continue }
            if let at = list.firstIndex(where: { $0.id == name.lowercased() }) { list[at].questions.append(item) } else { list.append(Point(name: name, questions: [item])) }
        }
        return list.enumerated().sorted { $0.element.questions.count != $1.element.questions.count ? $0.element.questions.count > $1.element.questions.count : $0.offset < $1.offset }.map(\.element)
    }

    /// 题单里先列哪两题：尽量挑不同题型。
    public static func pickTwo(_ list: [WrittenQuestion]) -> [WrittenQuestion] {
        guard let first = list.first else { return [] }
        let rest = list.dropFirst()
        return [first, rest.first { $0.kind != first.kind } ?? rest.first].compactMap { $0 }
    }
}
