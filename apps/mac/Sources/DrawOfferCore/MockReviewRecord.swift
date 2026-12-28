import Foundation

/// 完整问答记录（Figma 09 · 09；Web `review/MockRecord.tsx`、`recordMarkdown.tsx`）：批注落在哪一轮、哪一段原话，
/// 以及回答按 md 排版时怎样保留批注画线。位置都按回答原文的字数记。
public enum MockReviewRecord {
    public struct Note: Equatable, Identifiable, Sendable {
        public let id: Int
        public let tone: MockReviewTone
        public let title: String
        public let detail: String?
        public let start: Int, end: Int
        public var mark: String { MockReviewRecord.circled(id) }
    }
    public struct Turn: Equatable, Identifiable, Sendable {
        public var id: String { turn.id }
        public let turn: MockReviewItem.Turn
        /// 0 是主问题，之后是第几次追问
        public let follow: Int
        public let notes: [Note]
    }
    public struct Block: Equatable, Identifiable, Sendable {
        public var id: String { item.id }
        public let item: MockReviewItem
        public let turns: [Turn]
    }

    static func circled(_ no: Int) -> String { (1...20).contains(no) ? String(UnicodeScalar(UInt32(0x245F + no))!) : "(\(no))" }

    /// 每道题的批注落到哪一轮、原话里的哪一段；找不到原话的不标（复盘页上照样有），重叠的只留先到的
    public static func blocks(_ items: [MockReviewItem]) -> [Block] {
        var counter = 0
        return items.map { item in
            typealias Found = (turn: Int, tone: MockReviewTone, title: String, detail: String?, start: Int, end: Int)
            var found: [Found] = []
            func place(_ raw: String?, _ followUp: Int?, _ tone: MockReviewTone, _ title: String, _ detail: String?) {
                guard let raw else { return }
                let order = (followUp.flatMap { item.turns.indices.contains($0) ? [$0] : nil } ?? []) + Array(item.turns.indices)
                for index in order {
                    guard let text = item.turns[index].answer, let range = text.range(of: raw, options: .literal) else { continue }
                    let start = text.distance(from: text.startIndex, to: range.lowerBound), end = start + text.distance(from: range.lowerBound, to: range.upperBound)
                    if found.contains(where: { $0.turn == index && $0.start < end && start < $0.end }) { return }
                    found.append((index, tone, title, detail, start, end))
                    return
                }
            }
            for point in item.good { place(point.raw, point.followUp, .good, point.text, nil) }
            for fix in item.fixes { place(fix.raw, fix.followUp, fix.fact ? .bad : .warn, fix.title, fix.fix) }
            let turns = item.turns.enumerated().map { index, turn in
                let notes = found.filter { $0.turn == index }.sorted { $0.start < $1.start }.map { entry -> Note in
                    counter += 1
                    return Note(id: counter, tone: entry.tone, title: entry.title, detail: entry.detail, start: entry.start, end: entry.end)
                }
                return Turn(turn: turn, follow: index, notes: notes)
            }
            return Block(item: item, turns: turns)
        }
    }

    // MARK: 回答排版

