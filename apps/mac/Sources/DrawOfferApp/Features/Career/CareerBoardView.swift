import DrawOfferCore
import SwiftUI

enum CareerBoardMetrics {
    static let column: CGFloat = 242, gap: CGFloat = 10, collapsed: CGFloat = 40
    /// 卡片高、卡片间距（跟着每张卡走，拖走的那张不留空）、列头高
    static let card: CGFloat = 118, cardGap: CGFloat = 8, heading: CGFloat = 40
    /// 右边缘渐隐的宽度，滚到底时最后一列要能完整露出来
    static let fade: CGFloat = 56
}

/// 看板右边缘渐隐，提示后面还有列。
struct CareerBoardFade: ViewModifier {
    func body(content: Content) -> some View {
        content.mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: CareerBoardMetrics.fade)
            }
        }
    }
}

/// 卡片和列上的操作，由 `JobsBoardView` 接到弹窗和接口。
struct CareerBoardActions {
    enum Card { case open, category, advance, terminate, delete }
    let card: (Card, CareerApplication) -> Void
    /// 放到某一列上。返回 true 表示打开了表单，占位要一直留到表单关掉
    let drop: (CareerApplication, CareerBoardColumn) -> Bool
    /// 账号上的设置还没读到时为 nil
    let hide: ((String) -> Void)?
    let importJob: () -> Void
}

/// 04.1 投递看板（Web `ApplicationsBoard.tsx`）：每个阶段一列，242 宽；分组时列头在最上面一行，下面按求职分类分段。
struct CareerBoardView: View {
    /// 筛选、排序后的卡片
    let shown: [CareerApplication]
    /// 全部列（按全部卡片算，搜索时不会少列）
    let columns: [CareerBoardColumn]
    let hidden: Set<String>
    @Binding var options: CareerBoardOptions
    let drag: CareerBoardDrag
    /// 新手引导要指的那张卡
    let coach: CareerBoardCoach?
    let logo: CareerLogoSource
    let actions: CareerBoardActions

    var body: some View {
        let visible = columns.filter { !hidden.contains($0.id) }
        GeometryReader { box in
            ScrollView(.horizontal) {
                Group {
                    if options.grouped { lanes(visible, height: box.size.height) }
                    else {
                        HStack(alignment: .top, spacing: CareerBoardMetrics.gap) {
                            ForEach(filled(visible, with: shown)) { column in cell(column, lane: nil).frame(height: box.size.height) }
                        }
                    }
                }
                .padding(.trailing, CareerBoardMetrics.fade)
                .background(CareerBoardScrollAnchor(drag: drag))
            }
            .scrollIndicators(.never)
        }
        .modifier(CareerBoardFade())
        .accessibilityElement(children: .contain).accessibilityLabel("求职进程看板")
    }

    /// 列里只留这些卡片，顺序不变；改成按加入时间排的列另排一次。
    private func filled(_ columns: [CareerBoardColumn], with items: [CareerApplication]) -> [CareerBoardColumn] {
        let grouped = Dictionary(grouping: items) { CareerBoard.columnID($0.raw) }
        return columns.map { column in
            var column = column, items = grouped[column.id] ?? []
            if options.byAdded.contains(column.id) { items = CareerBoard.sorted(items, by: .earliestAdded) }
            column.items = items
            return column
        }
    }

    private func cell(_ column: CareerBoardColumn, lane: String?) -> some View {
        CareerBoardColumnView(column: column, lane: lane, collapsed: options.collapsed.contains(column.id), byAdded: options.byAdded.contains(column.id),
                              all: columns, applications: shown, drag: drag, coach: coach, logo: logo, actions: actions, toggle: toggle, reorder: reorder, move: { shift(column.id, by: $0) })
    }

