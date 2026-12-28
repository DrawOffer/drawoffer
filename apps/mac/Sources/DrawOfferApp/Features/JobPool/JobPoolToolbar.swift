import AppKit
import DrawOfferCore
import SwiftUI

/// 工具栏各段的实际宽度：搜索框放不放得下由它算，不写死窗口宽度。
private struct ToolbarRoom: Equatable {
    var width: CGFloat = 0, tabs: CGFloat = 0, controls: CGFloat = 0
    func fitsSearch(_ search: CGFloat) -> Bool { width == 0 || width >= tabs + 24 + controls + 8 + search }
}

/// 广场与公司页共用的一条（Web `.pool-bar`）：左侧类型 tab；右侧「智能推荐」、按岗位/按公司（公司页没有）、筛选、搜索；底部一条分隔线。
/// 窗口窄时照 macOS 工具栏的做法：字号和按钮不变，搜索框先收成放大镜（点开或有关键词时展开），再不够 tab 才去掉数量。
struct PoolToolbar: View {
    @Bindable var feed: PoolFeed
    let shelf: PoolShelf
    /// 公司页传公司信息：数字没到时先用它的，弹层里的城市与方向也从它起
    var company: JSONValue?
    var searchWidth: CGFloat = 180
    var placeholder = "岗位、公司或地点"
    let openCareerProfile: () -> Void
    @State private var panelOpen = false
    @State private var bar = ToolbarRoom()

    private var inCompany: Bool { !feed.plaza.companyID.isEmpty }

    private var tabs: [(value: String, label: String, count: Int?)] {
        let counts = feed.counts
        var items: [(value: String, label: String, count: Int?)] = [("", "全部", counts?["all"]?.integer ?? company?["open_count"]?.integer)]
        items += JobPool.types.map { (value: $0.value, label: $0.label, count: counts?["types"]?[$0.value]?.integer ?? company?["counts"]?[$0.value]?.integer) }
        // 官网没标类型的岗位：只有公司信息里有这个数
        let unclassified = company?["counts"]?["unclassified"]?.integer ?? 0
        if inCompany, feed.plaza.type == "unclassified" || (counts == nil && unclassified > 0) {
            items.append((value: "unclassified", label: "未分类", count: unclassified))
        }
        return items
    }

    var body: some View {
        let typeTabs = PoolTabs(items: tabs, selection: feed.plaza.type, loading: feed.countsLoading) { feed.plaza.type = $0 }
        HStack(alignment: .bottom, spacing: 8) {
            typeTabs
                .background { typeTabs.row(counts: true).hidden().accessibilityHidden(true).onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { bar.tabs = $0 } }
                .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                PoolIntentToggle(checked: feed.plaza.intent, intent: feed.intent, openCareerProfile: openCareerProfile) { feed.plaza.intent = $0 }
                if !inCompany {
                    V3Segmented(options: [(PoolPlaza.Mode.job, "按岗位"), (.company, "按公司")], selection: $feed.plaza.mode, height: 32)
                        .accessibilityElement(children: .contain).accessibilityLabel("查看方式")
                }
                filterButton
            }
            .fixedSize().onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { bar.controls = $0 }.padding(.bottom, 6)
            PoolSearchBox(text: $feed.plaza.q, placeholder: placeholder, width: searchWidth, folds: !bar.fitsSearch(searchWidth))
                .accessibilityLabel(inCompany ? "搜索本公司岗位" : "搜索岗位、公司或地点").padding(.bottom, 6)
        }
        .frame(minHeight: 44, alignment: .bottom)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { bar.width = $0 }
        .overlay(alignment: .bottom) { Rectangle().fill(V3.cl).frame(height: 1) }
        // 说明卡要盖在下面的列表上
        .zIndex(1)
    }

    private var filterButton: some View {
        Button { panelOpen.toggle() } label: {
            CareerMenuPill(title: feed.plaza.filterLabel, open: panelOpen, active: feed.plaza.panel.count > 0) { SideIconView(icon: .funnel, size: 14) }
        }
        .buttonStyle(.plain).accessibilityLabel(feed.plaza.filterLabel)
        .anchoredPanel(isPresented: $panelOpen, placement: .below, trailing: true, width: PoolFilterPanel.width, corner: 12) { _ in
            PoolFilterPanel(value: feed.plaza.panel, base: feed.plaza.base(keyword: feed.keyword), shelf: shelf, company: company) { value in
                panelOpen = false; feed.plaza.panel = value
            }
        }
    }
}

