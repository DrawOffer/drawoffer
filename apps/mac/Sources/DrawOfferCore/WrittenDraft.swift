import Foundation

/// 录题页的一道题（Web `written/writtenDraft.ts`）：选项和选中的位置分开放，删改选项时作答跟着走；存的时候才换成字母。
public struct WrittenDraft: Equatable, Sendable, Identifiable {
    public struct Option: Equatable, Sendable, Identifiable {
        public let key: String
        public var text: String
        /// 照片里有这个选项但没认出来，不能当成没填的空选项丢掉。
        public var missing: Bool
        public var id: String { key }
        public init(text: String = "", missing: Bool = false) { key = UUID().uuidString; self.text = text; self.missing = missing }
        public var gap: Bool { (missing && text.written.isEmpty) || text.contains(WrittenDraft.unreadable) }
    }

    /// 照片里没认出来的地方，后端写成这几个字，页面标黄让用户补。
    public static let unreadable = "（未识别）"
    public static let letters = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J"]
    public static let types: [WrittenQuestion.Kind] = [.single, .multiple, .blank, .essay, .algorithm]

    public let key: String
    /// 已经保存过的题的编号。
    public var serverID: String?
    public var type: WrittenQuestion.Kind
    public var text: String
    public var options: [Option]
    public var picked: [String]
    public var reply: String
    /// `recognized` 或 `user`。
    public var source: String
    /// 识别出的对错。
    public var result: String?
    public var photo: String?
    public var id: String { key }

    public static func blank(_ type: WrittenQuestion.Kind = .single, photo: String? = nil) -> WrittenDraft {
        WrittenDraft(key: UUID().uuidString, serverID: nil, type: type, text: "", options: type.choice ? (0..<4).map { _ in Option() } : [],
                     picked: [], reply: "", source: "user", result: nil, photo: photo)
    }

    private static func build(_ type: WrittenQuestion.Kind, options: [String], answer: String?) -> WrittenDraft {
        var draft = WrittenDraft(key: UUID().uuidString, serverID: nil, type: type, text: "", options: [], picked: [], reply: "", source: "user", result: nil, photo: nil)
        guard type.choice else { draft.reply = answer ?? ""; return draft }
        let chosen = (answer ?? "").split(separator: ",").compactMap { letters.firstIndex(of: String($0)) }
        // 只记得选了哪个、不记得选项内容的题：空着的选项补到选中的那个
        let size = max(options.count, chosen.map { $0 + 1 }.max() ?? 0)
        draft.options = (0..<size).map { index in
            let text = index < options.count ? options[index] : ""
            let missing = text.isEmpty || text == unreadable
            return Option(text: missing ? "" : text, missing: missing)
        }
        draft.picked = chosen.map { draft.options[$0].key }
        return draft
    }