    private func lanes(_ visible: [CareerBoardColumn], height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: CareerBoardMetrics.gap) {
                ForEach(filled(visible, with: shown)) { column in
                    CareerColumnHeading(column: column, collapsed: options.collapsed.contains(column.id), byAdded: options.byAdded.contains(column.id),
                                        drag: drag, actions: actions, toggle: toggle, move: { shift(column.id, by: $0) })
                        .padding(.horizontal, options.collapsed.contains(column.id) ? 0 : 6)
                        .frame(width: options.collapsed.contains(column.id) ? CareerBoardMetrics.collapsed : CareerBoardMetrics.column, alignment: .topLeading)
                        .modifier(CareerColumnReorderMark(column: column.id, drag: drag))
                        .onDrop(of: [.text], delegate: CareerColumnDrop(spot: .init(column: column.id, lane: "head"), width: CareerBoardMetrics.column, drag: drag) { payload, after in
                            if case .column(let source) = payload { reorder(source, column.id, after) }
                        })
                }
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(CareerBoard.lanes(shown)) { lane in
                        let closed = options.closedLanes.contains(lane.id)
                        CareerLaneHeading(lane: lane, closed: closed) { options.closedLanes.formSymmetricDifference([lane.id]) }
                            .padding(.top, 14).padding(.bottom, 8)
                            // 横向滚动时分组名留在左边
                            .visualEffect { content, proxy in content.offset(x: max(0, -proxy.frame(in: .scrollView(axis: .horizontal)).minX)) }
                        if !closed {
                            HStack(alignment: .top, spacing: CareerBoardMetrics.gap) {
                                ForEach(filled(visible, with: lane.items)) { column in cell(column, lane: lane.id).frame(minHeight: 72, maxHeight: .infinity) }
                            }.fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.padding(.bottom, 24)
            }.scrollIndicators(.never)
        }.frame(height: height, alignment: .top)
    }

    private func toggle(_ change: CareerColumnToggle, _ id: String) {
        switch change {
        case .collapse: options.collapsed.formSymmetricDifference([id])
        case .byAdded: options.byAdded.formSymmetricDifference([id])
        }
    }
    private func reorder(_ source: String, _ target: String, _ after: Bool) {
        options.order = CareerBoard.moving(source, to: target, after: after, in: columns.map(\.id))
    }
    /// 键盘和右键菜单：和看得见的左 / 右邻居换位
    private func shift(_ id: String, by step: Int) {
        let ids = columns.map(\.id).filter { !hidden.contains($0) }
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + step) else { return }
        reorder(id, ids[index + step], step > 0)
    }
}

enum CareerColumnToggle { case collapse, byAdded }

struct CareerBoardCoach {
    let card: String
    let dismiss: () -> Void
}

/// 读公司图标要用的东西，一起往下传。
struct CareerLogoSource {
    let api: any APIClient
    let refresh: String
    func logo(_ item: CareerApplication, size: CGFloat = 36, corner: CGFloat = 8) -> CompanyLogo {
        CompanyLogo(name: item.company, url: item.raw.text("company_logo_url"), api: api, refresh: refresh, size: size, corner: corner)
    }
}

/// 分组名：箭头 + 名称 + 数量，点一下收起。看板和列表共用。
struct CareerLaneHeading: View {
    let lane: CareerLane
    let closed: Bool
    var countSize: CGFloat = 11.5
    var countColor: Color = V3.quiet
    let toggle: () -> Void

    var body: some View {
        HoverRegion { hovering in
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.quiet).frame(width: 14)
                        .rotationEffect(.degrees(closed ? -90 : 0))
                    Text(lane.label).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt)
                    Text("\(lane.items.count)").font(V3.number(countSize, weight: .medium)).foregroundStyle(countColor)
                }
                .fixedSize().padding(.leading, 2).padding(.trailing, 6).frame(height: 24)
                .background(hovering ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.accessibilityValue(closed ? "已收起" : "已展开")
    }
}

/// 拖列时画在目标列左 / 右边的蓝线；被拖的那一列变淡。
private struct CareerColumnReorderMark: ViewModifier {
    let column: String
    let drag: CareerBoardDrag

    func body(content: Content) -> some View {
        let source: String? = if case .column(let id) = drag.payload { id } else { nil }
        let target = source != nil && source != column && drag.spot?.column == column
        content.opacity(source == column ? 0.58 : 1)
            .overlay(alignment: drag.after ? .trailing : .leading) {
                if target { Capsule().fill(V3.blue).frame(width: 3).padding(.vertical, 8).offset(x: drag.after ? 6.5 : -6.5).allowsHitTesting(false) }
            }
    }
}

/// 一列：40 高的列头 + 卡片。拖动时能放的列底色加深，停在上面时最上方留出虚线空位。
private struct CareerBoardColumnView: View {
    let column: CareerBoardColumn
    /// 分组时是哪一段；nil 为不分组（列头画在自己上面、卡片各自滚动）
    let lane: String?
    let collapsed: Bool
    let byAdded: Bool
    let all: [CareerBoardColumn]
    let applications: [CareerApplication]
    let drag: CareerBoardDrag
    let coach: CareerBoardCoach?
    let logo: CareerLogoSource
    let actions: CareerBoardActions
    let toggle: (CareerColumnToggle, String) -> Void
    let reorder: (String, String, Bool) -> Void
    let move: (Int) -> Void
    @State private var pointer = PointerFlag()

