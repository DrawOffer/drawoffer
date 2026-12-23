import DrawOfferCore
import SwiftUI

/// 主卡：当前优先补强的一个知识点，带平台写好的一段总结（不贴题目原文，也不写回答深度）；没有可补的时只给一句结论和去练一场。
struct DigestFocusCard: View {
    let digest: HomeDigest
    let doodle: String?
    let practice: (PracticeFocus?) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 整张卡至少 261 高（上下内边距 46），内容更高时跟着长；底部一行始终贴着下边
            Color.clear.frame(width: 0, height: 261 - 46)
            content.frame(maxHeight: .infinity, alignment: .top)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 20)
        .overlay(alignment: .topTrailing) { if let doodle { HomeDoodleView(id: doodle, size: 60).padding(.top, 18).padding(.trailing, 28) } }
        .background { DigestPaper.sheet() }
        .accessibilityElement(children: .contain)
    }

    private var content: some View {
        let focus = digest.focus
        return VStack(alignment: .leading, spacing: 0) {
            Text(HomeDigestText.eyebrow(focus)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 18).padding(.trailing, focus == nil ? 0 : 76)
            title(focus).padding(.top, 6)
            if let summary = HomeDigestText.summary(digest) {
                // 超长在这里按三行截断
                Text(summary).font(V3.sans(14)).foregroundStyle(V3.txt).lineLimit(3).digestLines(14, 22)
                    .frame(maxWidth: 524, alignment: .leading).padding(.top, focus == nil ? 16 : 8)
            }
            if let evidence = focus?.evidence {
                Text(HomeDigestText.source(evidence)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 18).padding(.top, 4)
            }
            Spacer(minLength: 17)
            HStack(spacing: 24) {
                Text(focus.map(HomeDigestText.focusFoot) ?? "").font(V3.sans(13)).foregroundStyle(V3.sub).digestLines(13, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(focus == nil ? "开始模拟面试" : "开始练习") { practice(focus.map { .topic($0.key, $0.name) }) }.buttonStyle(DigestDarkButton())
            }
            .padding(.top, 17).overlay(alignment: .top) { V3.line.frame(height: 1) }
        }
    }

    @ViewBuilder private func title(_ focus: HomeDigest.Card?) -> some View {
        let text = Text(focus?.name ?? HomeDigestText.conclusion(digest)).font(V3.serif(24)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 32)
        if focus == nil { text } else {
            // 标题下一道朱砂手绘下划线，宽度跟着知识点名走，只在有具体知识点时画
            text.padding(.bottom, 8).overlay(alignment: .bottom) { HandUnderline().frame(height: 10) }.padding(.trailing, 76)
        }
    }
}

