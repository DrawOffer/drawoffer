import AppKit
import DrawOfferCore
import PDFKit

/// 在本机打开用户刚选的简历文件，画成一页图并取出文字位置（Web `reading/openResume.ts`）。只读第一页，文件不另外发往任何地方。
/// 打不开（加密、损坏）时是 nil，由页面退回空白简历。坐标以纸面左上角为原点，纸面宽 420。
struct HomeResumeSheet: @unchecked Sendable {
    struct Row: Sendable { let x, y, w, size: Double }
    struct Skill: Sendable { let word: String; let x, y, w: Double }
    let image: CGImage
    let height: Double
    let rows: [Row]
    let skills: [Skill]

    static let width = HomeFigures.paper.width - 4
    /// 窗口放大时也清楚
    private static let sharp = 3.0

    static func open(_ url: URL) async -> HomeResumeSheet? {
        await Task.detached(priority: .userInitiated) {
            switch url.pathExtension.lowercased() {
            case "pdf": pdf(url)
            case "docx": word(url)
            default: (try? String(contentsOf: url, encoding: .utf8)).flatMap { page(markdown($0), size: CGSize(width: 794, height: 1123), inset: CGSize(width: 68, height: 72)) }
            }
        }.value
    }

    /// 一行字，`box` 给出其中一段的位置。
    private struct Line { let text: String; let frame: CGRect; let size: Double; let box: (NSRange) -> CGRect? }

    private init(image: CGImage, height: Double, lines: [Line]) {
        self.image = image; self.height = height
        let sorted = lines.filter { !$0.text.allSatisfy(\.isWhitespace) && $0.frame.width > 0 }.sorted { ($0.frame.midY, $0.frame.minX) < ($1.frame.midY, $1.frame.minX) }
        // 同一高度的几段（右侧日期、另一栏）算一行
        var rows: [Row] = [], skills: [Skill] = [], used = Set<String>()
        let bottom = HomeFigures.paper.height - 16
        for line in sorted {
            if let last = rows.last, abs(last.y - line.frame.midY) < max(4, line.frame.height * 0.4) {
                let left = min(last.x, line.frame.minX), right = max(last.x + last.w, line.frame.maxX)
                rows[rows.count - 1] = Row(x: left, y: last.y, w: right - left, size: max(last.size, line.size))
            } else { rows.append(Row(x: line.frame.minX, y: line.frame.midY, w: line.frame.width, size: line.size)) }
            for (word, range) in ResumeReading.skills(line.text) where skills.count < HomeFigures.Tile.most {
                guard let box = line.box(range), box.width > 0, box.midY < bottom, used.insert(word.lowercased().filter { !$0.isWhitespace }).inserted else { continue }
                skills.append(Skill(word: word, x: box.minX, y: box.midY, w: box.width))
            }
        }
        self.rows = rows.filter { $0.y < bottom }; self.skills = skills
    }

    private static func pdf(_ url: URL) -> HomeResumeSheet? {
        guard let document = PDFDocument(url: url), !document.isLocked, let page = document.page(at: 0) else { return nil }
        let bounds = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
        let size = turned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = width / size.width, height = size.height * scale
        guard let image = page.thumbnail(of: CGSize(width: width * sharp, height: height * sharp), for: .cropBox).cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // 横放的页面只显示，不逐行读
        guard page.rotation == 0, let text = page.string as NSString? else { return HomeResumeSheet(image: image, height: height, lines: []) }
        func place(_ box: CGRect) -> CGRect { CGRect(x: (box.minX - bounds.minX) * scale, y: (bounds.maxY - box.maxY) * scale, width: box.width * scale, height: box.height * scale) }
        let lines = (page.selection(for: bounds)?.selectionsByLine() ?? []).compactMap { line -> Line? in
            guard line.numberOfTextRanges(on: page) > 0 else { return nil }
            let range = line.range(at: 0, on: page)
            guard range.location != NSNotFound, NSMaxRange(range) <= text.length else { return nil }
            let frame = place(line.bounds(for: page))
            return Line(text: text.substring(with: range), frame: frame, size: frame.height / 1.3) { part in
                page.selection(for: NSRange(location: range.location + part.location, length: part.length)).map { place($0.bounds(for: page)) }
            }
        }
        return HomeResumeSheet(image: image, height: height, lines: lines)
    }

