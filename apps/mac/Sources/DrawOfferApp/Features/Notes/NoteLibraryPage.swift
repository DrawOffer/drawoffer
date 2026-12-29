import DrawOfferCore
import SwiftUI

/// 题库首页的条件与数据；看详情时它还在，回来时条件和已翻到的页都不变。
@MainActor @Observable final class NoteLibrary {
    enum Mode { case jobs, companies }
    var mode = Mode.jobs { didSet { if mode == .companies { filters.company = nil } } }
    var filters = NoteFilters()
    var sort = InterviewNotesAPI.Sort.relevant
    private(set) var feed: NoteFeed?
    private(set) var companies: [NoteCompany]?
    private(set) var failed = false
    private(set) var loadingMore = false
    private var revision = 0
    /// 当前 `feed` 是哪组条件取到的：换了条件、新的第一页还没回来时，旧的游标不能拿来翻页
    @ObservationIgnored private var loaded: Key?

    struct Key: Equatable { let mode: Mode, filters: NoteFilters, sort: InterviewNotesAPI.Sort, revision: Int }
    var key: Key { Key(mode: mode, filters: filters, sort: sort, revision: revision) }

    func reload() { revision += 1 }
    func clear() { filters = NoteFilters() }
    func show(direction: String) { filters = NoteFilters(); filters.direction = direction; mode = .jobs }
    func only(company: String) { filters.company = company; mode = .jobs }

    func load(_ api: any APIClient) async {
        let key = key
        failed = false
        guard loaded != key else { return }
        if !filters.keyword.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
        guard !Task.isCancelled else { return }
        do {
            async let first = api.send(InterviewNotesAPI.feed(key.filters, sort: key.sort))
            if key.mode == .companies {
                let list = try await api.send(InterviewNotesAPI.companies(key.filters))
                if key == self.key { companies = list }
            }
            let page = try await first
            guard key == self.key else { return }
            feed = page; loaded = key
        } catch { if !Task.isCancelled, key == self.key { failed = true } }
    }

    func more(_ api: any APIClient) async {
        guard let cursor = feed?.nextCursor, !loadingMore, loaded == key else { return }
        let key = key
        loadingMore = true
        defer { loadingMore = false }
        guard let page = try? await api.send(InterviewNotesAPI.feed(key.filters, sort: key.sort, cursor: cursor)), key == self.key, let items = feed?.items else { return }
        let known = Set(items.map(\.id))
        feed = page
        feed?.items = items + page.items.filter { !known.contains($0.id) }
    }

    // 详情里点了赞或收藏，卡片和页头的数字跟着变
    func liked(_ id: String, count: Int) {
        guard let index = feed?.items.firstIndex(where: { $0.id == id }) else { return }
        feed?.items[index].likeCount = count
    }
    func favorited(_ on: Bool) { if let count = feed?.favoriteCount { feed?.favoriteCount = max(0, count + (on ? 1 : -1)) } }
}

struct NoteLibraryPage: View {
    @Environment(SessionStore.self) private var session
    @Bindable var model: NoteLibrary
    let open: (String) -> Void
    let show: (InterviewNotesView.Route) -> Void
    @State private var panelOpen = false
    @State private var barWidth: CGFloat = 0

    var body: some View {
        PoolPage {
            VStack(alignment: .leading, spacing: 0) {
                V3PageHead(title: "面经题库") {
                    HStack(spacing: 20) {
                        shelf("我的收藏", model.feed?.favoriteCount) { show(.favorites) }
                        shelf("我的投稿", model.feed?.mineCount) { show(.mine) }
                    }
                }
                toolbar.padding(.top, V3PageMetrics.bar).padding(.bottom, 20)
                list
            }
        }
        .task(id: model.key) { await model.load(session.api) }
    }

