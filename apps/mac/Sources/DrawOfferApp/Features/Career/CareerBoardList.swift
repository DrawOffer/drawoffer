import DrawOfferCore
import SwiftUI

/// 投递看板的列表（Web `ApplicationsTable`）：岗位 | 当前进度 | 最近安排 | 投递日期。岗位和最近安排平分剩下的宽度。
struct CareerBoardList: View {
    let shown: [CareerApplication]
    @Binding var options: CareerBoardOptions
    let logo: CareerLogoSource
    let act: (CareerBoardActions.Card, CareerApplication) -> Void

    static let progress: CGFloat = 150, date: CGFloat = 96, minimum: CGFloat = 640

    var body: some View {
        GeometryReader { box in
            let table = VStack(spacing: 0) {
                header
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if options.grouped {
                            let lanes = CareerBoard.lanes(shown)
                            ForEach(lanes) { lane in
                                let closed = options.closedLanes.contains(lane.id)
                                CareerLaneHeading(lane: lane, closed: closed, countSize: 13, countColor: V3.sub) { options.closedLanes.formSymmetricDifference([lane.id]) }
                                    .padding(.top, lane.id == lanes.first?.id ? 4 : 16).padding(.bottom, 6)
                                if !closed { rows(lane.items) }
                            }
                        } else { rows(shown) }
                    }.padding(.bottom, 24)
                }
            }
            // 窗口很窄时整张表横向滚动，不把列挤没
            if box.size.width < Self.minimum { ScrollView(.horizontal) { table.frame(width: Self.minimum, height: box.size.height) } } else { table }
        }
    }

    private func rows(_ items: [CareerApplication]) -> some View {
        ForEach(items) { item in CareerBoardListRow(item: item, logo: logo, act: act) }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("岗位").frame(maxWidth: .infinity, alignment: .leading)
            Text("当前进度").frame(width: Self.progress, alignment: .leading)
            Text("最近安排").frame(maxWidth: .infinity, alignment: .leading)
            Text("投递日期").frame(width: Self.date, alignment: .trailing)
        }.font(V3.sans(12)).foregroundStyle(V3.quiet).frame(height: 32)
    }
}

private struct CareerBoardListRow: View {
    let item: CareerApplication
    let logo: CareerLogoSource
    let act: (CareerBoardActions.Card, CareerApplication) -> Void

    var body: some View {
        let schedule = CareerBoard.cardSchedule(item.raw, completed: item.completedSchedule != nil), stage = CareerBoard.projection(item.raw).column
        let quiet = schedule.tone == .muted || schedule.tone == .ended
        HoverRegion { hovering in
            HStack(spacing: 0) {
                HStack(spacing: 12) {
                    logo.logo(item, size: 28, corner: 6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(V3.sans(13.5, weight: .medium)).foregroundStyle(hovering ? V3.blue : V3.txt).frame(height: 20)
                        Text(item.category.isEmpty ? item.company : item.company + " · " + item.categoryLabel).font(V3.sans(12)).foregroundStyle(V3.quiet).frame(height: 17)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 16)
                HStack(spacing: 8) {
                    CareerStatusIcon(stage: stage)
                    Text(CareerBoard.listProgress(item.raw)).font(V3.sans(12.5)).foregroundStyle(V3.txt)
                }.frame(width: CareerBoardList.progress - 8, alignment: .leading).padding(.trailing, 8)
                HStack(spacing: 8) {
                    Text(schedule.text).font(V3.sans(12.5)).foregroundStyle(quiet ? V3.quiet : V3.txt)
                    if let relative = schedule.relative {
                        Text(relative).font(V3.sans(12, weight: schedule.tone == .near ? .medium : .regular))
                            .foregroundStyle(schedule.tone == .near ? CareerStatusIcon.color(stage) : V3.quiet)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(CareerBoard.relativeDay(item.raw.text("applied_at")) ?? "未投递").font(V3.sans(12.5)).foregroundStyle(V3.sub)
                    .frame(width: CareerBoardList.date, alignment: .trailing)
            }
            .lineLimit(1).frame(height: 60)
            .background { if hovering { Rectangle().fill(.white).shadow(color: .black.opacity(0.05), radius: 4, y: 2) } }
            .overlay(alignment: .top) { if hovering { Rectangle().fill(V3.line).frame(height: 1) } }
            .overlay(alignment: .bottom) { if hovering { Rectangle().fill(V3.line).frame(height: 1) } }
            .zIndex(hovering ? 1 : 0)
        }
        .contentShape(Rectangle()).onTapGesture { act(.open, item) }
        .contextMenu { CareerCardMenu(item: item, act: act) }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { act(.open, item) }
    }
}
