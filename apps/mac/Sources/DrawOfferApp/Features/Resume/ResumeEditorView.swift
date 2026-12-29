import AppKit
import DrawOfferCore
import DrawOfferRender
import SwiftUI
import UniformTypeIdentifiers

/// 简历编辑（Web `ResumeWorkbench` 的对应页）：纸面即编辑器，与 Web 同一套 TipTap 编辑器、分页、斜杠菜单与选区工具栏
/// （`ResumeEditorPaperView`）；顶栏、排版卡片、模板栏、引导与右下角缩放由原生实现。
/// 保存（Web a667ae1ba 起）：只有点顶栏“保存”或 ⌘S 才提交 `PUT /api/resumes/{id}` 的 data、style 与 base_lock_version；
/// 没保存的修改每分钟写到这台电脑（`ResumeDraftKeeper`），下次打开时恢复；冲突时提示重新载入，不覆盖他处的修改。
struct ResumeEditorView: View {
    @Environment(SessionStore.self) private var session
    let resumeID: String
    let close: () -> Void

    @State private var record: JSONValue?
    @State private var saved: JSONValue = .null
    @State private var doc: JSONValue = .null
    @State private var savedStyle: JSONValue = .null
    @State private var style: JSONValue = .null
    @State private var title = ""
    @State private var loading = true
    @State private var error: String?
    @State private var notice: String?
    @State private var saving = false
    @State private var conflict = false
    @State private var confirmLeave = false
    @State private var paperNote: String?
    /// 可编辑纸面：`paperSeed` 变化时重新载入（打开、换模板、重新载入）；版式在排版面板改动时按 `styleRevision` 下发。
    @State private var paperSeed: JSONValue?
    @State private var paperGeneration = 0
    @State private var styleRevision = 0
    /// 纸面最近一次回报的版式：与它相同的变化来自纸面本身，不再下发。
    @State private var paperStyle: JSONValue?
    @State private var channel = ResumeEditorChannel()
    @State private var canUndo = false
    @State private var canRedo = false
    @State private var zoom = 1.0
    @State private var zoomBadge: Double?
    @State private var typeCardHeight: CGFloat = 0
    @State private var uploading = false
    /// 右侧工具轨当前打开的面板（Web 大纲 / 模板 / 排版）。
    @State private var panel: String?
    /// 保存失败：顶部常驻“简历没有保存”（Web `wb3-save-notice`），保存成功后消失。
    @State private var saveFailed = false
    @State private var saveErrorCode: String?
    /// Web `Toast kind="error" persistent`：标题“简历没有保存”、说明按错误码、动作“重试”（点了先收起，没存成再出来）。
    @State private var saveNotice: NoticeToastItem?
    /// 顶部提示（Web `Toast`）：导出、换模板、保存并离开没存成。
    @State private var toast: NoticeToastItem?
    /// 本地草稿：第一次改动起每分钟写一次，离开时立刻写；保存后删掉。
    @State private var draftKeeper = ResumeDraftKeeper(store: ResumeDraftStore.standard())
    @State private var draftTimer: Task<Void, Never>?
    /// 这台电脑上没保存的修改写在旧版本上：等用户选留哪一份，选之前不动草稿文件。
    @State private var draftConflict: ResumeLocalDraft?
    @State private var exporting = false
    @State private var importWarnings: [String] = []
    /// 新建引导（A2，Web `GuideFlow`）：引导进行中时整页换成引导——顶栏换成六步进度，纸右边一列一次问一件事。
    @State private var guideFlow: ResumeGuideFlow?
    /// 纸面实际页数（排版卡片“共 N 页”）。
    @State private var pageCount = 1
    /// 07.2 模板悬停预览：纸面临时换成的那套模板名。
    @State private var templatePreviewName: String?
    @State private var templatePreviewTask: Task<Void, Never>?
    /// 同一份正文下各模板的预览结果；正文一改就作废。
    @State private var templatePreviewCache: [String: JSONValue] = [:]

