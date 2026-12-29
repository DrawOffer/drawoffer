import AppKit
import DrawOfferCore
import SwiftUI

/// 完整问答记录里的一段回答：按 md 排版，被批注的原话涂下半截荧光笔并跟一个编号，可以选中复制。
/// 量高、量批注高度和画出来用同一套排版（TextKit），批注才能和画线的那行对齐。
final class MockRecordText: @unchecked Sendable {
    fileprivate static let note = NSAttributedString.Key("drawoffer.note"), code = NSAttributedString.Key("drawoffer.code")

    let string: NSAttributedString
    fileprivate let tones: [Int: NSColor]
    fileprivate let line: CGFloat
    private let noteIDs: [Int]
    private let lock = NSLock()
    private var measured: [CGFloat: (height: CGFloat, tops: [Int: CGFloat])] = [:]

    init(_ answer: String, notes: [MockReviewRecord.Note], size: CGFloat = 14, line: CGFloat = 24) {
        tones = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, NSColor($0.tone.color)) })
        noteIDs = notes.map(\.id)
        self.line = line
        let result = NSMutableAttributedString()
        let paragraphs = MockReviewRecord.paragraphs(answer, notes: notes)
        let isItem = { (kind: MockReviewRecord.Paragraph.Kind) in kind != .text && kind != .heading }
        for (index, paragraph) in paragraphs.enumerated() {
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = line; style.maximumLineHeight = line
            var marker: String?
            switch paragraph.kind {
            case .bullet: marker = "•"
            case .ordered(let no): marker = "\(no)."
            default: break
            }
            let next = paragraphs.indices.contains(index + 1) ? paragraphs[index + 1] : nil
            if let next { style.paragraphSpacing = isItem(paragraph.kind) && isItem(next.kind) ? 4 : 10 }
            let base = { (bold: Bool) in NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular) }
            if let marker {
                style.headIndent = 20; style.tabStops = [NSTextTab(textAlignment: .left, location: 20)]; style.defaultTabInterval = 20
                result.append(NSAttributedString(string: marker + "\t", attributes: [.font: base(false), .foregroundColor: NSColor(V3.fnt), .paragraphStyle: style]))
            }
            for piece in paragraph.pieces {
                var attributes: [NSAttributedString.Key: Any] = [.font: piece.code ? NSFont.monospacedSystemFont(ofSize: size - 1, weight: .regular) : base(piece.bold || paragraph.kind == .heading),
                                                                 .foregroundColor: NSColor(V3.txt), .paragraphStyle: style]
                if piece.code { attributes[Self.code] = true }
                if let note = piece.note { attributes[Self.note] = note.id }
                // 段内换行用行分隔符，不算新段落
                result.append(NSAttributedString(string: piece.text.replacingOccurrences(of: "\n", with: "\u{2028}"), attributes: attributes))
                if piece.badge, let note = piece.note {
                    attributes[Self.code] = nil; attributes[.font] = base(false); attributes[.foregroundColor] = NSColor(note.tone.color)
                    result.append(NSAttributedString(string: note.mark, attributes: attributes))
                }
            }
            if next != nil { result.append(NSAttributedString(string: "\n", attributes: [.font: base(false), .paragraphStyle: style])) }
        }
        string = result
    }

    /// 这个宽度下的高度，和每条批注编号所在那行的顶边
    func measure(_ width: CGFloat) -> (height: CGFloat, tops: [Int: CGFloat]) {
        let width = max(1, width.rounded(.down))
        lock.lock(); defer { lock.unlock() }
        if let hit = measured[width] { return hit }
        let storage = NSTextStorage(attributedString: string), manager = NSLayoutManager(), container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container); storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        var tops: [Int: CGFloat] = [:]
        storage.enumerateAttribute(Self.note, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let id = value as? Int, range.length > 0 else { return }
            let glyph = manager.glyphIndexForCharacter(at: range.upperBound - 1)
            tops[id] = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }
        let value = (ceil(manager.usedRect(for: container).height), tops)
        if measured.count > 8 { measured.removeAll() }
        measured[width] = value
        return value
    }
}

/// 荧光笔只涂行高的下半截，行内代码垫一块纸色；其余照常画。
private final class MockMarkLayoutManager: NSLayoutManager {
    var tones: [Int: NSColor] = [:]
    var hot: Int?
    /// 行高；多出来的高度在字的上面，底色跟着往下挪
    var line: CGFloat = 24
    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        if let storage = textStorage, let container = textContainers.first {
            let chars = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let fill = { (range: NSRange, color: NSColor, top: CGFloat, height: CGFloat, radius: CGFloat) in
                color.setFill()
                self.enumerateEnclosingRects(forGlyphRange: self.glyphRange(forCharacterRange: range, actualCharacterRange: nil), withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                    let box = NSRect(x: rect.minX + origin.x, y: rect.minY + origin.y + top, width: rect.width, height: height)
                    NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius).fill()
                }
            }
            storage.enumerateAttribute(MockRecordText.code, in: chars) { value, range, _ in if value != nil { fill(range, NSColor(Color(hex: 0xFAF9F5)), line - 22, 20, 4) } }
            storage.enumerateAttribute(MockRecordText.note, in: chars) { value, range, _ in
                if let id = value as? Int, let tone = tones[id] { fill(range, tone.withAlphaComponent(id == hot ? 0.4 : 0.2), line - 10.5, 8.5, 0) }
            }
        }
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }
}

private final class MockRecordNSTextView: NSTextView {
    var onHot: (Int?) -> Void = { _ in }
    private var area: NSTrackingArea?
    private var last: Int?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let next = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(next); area = next
    }
    private func tell(_ id: Int?) { if id != last { last = id; onHot(id) } }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let manager = layoutManager, let container = textContainer, let storage = textStorage, storage.length > 0 else { return }
        let point = convert(event.locationInWindow, from: nil)
        let glyph = manager.glyphIndex(for: point, in: container)
        guard manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point) else { tell(nil); return }
        tell(storage.attribute(MockRecordText.note, at: min(storage.length - 1, manager.characterIndexForGlyph(at: glyph)), effectiveRange: nil) as? Int)
    }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); tell(nil) }
}

struct MockRecordTextView: NSViewRepresentable {
    let text: MockRecordText
    let hot: Int?
    let onHot: (Int?) -> Void

    func makeNSView(context: Context) -> NSTextView {
        let storage = NSTextStorage(), manager = MockMarkLayoutManager(), container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0; container.widthTracksTextView = true
        manager.addTextContainer(container); storage.addLayoutManager(manager)
        let view = MockRecordNSTextView(frame: .zero, textContainer: container)
        view.isEditable = false; view.isSelectable = true; view.drawsBackground = false
        view.textContainerInset = .zero; view.isVerticallyResizable = false; view.isHorizontallyResizable = false
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        guard let view = view as? MockRecordNSTextView, let manager = view.layoutManager as? MockMarkLayoutManager else { return }
        view.onHot = onHot
        if context.coordinator.shown !== text {
            context.coordinator.shown = text
            manager.tones = text.tones; manager.line = text.line
            view.textStorage?.setAttributedString(text.string)
            view.setAccessibilityLabel(text.string.string)
        }
        let mine = hot.flatMap { text.tones[$0] == nil ? nil : $0 }
        if manager.hot != mine { manager.hot = mine; view.needsDisplay = true }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: text.measure(width).height)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var shown: MockRecordText? }
}