    @Observable @MainActor final class PointerFlag { var inside = false }

    private var spot: CareerBoardDrag.Spot { .init(column: column.id, lane: lane ?? "") }
    private var width: CGFloat { collapsed ? CareerBoardMetrics.collapsed : CareerBoardMetrics.column }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if lane == nil {
                CareerColumnHeading(column: column, collapsed: collapsed, byAdded: byAdded, drag: drag, actions: actions, toggle: toggle, move: move)
            } else { Color.clear.frame(height: 6) }
            if !collapsed {
                if lane == nil { ScrollView(.vertical) { cards }.scrollIndicators(.never) } else { cards }
            }
        }
        .padding(.horizontal, collapsed ? 0 : 6).padding(.bottom, 6)
        .frame(width: width, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
        .background { RedrawRegion { RoundedRectangle(cornerRadius: 10).fill(accepts ? V3.field : V3.page) } }
        .modifier(CareerColumnReorderMark(column: lane == nil ? column.id : "", drag: drag))
        .contentShape(Rectangle())
        .onHover { pointer.inside = $0 }
        .onDrop(of: [.text], delegate: CareerColumnDrop(spot: spot, width: width, drag: drag, acceptsColumns: lane == nil) { payload, after in
            switch payload {
            case .column(let source): reorder(source, column.id, after)
            case .card(let id):
                guard let item = applications.first(where: { $0.id == id }), CareerBoard.columnID(item.raw) != column.id else { return }
                if actions.drop(item, column) { drag.pending = (id, spot) }
            }
        })
        .accessibilityElement(children: .contain).accessibilityLabel("\(column.label)，\(column.items.count) 个岗位")
    }

    /// 正在拖的卡片可以放进这一列
    private var accepts: Bool {
        guard case .card(let id) = drag.payload, let item = applications.first(where: { $0.id == id }), CareerBoard.columnID(item.raw) != column.id else { return false }
        if case .blocked = CareerBoard.drop(item, on: column, columns: all) { return false }
        return true
    }

    /// 分组时整段铺开，高度要按全部卡片算；不分组、卡片很多的列才只画看得见的。
    @ViewBuilder private var cards: some View {
        if lane == nil && column.items.count > 20 { LazyVStack(spacing: 0) { content } } else { VStack(spacing: 0) { content } }
    }
    @ViewBuilder private var content: some View {
        RedrawRegion { if drag.pending?.spot == spot || (drag.spot == spot && accepts) { CareerDropPlaceholder().padding(.bottom, CareerBoardMetrics.cardGap) } }
        ForEach(column.items) { item in
            CareerBoardCardSlot(item: item, stage: column.key, column: column.id, drag: drag, coach: coach?.card == item.id ? coach : nil, logo: logo, act: actions.card)
        }
        if column.key == "pending" {
            Button(action: actions.importJob) {
                HoverRegion { hovering in
                    HStack(spacing: 6) { Image(systemName: "plus").font(.system(size: 11, weight: .medium)).frame(width: 14); Text("添加岗位").font(V3.sans(12.5)) }
                        .foregroundStyle(hovering ? V3.txt : V3.quiet).padding(.horizontal, 8).frame(maxWidth: .infinity, alignment: .leading).frame(height: 32)
                        .background(hovering ? V3.line : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                }
            }.buttonStyle(.plain).modifier(ShownWhilePointerInside(pointer: pointer))
        }
    }

    /// 平时看不见但占着位置，鼠标进到这一列才显示。
    private struct ShownWhilePointerInside: ViewModifier {
        let pointer: PointerFlag
        func body(content: Content) -> some View { content.opacity(pointer.inside ? 1 : 0) }
    }
}

private struct CareerDropPlaceholder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 10).fill(V3.page)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(V3.fnt2, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            .frame(height: CareerBoardMetrics.card).accessibilityHidden(true)
    }
}

/// 列头：图标 + 名称 + 数量，悬停出现「…」（待投递另有「＋」）。拖列头换位置；收起时竖排，点一下展开。
private struct CareerColumnHeading: View {
    let column: CareerBoardColumn
    let collapsed: Bool
    let byAdded: Bool
    let drag: CareerBoardDrag
    let actions: CareerBoardActions
    let toggle: (CareerColumnToggle, String) -> Void
    /// 往左（-1）或往右（1）挪一列
    let move: (Int) -> Void

