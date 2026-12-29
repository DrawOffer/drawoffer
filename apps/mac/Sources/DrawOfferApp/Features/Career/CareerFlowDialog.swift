import DrawOfferCore
import SwiftUI

// 投递的几个弹窗（更新进度、安排和修改时间、记录投递、Offer）共用的版式和控件（Figma 07 页 456:5093；Web `progress/dialogParts.tsx`）：
// 公司和岗位 → 衬线大标题（画线的是这次要改的那件事，可点开换）→ 一排「标签在上、值在下」的字段 → 备注 → 底部按钮。

enum FlowArt: String { case coin, date, end, exam, judge, offer, plane, retry, talk }

// MARK: - 版式

struct FlowDialog<Job: View, Title: View, Fields: View, Foot: View>: View {
    let art: FlowArt
    /// 字段多时按五列对齐（Offer）。
    var grid = false
    /// nil 时不显示备注。
    var note: Binding<String>? = nil
    var noteLimit = 2000
    /// 时间撞上别的安排，或保存失败的原因。
    var problem: String? = nil
    var busy = false
    @ViewBuilder let job: () -> Job
    @ViewBuilder let title: () -> Title
    @ViewBuilder let fields: () -> Fields
    @ViewBuilder let foot: () -> Foot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            job().frame(maxWidth: 400, minHeight: 28, alignment: .leading)
            title().frame(maxWidth: 410, minHeight: 46, alignment: .leading).padding(.top, 20)
            if Fields.self != EmptyView.self {
                // 每个字段左边都有竖线，整体左移一格并裁掉，每行第一个就不画
                FlowFieldLayout(grid: grid) { fields() }.environment(\.flowGrid, grid)
                    .padding(.leading, -21).frame(maxWidth: .infinity, alignment: .leading).clipped().padding(.top, 38)
            }
            if let note {
                TextField("", text: note, prompt: Text("添加备注").foregroundStyle(V3.fnt), axis: .vertical)
                    .textFieldStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.txt).lineLimit(1...6).accessibilityLabel("备注")
                    .onChange(of: note.wrappedValue) { _, new in if new.count > noteLimit { note.wrappedValue = String(new.prefix(noteLimit)) } }
                    .padding(.top, 24)
            }
            if let problem {
                Text(problem).font(V3.sans(13)).foregroundStyle(V3.red).lineHeight(13, 20).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            }
            HStack(spacing: 10) { foot() }.frame(minHeight: 36).padding(.top, 24)
        }
        .padding(.top, 30).padding(.horizontal, 36).padding(.bottom, 28)
        .frame(width: 640, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if let image = BundledImage.named("dlg-\(art.rawValue)", "svg", in: "Branding/Flow") {
                Image(nsImage: image).resizable().frame(width: 132, height: 104).padding(.top, 42).padding(.trailing, 46)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .interactiveDismissDisabled(busy)
    }
}

/// 右下的「取消 + 主按钮」。
struct FlowFootButtons: View {
    let label: String
    let busy: Bool
    var disabled = false
    let close: () -> Void
    let save: () -> Void
    var body: some View {
        Spacer(minLength: 0)
        Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 72)).disabled(busy).keyboardShortcut(.cancelAction)
        Button(busy ? "正在保存…" : label, action: save).buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 108)).disabled(busy || disabled)
    }
}

/// 公司图标 + 「公司 · 岗位」。
struct FlowJobLine: View {
    let company: String
    let job: String
    var logo = ""
    let api: any APIClient

    init(company: String, job: String, logo: String = "", api: any APIClient) {
        self.company = company; self.job = job; self.logo = logo; self.api = api
    }
    init(application: JSONValue, api: any APIClient) {
        self.init(company: application.text("company_name_snapshot"), job: application.text("job_title_snapshot"), logo: application.text("company_logo_url"), api: api)
    }

    var body: some View {
        let name = [company, job].filter { !$0.isEmpty }.joined(separator: " · ")
        HStack(spacing: 10) {
            CompanyLogo(name: company, url: logo, api: api, size: 28, corner: 6)
            Text(name).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.tail).help(name)
        }
    }
}

