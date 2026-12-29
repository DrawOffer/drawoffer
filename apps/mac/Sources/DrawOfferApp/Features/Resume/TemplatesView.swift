import AppKit
import DrawOfferCore
import DrawOfferRender
import SwiftUI

/// 简历模板（Web `features/templates/ResumeTemplatesPage.tsx`）。
/// 读取 `GET /api/resume-templates` 的真实启用模板与使用次数，并可直接创建简历。
struct TemplatesView: View {
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let onCreated: (ResumeSummary.ID) -> Void

    @State private var templates: [ResumeTemplate] = []
    @State private var source = ""
    @State private var loading = false
    @State private var loadFailed = false
    @State private var reload = UUID()
    @State private var preview: ResumeTemplate?
    @State private var createAfterDismiss: ResumeTemplate?
    @State private var creating: ResumeTemplate?
    /// Web `TemplateFilterPopover`：风格与岗位多选，同组内任一命中、两组同时满足。
    @State private var selectedStyles: [String] = []
    @State private var selectedUses: [String] = []
    @State private var page = 1
    /// 79:2093 排序：默认按热度（`use_count` 降序，同数保持展示顺序），可切回展示顺序。
    @State private var byPopularity = true
    static let pageSize = 20

    private var account: String { if case .signedIn(let user) = session.phase { return user.id }; return "" }
    private var filtered: [ResumeTemplate] {
        let items = templates.filter {
            (selectedStyles.isEmpty || !Set(selectedStyles).isDisjoint(with: $0.styleCategories))
                && (selectedUses.isEmpty || !Set(selectedUses).isDisjoint(with: $0.useCases))
        }
        guard byPopularity else { return items }
        return items.enumerated().sorted { ($0.element.useCount ?? 0, -$0.offset) > ($1.element.useCount ?? 0, -$1.offset) }.map(\.element)
    }
    private var pageCount: Int { max(1, (filtered.count + Self.pageSize - 1) / Self.pageSize) }
    private var pageItems: [ResumeTemplate] { Array(filtered.dropFirst((min(page, pageCount) - 1) * Self.pageSize).prefix(Self.pageSize)) }
    private var filterCount: Int { selectedStyles.count + selectedUses.count }

    private var ready: Bool { !account.isEmpty && source == account }

    var body: some View {
        V3Page {
            VStack(alignment: .leading, spacing: 0) {
                V3PageHead(title: "简历模板") { headActions }
                if loadFailed, !ready {
                    V3LoadFailed { reload = UUID() }
                } else if !ready {
                    V3SkeletonTemplateGrid().padding(.top, V3PageMetrics.grid)
                } else if templates.isEmpty {
                    SpotEmpty(spot: "template", title: "暂无可用模板", detail: "模板上线后会显示在这里。") {
                        Button("返回我的简历", action: backToResumes).buttonStyle(.spot)
                    }
                } else { grid }
            }
        }
        .task(id: "\(account)|\(reload)") { await load() }
        .onChange(of: account) { _, _ in templates = []; source = ""; preview = nil; creating = nil; selectedStyles = []; selectedUses = []; page = 1 }
        .onChange(of: selectedStyles) { page = 1 }
        .onChange(of: selectedUses) { page = 1 }
        .onChange(of: byPopularity) { page = 1 }
        .centeredSheet(item: $preview, onDismiss: {
            if let template = createAfterDismiss { createAfterDismiss = nil; use(template) }
        }) { template in
            // Web 预览只在当前这一页里切换上一套 / 下一套
            let list = pageItems
            TemplatePreview(template: template, close: { preview = nil }, use: {
                createAfterDismiss = template
                preview = nil
            }, previous: list.firstIndex { $0.id == template.id }.flatMap { list.count > 1 ? list[($0 - 1 + list.count) % list.count] : nil },
               next: list.firstIndex { $0.id == template.id }.flatMap { list.count > 1 ? list[($0 + 1) % list.count] : nil },
               position: list.firstIndex { $0.id == template.id }.map { ($0, list.count) },
               show: { preview = $0 })
        }
        .centeredSheet(item: $creating) { template in
            CreateResumeSheet(template: template, close: { creating = nil }, created: { id in
                creating = nil
                onCreated(id)
            })
        }
    }

