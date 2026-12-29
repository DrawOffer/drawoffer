import AppKit
import DrawOfferCore
import SwiftUI

/// 一段话，`words` 里出现过的词后面涂荧光笔（Web `Marked` + `.ps-col mark`）。量高和画出来用同一套排版（TextKit），笔迹才能对准字。
struct CareerMarkedText: View {
    let text: String
    let words: [String]
    var size: CGFloat = 14
    var height: CGFloat = 22
    var serif = false
    var color: Color = V3.sub
    var lines = 2
    /// 笔迹图有多高（笔迹只占中间一半），以及往下挪多少
    var ink: CGFloat = 32
    var shift: CGFloat = 0

    var body: some View {
        MarkedLines(text: text, marks: CareerMarks.ranges(in: text, words: words), font: serif ? NSFont(name: "LinkResumeLibrarySerif-SemiBold", size: size) ?? .systemFont(ofSize: size) : .systemFont(ofSize: size),
                    height: height, color: NSColor(color), lines: lines, ink: ink, shift: shift)
            .help(text).accessibilityLabel(text)
    }
}

private struct MarkedLines: NSViewRepresentable {
    let text: String
    let marks: [NSRange]
    let font: NSFont
    let height: CGFloat
    let color: NSColor
    let lines: Int
    let ink: CGFloat, shift: CGFloat

    func makeNSView(context: Context) -> MarkedLinesView { MarkedLinesView() }
    func updateNSView(_ view: MarkedLinesView, context: Context) { view.show(self) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarkedLinesView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        nsView.show(self)
        return CGSize(width: width, height: nsView.measure(width))
    }

    var string: NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = height; style.maximumLineHeight = height
        let lift = (height - (font.ascender - font.descender)) / 2
        return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style, .baselineOffset: lift])
    }
}

private final class MarkedLinesView: NSView {
    private let storage = NSTextStorage(), manager = NSLayoutManager(), container = NSTextContainer(size: .zero)
    private var shown: MarkedLines?
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        container.lineFragmentPadding = 0; container.lineBreakMode = .byTruncatingTail
        manager.addTextContainer(container); storage.addLayoutManager(manager)
        clipsToBounds = false
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ next: MarkedLines) {
        if let shown, shown.text == next.text, shown.marks == next.marks, shown.font == next.font, shown.color == next.color, shown.lines == next.lines { return }
        shown = next
        container.maximumNumberOfLines = next.lines
        storage.setAttributedString(next.string)
        needsDisplay = true
    }

    func measure(_ width: CGFloat) -> CGFloat {
        container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        return ceil(manager.usedRect(for: container).height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let shown else { return }
        _ = measure(bounds.width)
        let glyphs = manager.glyphRange(for: container)
        if let pen = BundledImage.named("highlight", "svg", in: "Career/Sheet") {
            for mark in shown.marks {
                let range = NSIntersectionRange(manager.glyphRange(forCharacterRange: mark, actualCharacterRange: nil), glyphs)
                guard range.length > 0 else { continue }
                manager.enumerateEnclosingRects(forGlyphRange: range, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                    pen.draw(in: NSRect(x: rect.midX - rect.width * 0.54, y: rect.midY - shown.ink / 2 + shown.shift, width: rect.width * 1.08, height: shown.ink),
                             from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
            }
        }
        manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
    }
}