    private func shelf(_ title: String, _ count: Int?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(V3.sans(14)).foregroundStyle(V3.sub)
                if let count { Text("\(count)").font(V3.number(12, weight: .regular)).foregroundStyle(V3.fnt) } else { V3LoadingText(width: 14) }
            }.fixedSize().contentShape(Rectangle())
        }.buttonStyle(.plain).pointingHandCursor()
    }

    private var toolbar: some View {
        HStack(alignment: .bottom, spacing: 16) {
            NoteDirectionTabs(feed: model.feed, selection: $model.filters.direction)
            HStack(spacing: 8) {
                if let company = model.filters.company { companyChip(company) }
                V3Segmented(options: [(NoteLibrary.Mode.jobs, "按岗位"), (.companies, "按公司")], selection: $model.mode, height: 32)
                    .accessibilityElement(children: .contain).accessibilityLabel("面经视图")
                HStack(spacing: 8) {
                    filterButton
                    PoolSearchBox(text: Binding(get: { model.filters.keyword }, set: { model.filters.keyword = String($0.prefix(100)) }),
                                  placeholder: "搜公司或岗位", width: 180, folds: barWidth > 0 && barWidth < 860).accessibilityLabel("搜索面经")
                }
                // 浮层右缘和搜索框对齐
                .anchoredPanel(isPresented: $panelOpen, placement: .below, trailing: true, width: NoteFilterPanel.width, corner: 12) { _ in
                    NoteFilterPanel(value: model.filters, sort: model.mode == .jobs ? model.sort : nil) { filters, sort in
                        panelOpen = false; model.filters = filters
                        if let sort { model.sort = sort }
                    }
                }
            }.fixedSize().padding(.bottom, 6)
        }
        .frame(minHeight: 44, alignment: .bottom)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { barWidth = $0 }
        .overlay(alignment: .bottom) { Rectangle().fill(V3.cl).frame(height: 1) }
    }

    private func companyChip(_ company: String) -> some View {
        Button { model.filters.company = nil } label: {
            HStack(spacing: 6) { Text(company).lineLimit(1).truncationMode(.tail).frame(maxWidth: 140).fixedSize(); Image(systemName: "xmark").font(.system(size: 9, weight: .medium)) }
                .font(V3.sans(13, weight: .medium)).foregroundStyle(V3.blue).padding(.horizontal, 12).frame(height: 30)
                .background(V3.blueSoft, in: Capsule()).overlay(Capsule().strokeBorder(V3.blue.opacity(0.35))).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel("取消只看\(company)")
    }

    private var filterButton: some View {
        let count = model.filters.panelCount + (model.mode == .jobs && model.sort != .relevant ? 1 : 0)
        let title = count > 0 ? "筛选 · \(count)" : "筛选"
        return Button { panelOpen.toggle() } label: {
            CareerMenuPill(title: title, open: panelOpen, active: count > 0) { SideIconView(icon: .funnel, size: 14) }
        }.buttonStyle(.plain).accessibilityLabel(title)
    }

    @ViewBuilder private var list: some View {
        if model.failed {
            V3LoadFailed { model.reload() }
        } else if model.mode == .companies {
            if let companies = model.companies {
                if companies.isEmpty { noResult } else {
                    NoteGrid { ForEach(companies, id: \.name) { company in NoteCompanyCard(company: company) { model.only(company: company.name) } } }
                }
            } else { NoteSkeleton(companies: true) }
        } else if let feed = model.feed {
            if feed.items.isEmpty { noResult } else {
                NoteCards(items: feed.items, open: open)
                NoteMore(cursor: feed.nextCursor, loading: model.loadingMore) { await model.more(session.api) }
            }
        } else { NoteSkeleton() }
    }

    private var noResult: some View {
        SpotEmpty(spot: "search", title: "没有符合条件的面经", detail: "更换岗位、公司或轮次后再试。") { Button("清除筛选") { model.clear() }.buttonStyle(.spot) }
    }
}

private struct NoteCompanyCard: View {
    let company: NoteCompany
    let open: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: open) {
            HStack(spacing: 16) {
                PoolLogo(name: company.name, url: company.logoUrl ?? "", size: 48, filled: true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(company.name).font(V3.sans(17, weight: .semibold)).foregroundStyle(V3.txt).lineLimit(1)
                        Text("\(company.count) 场").font(V3.sans(13)).foregroundStyle(V3.fnt).fixedSize()
                    }
                    if !company.directions.isEmpty { Text(company.directions.joined(separator: " · ")).font(V3.sans(13)).foregroundStyle(V3.fnt).lineLimit(1) }
                }
            }
            .padding(22).modifier(NoteCardFrame(hover: hover))
        }
        .buttonStyle(.plain).onHover { hover = $0 }
    }
}