    /// 一小块可见文字；`note` 是盖在它上面的批注，`badge` 表示编号挂在它后面
    public struct Piece: Equatable, Sendable { public var text: String; public var bold = false; public var code = false; public var note: Note?; public var badge = false }
    public struct Paragraph: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case heading, text, bullet, ordered(Int) }
        public let kind: Kind
        public var pieces: [Piece]
    }

    private struct Run { var text: String; var start: Int; var bold = false; var code = false }
    private static let heading = try? NSRegularExpression(pattern: "^(#{1,6})[ \\t]+")
    private static let bullet = try? NSRegularExpression(pattern: "^[ \\t]*([-*+]|\\d{1,3}[.)])[ \\t]+")
    private static let closing = try? NSRegularExpression(pattern: "[ \\t]+#+[ \\t]*$")
    private static let inline = try? NSRegularExpression(pattern: "\\*\\*([^*\\n]+?)\\*\\*|__([^_\\n]+?)__|`([^`\\n]+)`")

    private static func match(_ regex: NSRegularExpression?, _ text: String) -> NSTextCheckingResult? { regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) }

    private static func runs(_ text: String, _ offset: Int) -> [Run] {
        var runs: [Run] = [], at = text.startIndex
        let place = { (index: String.Index) in offset + text.distance(from: text.startIndex, to: index) }
        for match in inline?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let whole = Range(match.range, in: text), let group = (1...3).first(where: { match.range(at: $0).location != NSNotFound }), let inner = Range(match.range(at: group), in: text) else { continue }
            if whole.lowerBound > at { runs.append(Run(text: String(text[at..<whole.lowerBound]), start: place(at))) }
            runs.append(Run(text: String(text[inner]), start: place(inner.lowerBound), bold: group < 3, code: group == 3))
            at = whole.upperBound
        }
        if at < text.endIndex { runs.append(Run(text: String(text[at...]), start: place(at))) }
        return runs
    }

    /// 回答原文 → 一段段文字；`notes` 必须按位置排好且互不重叠
    public static func paragraphs(_ source: String, notes: [Note]) -> [Paragraph] {
        var parsed: [(kind: Paragraph.Kind, runs: [Run])] = []
        var open = false, offset = 0
        for line in source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let start = offset
            offset += line.count + 1
            if line.trimmingCharacters(in: .whitespaces).isEmpty { open = false; continue }
            if let found = match(heading, line), let range = Range(found.range, in: line) {
                var body = String(line[range.upperBound...])
                if let tail = match(closing, body), let cut = Range(tail.range, in: body) { body = String(body[..<cut.lowerBound]) }
                parsed.append((.heading, runs(body, start + line.distance(from: line.startIndex, to: range.upperBound)))); open = false
                continue
            }
            if let found = match(bullet, line), let range = Range(found.range, in: line), let sign = Range(found.range(at: 1), in: line) {
                parsed.append((Int(line[sign].dropLast()).map { .ordered($0) } ?? .bullet, runs(String(line[range.upperBound...]), start + line.distance(from: line.startIndex, to: range.upperBound))))
                open = true
                continue
            }
            let lead = line.prefix { $0 == " " || $0 == "\t" }.count
            let isList = parsed.last.map { $0.kind != .text && $0.kind != .heading } ?? false
            if open, !isList || lead > 0 {
                // 同一段里的换行；列表项的续行去掉缩进
                parsed[parsed.count - 1].runs += [Run(text: "\n", start: -1)] + (isList ? runs(String(line.dropFirst(lead)), start + lead) : runs(line, start))
            } else {
                parsed.append((.text, runs(line, start))); open = true
            }
        }
        var result = parsed.map { Paragraph(kind: $0.kind, pieces: $0.runs.flatMap { cut($0, notes) }) }
        // 每条批注的编号挂在它最后一块可见文字后面
        var last: [Int: (Int, Int)] = [:]
        for (p, paragraph) in result.enumerated() { for (i, piece) in paragraph.pieces.enumerated() { if let note = piece.note { last[note.id] = (p, i) } } }
        for (p, i) in last.values { result[p].pieces[i].badge = true }
        return result
    }

    private static func cut(_ run: Run, _ notes: [Note]) -> [Piece] {
        guard run.start >= 0 else { return [Piece(text: run.text)] }
        let chars = Array(run.text), end = run.start + chars.count
        let edges = Set([run.start, end] + notes.flatMap { [$0.start, $0.end] }.filter { $0 > run.start && $0 < end }).sorted()
        return zip(edges, edges.dropFirst()).map { from, to in
            Piece(text: String(chars[(from - run.start)..<(to - run.start)]), bold: run.bold, code: run.code, note: notes.first { $0.start <= from && from < $0.end })
        }
    }

    // MARK: 全场录音

    /// 我的每段回答按顺序接着放
    public struct Segment: Equatable, Sendable { public let turnID: String; public let no: Int; public let follow: Int; public let ms: Double }
    /// 进度条一题一段：段长按这题回答的总时长
    public struct Group: Equatable, Sendable { public let no: Int; public let from: Double; public var ms: Double; public let first: Int }

    public static func segments(_ blocks: [Block]) -> [Segment] {
        blocks.flatMap { block in block.turns.filter { $0.turn.answer != nil && $0.turn.hasRecording }.map { Segment(turnID: $0.id, no: block.item.no, follow: $0.follow, ms: $0.turn.durationMs) } }
    }

    public static func groups(_ segments: [Segment]) -> [Group] {
        var list: [Group] = []
        for (index, segment) in segments.enumerated() {
            if let last = list.last, last.no == segment.no { list[list.count - 1].ms += segment.ms }
            else { list.append(Group(no: segment.no, from: list.last.map { $0.from + $0.ms } ?? 0, ms: segment.ms, first: index)) }
        }
        return list
    }
}