    /// 页头右侧（Web `.tpl-toolbar`）：清除筛选、排序、筛选，和标题同一行。
    private var headActions: some View {
        HStack(spacing: 16) {
            if filterCount > 0 {
                Button("清除筛选") { selectedStyles = []; selectedUses = [] }.buttonStyle(.plain)
                    .font(V3.sans(12, weight: .medium)).foregroundStyle(V3.txt)
            }
            Menu {
                Picker("排序", selection: $byPopularity) {
                    Text("按热度排序").tag(true)
                    Text("按展示顺序").tag(false)
                }.pickerStyle(.inline).labelsHidden()
            } label: {
                Text(byPopularity ? "按热度排序" : "按展示顺序").font(V3.sans(12)).foregroundStyle(TemplatesStyle.hint)
                    .frame(height: 32).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("模板排序")
            TemplateFilter(styles: $selectedStyles, uses: $selectedUses)
        }
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 0) {
            if filtered.isEmpty {
                SpotEmpty(spot: "search", title: "没有符合条件的模板", detail: "减少筛选条件后再试。") {
                    Button("清除筛选") { selectedStyles = []; selectedUses = [] }.buttonStyle(.spot)
                }
            } else {
                PaperGrid {
                    ForEach(pageItems) { template in
                        TemplatesCard(template: template) { preview = template }
                    }
                }.padding(.top, V3PageMetrics.grid)
                if pageCount > 1 { V3Pagination(page: min(page, pageCount), total: filtered.count, pageSize: Self.pageSize) { page = $0 }.padding(.top, 12) }
            }
        }
    }

    private func load() async {
        let owner = account
        loading = true; loadFailed = false
        defer { if owner == account { loading = false } }
        do {
            guard !owner.isEmpty else { return }
            let result = try await session.api.listResumeTemplates()
            try Task.checkCancellation()
            guard owner == account else { return }
            templates = result; source = owner
        } catch is CancellationError {
        } catch {
            guard owner == account else { return }
            if case APIError.unauthorized = error { return }
            loadFailed = true
        }
    }

    private func backToResumes() { router?.jump(.section(.resumes)) }

    private func use(_ template: ResumeTemplate) { creating = template }

    /// Web `formatTemplateUses`：千以下写原数，千以上写成 3.2k。
    static func formatUses(_ count: Int) -> String {
        guard count >= 1000 else { return String(count) }
        let value = (Double(count) / 100).rounded() / 10
        return value == value.rounded() ? "\(Int(value))k" : String(format: "%.1fk", value)
    }
}

/// 编辑器、弹窗里的小缩略纸面；模板页的卡片用 `TemplatesCard`。
struct TemplateThumbnail: View {
    let template: ResumeTemplate
    var radius: CGFloat = 6
    var bordered = true
    var body: some View {
        PaperThumbnail(key: "template|" + template.id, source: template.previewRequest()) {
            Text("预览不可用").font(.caption).padding(8).background(.white)
        }.aspectRatio(210.0 / 297, contentMode: .fit).background(.white)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay { if bordered { RoundedRectangle(cornerRadius: radius).stroke(Color(hex: 0xD3D3CE)) } }
    }
}

