import SwiftUI
import DrawOfferCore

/// 岗位广场的筛选下拉（Web `PoolFilterPanel.tsx`；macOS 稿 01.03–01.06）：城市、方向、发布时间、排序都在这里选，
/// 点「查看 N 个岗位」才生效，弹层里改的只是草稿。每个选项后面是按当前草稿算的数量（`/api/job-pool/count`，读缓存 2 分钟）。
struct PoolFilterPanel: View {
    static let width: CGFloat = 600
    @Environment(SessionStore.self) private var session
    let base: [String: String]
    let shelf: PoolShelf
    /// 公司页：数字没到时先用公司信息里的城市与方向
    let company: JSONValue?
    let apply: (PoolPanel) -> Void

    /// 打开前就选了的排在最前，不用滚就能看见；打开后点选的留在原位
    private let pinned: PoolPanel
    @State private var draft: PoolPanel
    @State private var cityText = ""
    @State private var counts: (key: String, value: JSONValue)?
    /// 弹层打开后第一次拿到的顺序与各自数字的位数：之后只改数字，选项不跳动、不重排、不消失（没有匹配写 0）。
    @State private var cities = FirstSeen()
    @State private var categories = FirstSeen()

    init(value: PoolPanel, base: [String: String], shelf: PoolShelf, company: JSONValue?, apply: @escaping (PoolPanel) -> Void) {
        self.base = base; self.shelf = shelf; self.company = company; self.apply = apply; pinned = value
        _draft = State(initialValue: value)
    }

    private struct FirstSeen {
        var order: [String] = []
        var digits: [String: Int] = [:]
        mutating func fix(_ items: [Counted]) {
            guard order.isEmpty else { return }
            order = items.map(\.name)
            digits = Dictionary(items.map { ($0.name, JobPool.grouped($0.count).count) }, uniquingKeysWith: { first, _ in first })
        }
    }
    private struct Counted { let name: String; let count: Int }
    private static func counted(_ value: JSONValue?) -> [Counted]? {
        value?.items.map { Counted(name: $0.text("name"), count: $0["count"]?.integer ?? 0) }
    }