/// 标题下拉里的一列。
struct FlowStageGroup: Identifiable {
    struct Item: Identifiable {
        let id: String
        let label: String
        var checked = false
        let pick: () -> Void
    }
    let label: String
    let items: [Item]
    var id: String { label }
}

/// 衬线大标题：画线的那一段是这次要做的事；给了 `groups` 时整个标题可点，按列列出能换成的进展。
struct FlowTitle: View {
    var lead = ""
    let mark: String
    var tail = ""
    /// 给了就让画线那一段可以改字（其他面试的名称）。
    var name: Binding<String>? = nil
    var groups: [FlowStageGroup]? = nil
    @State private var open = false

    var body: some View {
        HStack(spacing: 8) {
            if let name {
                HStack(spacing: 0) {
                    word(lead)
                    TextField("面试名称", text: name).textFieldStyle(.plain).font(V3.serif(36)).foregroundStyle(V3.txt).frame(width: 220, height: 46)
                        .overlay(alignment: .bottom) { Rectangle().fill(V3.fnt2).frame(height: 1) }
                        .onChange(of: name.wrappedValue) { _, new in if new.count > 100 { name.wrappedValue = String(new.prefix(100)) } }
                        .accessibilityLabel("面试名称")
                }
                if groups != nil { Button { open.toggle() } label: { chevron }.buttonStyle(.plain).accessibilityLabel("更换进展") }
            } else if groups != nil {
                Button { open.toggle() } label: { HStack(spacing: 8) { words; chevron }.contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(lead + mark + tail).accessibilityHint("更换进展")
            } else {
                words.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            }
        }
        .popover(isPresented: $open, arrowEdge: .bottom) { menu }
    }

    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.txt).frame(width: 20, height: 32).contentShape(Rectangle())
    }
    private func word(_ text: String) -> some View { Text(text).font(V3.serif(36)).foregroundStyle(V3.txt).lineLimit(1).minimumScaleFactor(0.6) }
    private var words: some View {
        HStack(spacing: 0) {
            if !lead.isEmpty { word(lead) }
            word(mark).overlay(alignment: .bottom) {
                if let line = BundledImage.named("title-line", "svg", in: "Branding/Flow") {
                    Image(nsImage: line).resizable().frame(height: 14).offset(y: 9).allowsHitTesting(false).accessibilityHidden(true)
                }
            }.layoutPriority(1)
            if !tail.isEmpty { word(tail) }
        }.frame(height: 46)
    }

    private var menu: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array((groups ?? []).enumerated()), id: \.element.id) { index, group in
                if index > 0 { Rectangle().fill(V3.cl).frame(width: 1) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.label).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18).padding(.horizontal, 12).padding(.bottom, 4)
                    ForEach(group.items) { item in
                        HoverRegion { hovering in
                            Button { open = false; item.pick() } label: {
                                Text(item.label).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).fixedSize()
                                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                                    .background(item.checked ? V3.field : hovering ? V3.page : .clear, in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(item.checked ? .isSelected : [])
                        }
                    }
                }.frame(minWidth: 96).padding(.horizontal, 10)
            }
        }
        .fixedSize().padding(.horizontal, 12).padding(.vertical, 14)
    }
}

// MARK: - 字段排版

private struct FlowGridKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var flowGrid: Bool { get { self[FlowGridKey.self] } set { self[FlowGridKey.self] = newValue } }
}

private struct FlowPlace: Equatable { var wide = false, breaks = false }
private struct FlowPlaceKey: LayoutValueKey { static let defaultValue = FlowPlace() }

extension View {
    /// Offer 的五列里：`wide` 占两列，`breaks` 从新的一行开始。
    func flowPlace(wide: Bool = false, breaks: Bool = false) -> some View { layoutValue(key: FlowPlaceKey.self, value: FlowPlace(wide: wide, breaks: breaks)) }
}

