import DrawOfferCore
import SwiftUI

/// 投递看板的显示设置，只在这次打开期间有效；「显示的列」另存在账号上（`CareerAPI.hiddenColumns`）。
struct CareerBoardOptions: Equatable {
    enum Mode { case board, list }
    var mode = Mode.board
    var query = ""
    /// 看板和列表各记各的排序
    var boardSort = CareerSort.recentUpdated
    var listSort = CareerSort.upcoming
    var status = CareerStatusFilter.all
    var grouped = false
    /// 用户拖出来的列顺序；没拖过为空
    var order: [String] = []
    /// 收起的列、改成按加入时间排的列、收起的分组
    var collapsed = Set<String>(), byAdded = Set<String>(), closedLanes = Set<String>()

    var sort: CareerSort {
        get { mode == .list ? listSort : boardSort }
        set { if mode == .list { listSort = newValue } else { boardSort = newValue } }
    }
    var needle: String { query.trimmingCharacters(in: .whitespaces) }
    var filtering: Bool { status != .all || grouped }
}

/// 页头右侧四个数（Web `ApplicationsHeader`）：投递 | 进面率 | 面试通过率 | Offer。
struct CareerFunnelStats: View {
    let applications: [CareerApplication]
    let loading: Bool

    var body: some View {
        let funnel = CareerFunnel(applications)
        let value = { (text: String?) in loading ? "—" : text ?? "—" }
        V3HeadStats(items: [
            .init(label: "投递", value: value("\(funnel.applied)")),
            .init(label: "进面率", value: value(funnel.interviewRate), help: loading ? "" : "\(funnel.applied) 份投递，\(funnel.reached) 份进面"),
            .init(label: "面试通过率", value: value(funnel.offerRate), help: loading ? "" : "\(funnel.reached) 份进面，\(funnel.offers) 个 Offer"),
            .init(label: "Offer", value: value("\(funnel.offers)"), tint: Color(hex: 0xB7860B)),
        ]).accessibilityLabel("投递看板统计")
    }
}

/// 看板 / 列表页签 + 搜索、排序、筛选、导入岗位（Web `ApplicationViewControls`），44 高。
struct CareerBoardToolbar: View {
    @Binding var options: CareerBoardOptions
    let applications: [CareerApplication]
    /// 全部列（含隐藏的），按当前顺序
    let columns: [CareerBoardColumn]
    let hidden: Set<String>
    /// 「显示的列」从账号读到之前不能改
    let hiddenReady: Bool
    let toggleColumn: (String) -> Void
    let importJob: () -> Void
    @State private var sorting = false
    @State private var filtering = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            tabs
            Spacer(minLength: 16)
            PoolSearchBox(text: $options.query, placeholder: "搜索公司、岗位…", sunken: true)
            Button { sorting.toggle() } label: { CareerMenuPill(title: Self.label(options.sort), open: sorting) { Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .medium)) } }
                .buttonStyle(.plain).accessibilityLabel("排序方式：" + Self.label(options.sort))
                .anchoredPanel(isPresented: $sorting, placement: .below, trailing: true, width: 232, corner: 12) { _ in sortMenu }
            Button { filtering.toggle() } label: { CareerMenuPill(title: "筛选", open: filtering, active: options.filtering) { SideIconView(icon: .funnel, size: 14) } }
                .buttonStyle(.plain).accessibilityLabel(options.filtering ? "筛选，已启用" : "筛选")
                .anchoredPanel(isPresented: $filtering, placement: .below, trailing: true, width: 232, corner: 12) { room in
                    CareerFilterMenu(options: $options, applications: applications, columns: columns, hidden: hidden, hiddenReady: hiddenReady,
                                     room: min(560, room), toggleColumn: toggleColumn, close: { filtering = false })
                }
            CareerImportButton(action: importJob).padding(.leading, 4)
        }
        .frame(height: 44)
    }

    private var tabs: some View {
        HStack(spacing: 24) {
            ForEach([(CareerBoardOptions.Mode.board, "看板"), (.list, "列表")], id: \.1) { mode, label in
                let active = options.mode == mode
                Button { options.mode = mode } label: {
                    Text(label).font(V3.sans(14, weight: active ? .medium : .regular)).foregroundStyle(active ? V3.txt : V3.sub)
                        .fixedSize().frame(height: 30, alignment: .top)
                        .overlay(alignment: .bottom) { if active { RoundedRectangle(cornerRadius: 1).fill(V3.txt).frame(height: 2) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .frame(height: 44, alignment: .bottom).accessibilityElement(children: .contain).accessibilityLabel("显示方式")
    }

    static func label(_ sort: CareerSort) -> String {
        switch sort {
        case .recentUpdated: "最近修改"
        case .earliestAdded: "最先添加"
        case .upcoming: "最近安排"
        }
    }

    private var sortMenu: some View {
        let rows: [(CareerSort, String, String)] = (options.mode == .list ? [(.upcoming, "calendar", "有安排的按时间从近到远")] : [])
            + [(.recentUpdated, "pencil", "改过的卡片排在最上面"), (.earliestAdded, "plus", "按加入看板的先后排列")]
        return VStack(spacing: 0) {
            ForEach(rows, id: \.1) { sort, icon, hint in
                CareerMenuRow(checked: options.sort == sort, twoLines: true, action: { options.sort = sort; sorting = false }) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: icon).font(.system(size: 11)).foregroundStyle(V3.fnt).frame(width: 14, height: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(Self.label(sort)).font(V3.sans(13)).foregroundStyle(V3.txt).frame(height: 20)
                            Text(hint).font(V3.sans(11.5)).foregroundStyle(V3.quiet).frame(height: 18)
                        }
                    }.padding(.vertical, 6)
                }
            }
        }.padding(6)
    }
}

/// 白底描边的菜单按钮：打开时底色变灰、箭头朝上；筛选生效时变蓝。
struct CareerMenuPill<Icon: View>: View {
    let title: String
    let open: Bool
    var active = false
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 6) {
            icon().foregroundStyle(active ? V3.blue : V3.sub).frame(width: 14)
            Text(title).font(V3.sans(13, weight: .medium)).foregroundStyle(active ? V3.blue : V3.txt).lineLimit(1).fixedSize()
            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .medium)).foregroundStyle(active ? V3.blue : V3.quiet)
        }
        .padding(.horizontal, 12).frame(height: 32)
        .background(active ? V3.blueSoft : open ? V3.field : .white, in: shape)
        .overlay(shape.strokeBorder(active ? V3.blue.opacity(0.35) : V3.cl)).contentShape(shape)
    }
}