    private var query: [String: String] { base.merging(draft.query) { $1 } }
    private var countKey: String { ReadCache.key(path: "", query: query) }
    private var pending: Bool { counts?.key != countKey }
    /// 城市数字不受城市选择影响，多选时每个城市仍显示自己的数；方向同理。
    private var cityCounts: [Counted]? { Self.counted(counts?.value["cities"] ?? company?["city_counts"]) }
    private var categoryCounts: [Counted]? { Self.counted(counts?.value["categories"] ?? company?["categories"]) }
    private var needle: String { cityText.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            group("工作城市") { cityOptions }
            directions
            group("发布时间") {
                FlowLayout(spacing: 6, lineSpacing: 8) {
                    ForEach(JobPool.withins, id: \.value) { item in
                        PoolOption(label: item.label, active: draft.within == item.value) { draft.within = item.value }
                    }
                }
            }
            group("排序") {
                FlowLayout(spacing: 6, lineSpacing: 8) {
                    ForEach(JobPool.sorts, id: \.value) { item in
                        PoolOption(label: item.label, active: draft.sort == item.value) { draft.sort = item.value }
                    }
                }
            }
            footer.padding(.top, 4)
        }
        .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 16)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: fixOrder)
        .task(id: countKey) {
            // 点选是离散的，立刻问；新数字到之前旧数字留在原处。
            let key = countKey
            guard let value = try? await session.api.careerRequest(path: "/api/job-pool/count", method: "GET", query: query, body: nil),
                  !Task.isCancelled, key == countKey else { return }
            counts = (key, value)
            fixOrder()
        }
        .accessibilityElement(children: .contain).accessibilityLabel("筛选岗位")
    }

    private func fixOrder() {
        if let cityCounts { cities.fix(cityCounts) }
        if let categoryCounts { categories.fix(categoryCounts) }
    }

    private func group<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(label).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).frame(width: 84, height: 18, alignment: .leading).padding(.top, 5)
            VStack(alignment: .leading, spacing: 8, content: content).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain).accessibilityLabel(label)
    }

    @ViewBuilder private var cityOptions: some View {
        let known = cityCounts
        let names = JobPool.panelCities(pinned: pinned.cities, order: cities.order, counted: (known ?? []).map(\.name), picked: draft.cities, needle: needle)
        let numbers = Dictionary((known ?? []).map { ($0.name, $0.count) }, uniquingKeysWith: { first, _ in first })
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(V3.fnt)
            TextField("", text: $cityText, prompt: Text("搜索城市名…").foregroundStyle(V3.fnt)).textFieldStyle(.plain).font(V3.sans(12))
                .accessibilityLabel("搜索城市")
            if !cityText.isEmpty {
                Button { cityText = "" } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 16, height: 16).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("清空城市搜索")
            }
        }
        .padding(.horizontal, 10).frame(width: 210, height: 28)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: 0xDBDBD6)))
        // 正好露两排，其余滚动
        PoolPeek(limit: 64, fixed: known == nil) {
            FlowLayout(spacing: 6, lineSpacing: 8) {
                ForEach(names, id: \.self) { name in
                    let count = numbers[name] ?? 0
                    PoolOption(label: name, active: draft.cities.contains(name), needle: needle,
                               count: known == nil ? nil : JobPool.grouped(count), zero: count == 0, digits: cities.digits[name] ?? 1) {
                        draft = draft.toggled(city: name)
                    }
                }
                if !needle.isEmpty && names.isEmpty { Text("没有找到这个城市").font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 28) }
            }
        }
    }

    /// 每个大类一行：灰色大类名，右边是它的方向；正好露四排，其余滚动。没有大类时平铺、露两排。
    @ViewBuilder private var directions: some View {
        let known = categoryCounts
        let names = JobPool.panelCategories(pinned: pinned.categories, order: categories.order, counted: (known ?? []).map(\.name),
                                            fallback: company == nil ? shelf.categories : [], picked: draft.categories)
        let numbers = Dictionary((known ?? []).map { ($0.name, $0.count) }, uniquingKeysWith: { first, _ in first })
        let rows = JobPool.directionRows(shelf.groups, names: names, pinned: pinned.categories)
        if !names.isEmpty {
            group("方向") {
                PoolPeek(limit: rows.isEmpty ? 64 : 136) {
                    if rows.isEmpty { chips(names, numbers, counted: known != nil) } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(rows, id: \.name) { row in
                                HStack(alignment: .top, spacing: 12) {
                                    Text(row.name).font(V3.sans(12.5)).foregroundStyle(V3.fnt).lineLimit(1).frame(width: 72, height: 28, alignment: .leading)
                                    chips(row.categories, numbers, counted: known != nil)
                                }.accessibilityElement(children: .contain).accessibilityLabel(row.name)
                            }
                        }
                    }
                }
            }
        } else if shelf.categoriesLoading && company == nil {
            group("方向") { HStack(spacing: 6) { ForEach([64, 52, 68, 56] as [CGFloat], id: \.self) { V3Skeleton(width: $0, height: 28, radius: 8) } } }
        }
    }

    private func chips(_ names: [String], _ numbers: [String: Int], counted: Bool) -> some View {
        FlowLayout(spacing: 6, lineSpacing: 8) {
            ForEach(names, id: \.self) { name in
                let count = numbers[name] ?? 0
                PoolOption(label: name, active: draft.categories.contains(name), count: counted ? JobPool.grouped(count) : nil, zero: count == 0,
                           digits: categories.digits[name] ?? 1) { draft = draft.toggled(category: name) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            PoolCheckbox(label: "不看已加入投递看板的岗位", checked: draft.excludeJoined) { draft.excludeJoined.toggle() }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button { draft = .empty; cityText = "" } label: {
                    Text("重置全部").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).frame(minWidth: 120).frame(height: 34).contentShape(Capsule())
                }.buttonStyle(.plain)
                Button { apply(draft) } label: {
                    HStack(spacing: 0) {
                        if let total = counts?.value["total"]?.integer {
                            Text("查看 "); Text(JobPool.grouped(total)).monospacedDigit().opacity(pending ? 0.55 : 1); Text(" 个岗位")
                        } else { Text("查看岗位") }
                    }
                    .font(V3.sans(13, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 16).frame(minWidth: 148).frame(height: 34)
                    .background(V3.txt, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.defaultAction).accessibilityLabel("查看岗位")
            }
        }
        .padding(.top, 12).overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
    }
}

/// 内容多高就占多高，最多 `limit`，再多在里面滚动；`fixed` 时先占满，内容到了弹层不撑高。
private struct PoolPeek<Content: View>: View {
    let limit: CGFloat
    var fixed = false
    @ViewBuilder let content: () -> Content
    @State private var height: CGFloat = 0
    var body: some View {
        // 四周多留 2：选项的描边和选中底色不被裁掉
        ScrollView {
            content().frame(maxWidth: .infinity, alignment: .leading).padding(2)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        }
        .frame(height: fixed || height == 0 ? limit + 4 : min(height, limit + 4))
        .scrollBounceBehavior(.basedOnSize).padding(-2)
    }
}

/// `.pool-opt`：28 高、圆角 8 的细边框选项；选中为浅蓝底蓝字蓝边。城市后接灰色小数字，0 更淡；搜索时输入部分标蓝。
private struct PoolOption: View {
    let label: String
    let active: Bool
    var needle = ""
    var count: String?
    var zero = false
    var digits = 1
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                name
                if let count {
                    Text(count).font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(active ? V3.blue : zero ? V3.fnt2 : V3.fnt)
                        .frame(minWidth: CGFloat(digits) * 6.4, alignment: .leading)
                }
            }
            .font(V3.sans(12.5, weight: active ? .medium : .regular))
            .foregroundStyle(active ? V3.blue : hover ? V3.txt : V3.sub)
            .padding(.horizontal, 10).frame(height: 28)
            .background(active ? V3.blueSoft : .white, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? V3.blue.opacity(0.45) : hover ? V3.fnt2 : V3.cl))
            .contentShape(Rectangle()).fixedSize()
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityLabel(label).accessibilityAddTraits(active ? .isSelected : [])
    }

    private var name: Text {
        guard !needle.isEmpty, let range = label.range(of: needle) else { return Text(label) }
        return Text(label[..<range.lowerBound]) + Text(label[range]).foregroundColor(V3.blue) + Text(label[range.upperBound...])
    }
}

/// `.pool-panel-check`：16 方框，勾上为蓝底白勾。
struct PoolCheckbox: View {
    let label: String
    let checked: Bool
    var color: Color = V3.sub
    var size: CGFloat = 12.5
    let toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(checked ? V3.blue : .white)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(checked ? V3.blue : V3.fnt2))
                    .overlay { if checked { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) } }
                    .frame(width: 16, height: 16)
                Text(label).font(V3.sans(size)).foregroundStyle(color)
            }.contentShape(Rectangle()).fixedSize()
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityValue(checked ? "已勾选" : "未勾选")
    }
}