    var body: some View {
        if collapsed {
            Button { toggle(.collapse, column.id) } label: {
                VStack(spacing: 8) {
                    CareerStatusIcon(stage: column.key)
                    Text("\(column.items.count)").font(V3.number(13, weight: .medium)).foregroundStyle(V3.sub)
                    VStack(spacing: 0) { ForEach(Array(vertical.enumerated()), id: \.offset) { _, part in Text(part) } }
                        .font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt)
                }
                .padding(.vertical, 13).frame(width: CareerBoardMetrics.collapsed).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("展开这一列").contextMenu { menu }
            .accessibilityLabel("展开“\(column.label)”列，\(column.items.count) 个岗位")
        } else {
            HoverRegion { hovering in
                HStack(spacing: 2) {
                    HStack(spacing: 8) {
                        CareerStatusIcon(stage: column.key)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(column.label).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1)
                            Text("\(column.items.count)").font(V3.number(13, weight: .medium)).foregroundStyle(V3.sub)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(Rectangle())
                    .help("拖动调整栏目位置")
                    .onDrag { drag.begin(.column(column.id)); return NSItemProvider(object: column.id as NSString) } preview: { ghost }
                    .contextMenu { menu }
                    HStack(spacing: 2) {
                        Menu { menu } label: { Image(systemName: "ellipsis").modifier(HeadingButton()) }
                            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("“\(column.label)”列操作")
                        if column.key == "pending" {
                            Button(action: actions.importJob) { Image(systemName: "plus").modifier(HeadingButton()) }.buttonStyle(.plain).accessibilityLabel("添加岗位")
                        }
                    }.opacity(hovering ? 1 : 0)
                }
                .padding(.leading, 6).padding(.trailing, 2)
            }
            .frame(height: CareerBoardMetrics.heading)
            .accessibilityElement(children: .contain)
        }
    }

    private var ghost: some View {
        HStack(spacing: 8) { CareerStatusIcon(stage: column.key); Text(column.label).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt) }
            .padding(.horizontal, 12).frame(height: 34).background(.white, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(V3.cl))
    }

    /// 竖排：汉字一字一行，英文（Offer）整个留在一行。
    private var vertical: [String] { column.label.allSatisfy(\.isASCII) ? [column.label] : column.label.map(String.init) }

    @ViewBuilder private var menu: some View {
        Button(collapsed ? "展开这一列" : "收起这一列") { toggle(.collapse, column.id) }
        Button("隐藏这一列") { actions.hide?(column.id) }.disabled(actions.hide == nil)
        Divider()
        Toggle("按加入时间排序", isOn: Binding(get: { byAdded }, set: { _ in toggle(.byAdded, column.id) }))
        Divider()
        Button("左移一列") { move(-1) }
        Button("右移一列") { move(1) }
    }

    private struct HeadingButton: ViewModifier {
        func body(content: Content) -> some View {
            HoverRegion { hovering in
                content.font(.system(size: 12, weight: .medium)).foregroundStyle(V3.sub).frame(width: 24, height: 24)
                    .background(hovering ? V3.line : .clear, in: Circle()).contentShape(Circle())
            }
        }
    }
}

/// 卡片所在的一格：被拖走时原位收起（节点留着，否则系统会中断拖动），拖回自己这一列时画虚线空位。
private struct CareerBoardCardSlot: View {
    let item: CareerApplication
    let stage: String
    let column: String
    let drag: CareerBoardDrag
    let coach: CareerBoardCoach?
    let logo: CareerLogoSource
    let act: (CareerBoardActions.Card, CareerApplication) -> Void

    var body: some View {
        let lifted = drag.payload == .card(item.id), away = drag.pending?.card == item.id || (lifted && drag.spot?.column != column)
        CareerBoardCard(item: item, stage: stage, logo: logo, act: act)
            .coachTarget(coach != nil, label: "投递看板引导",
                         message: "加入的岗位都在这儿。投出去后把它拖到「筛选中」，\n笔试、面试的时间也记在这张卡上。",
                         actions: [CoachAction(label: "知道了")], padding: 6, corner: 10) { coach?.dismiss() }
            .onDrag { drag.begin(.card(item.id)); return NSItemProvider(object: item.id as NSString) } preview: {
                CareerBoardCard(item: item, stage: stage, logo: logo, act: { _, _ in }).frame(width: CareerBoardMetrics.column - 12)
            }
            .opacity(lifted || away ? 0 : 1)
            .overlay { if lifted && !away { CareerDropPlaceholder() } }
            .frame(height: away ? 0 : CareerBoardMetrics.card, alignment: .top).padding(.bottom, away ? 0 : CareerBoardMetrics.cardGap)
            .allowsHitTesting(!away)
    }
}

