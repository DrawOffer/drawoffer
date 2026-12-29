import DrawOfferCore
import SwiftUI

/// 积分明细（Web `CreditsPanel.tsx`）：剩余积分一条按来源分段，下面是记录，同一天同一项的扣费合成一行。
struct MemberCreditsTab: View {
    @Environment(SessionStore.self) private var session
    @Environment(BillingStore.self) private var billing: BillingStore?
    private enum Filter: String { case all, use, gain }
    @State private var filter = Filter.all
    @State private var rows: [CreditLedger.Item]?
    @State private var cursor: String?
    @State private var loadingMore = false
    @State private var moreFailed = false
    @State private var failed = false
    @State private var attempt = 0

    private struct Key: Hashable { let filter: Filter; let attempt: Int }

    var body: some View {
        Group {
            if failed { MemberMessage(text: "暂时无法读取积分明细，请重试。") { attempt += 1 } }
            else {
                VStack(alignment: .leading, spacing: 32) {
                    if let summary = billing?.summary { CreditsMeter(summary: summary) }
                    else {
                        VStack(alignment: .leading, spacing: 12) { V3Skeleton(width: 100, height: 12); V3Skeleton(height: 8); V3Skeleton(width: 320, height: 9) }
                    }
                    ledger
                }.padding(.top, 32)
            }
        }
        .frame(maxWidth: 760)
        .task(id: Key(filter: filter, attempt: attempt)) { await load() }
    }

    private var ledger: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("积分记录").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).accessibilityAddTraits(.isHeader)
                Spacer()
                MemberSegmented(options: [.init(value: Filter.all, label: "全部"), .init(value: .use, label: "使用"), .init(value: .gain, label: "获得")],
                                selection: filter, height: 36, segment: 60, change: { filter = $0 })
            }.padding(.bottom, 12)
            if let rows {
                if rows.isEmpty { Text("还没有积分记录").font(V3.sans(14)).foregroundStyle(V3.fnt).frame(maxWidth: .infinity).padding(.vertical, 64) }
                else {
                    line(Text("项目"), Text("时间"), Text("积分")).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 32)
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in item(row) }
                        if cursor != nil {
                            Group {
                                if moreFailed {
                                    HStack(spacing: 0) { Text("加载失败，"); Button("重试") { Task { await more() } }.buttonStyle(.plain).foregroundStyle(V3.link) }
                                } else { V3SpinnerLine(label: "正在加载…").onAppear { Task { await more() } } } // 失败后等用户点重试，不自己再请求
                            }.font(V3.sans(13)).foregroundStyle(V3.fnt).frame(height: 44)
                        }
                    }
                }
            } else {
                // 稿 466:4431：表头照常，九行占位
                line(Text("项目"), Text("时间"), Text("积分")).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 32)
                ForEach(Array(([72, 48, 38, 84, 48, 74, 38, 72, 48] as [CGFloat]).enumerated()), id: \.offset) { _, width in
                    line(V3Skeleton(width: width, height: 10), V3Skeleton(width: 58, height: 10), V3Skeleton(width: 22, height: 10)).frame(height: 45)
                        .overlay(alignment: .top) { AccountHairline() }
                }
            }
        }
    }

    private func line(_ title: some View, _ time: some View, _ points: some View) -> some View {
        HStack(spacing: 0) {
            title.frame(maxWidth: .infinity, alignment: .leading)
            time.frame(width: 160, alignment: .leading)
            points.frame(width: 100, alignment: .trailing)
        }
    }

    private func item(_ row: CreditLedger.Item) -> some View {
        let gain = (PlanCopy.number(row.points) ?? 0) > 0, muted = !gain && (row.entryType == "expire" || row.entryType == "void")
        return line(
            HStack(spacing: 8) {
                Text(row.title).foregroundStyle(muted ? V3.quiet : V3.txt).lineLimit(1)
                if let count = row.count, count > 1 { Text("\(count) 笔").font(V3.sans(12)).foregroundStyle(V3.quiet) }
            },
            Text(PlanCopy.stamp(row.occurTime)).foregroundStyle(V3.fnt).monospacedDigit(),
            Text(PlanCopy.signed(row.points)).fontWeight(.medium).monospacedDigit().foregroundStyle(gain ? Color(hex: 0x2F7D4A) : muted ? V3.quiet : V3.txt)
        ).font(V3.sans(14)).frame(height: 44).overlay(alignment: .top) { AccountHairline() }.accessibilityElement(children: .combine)
    }

    private var direction: BillingAPI.Direction? { BillingAPI.Direction(rawValue: filter.rawValue) }

    private func load() async {
        rows = nil; cursor = nil; moreFailed = false; loadingMore = false; failed = false
        do {
            async let summary = billing?.load(api: session.api)
            let page = try await session.api.send(BillingAPI.ledger(direction: direction, mergeDays: true))
            _ = await summary
            try Task.checkCancellation()
            guard billing?.summary != nil else { failed = true; return }
            rows = page.items; cursor = page.nextCursor
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func more() async {
        guard let from = cursor, !loadingMore else { return }
        let wanted = filter
        loadingMore = true; moreFailed = false
        let page = try? await session.api.send(BillingAPI.ledger(direction: direction, cursor: from, mergeDays: true))
        // 中途换了筛选：这一页属于旧列表，丢掉
        guard wanted == filter, cursor == from else { return }
        loadingMore = false
        guard let page else { moreFailed = true; return }
        let known = Set(rows?.map(\.id) ?? [])
        rows = (rows ?? []) + page.items.filter { !known.contains($0.id) }
        cursor = page.nextCursor
    }
}

private struct CreditsMeter: View {
    let summary: BillingSummary

    private func color(_ kind: PlanCopy.MeterPart.Kind) -> Color {
        switch kind {
        case .period: V3.txt
        case .gift: V3.fnt2
        case .pack: Color(hex: 0x767670)
        case .used: Color(hex: 0xF0EEE6)
        }
    }

    var body: some View {
        let parts = PlanCopy.meter(summary), shown = parts.filter { $0.points > 0 }
        VStack(alignment: .leading, spacing: 12) {
            Text("剩余 \(PlanCopy.plain(summary.available)) 积分").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
            GeometryReader { box in
                let total = shown.reduce(0) { $0 + $1.points }, room = max(0, box.size.width - CGFloat(max(0, shown.count - 1)) * 2 - CGFloat(shown.count) * 4)
                HStack(spacing: 2) {
                    ForEach(shown) { part in Rectangle().fill(color(part.kind)).frame(width: 4 + room * part.points / max(total, 1)) }
                }
            }.frame(height: 8).background { if shown.isEmpty { color(.used) } }.clipShape(Capsule()).accessibilityHidden(true)
            FlowLayout(spacing: 20) {
                ForEach(parts) { part in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(color(part.kind)).frame(width: 8, height: 8)
                        Text(part.text).font(V3.sans(12)).foregroundStyle(V3.sub)
                    }.frame(height: 18)
                }
            }
            if (PlanCopy.number(summary.overdraft) ?? 0) > 0 {
                Text("含透支 \(PlanCopy.plain(summary.overdraft)) 积分，下次获得积分时先抵扣").font(V3.sans(12)).foregroundStyle(V3.fnt)
            }
        }
    }
}
