import Foundation

extension NoteCard {
    /// 「岗位 · 轮次」
    public var heading: String { [jobTitle, roundLabel].filter { !$0.isEmpty }.joined(separator: " · ") }
    /// 面试日期里的「MM-DD」
    public var shortDate: String { interviewDate.count >= 10 ? String(interviewDate.prefix(10).suffix(5)) : interviewDate }
}

extension NoteContent {
    /// 照面经练一场会问几道题（不含反问）。
    public var practiceCount: Int { questions.filter { !Self.isReversePrompt($0.text) }.count }

    /// 「你有什么想问我的」这类反问，规则与后端 `interview_notes/service.py`、Web `isReversePrompt` 一致；
    /// 「这种设计有什么问题」这类技术题不能命中。
    static func isReversePrompt(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.unicodeScalars.count <= 40 else { return false }
        return [#"反问|(有什么|有没有|还有什么|还有没有|有啥|什么).{0,8}(想问|要问|问我|想了解)"#,
                #"^(那|最后|好的?|OK|ok)?[，,\s]*(你|您)?(还有|有)(什么|没有|啥)?(其他|别的)?问题(吗|么)?[？?。]?$"#]
            .contains { text.range(of: $0, options: .regularExpression) != nil }
    }
}

extension NoteFilters {
    /// 筛选浮层里选了几项（方向、公司、关键词不在浮层里）。
    public var panelCount: Int { rounds.count + employment.count + (since == nil ? 0 : 1) + (source == nil ? 0 : 1) + (hasFollowUp ? 1 : 0) }

    /// 只清掉浮层里的条件。
    public func panelCleared() -> NoteFilters {
        var next = NoteFilters()
        next.direction = direction; next.company = company; next.keyword = keyword
        return next
    }
}

/// 方向标签一行摆得下几个（Web `DirectionChips`）：放不下的收进「更多」，选中的方向始终露在外面。
public enum NoteDirections {
    public static let visible = 7

    /// `widths` 与方向一一对应；`extra` 是选中却不在列表里的方向的宽度。
    public static func fit(available: Double, gap: Double, all: Double, widths: [Double], more: Double, picked: Int?, extra: Double?) -> Int {
        var count = min(visible, widths.count)
        while count > 0 {
            var total = all + (extra.map { gap + $0 } ?? 0) + widths.prefix(count).reduce(0) { $0 + gap + $1 }
            if let picked, picked >= count { total += gap + widths[picked] }
            if count < widths.count { total += gap + more }
            if total <= available + 0.5 { break }
            count -= 1
        }
        return count
    }
}

/// 面经答案是模型写的轻量 Markdown：只认段落、列表、代码块和引用，标题降成加粗段落（Web `answerMarkdown`）。
public enum NoteAnswer {
    public enum Block: Equatable, Sendable {
        case text(String), bold(String), quote(String), code(String)
        /// `marker` 为 nil 是圆点，否则是「1.」；`depth` 是缩进层级
        case item(marker: String?, text: String, depth: Int)
    }

    public static func parse(_ source: String) -> [Block] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        var blocks: [Block] = []
        /// 上一行还在同一段里：相邻的普通文字接上去、段内换行
        var open = false
        var index = 0
        while index < lines.count {
            let line = lines[index], text = line.trimmingCharacters(in: .whitespaces)
            index += 1
            if text.isEmpty { open = false; continue }
            if text.hasPrefix("```") {
                var code: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.append(lines[index]); index += 1 }
                index += 1
                blocks.append(.code(code.joined(separator: "\n"))); open = false
            } else if let heading = text.firstMatch(of: /^#{1,6}\s+(.+)$/) {
                blocks.append(.bold(String(heading.1))); open = false
            } else if let item = text.firstMatch(of: /^(?:[-*+]|(\d{1,3})[.)])\s+(.+)$/) {
                let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                blocks.append(.item(marker: item.1.map { "\($0)." }, text: String(item.2), depth: min(3, indent / 2))); open = true
            } else if text.hasPrefix(">") {
                let quoted = text.drop { $0 == ">" || $0 == " " }
                if open, case .quote(let last)? = blocks.last { blocks[blocks.count - 1] = .quote(last + "\n" + quoted) } else { blocks.append(.quote(String(quoted))) }
                open = true
            } else if open, let last = blocks.last {
                switch last {
                case .text(let before): blocks[blocks.count - 1] = .text(before + "\n" + text)
                case .item(let marker, let before, let depth): blocks[blocks.count - 1] = .item(marker: marker, text: before + "\n" + text, depth: depth)
                case .quote(let before): blocks[blocks.count - 1] = .quote(before + "\n" + text)
                case .bold, .code: blocks.append(.text(text))
                }
            } else { blocks.append(.text(text)); open = true }
        }
        return blocks
    }
}

/// 对话里的面经引用（Web `noteQuote`）：服务端存下的 `description` 按行是「第几题 / 题干 / 追问：…」，刚发出的只有 `question_no`。
public struct NoteQuote: Equatable, Sendable {
    public let id: String
    public let label: String
    public let number: Int?
    public let question: String
    public let followUp: String

    public init?(_ context: JSONValue) {
        guard context.text("type") == "interview_note" else { return nil }
        let lines = context.text("description").components(separatedBy: "\n")
        id = context.text("id"); label = context.text("label")
        number = context["question_no"]?.numberValue.map(Int.init) ?? lines[0].firstMatch(of: /\d{1,2}/).flatMap { Int($0.0) }
        question = lines.count > 1 ? lines[1] : ""; followUp = lines.count > 2 ? lines[2] : ""
    }

    public var head: String { ["面经", label, number.map { "第 \($0) 题" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
}