/// 两笔朱砂手绘线：画成比文字宽 8、右边裁掉；拉伸时笔画粗细不变。
private struct HandUnderline: View {
    var body: some View {
        Canvas { context, size in
            let fit = CGAffineTransform(scaleX: (size.width + 8) / 170, y: size.height / 12)
            for (d, width, opacity) in [("M2 8C40 4.6 92 4.4 130 6.2C146 7 158 5.6 168 4.4", 2.0, 0.75), ("M30 10.4C60 8.6 100 8.8 124 9.6", 1.3, 0.45)] {
                context.stroke(SVGPath.parse(d).applying(fit), with: .color(HomeMastery.weak.tint.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
        }.accessibilityHidden(true)
    }
}

/// 后续待加强：略微转动的小纸片。只转底纸和阴影，文字保持水平。
struct DigestNextCards: View {
    let cards: [HomeDigest.Card]
    let doodles: [String]
    let columns: Int
    /// 两栏时纸片拉高到和右边图谱底边对齐
    let stretch: Bool
    let practice: (PracticeFocus?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DigestHeading(icon: .trend, title: "后续待加强")
            // 只有两张时就分两列，不在右边空出一列
            let columns = min(columns, max(2, cards.count))
            let rows = stride(from: 0, to: cards.count, by: columns).map { Array($0..<min($0 + columns, cards.count)) }
            VStack(spacing: HomeDigestLayout.cardGap) {
                ForEach(rows, id: \.first) { row in
                    HStack(alignment: .top, spacing: HomeDigestLayout.cardGap) {
                        ForEach(row, id: \.self) { card(cards[$0], index: $0) }
                        // 放不满一行时照样按列宽留空
                        ForEach(row.count..<columns, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                    }.fixedSize(horizontal: false, vertical: !stretch)
                }
            }
        }.frame(maxHeight: stretch ? .infinity : nil, alignment: .top)
    }

    private func card(_ card: HomeDigest.Card, index: Int) -> some View {
        let required = HomeDigestText.required(card.requiredBy)
        return VStack(alignment: .leading, spacing: 0) {
            Text(card.name).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 22).padding(.trailing, 64)
            Text(required ?? "").font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: required == nil ? 0 : 18).padding(.trailing, 64).padding(.top, 4)
            if let note = card.note, !note.isEmpty {
                Text(note).font(V3.sans(13)).foregroundStyle(V3.txt).lineLimit(2).digestLines(13, 20).padding(.top, 16)
            }
            if let evidence = card.evidence {
                Text(HomeDigestText.source(evidence)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).frame(height: 18)
                    .padding(.top, card.note?.isEmpty == false ? 4 : 16)
            }
            Spacer(minLength: 16)
            HStack(spacing: 12) {
                Text(HomeDigestText.cardStatus(card)).font(V3.sans(12)).foregroundStyle(V3.sub).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Button("练习") { practice(.topic(card.key, card.name)) }.buttonStyle(DigestLineButton()).accessibilityLabel("练习 \(card.name)")
            }
            .padding(.top, 15).overlay(alignment: .top) { V3.line.frame(height: 1) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .overlay(alignment: .topTrailing) { if doodles.indices.contains(index) { HomeDoodleView(id: doodles[index], size: 52).padding(.top, 14).padding(.trailing, 18) } }
        .background { DigestPaper.sheet(tilt: index == 0 ? -0.8 : index == 1 ? 0.6 : 0) }
        .offset(y: index == 1 ? 4 : 0)
        .accessibilityElement(children: .contain)
    }
}

/// 手绘小插画：64 画布等比缩放，只是装饰。
struct HomeDoodleView: View {
    let id: String
    let size: CGFloat
    var body: some View {
        Canvas { context, canvas in
            guard let doodle = HomeDoodle.named(id) else { return }
            context.scaleBy(x: canvas.width / 64, y: canvas.height / 64)
            let ink = GraphicsContext.Shading.color(Color(hex: 0x2A2A27)), red = GraphicsContext.Shading.color(HomeMastery.weak.tint)
            func pen(_ width: CGFloat = 1.7, dash: [CGFloat] = []) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash) }
            context.fill(SVGPath.parse(doodle.wash).applying(CGAffineTransform(translationX: 3, y: 3)), with: .color(Color(hex: 0xECD9BF)))
            for stroke in doodle.strokes {
                switch stroke {
                case .ink(let d): context.stroke(SVGPath.parse(d), with: ink, style: pen())
                case .bold(let d): context.stroke(SVGPath.parse(d), with: ink, style: pen(3.2))
                case .accent(let d): context.stroke(SVGPath.parse(d), with: red, style: pen())
                case .dashed(let d): context.stroke(SVGPath.parse(d), with: red, style: pen(dash: [2, 4]))
                case .filled(let d):
                    context.fill(SVGPath.parse(d), with: .color(HomeMastery.weak.tint.opacity(0.85)))
                    context.stroke(SVGPath.parse(d), with: red, style: pen())
                case .dot(let x, let y, let r):
                    context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(HomeMastery.weak.tint.opacity(0.85)))
                }
            }
        }.frame(width: size, height: size).allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension PracticeFocus {
    /// 首页上的一个知识点（Web `practiceTopic`）
    static func topic(_ key: String, _ name: String) -> PracticeFocus { PracticeFocus(kind: "topic", ref: key, label: name, origin: "assistant") }
}