    private static let optionLine = try! NSRegularExpression(pattern: #"^([A-Ja-j])\s*[.、．:：)）]\s*(.+)$"#)

    private static func option(_ line: String) -> (letter: String, text: String)? {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = optionLine.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let letter = Range(match.range(at: 1), in: line), let text = Range(match.range(at: 2), in: line) else { return nil }
        return (line[letter].uppercased(), String(line[text]))
    }

    /// 分题型之前存的题：题干末尾按 A、B 排列的几行当作选项，作答是选项字母时才拆开。
    private static func legacy(text: String, answer: String?) -> WrittenDraft {
        let lines = text.components(separatedBy: "\n")
        let parsed = lines.map(option)
        let start = lines.indices.dropFirst().first { at in
            parsed[at...].enumerated().allSatisfy { index, line in index < letters.count && line?.letter == letters[index] }
        }
        let options = start.map { parsed[$0...].compactMap { $0?.text } } ?? []
        let upper = (answer ?? "").uppercased()
        let chosen = upper.range(of: #"^[A-J](?:[\s,，、]*[A-J])*$"#, options: .regularExpression) != nil
            ? Set(upper.map { String($0) }.filter { letters.contains($0) }).sorted() : []
        if let start, !options.isEmpty, (answer ?? "").isEmpty || (!chosen.isEmpty && chosen.allSatisfy { (letters.firstIndex(of: $0) ?? 0) < options.count }) {
            var draft = build(chosen.count > 1 ? .multiple : .single, options: options, answer: chosen.joined(separator: ","))
            draft.text = lines[..<start].joined(separator: "\n")
            return draft
        }
        var draft = build(.essay, options: [], answer: answer)
        draft.text = text
        return draft
    }

    public static func saved(_ question: WrittenQuestion) -> WrittenDraft {
        let raw = question.raw, answer = raw["answer"]?.stringValue
        var draft: WrittenDraft
        if question.kind == .other {
            draft = legacy(text: raw.text("question_text"), answer: answer)
        } else {
            draft = build(question.kind, options: question.options, answer: answer)
            draft.text = question.stem
        }
        draft.serverID = question.id
        return draft
    }

    /// 照片里认出来的一道题（`written-questions:extract`）。
    public static func read(_ question: JSONValue, photo: String?) -> WrittenDraft {
        let kind = WrittenQuestion.Kind(question["type"]?.stringValue)
        var draft = build(kind == .other ? .essay : kind, options: (question["options"]?.items ?? []).map { $0.stringValue ?? "" }, answer: question["answer"]?.stringValue)
        draft.text = question["stem"]?.stringValue ?? question.text("text")
        draft.source = "recognized"
        draft.result = question["result"]?.stringValue
        draft.photo = photo
        return draft
    }

    /// 换题型：选项和文字作答都留着，换回来还在；单选只留第一个选中的。
    public func with(type next: WrittenQuestion.Kind) -> WrittenDraft {
        var draft = self
        draft.type = next
        if next.choice && options.isEmpty { draft.options = Self.blank(next).options }
        if next == .single { draft.picked = Array(picked.prefix(1)) }
        return draft
    }

    public func toggling(_ option: String) -> WrittenDraft {
        var draft = self
        let on = picked.contains(option)
        if type == .single { draft.picked = on ? [] : [option] }
        else if on { draft.picked.removeAll { $0 == option } }
        else { draft.picked.append(option) }
        return draft
    }

    /// 空着的选项不存；选中的那个留下，只记得选了哪个字母、一个选项都没写的不留。
    private var keptOptions: [Option] {
        guard type.choice, options.contains(where: { !$0.text.written.isEmpty || $0.missing }) else { return [] }
        return options.filter { !$0.text.written.isEmpty || $0.missing || picked.contains($0.key) }
    }

    /// 什么都没填的题：不计数，也不保存。
    public var isBlank: Bool { text.written.isEmpty && keptOptions.isEmpty && (type.choice ? picked.isEmpty : reply.written.isEmpty) }

    private var answerValue: String? {
        guard type.choice else { return reply.written.nonEmptyValue }
        let kept = keptOptions
        return (kept.isEmpty ? options : kept).enumerated()
            .filter { picked.contains($0.element.key) && $0.offset < Self.letters.count }
            .map { Self.letters[$0.offset] }.joined(separator: ",").nonEmptyValue
    }

    /// `PUT .../written-questions` 里的一项；也用来比较内容有没有变。
    public var input: JSONValue {
        var fields: [String: JSONValue] = [
            "text": .string(text.written), "type": .string(type.rawValue),
            "options": .array(keptOptions.map { .string($0.text.written.nonEmptyValue ?? Self.unreadable) }),
            "answer": answerValue.map(JSONValue.string) ?? .null,
            "result": result.map(JSONValue.string) ?? .null, "source": .string(source),
        ]
        if let serverID { fields["id"] = .string(serverID) }
        return .object(fields)
    }

    /// 识别出的对错是照原来的作答判的，改了作答就不再算数。
    public func edited(to after: WrittenDraft) -> WrittenDraft {
        var draft = after
        if result != nil && answerValue != after.answerValue { draft.result = nil }
        return draft
    }

    /// 这道题还有几处没认出来。
    public var gaps: Int { (text.contains(Self.unreadable) ? 1 : 0) + (type.choice ? options.filter(\.gap).count : 0) }

    /// 题号顺序：先是原有的题，再按照片顺序。
    public static func inOrder(_ drafts: [WrittenDraft], photos: [WrittenPhoto]) -> [WrittenDraft] {
        func place(_ draft: WrittenDraft) -> Int { draft.photo.flatMap { id in photos.firstIndex { $0.id == id } } ?? -1 }
        return drafts.enumerated().map { (draft: $0.element, index: $0.offset, at: place($0.element)) }
            .sorted { $0.at != $1.at ? $0.at < $1.at : $0.index < $1.index }.map(\.draft)
    }
}

/// 上传的一张题目照片。
public struct WrittenPhoto: Equatable, Sendable, Identifiable {
    public let id: String
    public let url: URL
    public var reading: Bool
    /// 一道题都没认出来时的原因：`blurry` 或 `no_question`。
    public var reason: String?
    public init(url: URL) { id = UUID().uuidString; self.url = url; reading = true; reason = nil }

    public func gaps(in drafts: [WrittenDraft]) -> Int {
        if reading { return 0 }
        let own = drafts.filter { $0.photo == id }
        return own.isEmpty ? 1 : own.reduce(0) { $0 + $1.gaps }
    }
}

private extension String {
    var written: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