/// 一行排不下就换行，行距 24；`grid` 时按五列（4 × 114 + 剩余）对齐。每个字段自带 21 的左边距和竖线。
private struct FlowFieldLayout: Layout {
    let grid: Bool
    private static let column: CGFloat = 114, height: CGFloat = 44, gap: CGFloat = 24

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 589
        let last = frames(width, subviews).last
        return CGSize(width: width, height: last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var result: [CGRect] = [], row = 0, x: CGFloat = 0, column = 0
        func y() -> CGFloat { CGFloat(row) * (Self.height + Self.gap) }
        for subview in subviews {
            if grid {
                let place = subview[FlowPlaceKey.self], span = place.wide ? 2 : 1
                if column > 0, place.breaks || column + span > 5 { row += 1; column = 0 }
                let left = CGFloat(column) * Self.column
                let right = column + span == 5 ? width : CGFloat(column + span) * Self.column
                result.append(CGRect(x: left, y: y(), width: right - left, height: Self.height))
                column += span
            } else {
                let ideal = min(subview.sizeThatFits(.unspecified).width, width)
                // 最后一项右边的 20 可以超出去
                if x > 0, x + ideal - 20 > width { row += 1; x = 0 }
                result.append(CGRect(x: x, y: y(), width: ideal, height: Self.height))
                x += ideal
            }
        }
        return result
    }
}

// MARK: - 字段

/// 标签在上、值在下；没填时写「添加」。
struct FlowFieldLabel: View {
    let label: String
    let value: String?
    var placeholder = "添加"
    var menu = false
    /// 链接、地点可能很长，和前面几项排在同一行里截断。
    var clip = false
    var active = false
    @Environment(\.flowGrid) private var grid
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HoverRegion { hovering in
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18)
                HStack(spacing: 5) {
                    Text(value ?? placeholder).font(V3.sans(14, weight: value == nil || !enabled ? .regular : .medium)).monospacedDigit()
                        .foregroundStyle(enabled && (hovering || active) ? V3.link : value == nil || !enabled ? V3.fnt : V3.txt)
                        .lineLimit(1).truncationMode(.tail)
                    if menu { Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.fnt) }
                }.frame(height: 22).frame(maxWidth: grid ? .infinity : clip ? 168 : 240, alignment: .leading).fixedSize(horizontal: !grid && !clip, vertical: false)
            }
        }
        .padding(.leading, 21).padding(.trailing, grid ? 6 : 20)
        .overlay(alignment: .leading) { Rectangle().fill(V3.cl).frame(width: 1, height: 44) }
        .contentShape(Rectangle()).help(value ?? "")
    }
}

/// 只给看、不能改的一项。
struct FlowFact: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(V3.sans(12)).foregroundStyle(V3.fnt).frame(height: 18)
            Text(value).font(V3.sans(14, weight: .medium)).monospacedDigit().foregroundStyle(V3.txt).lineLimit(1).frame(height: 22)
        }
        .padding(.leading, 21).padding(.trailing, 20)
        .overlay(alignment: .leading) { Rectangle().fill(V3.cl).frame(width: 1, height: 44) }
        .accessibilityElement(children: .combine)
    }
}

/// 点开在下方浮层里填写。
struct FlowPopField<Content: View>: View {
    let label: String
    let value: String?
    var placeholder = "添加"
    var clip = false
    @ViewBuilder let content: (_ close: @escaping () -> Void) -> Content
    @State private var open = false
    var body: some View {
        Button { open.toggle() } label: { FlowFieldLabel(label: label, value: value, placeholder: placeholder, clip: clip, active: open) }
            .buttonStyle(.plain).accessibilityLabel(label).accessibilityValue(value ?? "未填写")
            .popover(isPresented: $open, arrowEdge: .bottom) { content { open = false } }
    }
}