/// 黑色「＋ 导入岗位」，页面上唯一的主按钮。
struct CareerImportButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) { Image(systemName: "plus").font(.system(size: 11, weight: .medium)); Text("导入岗位").font(V3.sans(13, weight: .medium)) }
                .foregroundStyle(.white).fixedSize().frame(width: 98, height: 32)
                .background(V3.txt, in: RoundedRectangle(cornerRadius: 8)).contentShape(RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain)
    }
}

/// 菜单里的一行：悬停浅灰底，选中的右侧打勾。
struct CareerMenuRow<Label: View>: View {
    var checked = false
    var count: Int? = nil
    var enabled = true
    /// 两行说明的菜单项：勾对齐第一行
    var twoLines = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        HoverRegion { hovering in
            Button(action: action) {
                HStack(alignment: twoLines ? .top : .center, spacing: 8) {
                    label().frame(maxWidth: .infinity, alignment: .leading)
                    if let count { Text("\(count)").font(V3.number(12, weight: .regular)).foregroundStyle(V3.quiet) }
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .medium)).foregroundStyle(V3.txt).opacity(checked ? 1 : 0).frame(width: 14, height: 20).padding(.top, twoLines ? 6 : 0)
                }
                .padding(.horizontal, 8).background(hovering && enabled ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!enabled)
        }.accessibilityAddTraits(checked ? .isSelected : [])
    }
}

/// 筛选菜单：状态、分组、显示的列（仅看板）。选状态和分组后关闭，开关列时留着。
private struct CareerFilterMenu: View {
    @Binding var options: CareerBoardOptions
    let applications: [CareerApplication]
    let columns: [CareerBoardColumn]
    let hidden: Set<String>
    let hiddenReady: Bool
    let room: CGFloat
    let toggleColumn: (String) -> Void
    let close: () -> Void
    @State private var expanded = false

    var body: some View {
        // 菜单按内容高，超过窗口能放下的才滚动
        HeightLimit(limit: room) { ViewThatFits(in: .vertical) { list; ScrollView { list } } }
    }

    private var list: some View {
        VStack(spacing: 0) {
            status(.all, "全部状态") { SideIconView(icon: .kanban, size: 14) }
            status(.inProgress, "进行中") { Image(systemName: "clock").font(.system(size: 12)) }
            status(.completed, "已完成") { Image(systemName: "checkmark.circle").font(.system(size: 12)) }
            line
            row("不分组", checked: !options.grouped, action: { options.grouped = false; close() }) { Image(systemName: "list.bullet").font(.system(size: 11)) }
            row("按求职分类分组", checked: options.grouped, action: { options.grouped = true; close() }) { SideIconView(icon: .folder, size: 14) }
            if options.mode == .board {
                line
                HoverRegion { hovering in
                    Button { expanded.toggle() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "eye").font(.system(size: 10.5)).foregroundStyle(V3.fnt).frame(width: 14)
                            Text("显示的列").font(V3.sans(13)).foregroundStyle(V3.txt).frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(columns.count { !hidden.contains($0.id) })/\(columns.count)").font(V3.number(12, weight: .regular)).foregroundStyle(V3.quiet)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.quiet).frame(width: 14)
                        }
                        .padding(.horizontal, 8).frame(height: 30).background(hovering ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if expanded {
                    ForEach(columns) { column in
                        CareerMenuRow(checked: !hidden.contains(column.id), enabled: hiddenReady, action: { toggleColumn(column.id) }) {
                            HStack(spacing: 8) {
                                CareerStatusIcon(stage: column.key)
                                Text(column.label).font(V3.sans(13)).foregroundStyle(V3.txt).lineLimit(1)
                            }.padding(.leading, 14).frame(height: 30)
                        }
                    }
                }
            }
        }.padding(6)
    }

    private var line: some View { Rectangle().fill(V3.line).frame(height: 1).padding(.horizontal, 4).padding(.vertical, 5) }

    private func status<Icon: View>(_ value: CareerStatusFilter, _ title: String, @ViewBuilder icon: @escaping () -> Icon) -> some View {
        row(title, checked: options.status == value, count: applications.count { CareerBoard.matches($0, status: value) }, action: { options.status = value; close() }, icon: icon)
    }

    private func row<Icon: View>(_ title: String, checked: Bool, count: Int? = nil, action: @escaping () -> Void, @ViewBuilder icon: @escaping () -> Icon) -> some View {
        CareerMenuRow(checked: checked, count: count, action: action) {
            HStack(spacing: 8) {
                icon().foregroundStyle(V3.fnt).frame(width: 14)
                Text(title).font(V3.sans(13)).foregroundStyle(V3.txt)
            }.frame(height: 30)
        }
    }
}