/// 岗位卡（Web `ProgressCard`）：左 36 公司图标，岗位名最多两行、公司 · 分类，底部一行安排；118 高。
struct CareerBoardCard: View {
    let item: CareerApplication
    let stage: String
    let logo: CareerLogoSource
    let act: (CareerBoardActions.Card, CareerApplication) -> Void

    var body: some View {
        let schedule = CareerBoard.cardSchedule(item.raw, completed: item.completedSchedule != nil)
        let ended = schedule.tone == .ended
        HoverRegion { hovering in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    logo.logo(item)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(V3.sans(14.5, weight: .medium)).foregroundStyle(ended ? V3.sub : V3.txt).lineHeight(14.5, 20).lineLimit(2).padding(.trailing, 18)
                        Text(item.category.isEmpty ? item.company : item.company + " · " + item.categoryLabel).font(V3.sans(12)).foregroundStyle(V3.quiet).lineLimit(1).frame(height: 17)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(V3.quiet).frame(width: 12)
                    HStack(spacing: 5) {
                        if let stage = schedule.stage { Text(stage).font(V3.sans(12, weight: .medium)) }
                        Text(schedule.time).font(V3.sans(12, weight: quiet(schedule) ? .regular : .medium))
                    }.foregroundStyle(quiet(schedule) ? V3.quiet : V3.txt)
                    Spacer(minLength: 0)
                    if let relative = schedule.relative {
                        Text(relative).font(V3.sans(11, weight: schedule.tone == .near ? .medium : .regular))
                            .foregroundStyle(schedule.tone == .near ? CareerStatusIcon.color(stage) : V3.quiet).fixedSize()
                    }
                }.lineLimit(1).frame(height: 18)
            }
            .padding(14).frame(height: CareerBoardMetrics.card).opacity(ended ? 0.72 : 1)
            .background {
                RoundedRectangle(cornerRadius: 10).fill(.white)
                    .shadow(color: .black.opacity(hovering ? 0.1 : 0.08), radius: hovering ? 4 : 1.5, y: hovering ? 2 : 1)
            }
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(hovering ? V3.cl : V3.line))
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .onTapGesture { act(.open, item) }
            .overlay(alignment: .topTrailing) {
                Menu { CareerCardMenu(item: item, act: act) } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.sub).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .padding(.top, 10).padding(.trailing, 8).opacity(hovering ? 1 : 0)
                .accessibilityLabel("更多求职操作 \(item.company) \(item.title)")
            }
        }
        .contextMenu { CareerCardMenu(item: item, act: act) }
        .help(item.title + "\n" + item.company)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([item.company, item.title, schedule.text, schedule.relative ?? ""].filter { !$0.isEmpty }.joined(separator: "，"))
        .accessibilityAddTraits(.isButton).accessibilityAction { act(.open, item) }
    }

    private func quiet(_ schedule: CareerCardSchedule) -> Bool { schedule.tone == .muted || schedule.tone == .ended }
}

/// 卡片和列表行的操作菜单。
struct CareerCardMenu: View {
    let item: CareerApplication
    let act: (CareerBoardActions.Card, CareerApplication) -> Void

    var body: some View {
        let column = CareerBoard.projection(item.raw).column
        Button { act(.open, item) } label: { Label("查看详情", systemImage: "eye") }
        if column == "ended" {
            Button(role: .destructive) { act(.delete, item) } label: { Label("删除岗位", systemImage: "trash") }
        } else {
            Button { act(.category, item) } label: { Label("修改分类", systemImage: "tag") }
            Button { act(.advance, item) } label: { Label("推进流程", systemImage: "arrow.right") }.disabled(column == "offer" || item.raw.text("status") != "active")
            if item.raw.text("status") == "active" && ["", "none"].contains(item.raw.text("offer_status")) {
                Button(role: .destructive) { act(.terminate, item) } label: { Label("终止求职", systemImage: "nosign") }
            }
        }
    }
}
