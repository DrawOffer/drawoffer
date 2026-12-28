import DrawOfferCore
import SwiftUI

/// 复盘页和完整问答记录共用的小部件（Web `review/mockReview.css`）。
extension MockReviewTone {
    var color: Color {
        switch self {
        case .good: Color(hex: 0x2F6B4A)
        case .warn: Color(hex: 0xD9A23A)
        case .bad: V3.red
        case .info: V3.blue
        case .mute: V3.fnt2
        }
    }
    /// 小标签的底和字
    var soft: (fill: Color, text: Color) {
        switch self {
        case .good: (V3.greenSoft, color)
        case .warn: (color.opacity(0.12), Color(hex: 0xA8641C))
        case .bad: (V3.redSoft, color)
        case .info: (V3.blueSoft, color)
        case .mute: (V3.field, V3.sub)
        }
    }
}

struct MockDot: View {
    let tone: MockReviewTone
    var body: some View { Circle().fill(tone.color).frame(width: 6, height: 6).accessibilityHidden(true) }
}

/// 事实错误的小方点
struct MockErrorDot: View {
    var body: some View { RoundedRectangle(cornerRadius: 2).fill(V3.red).frame(width: 5, height: 5) }
}

/// `.mr-chip`：12 字、圆角 4 的小标签。
struct MockChip: View {
    let text: String
    var tone: MockReviewTone = .mute
    var body: some View {
        Text(verbatim: text).font(V3.sans(12)).foregroundStyle(tone.soft.text).lineLimit(1).fixedSize()
            .padding(.horizontal, 6).frame(height: 20).background(tone.soft.fill, in: RoundedRectangle(cornerRadius: 4))
    }
}

/// 手绘的一笔：按画板拉伸到所在大小，线宽不变。
struct MockStroke: Shape {
    let d: String
    let box: CGSize
    func path(in rect: CGRect) -> Path {
        SVGPath.parse(d).applying(CGAffineTransform(scaleX: rect.width / box.width, y: rect.height / box.height).concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }

    private static let red = Color(hex: 0xB5462F)
    private static func pen(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }

    /// 圈住分数的一笔
    static var ring: some View {
        MockStroke(d: "M56.7011 4.05672C38.5459 -3.44699 9.49759 1.9128 2.2355 21.208C-4.11882 40.5033 11.3131 57.6546 34.9149 58.7266C60.3322 59.7985 76.6719 49.079 75.7641 29.7837C74.8563 12.6324 58.5167 1.9128 38.5459 2.98476C29.4683 4.05672 22.2062 7.27259 16.7597 11.5604", box: CGSize(width: 76.6, height: 59.6))
            .stroke(red.opacity(0.8), style: pen(1.6)).accessibilityHidden(true)
    }
    /// 结论后半句下面的两道
    static var headline: some View {
        MockStroke(d: "M1.00003 4.60005C61.72 1.20005 143.56 1.00005 204.28 2.80005C230.68 3.60005 249.16 2.20005 265 1.00005M48.52 8.40005C96.04 6.60005 159.4 6.80005 196.36 7.60005", box: CGSize(width: 266, height: 9.4))
            .stroke(red.opacity(0.75), style: pen(2)).frame(height: 7.4).accessibilityHidden(true)
    }
    /// 原话下面的两道
    static var quote: some View {
        MockStroke(d: "M0.650006 2.25C77.65 -0.149997 171.25 3.85 310.65 0.650003M24.61 4.85C124.45 2.85 218.05 5.45 280.45 3.65", box: CGSize(width: 311.3, height: 5.5))
            .stroke(red.opacity(0.75), style: pen(1.3)).frame(height: 5.5).accessibilityHidden(true)
    }
    static var arrow: some View {
        MockStroke(d: "M1.05174 3C0.651741 8.5 2.45174 12.7 10.6517 12.9M7.45174 9.5L10.8517 12.9L7.25174 16.1", box: CGSize(width: 16, height: 22))
            .stroke(V3.txt, style: pen(1.5)).frame(width: 16, height: 22).accessibilityHidden(true)
    }
}

/// 语音表达卡上的手绘麦克风。
struct MockMicDoodle: View {
    private static let wash = "M12 24.7495C10.5 16.4995 18.75 13.4995 27 14.9995C36 16.4995 40.5 22.4995 38.25 29.9995C36 37.4995 27 39.7495 20.25 37.4995C13.5 35.9995 12.75 30.7495 12 24.7495Z"
    private static let ink = [
        "M18.45 12.7487C18.3 8.69868 21 6.89868 24.15 7.04868C27.45 7.19868 29.7 9.29868 29.55 12.8987L29.4 21.7487C29.4 25.4987 27 27.5987 24 27.5987C20.85 27.5987 18.6 25.4987 18.6 21.8987L18.45 12.7487Z",
        "M19.05 15.3013C22.2 14.8513 25.8 14.9263 28.95 15.4513", "M19.2 19.6493C22.2 19.2743 25.8 19.3493 29.1 19.7993",
        "M13.5 22.1988C13.8 29.5488 18.45 33.1488 24 33.1488C29.7 33.1488 34.35 29.2488 34.5 22.0488", "M24 33.2988C24.15 35.5488 23.925 37.6488 24.075 39.7488",
        "M17.7 40.2008C21.75 39.6008 26.55 39.6758 30.45 40.3508", "M41.7 8.70117C45.3 13.0512 45.45 18.9012 42 23.2512",
    ]
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 48, y: size.height / 48)
            let pen = StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)
            context.fill(SVGPath.parse(Self.wash), with: .color(Color(hex: 0xECD9BF)))
            for d in Self.ink { context.stroke(SVGPath.parse(d), with: .color(Color(hex: 0x2A2A27)), style: pen) }
            context.stroke(SVGPath.parse("M38.25 11.25C40.65 13.8 40.8 18 38.55 20.7"), with: .color(Color(hex: 0xB5462F)), style: pen)
        }.frame(width: 48, height: 48).accessibilityHidden(true)
    }
}

/// 换行排列：一行放不下就折到下一行。
struct MockFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { y += line + lineSpacing; x = 0; line = 0 }
            x += size.width + spacing; line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: min(width, widest), height: y + line)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { y += line + lineSpacing; x = bounds.minX; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; line = max(line, size.height)
        }
    }
}