    private var dirty: Bool { record != nil && (doc != saved || style != savedStyle || title != (record?.text("title") ?? "")) }
    private var sections: [JSONValue] { doc["sections"]?.items ?? [] }
    private var templateKey: String { style["template_snapshot"]?.text("template_key") ?? "" }
    private var busy: Bool { saving || uploading }
    private var saveStatus: ResumeSave.Status { saving ? .saving : saveFailed ? .error : .idle }
    private var userID: String { session.coachUser }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let guideFlow {
                    ResumeGuideHead(flow: guideFlow, back: leave)
                        .padding(.leading, TitleRow.start).padding(.trailing, 14).frame(height: MainWindowSize.titleRow).background(Self.canvas)
                } else { toolbar }
            }.titleRowAbove()
            if !importWarnings.isEmpty { importBanner }
            if loading && record == nil { V3Loading("正在读取简历…").frame(maxWidth: .infinity, maxHeight: .infinity).background(Self.canvas) }
            else if record == nil {
                SpotEmpty(spot: "failed", title: "无法打开这份简历", detail: error ?? "简历读取失败。") {
                    Button("返回主页", action: leave).buttonStyle(.spot)
                    Button("重新尝试") { Task { await load() } }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36, width: 132))
                }.background(Self.canvas)
            } else {
                canvasArea
            }
        }
        .task { await load(); await loadGuide() }
        .onExitCommand { panel = nil }
        .onChange(of: doc) { _, next in templatePreviewCache = [:]; guideFlow?.paper = next; noteDraft() }
        .onChange(of: panel) { _, next in
            if next != "template" { previewTemplate(nil) }
        }
        .onChange(of: style) { _, _ in
            // 排版面板改的版式下发给纸面；纸面自己回报的（头像尺寸）不再回送
            if style != paperStyle { styleRevision += 1 }
            noteDraft()
        }
        .onChange(of: title) { _, _ in noteDraft() }
        .onDisappear { draftTimer?.cancel(); draftKeeper.flush() }
        // 直接退出应用时不一定走 onDisappear：没保存的修改也写到这台电脑，下次打开恢复
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in draftKeeper.flush() }
        // Web `ConfirmDialog`「修改还没保存」：暂不保存（修改留在这台电脑，下次打开时恢复）/ 保存并离开
        .centeredConfirmation(ResumeSave.leaveTitle, isPresented: $confirmLeave) {
            Button(ResumeSave.leaveConfirm) { Task { await saveAndLeave() } }.keyboardShortcut(.defaultAction)
            Button(ResumeSave.leaveDiscard) { leaveNow() }.alertSecondary()
            Button("取消", role: .cancel) {}
        } message: { Text(ResumeSave.leaveMessage) }
        // 必须选一个：没有「取消」，Esc 不关
        .centeredConfirmation(ResumeSave.draftConflictTitle, isPresented: Binding(get: { draftConflict != nil }, set: { _ in })) {
            Button(ResumeSave.draftConflictRestore) { resolveDraft(restore: true) }
            Button(ResumeSave.draftConflictDiscard, role: .destructive) { resolveDraft(restore: false) }
        } message: { Text(ResumeSave.draftConflictMessage) }
    }

    // MARK: Canvas

    /// Figma 03 页 07.0：编辑器整页铺满窗口，#f3f3f0 画布，顶栏与红绿灯同一行、和画布同底。
    static let canvas = Color(hex: 0xF3F3F0)
    /// 排版卡片（06.2）：顶栏「排版」打开，320 宽白卡贴在纸右边 28、和纸上沿对齐；窗口够宽时纸不让开。
    private var typeOpen: Bool { panel == "type" }
    private var guideOpen: Bool { guideFlow != nil }
    /// 模板栏（07.1）：顶栏「模板」打开，贴编辑器右边一整列（跟 Web 分区 18 一样，和右上角“模板”按钮同侧），纸往左让开。
    private var templateOpen: Bool { panel == "template" }
    /// 07.1 模板栏宽 343（含左侧 1 的细线）。
    static let railWidth: CGFloat = 343
    /// 引导列距纸 64（`.gf-stage`）。
    static let guideGap: CGFloat = 64
    /// 编辑器里 100% 时纸面宽 560（稿 A4 Page 560）。
    static let paperWidth: CGFloat = 560
    /// 纸面上沿离画布顶（稿 06.1：纸距顶栏下沿 57）；渲染器自己在纸上方留 8。
    static let paperTop: CGFloat = 49
    static let typeGap: CGFloat = 28
    static let zoomRange = 0.5...1.6

    /// 纸与右边一列当成一组居中：纸面宽 560 × 缩放（渲染器 EDITOR_PAGE_BASE_SCALE = 560 / 794，稿 A4 Page 560）；放不下时右列贴右 24。
    private func columnLayout(width: CGFloat) -> (paperTrailing: CGFloat, columnX: CGFloat) {
        let column = ResumeGuideColumn.width
        let gap = Self.guideGap
        let paper = Self.paperWidth * zoom
        let group = paper + gap + column
        if width >= group + 80 {
            let left = (width - group) / 2
            return (max(0, width - 2 * left - paper), left + paper + gap)
        }
        return (column + gap, width - column - 24)
    }

    /// 排版卡片开着时纸右边要让多少：窗口宽时纸不动；窄了先往左挪，再窄就跟着可用宽度缩小，卡片不压在纸上。
    private func typeInset(width: CGFloat) -> CGFloat {
        let column = Self.typeGap + 320 + 24
        return min(column, max(0, Self.paperWidth * zoom + column * 2 - width))
    }

    /// 排版卡片的左边。纸居中：纸右沿 = (宽 + 纸宽) / 2；放不下时卡片贴右 24，纸往左让（`typeInset`）
    private func typeCardX(width: CGFloat) -> CGFloat {
        max(24, min((width + Self.paperWidth * zoom) / 2 + Self.typeGap, width - 320 - 24))
    }

    /// 缩放条平时在右下角（右 24、下 22）；排版卡片会伸到那里时，让到卡片左边
    private func zoomBarTrailing(in size: CGSize) -> CGFloat {
        let corner = 24 + (templateOpen ? Self.railWidth : 0)
        guard typeOpen else { return corner }
        let x = typeCardX(width: size.width)
        let meets = x + 320 + 12 > size.width - corner - ResumeZoomBar.width && Self.paperTop + 8 + typeCardHeight + 12 > size.height - 22 - 30
        return meets ? size.width - x + 12 : corner
    }

    private var canvasArea: some View {
        GeometryReader { geometry in
            let width = geometry.size.width - (templateOpen ? Self.railWidth : 0)
            let layout = columnLayout(width: width)
            let typeInset = typeOpen && !guideOpen ? typeInset(width: width) : 0
            ZStack(alignment: .topLeading) {
                preview.padding(.top, Self.paperTop).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.trailing, (guideOpen ? layout.paperTrailing : typeInset) + (templateOpen ? Self.railWidth : 0))
                    .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.22), value: guideOpen || templateOpen || typeOpen)
                    .overlay(alignment: .topLeading) {
                        if typeOpen && !guideOpen {
                            typeCard.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { typeCardHeight = $0 }
                                .offset(x: typeCardX(width: width), y: Self.paperTop + 8)
                                .transition(.opacity.combined(with: .offset(y: -4)))
                        }
                    }
                // 引导列不挂在纸面上：纸面换稿（paperGeneration）会连带重建挂在它上面的视图，各步写到一半的状态会丢
                if let guideFlow {
                    ResumeGuideColumn(flow: guideFlow).frame(maxHeight: .infinity, alignment: .top).offset(x: layout.columnX)
                }
            }
        }
        .background(Self.canvas)
        .overlay(alignment: .trailing) {
            if templateOpen {
                // 稿：栏底色跟画布一样，不加白底；只有一条 #e4e4e0 竖线，从工具栏下 40 起一直到底
                VStack(spacing: 0) { panelView }.frame(width: Self.railWidth).frame(maxHeight: .infinity, alignment: .top)
                    .overlay(alignment: .leading) { Rectangle().fill(V3.cl).frame(width: 1).padding(.top, 40) }
                    .transition(.move(edge: .trailing)).accessibilityElement(children: .contain)
            }
        }
        .overlay {
            if record != nil, paperSeed != nil, !guideOpen {
                GeometryReader { geometry in
                    ResumeZoomBar(zoom: zoom, range: Self.zoomRange) { setZoom($0) }
                        .coachTarget(canvasCoach.open && panel == nil, label: "编辑器画布引导",
                                     message: "按住纸外空白处可以拖动，双击回到中间。\n按住 ⌘ 滚动滚轮缩放，或点这里的 − 和 +。",
                                     actions: [CoachAction(label: "知道了")]) { canvasCoach.dismiss() }
                        .padding(.trailing, zoomBarTrailing(in: geometry.size)).padding(.bottom, 22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                // 保存失败：常驻顶部（Figma 21 · C3），不自动消失、不能关，保存成功后消失
                NoticeToast(item: $saveNotice) { _ in Task { await save() } }
                NoticeToast(item: $toast)
            }.padding(.top, 15)
        }
        .overlay { if let zoomBadge { zoomFeedback(zoomBadge) } }
        .animation(.easeOut(duration: 0.16), value: typeOpen)
    }

    /// 14.2：每份简历第一次打开时指一下缩放条（Web `useScenario("editor-canvas:<id>")`）。
    private var canvasCoach: CoachSlot { CoachSlot(id: "editor-canvas:\(resumeID)", user: session.coachUser) }

    @ViewBuilder private var typeCard: some View {
        if ResumeTypeSettings.read(style) != nil {
            TypeCard(settings: typeBinding, pageCount: pages, sections: sections,
                     columns: ResumeLayout.columns(data: doc, style: style), label: sectionLabel, disabled: busy,
                     reorder: { order in channel.send(.reorder(order.map(\.nodeKey))) },
                     rename: { id, title in channel.send(.rename(id, title)) },
                     remove: { id in channel.send(.remove(id)) })
        } else {
            Text("当前模板不支持调整排版").font(V3.sans(12.5)).foregroundStyle(V3.fnt).padding(24).frame(width: 320)
                .background(.white, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(V3.cl))
        }
    }

    /// `.workbench-zoom-feedback`：居中 104×68 的深色半透明块，等宽数字百分比。
    private func zoomFeedback(_ value: Double) -> some View {
        Text("\(Int((value * 100).rounded()))%").font(.system(size: 20, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
            .padding(.horizontal, 18).frame(minWidth: 104, minHeight: 68)
            .background(Color(red: 15 / 255, green: 18 / 255, blue: 22 / 255).opacity(0.84), in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: Color(red: 15 / 255, green: 18 / 255, blue: 22 / 255).opacity(0.22), radius: 21, y: 16)
            .allowsHitTesting(false).accessibilityLabel("缩放 \(Int((value * 100).rounded()))%")
    }

    /// Web `previewScale`：0.5–1.6；按钮与快捷键按 0.1 取整，滚轮按页面给的步进。
    private func setZoom(_ value: Double, step: Bool = true) {
        zoom = min(1.6, max(0.5, step ? (value * 10).rounded() / 10 : value))
        zoomBadge = zoom
        Task { try? await Task.sleep(for: .milliseconds(900)); if zoomBadge == zoom { zoomBadge = nil } }
    }

    private var importBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(V3.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("请检查导入结果").font(V3.sans(12.5, weight: .semibold))
                Text(importWarnings.map(Self.importWarningText).joined(separator: "；")).font(V3.sans(12)).foregroundStyle(V3.sub).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button { importWarnings = [] } label: { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("关闭导入质量提示")
        }.padding(12).background(V3.orangeSoft).accessibilityElement(children: .contain)
    }

    // MARK: Toolbar & preview

    /// 顶栏（Figma 04 页 04 分区）：左 ← | 排版 模板；简历名在整个窗口正中、点了直接改名；
    /// 右 撤销 重做 | 保存 +「导出 PDF」浅灰胶囊。没有改动时保存显示灰字“已保存”。
    /// 整行 52 高，与红绿灯同一中线（y=26），左边让开红绿灯（`TitleRow.start`）。
    private var toolbar: some View {
        let open: ResumeEditorMenu.Command? = typeOpen ? .type : templateOpen ? .template : nil
        let locked = busy || conflict || record == nil
        let items = ResumeEditorMenu.items(canUndo: canUndo && !busy, canRedo: canRedo && !busy, openCard: open, exporting: exporting,
                                           typeDisabled: locked, templateDisabled: locked, exportDisabled: exporting || record == nil)
        let item = Dictionary(uniqueKeysWithValues: items.compactMap { entry in entry.command.map { ($0, entry) } })
        return ZStack {
            HStack(spacing: 2) {
                Button { leave() } label: {
                    Image(systemName: "arrow.left").font(.system(size: 14)).frame(width: 28, height: 28).contentShape(Circle())
                }.buttonStyle(HeadIconStyle()).help("返回我的简历").accessibilityLabel("返回我的简历")
                divider
                command(item[.type]); command(item[.template])
                Spacer(minLength: 16)
                iconCommand(item[.undo], "arrow.uturn.backward").keyboardShortcut("z", modifiers: .command)
                iconCommand(item[.redo], "arrow.uturn.forward").keyboardShortcut("z", modifiers: [.command, .shift])
                divider
                if conflict { Button("重新载入") { Task { await load() } }.buttonStyle(HeadTextStyle(strong: true)) }
                Button(ResumeSave.headLabel(saveStatus, dirty: dirty)) { Task { await save() } }
                    .buttonStyle(HeadTextStyle(strong: true))
                    .disabled(!ResumeSave.buttonEnabled(loaded: record != nil, dirty: dirty, status: saveStatus, pending: uploading || conflict))
                    .keyboardShortcut("s", modifiers: .command)
                    .help("保存到云端（⌘S）")
                if let export = item[.export] {
                    Button(export.label) { perform(.export) }.buttonStyle(HeadTextStyle(strong: true, filled: true)).disabled(!export.enabled).padding(.leading, 4)
                }
            }
            .padding(.leading, TitleRow.start).padding(.trailing, 14)
            // 简历名在整个窗口正中，不随左边给红绿灯让出的位置偏右；窄窗口给两侧按钮让位
            TitleField(title: $title).frame(maxWidth: 300).disabled(saving && panel == "template")
        }
        .frame(height: MainWindowSize.titleRow)
        .background(Self.canvas)
    }

    private var divider: some View { Rectangle().fill(Color.black.opacity(0.1)).frame(width: 1, height: 16).padding(.horizontal, 6) }

    /// 排版、模板：文字按钮，卡片开着时垫浅灰底。
    @ViewBuilder private func command(_ item: ResumeEditorMenu.Item?) -> some View {
        if let item, let name = item.command {
            Button(item.label) { perform(name) }.buttonStyle(HeadTextStyle(filled: item.checked)).disabled(!item.enabled)
                .accessibilityAddTraits(item.checked ? .isSelected : [])
        }
    }

    private func iconCommand(_ item: ResumeEditorMenu.Item?, _ icon: String) -> some View {
        Button { if let name = item?.command { perform(name) } } label: {
            Image(systemName: icon).font(.system(size: 13)).frame(width: 28, height: 28).contentShape(Circle())
        }
        .buttonStyle(HeadIconStyle()).disabled(item?.enabled != true)
        .help("\(item?.label ?? "")（\(item?.hint ?? "")）").accessibilityLabel(item?.label ?? "")
    }

    private func perform(_ command: ResumeEditorMenu.Command) {
        switch command {
        case .undo: channel.send(.undo)
        case .redo: channel.send(.redo)
        case .type: togglePanel("type")
        case .template: togglePanel("template")
        case .export: Task { await exportPDF() }
        }
    }

    /// 纸面实际页数；智能一页时为 1。
    private var pages: Int { ResumeTypeSettings.read(style)?.smartOnePage == true ? 1 : max(1, pageCount) }

    @ViewBuilder private var panelView: some View {
        switch panel {
        case "template":
            TemplateSwitchSheet(currentKey: templateKey, disabled: busy || conflict, apply: applyTemplate, close: { panel = nil },
                                preview: previewTemplate)
        default: EmptyView()
        }
    }

    private var typeBinding: Binding<ResumeTypeSettings> {
        Binding(get: { ResumeTypeSettings.read(style) ?? ResumeTypeSettings(fontFamily: ResumeTypeSettings.serifStack, fontSize: 10, lineHeight: 1.5, pageMargin: 16, verticalPageMargin: 14, smartOnePage: false) },
                set: { style = $0.apply(to: style) })
    }

    /// 可编辑纸面：`.workbench-paper-scroll` 与纸面缩放都在页面里按 Web 规则实现（⌘ + 滚轮缩放回报给原生）；
    /// ⌘+ / ⌘− / ⌘0 缩放并显示百分比。
    @ViewBuilder private var preview: some View {
        if let paperSeed, let record {
            ResumeEditorPaperView(resumeID: resumeID, data: paperSeed["data"] ?? .null, style: paperSeed["style"] ?? .null, layoutPlan: record["layout_plan"],
                                  liveStyle: style, styleRevision: styleRevision, zoom: zoom, horizontal: false,
                                  channel: channel, api: session.api, onEvent: handlePaper)
                .id(paperGeneration)
                .clipped()
                .overlay(alignment: .bottom) {
                    if let paperNote { Text(paperNote).font(V3.sans(11.5)).foregroundStyle(V3.orange).padding(8).background(.white, in: Capsule()).padding(.bottom, 16) }
                }
                .background {
                    Group {
                        Button("") { setZoom(zoom + 0.1) }.keyboardShortcut("=", modifiers: .command)
                        Button("") { setZoom(zoom - 0.1) }.keyboardShortcut("-", modifiers: .command)
                        Button("") { setZoom(1) }.keyboardShortcut("0", modifiers: .command)
                    }.opacity(0).accessibilityHidden(true)
                }
        } else { V3Loading("正在读取简历…").frame(maxWidth: .infinity, maxHeight: .infinity) }
    }

    private func handlePaper(_ event: ResumeEditorEvent) {
        switch event {
        case .changed(let data, let next):
            paperNote = nil
            doc = data
            paperStyle = next
            if next != style { style = next }
        case .history(let undo, let redo): canUndo = undo; canRedo = redo
        case .zoom(let value): setZoom(value, step: false)
        case .error(let message): paperNote = message
        case .pages(let count): pageCount = count
        }
    }

    // MARK: Template preview

    /// 07.2：鼠标停在一套上，纸面临时换成这套（内容还是这份，`template-preview` 不保存）；nil 恢复原纸面。
    private func previewTemplate(_ template: ResumeTemplate?) {
        templatePreviewTask?.cancel()
        guard let template, panel == "template", !busy, TemplateSwitchSheet.key(template) != templateKey else {
            templatePreviewTask = nil
            if templatePreviewName != nil { templatePreviewName = nil; channel.previewTemplate(nil) }
            return
        }
        if let cached = templatePreviewCache[template.id] {
            templatePreviewName = template.name
            channel.previewTemplate(cached)
            return
        }
        let body: JSONValue = .object(["template_id": .string(template.id), "data": ResumeDocument.prepareForSave(doc, previous: saved)])
        templatePreviewTask = Task {
            // 预览失败就停在原纸面，不打扰；点卡片换模板时才报错
            guard let preview = try? await session.api.careerRequest(path: "/api/resumes/\(resumeID)/template-preview", method: "POST", query: [:], body: body)["preview"],
                  !Task.isCancelled, panel == "template" else { return }
            templatePreviewCache[template.id] = preview
            templatePreviewName = template.name
            channel.previewTemplate(preview)
        }
    }

    /// 与 Web `importWarningMessage` 相同的导入质量提示文案。
    static func importWarningText(_ code: String) -> String {
        [
            "pdf_ocr_applied": "PDF 已使用 OCR，请核对姓名、日期和数字",
            "pdf_low_text_quality": "PDF 文本质量偏低，请重点核对遗漏和错字",
            "docx_embedded_images_omitted": "DOCX 中的图片未导入",
            "docx_textbox_order_may_change": "DOCX 文本框的阅读顺序可能发生变化",
            "document_heading_structure_missing": "原文缺少明确章节标题，已按全文识别",
            "source_quote_not_found": "部分结构化内容无法定位到原文短句",
            "unparsed_work_start_date": "部分工作开始日期未能识别",
            "unparsed_work_end_date": "部分工作结束日期未能识别",
            "unmapped_fragments_preserved": "部分原文已按自定义章节保留，请人工整理",
            "structure_enhancement_unavailable": "自动分段未完成，请检查板块和经历条目",
            "structure_needs_review": "部分经历可能识别有误，请检查板块和经历条目",
        ][code] ?? "部分内容需要人工核对"
    }

    private func sectionLabel(_ section: JSONValue) -> String {
        let title = ResumeDocument.value(section["title"])
        return title.isEmpty ? (ResumeDocument.sectionKinds.first { $0.key == section.text("semantic_kind") }?.label ?? "模块") : title
    }

    // MARK: Actions

    /// `restoreDraft`：打开编辑器时，这台电脑上有这一版的没保存修改就换上（Web `applyResumeWithLocalDraft`）。
    private func apply(_ resume: JSONValue, restoreDraft: Bool = false) async {
        record = resume
        saved = resume["data"] ?? .null
        doc = saved
        savedStyle = resume["style"] ?? .null
        style = savedStyle
        title = resume.text("title")
        paperNote = nil
        templatePreviewTask?.cancel(); templatePreviewName = nil; templatePreviewCache = [:]
        importWarnings = (resume["import"]?["warnings"]?.items ?? resume["import_warnings"]?.items ?? []).compactMap(\.stringValue)
        saveFailed = false; saveNotice = nil; canUndo = false; canRedo = false
        draftConflict = nil
        if restoreDraft, let draft = draftKeeper.store?.read(user: userID, resume: resumeID),
           draft.data != doc || draft.style != style || draft.title != title {
            if draft.baseLockVersion == resume["lock_version"]?.integer ?? 0 { doc = draft.data; style = draft.style; title = draft.title }
            else { draftConflict = draft }
        }
        showOnPaper()
    }

    /// 纸面整份换成当前的正文与版式。
    private func showOnPaper() {
        paperSeed = .object(["data": doc, "style": style])
        paperStyle = style
        paperGeneration += 1
    }

    /// 恢复：换上草稿，留待保存（保存时以现在这一版为底，会盖掉别处的更新）；用最新版本：删掉草稿。
    private func resolveDraft(restore: Bool) {
        guard let draft = draftConflict else { return }
        draftConflict = nil
        guard restore else { draftKeeper.clear(user: userID, resume: resumeID); return }
        doc = draft.data; style = draft.style; title = draft.title
        showOnPaper()
        noteDraft()
        // 立刻按现在这一版重写，不等一分钟的计时
        draftTimer?.cancel(); draftKeeper.flush()
    }

    /// 保存成功：更新已保存的基线与记录；保存期间用户继续编辑的内容保留，等下一次点保存。
    private func applySaved(_ resume: JSONValue, keeping pending: (JSONValue, JSONValue, String)) async {
        let editedDuringSave = doc != pending.0 || style != pending.1 || title != pending.2
        let current = (doc, style, title)
        record = resume
        saved = resume["data"] ?? .null
        savedStyle = resume["style"] ?? .null
        if editedDuringSave {
            doc = current.0; style = current.1; title = current.2
        } else {
            // 已保存的正文以服务端为准，但不重载纸面（保留光标与撤销历史）
            doc = saved; title = resume.text("title")
            if style != savedStyle { paperStyle = savedStyle; style = savedStyle }
        }
        noteDraft()
    }

    /// 本地草稿（Web `scheduleLocalResumeDraft`）：有没保存的修改就记下，第一次改动起一分钟写一次；已保存就删掉。
    private func noteDraft() {
        guard let record, !userID.isEmpty, draftConflict == nil else { return }
        guard dirty else {
            draftTimer?.cancel(); draftTimer = nil
            draftKeeper.clear(user: userID, resume: resumeID)
            return
        }
        let draft = ResumeLocalDraft(userID: userID, resumeID: resumeID, baseLockVersion: record["lock_version"]?.integer ?? 0,
                                     title: title, data: doc, style: style)
        if draftKeeper.note(draft) {
            let keeper = draftKeeper
            draftTimer = Task {
                try? await Task.sleep(for: ResumeSave.draftInterval)
                guard !Task.isCancelled else { return }
                keeper.flush()
            }
        }
    }

    /// 离开编辑器：有没保存的修改时先问（Web `leaveSafely`）。
    private func leave() {
        guard ResumeSave.needsLeaveConfirmation(dirty: dirty, uploading: uploading) else { leaveNow(); return }
        confirmLeave = true
    }

    /// 直接离开（暂不保存）：没保存的修改立刻写到这台电脑，下次打开时恢复。
    private func leaveNow() {
        draftTimer?.cancel()
        draftKeeper.flush()
        close()
    }

    /// 保存并离开：没存成就留在本页说一句（Web `saveAndLeave`）。
    private func saveAndLeave() async {
        await save()
        if saveFailed || dirty {
            toast = .failed(ResumeSave.leaveFailed)
            return
        }
        leaveNow()
    }

    /// 编辑器“导出 PDF”（Web `exportResumePdf`）：先把当前修改存到服务端，再按最新 lock_version 导出。
    private func exportPDF() async {
        guard !exporting else { return }
        if dirty { await save() }
        guard !dirty, !saveFailed else {
            toast = .failed(ResumeSave.imageContractMessage(saveErrorCode) ?? "简历保存失败，请修正后重试")
            return
        }
        guard let record, let version = record["lock_version"]?.integer, version > 0 else { toast = .failed("简历暂时无法导出，请稍后重试"); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = ResumesView.fileName(title)
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        exporting = true; error = nil
        toast = .waiting("正在生成 PDF…")
        defer { exporting = false }
        do {
            let data = try await session.api.downloadResumePDF(id: resumeID, lockVersion: version)
            try data.write(to: destination, options: .atomic)
            toast = .done("PDF 已导出")
        } catch {
            if case APIError.unauthorized = error { toast = nil; return }
            if error is CocoaError { toast = .failed("PDF 已生成，但保存到所选位置失败，请换个位置重试。"); return }
            let code: String? = if case APIError.server(_, let code) = error { code } else { nil }
            let status: Int? = if case APIError.server(let status, _) = error { status } else { nil }
            toast = .failed(ResumeSave.pdfExportError(code: code, status: status))
        }
    }

    /// 引导、小绘写入前：有未保存修改先保存；保存失败不写（Web `flushActiveDraft`）。
    private func saveBeforeWrite() async -> Bool {
        if dirty { await save() }
        return !dirty
    }

    private func togglePanel(_ key: String) {
        panel = panel == key ? nil : key
    }

    /// 进编辑器先读引导：进行中才换成引导页；已结束或没有引导时就是普通编辑器（Web 已去掉编辑器里的重新打开入口）。
    private func loadGuide() async {
        guard let loaded = try? await session.api.careerRequest(path: "/api/resumes/\(resumeID)/guide", method: "GET", query: [:], body: nil)["guide"],
              loaded.text("status") == "active" else { return }
        let flow = ResumeGuideFlow(resumeID: resumeID, guide: loaded, templateID: record?["template_id"]?.stringValue, api: session.api)
        flow.paper = doc
        flow.applied = { resume in Task { await apply(resume) } }
        flow.saveFirst = { await saveBeforeWrite() }
        flow.restore = { before in doc = before; channel.replaceData(before) }
        flow.applyTemplate = { template in
            let failed = await applyTemplate(template)
            if failed == nil { flow.templateID = template.id }
            return failed
        }
        flow.finished = { guideFlow = nil; panel = nil }
        panel = nil
        guideFlow = flow
    }

    private func load() async {
        // 保存冲突后重新载入：页面上的修改先写到这台电脑，读回最新版本后由用户选留哪一份
        draftTimer?.cancel(); draftKeeper.flush()
        loading = true; error = nil; conflict = false
        defer { loading = false }
        do {
            let result = try await session.api.careerRequest(path: "/api/resumes/\(resumeID)", method: "GET", query: [:], body: nil)
            guard let resume = result["resume"] else { throw APIError.invalidResponse }
            // 等结果的这段时间页面还能编辑，新改的也要先写下来再读草稿
            draftTimer?.cancel(); draftKeeper.flush()
            await apply(resume, restoreDraft: true)
        } catch {
            self.error = ResumeRequest.errorMessage(error, fallback: "简历读取失败，请稍后重试。")
        }
    }

    private func save() async {
        guard let record, dirty, !saving else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { error = "简历名称不能为空。"; return }
        saving = true; error = nil; notice = nil
        defer { saving = false }
        var body: [String: JSONValue] = ["base_lock_version": record["lock_version"] ?? .number(1)]
        if doc != saved { body["data"] = ResumeDocument.prepareForSave(doc, previous: saved) }
        if style != savedStyle { body["style"] = style }
        if name != record.text("title") { body["title"] = .string(name) }
        do {
            let result = try await session.api.careerRequest(path: "/api/resumes/\(resumeID)", method: "PUT", query: [:], body: .object(body))
            guard let resume = result["resume"] else { throw APIError.invalidResponse }
            let pending = (doc, style, title)
            await applySaved(resume, keeping: pending)
            saveFailed = false; saveErrorCode = nil; saveNotice = nil
        } catch {
            if case APIError.server(409, "RESUME_EDIT_CONFLICT") = error { conflict = true }
            self.error = ResumeDocument.saveError(error)
            saveErrorCode = if case APIError.server(_, let code) = error { code } else { nil }
            saveFailed = true
            saveNotice = .failed(ResumeSave.failureTitle, ResumeSave.failureMessage(code: saveErrorCode),
                                 actions: [.init(label: "重试", id: "retry")], persistent: true)
        }
    }

    /// Web `applyTemplate`：随请求提交当前正文与名称；未保存的版式设置在新模板上重新套用，留待保存。
    private func applyTemplate(_ template: ResumeTemplate) async -> String? {
        guard let record, !busy else { return nil }
        previewTemplate(nil)
        saving = true; error = nil; notice = nil
        defer { saving = false }
        let pendingType = style != savedStyle ? ResumeTypeSettings.read(style) : nil
        var body: [String: JSONValue] = ["template_id": .string(template.id), "base_lock_version": record["lock_version"] ?? .number(1)]
        if doc != saved { body["data"] = ResumeDocument.prepareForSave(doc, previous: saved) }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != record.text("title") { body["title"] = .string(name) }
        do {
            let result = try await session.api.careerRequest(path: "/api/resumes/\(resumeID)/apply-template", method: "POST", query: [:], body: .object(body))
            guard let resume = result["resume"] else { throw APIError.invalidResponse }
            await apply(resume)
            if let pendingType { style = pendingType.apply(to: style) }
            toast = .done("已切换为“\(template.name)”，内容已按新模板重新排版")
            return nil
        } catch {
            if case APIError.server(409, "RESUME_EDIT_CONFLICT") = error { conflict = true }
            let message = ResumeDocument.saveError(error)
            self.error = message
            if guideFlow == nil { toast = .failed("模板切换失败，当前简历未被替换") }
            return message
        }
    }

}

/// 顶栏图标按钮：28×28 圆形，平时透明，悬停浅灰底。
private struct HeadIconStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        let on = enabled && (hover || configuration.isPressed)
        configuration.label
            .foregroundStyle(!enabled ? Color(hex: 0xC4C4BD) : on ? V3.txt : Color(hex: 0x3B3B37))
            .background(on ? Color.black.opacity(0.06) : .clear, in: Circle())
            .onHover { hover = $0 }
            .titleRowControl()
    }
}

/// 顶栏文字按钮：30 高、13 号；`strong` 墨黑中粗（保存、导出），`filled` 垫浅灰胶囊（导出、开着的卡片）。
private struct HeadTextStyle: ButtonStyle {
    var strong = false
    var filled = false
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        let on = enabled && (hover || configuration.isPressed)
        configuration.label
            .font(V3.sans(13, weight: strong ? .medium : .regular)).lineLimit(1).fixedSize()
            .foregroundStyle(!enabled ? Color(hex: 0x8A8A83) : strong || on ? V3.txt : Color(hex: 0x3B3B37))
            .padding(.horizontal, filled && strong ? 16 : 12).frame(height: 30)
            .background(Color.black.opacity(filled ? (on ? 0.09 : 0.055) : on ? 0.04 : 0), in: Capsule())
            .contentShape(Capsule())
            .onHover { hover = $0 }
            .titleRowControl()
    }
}

/// `.workbench-title`：标题随内容伸缩（最宽 420、最窄 40），28 高、内边距 6、14.5/500 居中；悬停灰底，编辑时白底描边。
private struct TitleField: View {
    @Binding var title: String
    @FocusState private var focused: Bool
    @State private var hover = false
    var body: some View {
        // 宽度按同一字体的隐藏文字量（系统字体量出来比随包字体窄，短标题也会被截成「我的…」）
        Text(verbatim: title.isEmpty ? " " : title).font(V3.sans(14, weight: .medium)).lineLimit(1).padding(.horizontal, 2).hidden()
            .overlay {
                TextField("", text: $title).textFieldStyle(.plain).font(V3.sans(14, weight: .medium)).lineLimit(1).truncationMode(.tail).foregroundStyle(V3.txt)
                    .multilineTextAlignment(.center).focused($focused).accessibilityLabel("简历标题")
            }
            .padding(.horizontal, 6).frame(minWidth: 40, maxWidth: 560).frame(height: 28).fixedSize(horizontal: true, vertical: false)
            .background(focused ? .white : hover ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(focused ? V3.cl : .clear))
            .onHover { hover = $0 }
    }
}