/// 卡片骨架（Web `SkeletonNoteCards` / `SkeletonNoteCompanies`）。
private struct NoteSkeleton: View {
    var companies = false
    var body: some View {
        NoteGrid {
            ForEach(0..<(companies ? 24 : 18), id: \.self) { index in
                if companies {
                    HStack(spacing: 16) {
                        V3Skeleton(width: 48, height: 48, radius: 10)
                        VStack(alignment: .leading, spacing: 10) { V3SkeletonLine(fraction: 0.4 + CGFloat(index % 3) * 0.1, height: 16); V3SkeletonLine(fraction: 0.56) }
                    }.padding(22).modifier(NoteCardFrame())
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) { V3Skeleton(width: 24, height: 24, radius: 6); V3SkeletonLine(fraction: 0.34 + CGFloat(index % 3) * 0.08) }
                        V3SkeletonLine(fraction: 0.58 + CGFloat(index % 2) * 0.14, height: 16).frame(height: 24).padding(.top, 16)
                        HStack { V3Skeleton(width: 96, height: 12); Spacer(); V3Skeleton(width: 32, height: 12) }.frame(height: 20).padding(.top, 10)
                    }.padding(.horizontal, 20).padding(.vertical, 18).modifier(NoteCardFrame())
                }
            }
        }
        .v3SkeletonFade(0.6)
        .accessibilityElement(children: .ignore).accessibilityLabel(companies ? "正在加载公司…" : "正在加载面经…")
    }
}

// MARK: - 方向标签

/// 「全部」和各方向的下划线标签；一行放不下的收进「更多」，标签栏不换行（Web `DirectionChips`）。
private struct NoteDirectionTabs: View {
    let feed: NoteFeed?
    @Binding var selection: String?
    @State private var width: CGFloat = 0
    /// 各标签的实际宽度；"" 是「全部」，"…" 是「更多」
    @State private var widths: [String: CGFloat] = [:]
    @State private var moreOpen = false
    private static let gap: CGFloat = 24

    private var directions: [NoteFeed.Direction] { feed?.directions ?? [] }
    private var total: Int? { feed.map { $0.directions.reduce(0) { $0 + $1.count } } }
    /// 选中的方向在当前条件下没有面经时不在列表里，仍留一个 0 的标签
    private var missing: String? { selection.flatMap { name in directions.contains { $0.name == name } ? nil : name } }
    private var fit: Int {
        guard width > 0 else { return 0 }
        return NoteDirections.fit(available: width, gap: Self.gap, all: widths[""] ?? 0, widths: directions.map { Double(widths[$0.name] ?? 0) }, more: widths["…"] ?? 0,
                                  picked: directions.firstIndex { $0.name == selection }, extra: missing.map { Double(widths[$0] ?? 0) })
    }

    var body: some View {
        let fit = fit
        let rest = Array(directions.dropFirst(fit))
        Color.clear.frame(maxWidth: .infinity).frame(height: 30)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .overlay(alignment: .leading) { measure.hidden().accessibilityHidden(true).allowsHitTesting(false) }
            .overlay(alignment: .leading) {
                HStack(spacing: Self.gap) {
                    tab(nil, total)
                    if feed == nil { ForEach(Array([30, 30, 42, 30, 30].enumerated()), id: \.offset) { _, width in V3Skeleton(width: CGFloat(width), height: 14).frame(height: 30, alignment: .top) } }
                    ForEach(directions.prefix(fit), id: \.name) { tab($0.name, $0.count) }
                    if let picked = rest.first(where: { $0.name == selection }) { tab(picked.name, picked.count) } else if let missing { tab(missing, feed == nil ? nil : 0) }
                    if !rest.isEmpty {
                        Button { moreOpen.toggle() } label: { moreLabel }.buttonStyle(.plain)
                            .anchoredPanel(isPresented: $moreOpen, placement: .below, width: 180, corner: 10) { _ in menu(rest) }
                    }
                }.fixedSize()
            }
            .accessibilityElement(children: .contain).accessibilityLabel("方向")
    }

    private var measure: some View {
        ZStack(alignment: .leading) {
            measured("", label(nil, total))
            ForEach(directions, id: \.name) { measured($0.name, label($0.name, $0.count)) }
            if let missing { measured(missing, label(missing, 0)) }
            measured("…", moreLabel)
        }
    }

    private func measured(_ key: String, _ view: some View) -> some View {
        view.fixedSize().onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { widths[key] = $0 }
    }

    private func tab(_ name: String?, _ count: Int?) -> some View {
        Button { selection = name } label: { label(name, count) }.buttonStyle(.plain).accessibilityAddTraits(selection == name ? .isSelected : [])
    }

    private func label(_ name: String?, _ count: Int?) -> some View {
        let active = selection == name
        return HStack(spacing: 5) {
            Text(name ?? "全部").font(V3.sans(14, weight: active ? .medium : .regular)).foregroundStyle(active ? V3.txt : V3.sub)
            if let count { Text(JobPool.grouped(count)).font(V3.number(12, weight: .regular)).foregroundStyle(V3.fnt) } else { V3Skeleton(width: 26, height: 12, radius: 3) }
        }
        .lineLimit(1).fixedSize().frame(height: 30, alignment: .top)
        .overlay(alignment: .bottom) { if active { RoundedRectangle(cornerRadius: 1).fill(V3.txt).frame(height: 2) } }
        .contentShape(Rectangle())
    }

