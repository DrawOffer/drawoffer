import Foundation
import NaturalLanguage

/// 手绘画面里的文字排法（Web `sketch/speech.ts`）：按字宽估一段话多长、在词和词之间折行、放不下时缩一档字号。
public enum SketchText {
    private static func wide(_ char: Character) -> Double {
        guard let scalar = char.unicodeScalars.first else { return 0 }
        if scalar.value > 255 { return 1 }
        if char.isASCII, char.isUppercase || char.isNumber || "mw%@".contains(char) { return 0.62 }
        if char == " " { return 0.25 }
        return ".,:;'!|ilI()[]".contains(char) ? 0.3 : 0.53
    }
    /// 一段文字有几个字宽（全角算 1）。
    public static func width(_ text: String) -> Double { text.reduce(0) { $0 + wide($1) } }

    private static let closing = Set("，。、；：！？」』）》,.;:!?)"), stopped = Set("，。、；：！？」』）》,;:!?)")
    private static let leading = Set("与和及或并在把被将对从向为不没未要最更再先还请「『（《("), trailing = Set("的了着过者化性率器式型量级法们上中里后")
    private static func isHan(_ char: Character) -> Bool { char.unicodeScalars.first.map { (0x4E00...0x9FA5).contains($0.value) } ?? false }
    private static func isClosing(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy { closing.contains($0) } }

    /// 英文、数字连着的一串不从中间断开。
    static func units(_ text: String) -> [String] {
        var out: [String] = [], kind = 0
        for char in text {
            let next = char.isASCII && (char.isLetter || char.isNumber || "_+#./&'-".contains(char)) ? 1 : char.isWhitespace ? 2 : 0
            if next != 0, next == kind, !out.isEmpty { out[out.count - 1].append(char) } else { out.append(String(char)) }
            kind = next
        }
        return out
    }

    /// 按词分；空格、标点也各成一段，拼起来就是原文。
    static func words(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(.simplifiedChinese)
        var out: [String] = [], at = text.startIndex
        for range in tokenizer.tokens(for: text.startIndex..<text.endIndex) {
            out += text[at..<range.lowerBound].map(String.init)
            out.append(String(text[range]))
            at = range.upperBound
        }
        return out + text[at...].map(String.init)
    }

    /// 折行时不拆开的一段一段：连着的几个单字合回一段，落单的跟前面的词走。
    static func phrases(_ text: String) -> [String] {
        func single(_ segment: String?) -> Bool { segment.map { $0.count == 1 && isHan($0.first!) && !leading.contains($0.first!) } ?? false }
        let segments = words(text)
        var list: [String] = [], run = false
        for (i, segment) in segments.enumerated() {
            let last = list.last ?? "", bare = last.trimmingCharacters(in: .whitespaces)
            let one = single(segment), alone = bare.count == 1, ended = bare.last.map { stopped.contains($0) } ?? false
            let symbol = segment.count == 1 && !(segment.first!.isASCII && (segment.first!.isLetter || segment.first!.isNumber || segment == "_")) && !isHan(segment.first!) && !"「『（《(".contains(segment)
            let follows = segment.count == 1 && trailing.contains(segment.first!)
            let joined = one && !last.hasSuffix("的") && (run || !single(i + 1 < segments.count ? segments[i + 1] : nil))
            if !last.isEmpty, segment.allSatisfy(\.isWhitespace) || isClosing(segment) || alone || (!ended && (symbol || follows || joined)) {
                list[list.count - 1] += segment
                run = one && (run || alone)
            } else {
                list.append(segment)
                run = one
            }
        }
        return list
    }