/// 03.1a 模板预览，对齐 Web `TemplatePreviewDialog`（760×900，放不下时随窗口收矮）：标题与标签、使用次数，
/// 点阵舞台里 420 宽（100%）的 A4，两侧圆形切换钮（循环，← → 同样），底部缩放条，页脚「第 n / N 套」、取消与主按钮。
private struct TemplatePreview: View {
    @Environment(SessionStore.self) private var session
    let template: ResumeTemplate
    let close: () -> Void
    let use: () -> Void
    var previous: ResumeTemplate? = nil
    var next: ResumeTemplate? = nil
    var position: (index: Int, count: Int)? = nil
    var show: (ResumeTemplate) -> Void = { _ in }
    @State private var paper: ResumeRenderRequest?
    @State private var height: CGFloat = 1123
    @State private var error: String?
    @State private var zoom = 1.0
    static let minZoom = 0.5, maxZoom = 2.0, step = 0.1
    /// 100% 时纸面宽 420（A4 794 × 0.5292）。
    static let base = 0.5292

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 7) {
                Text(template.name).font(V3.serif(20)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 29)
                    .padding(.trailing, 40)
                HStack(spacing: 6) {
                    ForEach(template.styleCategories + template.useCases, id: \.self) { V3Chip(label: $0) }
                    if let count = template.useCount {
                        Text("\(TemplatesView.formatUses(count)) 使用").font(V3.number(11, weight: .regular)).foregroundStyle(V3.fnt).padding(.leading, 6)
                    }
                }.frame(height: 20)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 32).padding(.top, 28).frame(height: 100, alignment: .top)
                .overlay(alignment: .topTrailing) {
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(V3.fnt).keyboardShortcut(.cancelAction).accessibilityLabel("关闭").padding(.top, 26).padding(.trailing, 26)
                        .opacity(0).allowsHitTesting(false).accessibilityHidden(true) // macOS Sheet 不显示 ×，只保留 Esc 关闭；可见的关闭在底部按钮行
                }
            ZStack {
                // 79:677：舞台为 #F4F4F2 纯色底（无点阵），圆角 10
                RoundedRectangle(cornerRadius: 10).fill(V3.field)
                ScrollView([.vertical, .horizontal]) {
                    if let paper {
                        let scale = zoom * Self.base
                        ResumePaperView(request: paper, onRendered: { height = max(1123, $0) }, onError: { error = $0 })
                            .frame(width: 794 * scale, height: height * scale)
                            .clipShape(RoundedRectangle(cornerRadius: 4)).shadow(color: .black.opacity(0.08), radius: 12, y: 8)
                            .padding(.top, 34).padding(.horizontal, 76).padding(.bottom, 80)
                            .frame(minWidth: 0, maxWidth: .infinity)
                    } else if let error { Text(error).font(V3.sans(13)).foregroundStyle(V3.red).padding(40) }
                    else { V3SpinnerLine(label: "正在加载预览…").padding(40) }
                }
                HStack {
                    navButton(previous, left: true)
                    Spacer()
                    navButton(next, left: false)
                }.padding(.horizontal, 20)
                VStack {
                    Spacer()
                    HStack {
                        zoomButton("−", label: "缩小模板", enabled: zoom > Self.minZoom) { change(-1) }
                        Spacer()
                        Text("\(Int((zoom * 100).rounded()))%").font(V3.number(11.5, weight: .medium)).foregroundStyle(V3.txt).accessibilityLabel("模板预览缩放比例")
                        Spacer()
                        zoomButton("+", label: "放大模板", enabled: zoom < Self.maxZoom) { change(1) }
                    }.padding(.horizontal, 6).frame(width: 132, height: 32)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(V3.cl))
                        .shadow(color: .black.opacity(0.06), radius: 3, y: 2)
                        .accessibilityElement(children: .contain).accessibilityLabel("模板预览缩放")
                        .padding(.bottom, 16)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 32).padding(.bottom, 24)
            HStack(spacing: 10) {
                if let position { Text("第 \(position.index + 1) / \(position.count) 套").font(V3.sans(11.5)).foregroundStyle(V3.fnt) }
                Spacer()
                Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36, width: 80))
                Button("创建简历", action: use).buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 100))
            }.padding(.horizontal, 32).frame(minHeight: 88).overlay(alignment: .top) { Rectangle().fill(V3.line).frame(height: 1) }
        }
        // Web：760×900，窗口放不下时上下各留 24
        .modalFrame(width: 760, height: 900)
        .onKeyPress(.leftArrow) { if let previous { show(previous); return .handled }; return .ignored }
        .onKeyPress(.rightArrow) { if let next { show(next); return .handled }; return .ignored }
        .task(id: template.id) {
            paper = nil; error = nil; height = 1123
            do {
                let result = try await session.api.preparePaper(template.previewRequest())
                try Task.checkCancellation(); paper = result.request
            }
            catch is CancellationError { }
            catch { self.error = "预览加载失败，请重试。" }
        }
    }

    private func navButton(_ target: ResumeTemplate?, left: Bool) -> some View {
        Button { if let target { show(target) } } label: {
            Image(systemName: left ? "chevron.left" : "chevron.right").font(.system(size: 12, weight: .medium)).frame(width: 36, height: 36)
                .background(.white, in: Circle()).overlay(Circle().stroke(V3.cl)).shadow(color: .black.opacity(0.06), radius: 3, y: 2)
        }.buttonStyle(.plain).foregroundStyle(V3.sub).disabled(target == nil).opacity(target == nil ? 0.4 : 1)
            .accessibilityLabel(target.map { "\(left ? "上一个" : "下一个")模板：\($0.name)" } ?? (left ? "没有上一个模板" : "没有下一个模板"))
    }

    private func zoomButton(_ title: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 14, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(V3.sub).disabled(!enabled).opacity(enabled ? 1 : 0.35).accessibilityLabel(label)
    }

    private func change(_ direction: Double) {
        zoom = min(Self.maxZoom, max(Self.minZoom, ((zoom + direction * Self.step) * 100).rounded() / 100))
    }
}

