import DrawOfferCore
import SwiftUI

/// 下一场面试可能考察：每行 40 高，状态、知识点、依据、可能性和练习；没有在投岗位时提示去添加。
struct DigestLikelySection: View {
    let likely: HomeDigest.Likely?
    let practice: (PracticeFocus?) -> Void
    let addJob: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                DigestHeading(icon: .mic, title: HomeDigestText.likelyTitle(likely))
                Spacer(minLength: 0)
                if let likely { Text(HomeDigestText.likelyWhere(likely)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1) }
            }.frame(height: 24)
            if let likely, !likely.points.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(likely.points.enumerated()), id: \.element.key) { index, point in row(point).digestRow(first: index == 0) }
                }.padding(.top, 8)
            } else if likely != nil {
                DigestEmpty("这个岗位暂无未掌握的要求。")
            } else {
                DigestEmpty("添加在投岗位后，按岗位要求和以往面试列出下一场可能考察的知识点。")
                Button("添加岗位", action: addJob).buttonStyle(DigestLineButton()).padding(.top, 14)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ point: HomeDigest.Point) -> some View {
        HStack(spacing: 0) {
            Text(point.name).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).layoutPriority(1)
            DigestDot(status: point.status).padding(.leading, 12)
            Text(HomeDigestText.likelyWhy(point)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).padding(.leading, 5)
            Spacer(minLength: 8)
            if let probability = point.probability { Text(HomeDigestText.chance(probability)).font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize() }
            Button("练习") { practice(.topic(point.key, point.name)) }
                .buttonStyle(DigestTextButton(weight: .medium, color: V3.link, underline: true)).fixedSize().padding(.leading, 16)
                .accessibilityLabel("练习 \(point.name)")
        }
    }
}

/// 知识点掌握情况：每行是一项技术或一个领域，一格一个知识点；悬停出卡片，点格子和名称进知识图谱。
struct DigestMasterySection: View {
    let rows: [HomeDigest.Row]
    let tip: DigestTip
    let open: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                DigestHeading(icon: .grid, title: "知识点掌握情况")
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    ForEach(HomeDigestText.statuses, id: \.self) { status in
                        HStack(spacing: 5) { DigestDot(status: status); Text(HomeDigestText.label(status)).font(V3.sans(12)).foregroundStyle(V3.fnt) }
                    }
                }.fixedSize()
            }.frame(height: 24)
            if rows.isEmpty {
                DigestEmpty("暂无知识点。完成模拟面试或添加在投岗位后，这里按技术和领域列出各知识点的掌握情况。")
            } else {
                VStack(spacing: 0) { ForEach(Array(rows.enumerated()), id: \.element.key) { index, item in row(item).digestRow(first: index == 0) } }.padding(.top, 8)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ row: HomeDigest.Row) -> some View {
        // 领域不是图谱上的节点，点它进总览
        let key = row.kind == "area" ? nil : row.key
        return HStack(spacing: 0) {
            Button { open(key) } label: { Text(row.name).lineLimit(1).frame(width: 96, alignment: .leading) }
                .buttonStyle(DigestTextButton(size: 14, weight: .medium, color: V3.txt, underline: true)).help(row.name)
            HStack(spacing: 4) { ForEach(row.points, id: \.key) { point in DigestSquare(point: point, tip: tip) { open(point.key) } } }
            if row.hidden > 0 {
                Button("+\(row.hidden)") { open(key) }.buttonStyle(DigestTextButton(hover: V3.txt)).fixedSize().padding(.leading, 2)
                    .accessibilityLabel("另有 \(row.hidden) 个知识点，在知识图谱中查看")
            }
            Spacer(minLength: 12)
            Text(HomeDigestText.rowNote(row)).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
        }
    }
}

private extension View {
    /// 40 高的一行；第二行起顶上一条细线（线算在 40 里，内容居中在线下面）
    func digestRow(first: Bool) -> some View {
        padding(.top, first ? 0 : 1).frame(height: 40).overlay(alignment: .top) { if !first { V3.line.frame(height: 1) } }
    }
}

/// 正悬停在哪一格：单独存一份，鼠标划过时只重画那一格和卡片。
@MainActor @Observable final class DigestTip {
    static let space = "digestHome"
    struct Shown: Equatable {
        let point: HomeDigest.Point
        /// 这一格在页面里的位置
        let square: CGRect
        /// 下方放不下时翻到上方，右边放不下时改为右对齐
        let above: Bool
        let end: Bool
    }
    var shown: Shown?
}

private struct DigestSquare: View {
    let point: HomeDigest.Point
    let tip: DigestTip
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        GeometryReader { geometry in
            Button(action: open) {
                RoundedRectangle(cornerRadius: 3, style: .circular).fill(point.status.tint)
                    .overlay { if hovering { RoundedRectangle(cornerRadius: 3, style: .circular).strokeBorder(V3.txt, lineWidth: 1.5) } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { inside in
                hovering = inside
                if inside { tip.shown = place(geometry) } else if tip.shown?.point.key == point.key { tip.shown = nil }
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityLabel("\(point.name) · \(HomeDigestText.tip(point))")
    }

    private func place(_ geometry: GeometryProxy) -> DigestTip.Shown {
        let visible = geometry.bounds(of: .scrollView) ?? .infinite
        return .init(point: point, square: geometry.frame(in: .named(DigestTip.space)),
                     above: visible.maxY - geometry.size.height < DigestTipLayer.room, end: DigestTipLayer.width - 14 > visible.maxX - 8)
    }
}

/// 悬停卡：这一格是哪个知识点、现在的状态、考察过几次、哪些岗位要求。贴着格子 8，文字左缘和格子对齐。
struct DigestTipLayer: View {
    static let width = 220.0
    static let room = 120.0
    let tip: DigestTip

    var body: some View {
        if let shown = tip.shown {
            card(shown.point)
                .frame(height: 0, alignment: shown.above ? .bottom : .top)
                .offset(x: shown.end ? shown.square.maxX + 14 - Self.width : shown.square.minX - 14, y: shown.above ? shown.square.minY - 8 : shown.square.maxY + 8)
                .allowsHitTesting(false)
        }
    }

    private func card(_ point: HomeDigest.Point) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(point.name).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).digestLines(14, 22)
            HStack(spacing: 5) {
                DigestDot(status: point.status)
                Text(HomeDigestText.tip(point)).font(V3.sans(12)).foregroundStyle(V3.sub).frame(height: 18)
            }
            if let required = HomeDigestText.required(point.requiredBy) { Text(required).font(V3.sans(12)).foregroundStyle(V3.fnt).digestLines(12, 18) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 12).frame(width: Self.width, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .circular).fill(DigestPaper.fill)
                .shadow(color: .black.opacity(0.04), radius: 3, y: 1).shadow(color: .black.opacity(0.09), radius: 48, y: 18)
        }
        .fixedSize()
    }
}