    private static func word(_ url: URL) -> HomeResumeSheet? {
        var info: NSDictionary?
        guard let text = try? NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: &info), text.length > 0 else { return nil }
        let paper = (info?[NSAttributedString.DocumentAttributeKey.paperSize] as? NSValue)?.sizeValue ?? CGSize(width: 595, height: 842)
        func margin(_ key: NSAttributedString.DocumentAttributeKey) -> Double { (info?[key] as? NSNumber)?.doubleValue ?? 54 }
        return page(text, size: paper, inset: CGSize(width: margin(.leftMargin), height: margin(.topMargin)), right: margin(.rightMargin))
    }

    /// Markdown 没有版式：按标题、列表、正文三种字号排成一页。
    private static func markdown(_ source: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        func swap(_ text: String, _ pattern: String, _ with: String) -> String { text.replacingOccurrences(of: pattern, with: with, options: .regularExpression) }
        for raw in source.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n").prefix(80) {
            let level = raw.range(of: #"^#{1,6}\s"#, options: .regularExpression).map { raw[$0].count - 1 }
            var text = swap(swap(raw, #"^\s*(?:#{1,6}|>)\s+"#, ""), #"^\s*[-*+]\s+"#, "• ")
            text = swap(swap(text, #"!?\[([^\]]*)\]\([^)]*\)"#, "$1"), #"\*\*|__|`"#, "").trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.range(of: #"^[-=*_|:\s]{3,}$"#, options: .regularExpression) != nil { continue }
            let size: Double = switch level { case nil: 16; case 1: 34; case 2: 20; default: 17 }
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = level == nil ? 30 : size * 1.6; style.maximumLineHeight = style.minimumLineHeight
            if let level { style.paragraphSpacingBefore = level == 1 ? 0 : 18; style.paragraphSpacing = level == 1 ? 8 : 4 }
            out.append(NSAttributedString(string: text + "\n", attributes: [.font: NSFont.systemFont(ofSize: size, weight: level == nil ? .regular : .semibold), .paragraphStyle: style, .foregroundColor: NSColor.black]))
        }
        return out
    }

    /// 排成一页并画出来，每一行的位置一起取出。
    private static func page(_ text: NSAttributedString, size: CGSize, inset: CGSize, right: Double? = nil) -> HomeResumeSheet? {
        guard text.length > 0, size.width > 0, size.height > 0 else { return nil }
        let storage = NSTextStorage(attributedString: text), layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: max(100, size.width - inset.width - (right ?? inset.width)), height: max(100, size.height - inset.height)))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container); storage.addLayoutManager(layout)
        let glyphs = layout.glyphRange(for: container), scale = width / size.width
        let pixels = CGSize(width: (width * sharp).rounded(), height: (size.height * scale * sharp).rounded())
        guard glyphs.length > 0, let context = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(.white); context.fill(CGRect(origin: .zero, size: pixels))
        context.translateBy(x: 0, y: pixels.height); context.scaleBy(x: scale * sharp, y: -scale * sharp)
        let before = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        let origin = CGPoint(x: inset.width, y: inset.height)
        layout.drawBackground(forGlyphRange: glyphs, at: origin); layout.drawGlyphs(forGlyphRange: glyphs, at: origin)
        NSGraphicsContext.current = before
        guard let image = context.makeImage() else { return nil }
        func place(_ box: CGRect) -> CGRect { CGRect(x: (box.minX + origin.x) * scale, y: (box.minY + origin.y) * scale, width: box.width * scale, height: box.height * scale) }
        let string = storage.string as NSString
        var lines: [Line] = []
        layout.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, range, _ in
            let characters = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            guard characters.length > 0 else { return }
            let font = storage.attribute(.font, at: characters.location, effectiveRange: nil) as? NSFont
            lines.append(Line(text: string.substring(with: characters), frame: place(used), size: (font?.pointSize ?? 12) * scale) { part in
                let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: characters.location + part.location, length: part.length), actualCharacterRange: nil)
                return place(layout.boundingRect(forGlyphRange: glyphs, in: container))
            })
        }
        return HomeResumeSheet(image: image, height: size.height * scale, lines: lines)
    }
}