    private static func clauses(_ text: String) -> [String] {
        var out: [String] = [""]
        for char in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            out[out.count - 1].append(char)
            if char == "，" || char == "；" { out.append("") }
        }
        return out.filter { !$0.isEmpty }
    }
    private static func trimEnd(_ text: String) -> String { String(text.reversed().drop(while: \.isWhitespace).reversed()) }
    private static func trimStart(_ text: String) -> String { String(text.drop(while: \.isWhitespace)) }

    /// 把一句话折成行：先在逗号处分开，每行至多 limit 个字宽，标点不放在行首。
    static func wrap(_ clauses: [String], _ limit: Double, last: Double? = nil) -> [String] {
        var lines: [String] = []
        for (index, clause) in clauses.enumerated() {
            var line = ""
            let most = index == clauses.count - 1 ? last ?? limit : limit
            for unit in phrases(clause).flatMap({ width($0.trimmingCharacters(in: .whitespaces)) > limit ? units($0) : [$0] }) {
                var next = trimEnd(line + unit)
                if let last = next.last, "，。、；：！？…".contains(last) { next.removeLast() }
                if !line.isEmpty, width(next) > most, !isClosing(unit) { lines.append(trimEnd(line)); line = trimStart(unit) } else { line += unit }
            }
            if !line.allSatisfy(\.isWhitespace) { lines.append(trimEnd(line)) }
        }
        return lines
    }

    /// 小绘气泡里的一句话：逗号处换行，每行至多 `limit` 个字宽，末行至多 `last`（给箭头留位置）。
    public static func speech(_ text: String, limit: Double, last: Double) -> [String] { wrap(clauses(text), limit, last: last) }

    public struct Fit: Equatable, Sendable { public var size: Double; public var lines: [String] }

    /// 装得下就用原字号，装不下按给的字号依次缩小；都装不下时用最小的一档截断。
    public static func fit(_ text: String, box: Double, sizes: [Double], most: Int) -> Fit {
        let whole = [text.trimmingCharacters(in: .whitespacesAndNewlines)]
        for size in sizes {
            for parts in [clauses(text), whole] {
                let lines = wrap(parts, box / size)
                if lines.count <= most { return Fit(size: size, lines: lines) }
            }
        }
        let size = sizes.last ?? 14
        var lines = Array(wrap(whole, box / size).prefix(most))
        var last = lines.last ?? ""
        while !last.isEmpty, width(last + "…") > box / size { last.removeLast() }
        while let end = last.last, "，、；".contains(end) || end.isWhitespace { last.removeLast() }
        lines[lines.count - 1] = last + "…"
        return Fit(size: size, lines: lines)
    }

    /// 至多两行的一段话：在逗号处断开时两行差得太多，就换成差不多长的两行。
    public static func pair(_ text: String, box: Double, sizes: [Double]) -> Fit {
        let fit = fit(text, box: box, sizes: sizes, most: 2), most = box / fit.size
        func gap(_ lines: [String]) -> Double { abs(width(lines[0]) - width(lines[1])) }
        guard fit.lines.count > 1, !fit.lines[1].hasSuffix("…"), gap(fit.lines) > most / 3 else { return fit }
        let units = phrases(text.trimmingCharacters(in: .whitespacesAndNewlines))
        var best = fit.lines
        for i in 1..<max(1, units.count) {
            let next = [trimEnd(units[..<i].joined()), trimStart(units[i...].joined())]
            if next.allSatisfy({ width($0) <= most }), gap(next) < gap(best) { best = next }
        }
        return Fit(size: fit.size, lines: best)
    }

    public struct Asked: Equatable, Sendable { public var size, line, first: Double; public var lines: [String] }
    /// 面试官的话：一般两行，长的缩小字号，再长就截断。`first` 是第一行的基线。
    public static func asked(_ text: String, box: Double = 494) -> Asked {
        let sizes: [(size: Double, line: Double, first: Double, most: Int)] = [(36, 46, 189, 2), (32, 44, 189, 2), (28, 40, 189, 2), (24, 32, 177, 3), (21, 29, 179, 3)]
        let given = text.components(separatedBy: "\n"), joined = given.joined()
        for one in sizes {
            let lines = given.count > 1 ? given : fit(text, box: box, sizes: [one.size], most: 99).lines
            if lines.count <= one.most, lines.allSatisfy({ width($0) * one.size <= box + one.size }) { return Asked(size: one.size, line: one.line, first: one.first, lines: lines) }
            // 逗号多的句子按分句放不下时连着排
            let packed = fit(joined, box: box, sizes: [one.size], most: one.most).lines
            if packed.last?.hasSuffix("…") != true { return Asked(size: one.size, line: one.line, first: one.first, lines: packed) }
        }
        let last = sizes[sizes.count - 1]
        return Asked(size: last.size, line: last.line, first: last.first, lines: fit(joined, box: box, sizes: [last.size], most: last.most).lines)
    }
}