/// Web 模板页的“创建简历”弹窗：基于所选模板创建，输入一个便于识别的名称。
/// 创建接口没有幂等标识；结果不确定时提示先查看简历列表，避免重复创建。
private struct CreateResumeSheet: View {
    @Environment(SessionStore.self) private var session
    let template: ResumeTemplate
    let close: () -> Void
    let created: (ResumeSummary.ID) -> Void
    @State private var title = ""
    @State private var busy = false
    @State private var error: String?
    @State private var uncertain = false

    var body: some View {
        V3StandardDialog(title: "创建简历", subtitle: "基于“\(template.name)”创建简历，输入一个便于识别的名称。", close: { if !busy { close() } }) {
            ResumeDialogInput(label: "简历名称", placeholder: "例如：2026 产品经理简历", text: $title, error: error, disabled: busy, submit: submit)
                .onChange(of: title) { if error != nil && !uncertain { error = nil } }
        } note: {
            EmptyView()
        } actions: {
            Button("取消", action: close).buttonStyle(V3ButtonStyle(kind: .ghost, height: 36)).disabled(busy)
            Button(busy ? "正在创建…" : uncertain ? "查看简历列表" : "确认创建", action: submit)
                .buttonStyle(V3ButtonStyle(kind: .dark, height: 36)).disabled(busy)
        }
    }

    /// Web `createErrorMessage`。
    static func message(_ error: Error) -> String {
        guard case APIError.server(_, let code) = error else { return "创建简历失败，请稍后重试。" }
        switch code {
        case "RESUME_LIMIT_REACHED": return ResumeRequest.limitMessage
        case "INVALID_RESUME_TITLE": return "请输入 1–255 个字符的简历名称。"
        case "RESUME_TITLE_CONFLICT": return "该名称已经存在，请换一个名称。"
        case "TEMPLATE_INACTIVE": return "所选模板已不可用，请重新选择。"
        default: return "创建简历失败，请稍后重试。"
        }
    }