    private var moreLabel: some View {
        HStack(spacing: 5) { Text("更多").font(V3.sans(14)); Image(systemName: "chevron.down").font(.system(size: 8, weight: .medium)) }
            .foregroundStyle(V3.sub).fixedSize().frame(height: 30, alignment: .top).contentShape(Rectangle())
    }

    private func menu(_ items: [NoteFeed.Direction]) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(items, id: \.name) { item in
                    NoteMenuRow(title: item.name, hint: JobPool.grouped(item.count), active: item.name == selection) { selection = item.name; moreOpen = false }
                }
            }.padding(6)
        }.frame(width: 180, height: min(360, CGFloat(items.count) * 34 + 12))
    }
}

private struct NoteMenuRow: View {
    let title: String
    let hint: String
    let active: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack { Text(title).font(V3.sans(13, weight: active ? .medium : .regular)).foregroundStyle(V3.txt).lineLimit(1); Spacer(minLength: 8); Text(hint).font(V3.number(12, weight: .regular)).foregroundStyle(V3.fnt) }
                .padding(.horizontal, 10).frame(height: 34).background(active || hover ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

// MARK: - 筛选浮层

/// 筛选（稿 01.05）：改的是草稿，底部按钮显示草稿条件下有几份，点了才生效；按公司看时没有排序。
struct NoteFilterPanel: View {
    static let width: CGFloat = 380
    @Environment(SessionStore.self) private var session
    let apply: (NoteFilters, InterviewNotesAPI.Sort?) -> Void
    @State private var draft: NoteFilters
    @State private var sort: InterviewNotesAPI.Sort?
    @State private var count: Int?

    init(value: NoteFilters, sort: InterviewNotesAPI.Sort?, apply: @escaping (NoteFilters, InterviewNotesAPI.Sort?) -> Void) {
        self.apply = apply; _draft = State(initialValue: value); _sort = State(initialValue: sort)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            group("面试轮次") { ForEach(NoteFilters.Round.allCases, id: \.self) { round in pick(round.label, draft.rounds.contains(round)) { draft.rounds.formSymmetricDifference([round]) } } }
            group("面试时间") {
                pick("不限", draft.since == nil) { draft.since = nil }
                ForEach(NoteFilters.Since.allCases, id: \.self) { since in pick(since.label, draft.since == since) { draft.since = since } }
            }
            group("来源") {
                pick("不限", draft.source == nil) { draft.source = nil }
                pick("真实面试", draft.source == .interview) { draft.source = .interview }
                pick("模拟面试", draft.source == .mock) { draft.source = .mock }
            }
            group("招聘类型") { ForEach(NoteFilters.Employment.allCases, id: \.self) { type in pick(type.label, draft.employment.contains(type)) { draft.employment.formSymmetricDifference([type]) } } }
            if let sort {
                group("排序") {
                    pick("与我相关", sort == .relevant) { self.sort = .relevant }
                    pick("最新发布", sort == .latest) { self.sort = .latest }
                    pick("点赞最多", sort == .likes) { self.sort = .likes }
                }
            }
            HStack {
                Text("只看有追问的面经").font(V3.sans(13)).foregroundStyle(V3.txt)
                Spacer()
                Toggle("只看有追问的面经", isOn: $draft.hasFollowUp).toggleStyle(.switch).controlSize(.small).tint(V3.txt).labelsHidden()
            }
            .padding(.top, 4).padding(.bottom, 18).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
            HStack {
                Button("清除") { draft = draft.panelCleared(); if sort != nil { sort = .relevant } }.buttonStyle(MockLinkStyle(color: V3.sub))
                Spacer()
                Button(count.map { "查看 \(JobPool.grouped($0)) 份" } ?? "查看面经") { apply(draft, sort) }.buttonStyle(CareerPillStyle(kind: .dark, height: 32))
            }.padding(.top, -2)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
        .frame(width: Self.width, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        .task(id: draft) {
            count = nil
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let feed = try? await session.api.send(InterviewNotesAPI.feed(draft)), !Task.isCancelled else { return }
            count = feed.total
        }
        .accessibilityElement(children: .contain).accessibilityLabel("筛选面经")
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(V3.sans(12)).foregroundStyle(V3.fnt)
            FlowLayout(spacing: 8) { content() }
        }.accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    private func pick(_ title: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(V3.sans(13, weight: on ? .medium : .regular)).foregroundStyle(V3.txt).fixedSize().padding(.horizontal, 12).frame(height: 30)
                .background(on ? V3.field : .white, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? .clear : V3.cl)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