/// 下拉选一个。
struct FlowSelectField: View {
    let label: String
    let value: String?
    var placeholder = "添加"
    let options: [(id: String, name: String)]
    var selected = ""
    let pick: (String) -> Void
    var body: some View {
        Menu {
            ForEach(options, id: \.id) { option in
                Button { pick(option.id) } label: { if option.id == selected { Label(option.name, systemImage: "checkmark") } else { Text(option.name) } }
            }
        } label: { FlowFieldLabel(label: label, value: value, placeholder: placeholder, menu: true) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(label).accessibilityValue(value ?? "未填写")
    }
}

/// 选填的文字：浮层里一行输入，回车或点外面就收起，内容实时保存；网址只显示域名。
struct FlowTextField: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    let limit: Int
    var body: some View {
        FlowPopField(label: label, value: FlowText.host(text), clip: true) { close in
            FlowInput(text: $text, placeholder: placeholder, limit: limit, label: label, submit: close).padding(12).frame(width: 288)
        }
    }
}

/// 只选到哪一天；`clearable` 时能清掉。
struct FlowDateField: View {
    let label: String
    @Binding var value: Date?
    var placeholder = "添加"
    var year = false
    var clearable = false
    var body: some View {
        FlowPopField(label: label, value: value.map { FlowText.day($0, year: year) }, placeholder: placeholder) { close in
            FlowDayPicker(value: value, clear: clearable && value != nil ? { value = nil; close() } : nil) { value = $0; close() }
        }
    }
}

private struct FlowDayPicker: View {
    let value: Date?
    let clear: (() -> Void)?
    let pick: (Date) -> Void
    @State private var month: Date
    init(value: Date?, clear: (() -> Void)?, pick: @escaping (Date) -> Void) {
        self.value = value; self.clear = clear; self.pick = pick; _month = State(initialValue: value ?? Date())
    }
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            CareerMiniCalendar(month: $month, selected: value) { pick(Beijing.calendar.startOfDay(for: $0)) }
            if let clear { V3TextLink(title: "清除", chevron: false, action: clear) }
        }.padding(14).frame(width: 280)
    }
}

struct FlowDurationField: View {
    @Binding var minutes: String
    var body: some View {
        let current = Int(minutes) ?? 0
        let options = Set([30, 45, 60, 90, 120, 180] + (current > 0 ? [current] : [])).sorted()
        FlowSelectField(label: "时长", value: "\(current) 分钟", options: options.map { (String($0), "\($0) 分钟") }, selected: minutes) { minutes = $0 }
    }
}

/// 浮层里的输入框。
struct FlowInput: View {
    @Binding var text: String
    var placeholder = ""
    var limit = 100
    /// 只收数字和小数点。
    var digits = false
    let label: String
    let submit: () -> Void
    @FocusState private var focused: Bool
    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(V3.quiet)).textFieldStyle(.plain).font(V3.sans(13)).foregroundStyle(V3.txt)
            .focused($focused).padding(.horizontal, 10).frame(height: 32)
            .background(.white, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? V3.blue : V3.cl))
            .onSubmit(submit).accessibilityLabel(label)
            .onChange(of: text) { _, new in
                let clean = String((digits ? new.filter { $0.isASCII && ($0.isNumber || $0 == ".") } : new).prefix(limit))
                if clean != new { text = clean }
            }
            .task { focused = true }
    }
}

enum FlowText {
    /// 「12 月 30 日」。
    static func day(_ date: Date, year: Bool = false) -> String { Beijing.text(date, year ? "yyyy 年 M 月 d 日" : "M 月 d 日", locale: Beijing.chinese) }
    /// 「12 月 30 日 周三 15:00」。
    static func time(_ date: Date) -> String { Beijing.text(date, "M 月 d 日 EEE HH:mm", locale: Beijing.chinese) }
    static func span(_ start: Date, _ end: Date) -> String { "\(day(start)) 至 \(day(end))" }
    /// 网址只留域名，其他文字照原样；空的返回 nil。
    static func host(_ text: String) -> String? {
        guard let value = text.trimmingCharacters(in: .whitespacesAndNewlines).nonEmptyValue else { return nil }
        guard let url = URL(string: value), let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()) else { return value }
        return url.host() ?? value
    }
}