    private func submit() {
        guard !busy else { return }
        if uncertain { created(""); return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { error = "请输入简历名称。"; return }
        busy = true; error = nil
        Task {
            defer { busy = false }
            do {
                let result = try await session.api.careerRequest(path: "/api/resumes", method: "POST", query: [:],
                    body: .object(["title": .string(name), "template_id": .string(template.id), "guide": .bool(true)]))
                created(result["resume"]?["id"]?.stringValue ?? "")
            } catch {
                if case APIError.server = error {
                    self.error = Self.message(error)
                } else if case APIError.unauthorized = error {
                    self.error = ResumeRequest.errorMessage(error, fallback: "")
                } else {
                    uncertain = true
                    self.error = "网络中断，无法确认是否已创建。请先查看简历列表，避免重复创建。"
                }
            }
        }
    }
}


/// 筛选按钮与投递看板同一个样子（32 高、圆角 8），选了条件写成「筛选 · N」并换成浅蓝底。
/// 弹层 300 宽：标题与重置，风格、岗位两组胶囊多选，一行放不下时整颗换行（Web `V3TemplateFilter`）。
struct TemplateFilter: View {
    @Binding var styles: [String]
    @Binding var uses: [String]
    @State private var open = false
    static let styleOptions = ["简约", "经典", "现代", "创意"]
    private var count: Int { styles.count + uses.count }

    var body: some View {
        Button { open.toggle() } label: {
            CareerMenuPill(title: count > 0 ? "筛选 · \(count)" : "筛选", open: open, active: count > 0) { SideIconView(icon: .funnel, size: 14) }
        }.buttonStyle(.plain).accessibilityLabel("筛选简历模板")
            .anchoredPanel(isPresented: $open, placement: .below, trailing: true, width: 300, corner: 12) { _ in popover }
    }

    private var popover: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("筛选简历模板").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt)
                Spacer()
                Button { styles = []; uses = [] } label: { Image(systemName: "arrow.clockwise").font(.system(size: 12)).frame(width: 22, height: 22) }
                    .buttonStyle(.plain).foregroundStyle(V3.sub).disabled(count == 0).opacity(count == 0 ? 0.4 : 1)
                    .help("重置筛选").accessibilityLabel("重置筛选")
            }.frame(height: 16)
            group("风格", Self.styleOptions, $styles).padding(.top, 20)
            group("岗位", ResumeCreatePicker.useCases, $uses).padding(.top, 18)
        }.padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 18).frame(width: 300)
            .accessibilityElement(children: .contain).accessibilityLabel("筛选简历模板")
    }

    private func group(_ title: String, _ options: [String], _ values: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(V3.sans(11)).foregroundStyle(TemplatesStyle.hint).frame(height: 13)
            FlowLayout(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let on = values.wrappedValue.contains(option)
                    Button {
                        if on { values.wrappedValue.removeAll { $0 == option } } else { values.wrappedValue.append(option) }
                    } label: {
                        HoverRegion { hover in
                            Text(option).font(V3.sans(12, weight: .medium)).lineLimit(1).fixedSize().foregroundStyle(on ? V3.blue : V3.sub)
                                .padding(.horizontal, 12).frame(height: 28)
                                .background(on ? V3.blueSoft : hover ? V3.hl : V3.field, in: Capsule()).contentShape(Capsule())
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}


// MARK: - 05 · 简历模板 卡片与状态

enum TemplatesStyle {
    /// 稿中眉题、排序说明、使用次数的浅灰字 #96968F。
    static let hint = Color(hex: 0x96968F)
}

/// 模板卡片：A4 纸面铺满卡片宽度（纸面样式见 `paperCard`，不加灰底和描边，按用户要求偏离 79:2093 的灰底卡）；
/// 下面是名称，再下面一行是标签（10px、20 高、圆角 5）与「N 使用」。
struct TemplatesCard: View {
    let template: ResumeTemplate
    let open: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                PaperThumbnail(key: "template|" + template.id, source: template.previewRequest()) {
                    Text("预览不可用").font(V3.sans(11)).foregroundStyle(V3.fnt).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.paperCard(hover: hover)
                Text(template.name).paperCardName()
                HStack(spacing: 6) {
                    ForEach(template.styleCategories + template.useCases, id: \.self) { V3Chip(label: $0, height: 20, size: 10) }
                    Spacer(minLength: 0)
                    if let count = template.useCount {
                        Text("\(TemplatesView.formatUses(count)) 使用").font(V3.sans(10.5)).foregroundStyle(TemplatesStyle.hint).lineLimit(1)
                    }
                }.paperCardMeta()
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
        .accessibilityLabel("查看模板：\(template.name)")
    }
}