/// 「智能推荐」（Web `IntentToggle`，macOS 稿 01.02）：画像可用时点按开关；悬停 100ms 展开说明卡，离开 220ms 收起。
/// 缺求职画像时呈浅灰，点一下把说明卡钉住，点别处或按 Esc 收起。数字还没到时只有按钮，不出卡片。
private struct PoolIntentToggle: View {
    let checked: Bool
    let intent: PoolIntent?
    let openCareerProfile: () -> Void
    let change: (Bool) -> Void
    @State private var hovering = false
    @State private var open = false
    @State private var pinned = false
    @State private var monitor: Any?

    private var ready: Bool { intent?.ready == true }
    private var active: Bool { checked && (intent == nil || ready) }
    private var muted: Bool { intent != nil && !ready }

    var body: some View {
        Button {
            if ready {
                change(!active)
                if !active { open = true }
            } else if intent != nil { pinned = true }
        } label: {
            HStack(spacing: 6) { PoolRadar().frame(width: 14, height: 14); Text("智能推荐").font(V3.sans(13, weight: .medium)) }
                .foregroundStyle(active ? V3.blue : muted ? V3.fnt : V3.txt).fixedSize()
                .padding(.horizontal, 13).frame(height: 32)
                .background(active ? V3.blueSoft : muted ? V3.field : .white, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? V3.blue.opacity(hovering ? 0.55 : 0.35) : hovering ? V3.fnt2 : V3.cl))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : []).accessibilityHint(intent?.tip ?? "")
        .overlay(alignment: .topLeading) {
            if let intent, open || pinned { card(intent).offset(y: 38).transition(.opacity.combined(with: .offset(y: -4))) }
        }
        .onHover { hovering = $0 }
        .task(id: hovering) {
            guard intent != nil else { return }
            try? await Task.sleep(for: .milliseconds(hovering ? 100 : 220))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.15)) { open = hovering }
        }
        .onChange(of: pinned) { _, on in on ? watchClicks() : stopWatching() }
        .onDisappear(perform: stopWatching)
        .onExitCommand(perform: close)
    }

    private func close() { open = false; pinned = false }

    private func watchClicks() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if !hovering { close() }
            return event
        }
    }

    private func stopWatching() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func card(_ intent: PoolIntent) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("智能推荐").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).frame(height: 20)
            Text(intent.tip).font(V3.sans(11.5)).foregroundStyle(V3.fnt).lineHeight(11.5, 16).fixedSize(horizontal: false, vertical: true)
            if let link = intent.link {
                Button { close(); openCareerProfile() } label: { Text(link + " ›").font(V3.sans(12)).foregroundStyle(V3.blue) }
                    .buttonStyle(.plain).pointingHandCursor()
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14).frame(width: 288, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(V3.cl))
        .shadow(color: .black.opacity(0.10), radius: 16, y: 12)
        .contentShape(Rectangle()).onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }
}

/// Web 的 `radar` 图标（24 格）：两段开口圆弧、一根指针、中心圆点。
private struct PoolRadar: View {
    var body: some View {
        Canvas { context, size in
            let unit = size.width / 24
            let center = CGPoint(x: 12 * unit, y: 12 * unit)
            var lines = Path()
            for radius in [8, 4.5] as [CGFloat] {
                lines.move(to: CGPoint(x: center.x, y: center.y - radius * unit))
                lines.addArc(center: center, radius: radius * unit, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: true)
            }
            lines.move(to: center); lines.addLine(to: CGPoint(x: 17.5 * unit, y: 6.5 * unit))
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 1.8 * unit, lineCap: .round, lineJoin: .round))
            let dot = 2.2 * unit
            context.fill(Path(ellipseIn: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)), with: .foreground)
        }
        .accessibilityHidden(true)
    }
}
