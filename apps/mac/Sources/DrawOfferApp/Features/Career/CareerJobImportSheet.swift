import AppKit
import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

/// 03 · 导入岗位（Web `JobSmartImportDialog`）：固定 640×600，粘贴文字 / 上传截图 / 手工填写三种方式，
/// 识别后切到「手工填写」并填好字段，核对后创建岗位、放进看板「待投递」。来源链接已有岗位时先问要不要更新原来那条。
struct CareerJobImportSheet: View {
    enum Tab: Hashable { case text, image, manual }
    let api: any APIClient
    let close: () -> Void
    let installPlugin: () -> Void
    let created: (CreatedJob) -> Void

    @State private var tab: Tab = .text
    @State private var text = ""
    @State private var image: (data: Data, name: String, type: String)?
    @State private var preview: NSImage?
    @State private var form: [String: String] = [:]
    /// 字段是识别出来的：不再显示「手工填写」的说明，有提醒就放在字段上面
    @State private var recognized = false
    @State private var warnings: [String] = []
    /// 已经在本机识别过的文字；同一段文字再点“确认导入”就交给 AI。
    @State private var locallyParsed: String?
    @State private var expanded = Set<String>()
    @State private var busy = false
    @State private var error: String?
    /// 手工填写页保存失败：顶部提示，不占表单的位置
    @State private var notice: NoticeToastItem?
    @State private var duplicate: JobDuplicateError?
    @State private var replacing = false
    @State private var replaceError: String?
    /// 公司库里查到的图标，记着是给哪个名字查的
    @State private var library: (name: String, url: String)?
    @State private var pasteMonitor: Any?
    @State private var dropping = false
    @State private var task: Task<Void, Never>?
    /// 投递简历：nil 为还没读到列表；只有一份时直接选上，多份由用户自己选。岗位创建时同一事务绑定到待投递记录。
    @State private var resumes: [JSONValue]?
    @State private var resumeID = ""
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?

    private static let limit = 60_000
    private var companyName: String { (form["company_name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 自己填的 https 图标地址优先，其次公司库
    private var companyLogo: String {
        let own = (form["logo_url"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return own.hasPrefix("https://") ? own : library?.name == companyName ? library?.url ?? "" : ""
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                head
                tabs.padding(.top, 19)
                if tab == .manual && recognized { Color.clear.frame(height: 18) } else {
                    Text(hint).font(V3.sans(12)).foregroundStyle(V3.fnt).lineSpacing(3).padding(.top, 18).padding(.bottom, 12)
                }
                Group {
                    switch tab {
                    case .text: textPane
                    case .image: imagePane
                    case .manual: manualPane
                    }
                }.frame(maxHeight: .infinity, alignment: .top)
                if busy && tab != .manual { progress }
                if let error, tab != .manual {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.circle").font(.system(size: 12))
                        Text(error).fixedSize(horizontal: false, vertical: true)
                        Button("改为手工填写") { select(.manual) }.buttonStyle(.plain).foregroundStyle(V3.link).padding(.leading, 4).fixedSize()
                    }.font(V3.sans(12)).foregroundStyle(V3.red).padding(.top, 10)
                }
            }
            .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 24)
            .frame(maxHeight: .infinity, alignment: .top)
            Rectangle().fill(ImportInk.divider).frame(height: 1)
            foot.padding(.horizontal, 32).frame(height: 72)
        }
        .frame(width: 640, height: 600)
        .background(.white)
        .interactiveDismissDisabled(busy)
        .onDisappear { task?.cancel(); if let pasteMonitor { NSEvent.removeMonitor(pasteMonitor) }; pasteMonitor = nil }
        .overlay(alignment: .top) { NoticeToast(item: $notice).padding(.top, 16) }
        .task { await loadResumes() }
        .task(id: companyName) { await loadLogo() }
        .onAppear(perform: watchPaste)
        .centeredSheet(isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } })) { duplicateDialog }
    }

    // MARK: 头部与切换

    private var head: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 7) {
                Text("导入岗位").font(V3.sans(20, weight: .semibold)).foregroundStyle(V3.txt).frame(height: 28)
                Text("识别成岗位草稿，核对后放进看板「待投递」。").font(V3.sans(14)).foregroundStyle(V3.fnt).frame(height: 22)
            }
            Spacer(minLength: 12)
            CareerCloseButton(action: cancel)
        }
    }

    private var tabs: some View {
        HStack(spacing: 3) {
            ForEach([(Tab.text, "text.alignleft", "粘贴岗位文字"), (.image, "photo", "上传岗位截图"), (.manual, "pencil", "手工填写")], id: \.0) { item in
                let on = tab == item.0
                Button { select(item.0) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.1).font(.system(size: 13)).foregroundStyle(on ? V3.txt : V3.fnt)
                        Text(item.2).font(V3.sans(13, weight: on ? .medium : .regular)).foregroundStyle(on ? V3.txt : V3.fnt).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).frame(height: 32)
                    .background(on ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? V3.sk2 : .clear))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(busy).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(3).background(V3.field, in: RoundedRectangle(cornerRadius: 10)).opacity(busy ? 0.55 : 1)
    }

    private var hint: String {
        switch tab {
        case .text: "适合网页上能复制文字的岗位：职位、职责、要求和薪资一起粘进来，识别得更完整。"
        case .image: "适合 App 里不能复制的岗位：截一张包含职位名称和岗位要求的图，识别后逐项核对。"
        case .manual: "适合内推、线下招聘的岗位：填好带 * 的四项就能创建，其余之后在岗位详情里补。"
        }
    }

    // MARK: 粘贴文字

    private var textPane: some View {
        ZStack(alignment: .bottomTrailing) {
            TextEditor(text: $text)
                .font(V3.sans(13)).foregroundStyle(V3.txt).scrollContentBackground(.hidden)
                .lineSpacing(5).padding(.horizontal, 11).padding(.top, 10).padding(.bottom, 26)
                .disabled(busy).opacity(busy ? 0.55 : 1)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("粘贴职位名称、岗位职责、任职要求、薪资和公司信息…").font(V3.sans(13)).foregroundStyle(ImportInk.placeholder)
                            .padding(.horizontal, 16).padding(.top, 10).allowsHitTesting(false)
                    }
                }
                .onChange(of: text) { _, _ in error = nil }
                .accessibilityLabel("岗位文字")
            Text("\(text.count) / \(Self.limit)").font(V3.number(11, weight: .regular))
                .foregroundStyle(text.count > Self.limit ? V3.red : ImportInk.placeholder).padding(.trailing, 14).padding(.bottom, 10)
        }
        .frame(minHeight: 140, maxHeight: .infinity)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(V3.sk2))
    }

    // MARK: 上传截图

    private var imagePane: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let image {
                HStack(spacing: 14) {
                    Group {
                        if let preview { Image(nsImage: preview).resizable().aspectRatio(contentMode: .fill) } else { V3.field }
                    }.frame(width: 116, height: 96).clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(image.name).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.middle)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(image.data.count), countStyle: .file)).font(V3.number(11, weight: .regular)).foregroundStyle(V3.fnt)
                    }
                    Spacer(minLength: 8)
                    Button("移除图片") { self.image = nil; preview = nil; error = nil }.buttonStyle(CareerPillStyle(height: 30)).disabled(busy)
                }
                .padding(16).frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(V3.sk2))
            } else {
                Button(action: chooseImage) {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.up.to.line").font(.system(size: 16, weight: .medium)).foregroundStyle(V3.txt)
                            .frame(width: 43, height: 43).background(.white, in: Circle()).overlay(Circle().stroke(V3.cl))
                        Text("点击上传，或把截图拖进来、直接粘贴（⌘V）").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt)
                        Text("PNG、JPEG 或 WebP · 最大 10 MB · 每次一张").font(V3.sans(12)).foregroundStyle(ImportInk.hint)
                    }
                    .frame(maxWidth: .infinity, minHeight: 140, maxHeight: .infinity)
                    .background(dropping ? V3.field : Color(hex: 0xFAFAF8), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(dropping ? V3.txt : Color(hex: 0xCFCFCB), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(busy).accessibilityLabel("选择岗位截图")
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first else { return false }
                    load(url); return true
                } isTargeted: { dropping = $0 }
            }
            HStack(spacing: 18) {
                ForEach(["截图里要有职位名称和公司", "一屏放不下就截最关键的一屏"], id: \.self) { tip in
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(V3.green)
                        Text(tip).font(V3.sans(12)).foregroundStyle(V3.fnt)
                    }
                }
            }
        }
    }

    // MARK: 手工填写 / 核对

    private var manualPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if recognized && !warnings.isEmpty {
                    Text(warnings.joined(separator: " ")).font(V3.sans(12)).foregroundStyle(V3.orange).lineHeight(12, 18).padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading).background(V3.orangeSoft, in: RoundedRectangle(cornerRadius: 8)).padding(.bottom, 16)
                }
                grid([
                    field("job_title", "职位名称", "例如：后端开发工程师", required: true),
                    field("company_name", "公司名称", "例如：星河科技", required: true),
                    choice("employment_type", "求职分类", [("internship", "实习"), ("campus", "校招"), ("full_time", "正式")], required: true),
                    resumeCell,
                    field("salary_text", "薪资范围", "例如：25-40K，或面议"),
                    field("work_city", "工作城市", "例如：杭州", icon: "mappin"),
                ])
                HStack(alignment: .firstTextBaseline) {
                    Text("更多信息").font(V3.sans(12, weight: .medium)).foregroundStyle(V3.fnt)
                    Spacer()
                    Text("可选，之后在岗位详情也能改").font(V3.sans(11)).foregroundStyle(ImportInk.placeholder)
                }.padding(.top, 24).padding(.bottom, 8)
                FlowLayout(spacing: 8) {
                    ForEach(groups, id: \.0) { group in
                        let open = expanded.contains(group.0)
                        Button {
                            if open { expanded.remove(group.0) } else { expanded.insert(group.0) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: open ? "minus" : "plus").font(.system(size: 10, weight: .medium)).foregroundStyle(V3.sub)
                                Text(group.1).font(V3.sans(12)).foregroundStyle(Color(hex: 0x3A3A38))
                            }
                            .padding(.leading, 10).padding(.trailing, 12).frame(height: 28)
                            .background(.white, in: Capsule()).overlay(Capsule().stroke(open ? V3.txt : V3.sk2))
                            .contentShape(Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(open ? .isSelected : [])
                    }
                }
                if expanded.contains("requirements") {
                    section([
                        area("description", "职位描述", "填写岗位职责、工作内容和任职要求（可选）"),
                        field("skills", "技能", "使用逗号或换行分隔，例如：Java、SQL"),
                        field("education_requirement", "学历要求", "例如：本科及以上"),
                        field("experience_requirement", "经验要求", "例如：3-5年"),
                    ])
                }
                if expanded.contains("work") {
                    section([choice("work_mode", "工作方式", [("onsite", "现场"), ("hybrid", "混合"), ("remote", "远程")]),
                                         field("work_address", "详细地址", "填写办公地点或详细地址"), field("work_schedule", "工作安排", "例如：双休、弹性打卡")])
                }
                if expanded.contains("company") {
                    section([
                        field("company_industry", "行业", "例如：互联网、金融"), field("company_size", "公司规模", "例如：100-499人"),
                        field("company_financing_stage", "融资阶段", "例如：A轮、上市公司"), field("recruiter_name", "招聘者姓名", "填写联系人姓名"),
                        field("recruiter_title", "招聘者职位", "填写联系人职位"), field("logo_url", "公司 Logo URL（可选）", "填写公开可访问的 HTTPS 图片地址", wide: true),
                    ])
                }
                if expanded.contains("source") {
                    section([field("source_url", "来源链接（可选）", "粘贴岗位原始链接", icon: "link", wide: true), area("notes", "个人备注", "填写你对这个岗位的补充备注")])
                }
            }.padding(.trailing, 12)
        }
        .padding(.trailing, -12)
        .scrollIndicators(.automatic)
    }

    private let groups = [("requirements", "任职要求"), ("work", "工作安排"), ("company", "公司与联系人"), ("source", "来源与备注")]

    private struct Cell: Identifiable { let id: String; let wide: Bool; let view: AnyView }

    private func grid(_ cells: [Cell]) -> some View {
        var rows: [[Cell]] = []; var pending: [Cell] = []
        for cell in cells {
            if cell.wide { if !pending.isEmpty { rows.append(pending); pending = [] }; rows.append([cell]) }
            else { pending.append(cell); if pending.count == 2 { rows.append(pending); pending = [] } }
        }
        if !pending.isEmpty { rows.append(pending) }
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(rows.enumerated()), id: \.offset) { row in
                HStack(alignment: .top, spacing: 16) {
                    ForEach(row.element) { cell in cell.view.frame(maxWidth: .infinity, alignment: .leading) }
                    if row.element.count == 1 && !row.element[0].wide { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }

    private func section(_ cells: [Cell]) -> some View { grid(cells).padding(.top, 12) }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { form[key] ?? "" }, set: { form[key] = $0; error = nil })
    }

    private func label(_ title: String, required: Bool) -> some View {
        HStack(spacing: 3) {
            Text(title).font(V3.sans(12, weight: .medium)).foregroundStyle(V3.sub)
            if required { Text("*").font(V3.sans(12, weight: .bold)).foregroundStyle(V3.red) }
        }.frame(height: 18)
    }

    private var box: some View { RoundedRectangle(cornerRadius: 8).strokeBorder(V3.sk2) }

    private func field(_ key: String, _ title: String, _ placeholder: String, required: Bool = false, icon: String? = nil, wide: Bool = false) -> Cell {
        Cell(id: key, wide: wide, view: AnyView(VStack(alignment: .leading, spacing: 8) {
            label(title, required: required)
            HStack(spacing: 8) {
                if icon == "mappin" { SideIconView(icon: .pin, size: 14).foregroundStyle(V3.fnt) }
                else if let icon { Image(systemName: icon).font(.system(size: 12)).foregroundStyle(V3.fnt) }
                if key == "company_name" && !companyName.isEmpty { CompanyLogo(name: companyName, url: companyLogo, api: api, size: 20, corner: 5) }
                TextField("", text: binding(key), prompt: Text(placeholder).foregroundStyle(ImportInk.placeholder))
                    .textFieldStyle(.plain).font(V3.sans(14)).foregroundStyle(V3.txt).accessibilityLabel(title)
            }
            .padding(.horizontal, icon == nil && !(key == "company_name" && !companyName.isEmpty) ? 14 : 11).frame(height: 38)
            .background(.white, in: RoundedRectangle(cornerRadius: 8)).overlay(box)
        }))
    }

    private func area(_ key: String, _ title: String, _ placeholder: String) -> Cell {
        Cell(id: key, wide: true, view: AnyView(VStack(alignment: .leading, spacing: 8) {
            label(title, required: false)
            TextField("", text: binding(key), prompt: Text(placeholder).foregroundStyle(ImportInk.placeholder), axis: .vertical)
                .textFieldStyle(.plain).font(V3.sans(14)).foregroundStyle(V3.txt).lineLimit(4...10).lineSpacing(3)
                .padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 88, alignment: .topLeading)
                .background(.white, in: RoundedRectangle(cornerRadius: 8)).overlay(box).accessibilityLabel(title)
        }))
    }

    /// 下拉字段：必填时不给「未填写」选项。
    private func choice(_ key: String, _ title: String, _ options: [(String, String)], required: Bool = false) -> Cell {
        let value = form[key] ?? ""
        return Cell(id: key, wide: false, view: AnyView(VStack(alignment: .leading, spacing: 8) {
            label(title, required: required)
            Menu {
                if !required { Button("未填写") { form[key] = "" } }
                ForEach(options, id: \.0) { option in Button(option.1) { form[key] = option.0; error = nil } }
            } label: {
                picker(options.first { $0.0 == value }?.1, placeholder: required ? "请选择" : "未填写")
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(title)
        }))
    }

    private func picker(_ value: String?, placeholder: String) -> some View {
        HStack {
            Text(value ?? placeholder).font(V3.sans(14)).foregroundStyle(value == nil ? ImportInk.placeholder : V3.txt).lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(V3.fnt)
        }
        .padding(.horizontal, 12).frame(height: 32)
        .background(.white, in: RoundedRectangle(cornerRadius: 8)).overlay(box).contentShape(Rectangle())
    }

    /// 投递简历（必填）：一份简历都没有时引导去新建。
    private var resumeCell: Cell {
        Cell(id: "resume_id", wide: false, view: AnyView(VStack(alignment: .leading, spacing: 8) {
            label("投递简历", required: true)
            if resumes?.isEmpty == true {
                HStack(spacing: 10) {
                    Text("还没有简历").foregroundStyle(V3.fnt)
                    Button("去新建") { cancel(); router?.jump(.section(.resumes)) }.buttonStyle(.plain).fontWeight(.medium).foregroundStyle(V3.txt)
                }.font(V3.sans(14)).frame(height: 32)
            } else {
                Menu {
                    ForEach(resumes ?? [], id: \.self) { item in Button(item.text("title")) { resumeID = item.text("id"); error = nil } }
                } label: { picker(resumes?.first { $0.text("id") == resumeID }?.text("title"), placeholder: "请选择") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).disabled(resumes == nil).accessibilityLabel("投递简历")
            }
        }))
    }

    // MARK: 进度与底部

    private var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("正在提取职位、公司、薪资和任职要求").font(V3.sans(12)).foregroundStyle(V3.sub)
                Spacer()
                Text("约 5 秒").font(V3.number(11, weight: .medium)).foregroundStyle(V3.fnt)
            }
            CareerImportProgressTrack()
        }.padding(.top, 14).accessibilityElement(children: .combine).accessibilityLabel("正在识别")
    }

    private var foot: some View {
        HStack(spacing: 12) {
            if busy && tab != .manual { Text("关闭弹窗会取消识别").font(V3.sans(12)).foregroundStyle(V3.fnt) }
            else {
                Button { installPlugin() } label: {
                    HStack(spacing: 6) { Text("用浏览器插件一键保存"); Image(systemName: "arrow.right").font(.system(size: 10, weight: .medium)) }
                }.buttonStyle(.plain).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.link).lineLimit(1).disabled(busy)
            }
            Spacer(minLength: 8)
            if tab != .manual { Text("按实际用量消耗积分").font(V3.sans(12)).foregroundStyle(V3.fnt) }
            HStack(spacing: 10) {
                Button("取消") { cancel() }.buttonStyle(CareerPillStyle())
                Button(primaryLabel) { submit() }.buttonStyle(CareerPillStyle(kind: .dark)).keyboardShortcut(.defaultAction)
                    .disabled(busy || (tab == .manual && resumes?.isEmpty == true))
            }
        }
    }

    private var primaryLabel: String {
        if busy { return tab == .manual ? "正在创建…" : "正在识别…" }
        return tab == .manual ? "创建岗位" : "确认导入"
    }

    // MARK: 行为

    private func select(_ next: Tab) {
        guard !busy else { return }
        tab = next; error = nil
    }

    private func cancel() { task?.cancel(); close() }

    private func submit() {
        guard !busy else { return }
        if tab == .manual { task = Task { await create() } } else { task = Task { await parse() } }
    }

    private func chooseImage() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.png, .jpeg, .webP]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url)
    }

    private func load(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ["png", "jpg", "jpeg", "webp"].contains(ext) else { error = "仅支持 PNG、JPEG 或 WebP 图片。"; return }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 10 * 1024 * 1024 else { error = "图片不能超过 10 MiB。"; return }
        guard let data = try? Data(contentsOf: url) else { error = "截图读取失败，请重新选择。"; return }
        image = (data, url.lastPathComponent, ext == "png" ? "image/png" : ext == "webp" ? "image/webp" : "image/jpeg")
        preview = NSImage(data: data); error = nil
    }

    /// 弹窗开着时接管 ⌘V：剪贴板里是图片就切到「上传岗位截图」并放进去，其余交给输入框。
    /// 文字输入框不收图片，图片的 ⌘V 走不到 `onPasteCommand`，所以在按键这一层看。
    private func watchPaste() {
        guard pasteMonitor == nil else { return }
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "v" else { return event }
            return pasteImage() ? nil : event
        }
    }

    /// 返回 false 表示这次粘贴不归这里管。
    private func pasteImage() -> Bool {
        guard tab != .manual, !busy, duplicate == nil else { return false }
        let board = NSPasteboard.general
        if let url = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first,
           tab == .image || UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            tab = .image; load(url); return true
        }
        // 从网页或文档里复制的文字常常附带一张图：粘贴文字时以文字为准
        if tab == .text && board.string(forType: .string) != nil { return false }
        var data = board.data(forType: .png)
        if data == nil, let tiff = board.data(forType: .tiff) { data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) }
        guard let data else {
            if tab == .image { error = "剪贴板里没有截图。" }
            return tab == .image
        }
        tab = .image
        guard data.count <= 10 * 1024 * 1024 else { error = "图片不能超过 10 MiB。"; return true }
        image = (data, "粘贴的截图.png", "image/png")
        preview = NSImage(data: data); error = nil
        return true
    }

    @discardableResult private func loadResumes() async -> [JSONValue]? {
        guard let items = try? await api.careerRequest(path: "/api/resumes", method: "GET", query: [:], body: nil)["resumes"]?.items else { return nil }
        resumes = items
        if items.count == 1 && resumeID.isEmpty { resumeID = items[0].text("id") }
        return items
    }

    /// 公司名停下来 0.4 秒后去公司库找图标；找不到就显示公司名第一个字。
    private func loadLogo() async {
        let name = companyName
        guard !name.isEmpty, library?.name != name else { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, let url = try? await api.send(CareerAPI.companyLogo(name)), !Task.isCancelled else { return }
        library = (name, url)
    }

    private func parse() async {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 没有简历就建不了岗位，识别前先拦下，不白扣积分
        if resumes?.isEmpty == true { error = "导入岗位要先选一份投递简历，你还没有简历，请先新建。"; return }
        if tab == .image && image == nil { error = "请上传岗位截图。"; return }
        if tab == .text && normalized.isEmpty { error = "请输入岗位文字。"; return }
        if tab == .text && normalized.count > Self.limit { error = "岗位文字不能超过 60000 个字符。"; return }
        let source = tab
        // 带“职位：”“公司：”这类标注的文字先在本机识别，不调 AI、不扣积分；用户回来再点一次才走 AI。
        if source == .text, locallyParsed != normalized, let local = JobDraftParser.parse(normalized) {
            locallyParsed = normalized
            form = local
            warnings = ["已按文字里的标注在本机识别，没有调用 AI，也没有消耗积分。识别不全时回到「粘贴岗位文字」再点一次「确认导入」，会改用 AI 识别。"]
            recognized = true; tab = .manual; error = nil
            return
        }
        busy = true; error = nil
        defer { busy = false }
        do {
            let body: JSONValue = source == .image
                ? .object(["image_base64": .string(image!.data.base64EncodedString()), "content_type": .string(image!.type)])
                : .object(["text": .string(normalized)])
            let result = try await api.careerRequest(path: "/api/job-descriptions/parse-draft", method: "POST", query: [:], body: body)
            try Task.checkCancellation()
            let draft = result["draft"] ?? .null
            var next: [String: String] = [:]
            for key in Self.keys { next[key] = Self.string(draft[key]) }
            if let skills = draft["skills"]?.items, !skills.isEmpty { next["skills"] = skills.compactMap(\.stringValue).joined(separator: ", ") }
            form = next
            warnings = (result["warnings"]?.items ?? []).compactMap { $0.stringValue ?? $0["message"]?.stringValue }
            recognized = true; tab = .manual
        } catch is CancellationError { return }
        catch { self.error = Self.parseError(error, image: source == .image) }
    }

    private func create() async {
        var required = [("job_title", "职位名称"), ("company_name", "公司名称"), ("employment_type", "求职分类")]
            .filter { (form[$0.0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.1)
        if resumeID.isEmpty && resumes != nil { required.append("投递简历") }
        if !required.isEmpty { notice = .failed("还不能创建岗位", "请先填写" + required.joined(separator: "、") + "。"); return }
        if resumeID.isEmpty {
            // 列表没读到：重读一次让用户选，不放行没绑简历的岗位
            notice = await loadResumes() != nil ? .failed("还不能创建岗位", "请先选择投递简历。") : .failed("简历列表加载失败", "请稍后重试。")
            return
        }
        busy = true; notice = nil
        defer { busy = false }
        do { created(try await api.send(CareerAPI.createJob(payload))) }
        catch let found as JobDuplicateError { replaceError = nil; duplicate = found }
        catch is CancellationError { return }
        catch { notice = .failed("岗位没有保存", Self.saveError(error)) }
    }

    /// 同一个来源链接已经有岗位：更新原来那条，不建第二条。
    private var duplicateDialog: some View {
        CareerConfirmDialog(title: duplicate?.title ?? "", message: "发现相同来源：这条岗位已经存在。\n可以更新原记录，系统不会创建第二条。", confirm: "更新原记录", busyLabel: "正在处理…",
                            busy: replacing, error: replaceError, cancel: { duplicate = nil }, run: { task = Task { await replace() } }) {
            ArtPaper(x: 106, y: 21, w: 151, h: 59, shadow: false) { ArtBar(x: 14, y: 13, w: 70, h: 6, r: 3) }.opacity(0.7)
            ArtPaper(x: 122, y: 40, w: 151, h: 64) {
                ArtBar(x: 14, y: 13, w: 70, h: 7, r: 3.5, color: V3.txt)
                ArtBar(x: 14, y: 28, w: 100, h: 4, r: 2)
                ArtBar(x: 14, y: 43, w: 40, h: 12, r: 4, color: V3.field)
            }
            ArtBadge(x: 259, y: 85, size: 30, symbol: "arrow.clockwise", fill: V3.blueSoft, color: V3.blue, border: Color(hex: 0xC9D7F3))
        }
    }

    private func replace() async {
        guard let duplicate, !replacing else { return }
        replacing = true; replaceError = nil
        defer { replacing = false }
        do { created(try await api.send(CareerAPI.createJob(payload, replacing: duplicate))) }
        catch let found as JobDuplicateError { self.duplicate = found; replaceError = "重复岗位内容已经变化，请刷新后重试。" }
        catch is CancellationError { return }
        catch { replaceError = Self.saveError(error) }
    }

    /// 与 Web `jobPayloadFromForm` 相同的字段与空值规则。
    private var payload: [String: JSONValue] {
        func value(_ key: String) -> String { (form[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func nullable(_ key: String) -> JSONValue { value(key).isEmpty ? .null : .string(value(key)) }
        var fields: [String: JSONValue] = [:]
        for key in Self.keys where !["job_title", "company_name", "description", "salary_months_per_year"].contains(key) { fields[key] = nullable(key) }
        fields["job_title"] = .string(value("job_title"))
        fields["company_name"] = .string(value("company_name"))
        fields["description"] = .string(value("description"))
        fields["skills"] = .array((form["skills"] ?? "").split(whereSeparator: { [",", "，", "\n"].contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map(JSONValue.string))
        fields["salary_months_per_year"] = Double(value("salary_months_per_year")).map(JSONValue.number) ?? .null
        fields["source_type"] = .string("manual")
        fields["resume_id"] = .string(resumeID)
        return fields
    }

    private static let keys = ["job_title", "company_name", "logo_url", "employment_type", "description", "education_requirement",
                               "experience_requirement", "work_schedule", "work_city", "work_address", "work_mode", "salary_text", "salary_min",
                               "salary_max", "salary_currency", "salary_period", "salary_months_per_year", "company_legal_name", "company_industry",
                               "company_size", "company_financing_stage", "company_description", "recruiter_name", "recruiter_title", "source_url", "notes"]

    private static func string(_ value: JSONValue?) -> String {
        guard let value else { return "" }
        if let text = value.stringValue { return text }
        if case .number(let number) = value { return number == number.rounded() ? String(Int(number)) : String(number) }
        return ""
    }

    private static func parseError(_ error: Error, image: Bool) -> String {
        guard case APIError.server(_, let code) = error else {
            if case APIError.unauthorized = error { return "登录状态已失效，请重新登录。" }
            return "暂时无法识别，请稍后重试。"
        }
        switch code {
        case "JD_IMPORT_MODEL_NOT_CONFIGURED": return "\(image ? "图片" : "文字")解析模型尚未配置，请联系管理员或改为填写。"
        case "JD_IMPORT_PARSE_TIMEOUT": return "识别超时，请重试或改为填写。"
        case "JD_IMPORT_IMAGE_TOO_LARGE": return "图片不能超过 10 MiB。"
        case "JD_IMPORT_IMAGE_UNSUPPORTED": return "仅支持 PNG、JPEG 或 WebP 图片。"
        case "JD_IMPORT_IMAGE_INVALID": return "无法读取这张图片，请更换后重试。"
        case "JD_IMPORT_PARSE_FAILED": return "未能从\(image ? "图片" : "文字")中识别出有效岗位信息，请重试或改为填写。"
        case "JD_IMPORT_TEXT_TOO_LARGE": return "岗位文字不能超过 60000 个字符。"
        case "INSUFFICIENT_CREDITS", "CREDITS_INSUFFICIENT": return "积分不足，充值后再识别，或改为手工填写。"
        default: return "暂时无法识别，请稍后重试或改为填写。"
        }
    }

    private static func saveError(_ error: Error) -> String {
        if case APIError.unauthorized = error { return "登录状态已失效，请重新登录。" }
        guard case APIError.server(_, let code) = error else { return "保存岗位失败，请稍后重试。" }
        switch code {
        case "INVALID_JOB_DESCRIPTION": return "请检查必填字段、薪资组合和字段长度。"
        case "INVALID_JOB_SOURCE": return "来源链接无法识别，请检查后重试。"
        default: return "保存岗位失败，请稍后重试。"
        }
    }
}

/// `.job-import-progress-track`：4pt 细轨上来回滑动的墨黑短条。
private struct CareerImportProgressTrack: View {
    @State private var moving = false
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(V3.line)
                Capsule().fill(V3.txt).frame(width: geometry.size.width * 0.28)
                    .offset(x: moving ? geometry.size.width : -geometry.size.width * 0.28)
            }.clipShape(Capsule())
        }
        .frame(height: 4)
        .onAppear { withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { moving = true } }
    }
}

/// 03.11 · 安装 DrawOffer 求职助手（Web `PluginInstallDialog`）：下载行、三步安装和一句用法。
/// 客户端没有二进制下载通道，「下载 ZIP」在浏览器里打开网页版投递看板完成下载。
struct CareerPluginSheet: View {
    let api: any APIClient
    let close: () -> Void
    @State private var status: String?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("安装 DrawOffer 求职助手").font(V3.sans(20, weight: .semibold)).foregroundStyle(V3.txt).frame(height: 28)
                    Text("下载后解压，按下面三步装到浏览器。").font(V3.sans(14)).foregroundStyle(V3.sub).frame(height: 22)
                }
                Spacer(minLength: 12)
                CareerCloseButton(action: close)
            }
            HStack(spacing: 12) {
                Image(systemName: "puzzlepiece.extension").font(.system(size: 14)).foregroundStyle(V3.txt)
                    .frame(width: 36, height: 36).background(V3.field, in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text("DrawOffer 求职助手").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 20)
                    Text(stateText).font(V3.sans(12)).foregroundStyle(failed ? V3.red : V3.sub).frame(height: 18)
                }.lineLimit(1)
                Spacer(minLength: 8)
                if status == "available" {
                    Button { WebBridge.open("/career/applications", api: api) } label: { Image(systemName: "arrow.down.to.line").font(.system(size: 11, weight: .medium)); Text("下载 ZIP") }
                        .buttonStyle(CareerPillStyle(kind: .dark)).help("在浏览器里打开网页版投递看板下载")
                }
            }.padding(.top, 24)
            line.padding(.top, 18)
            Text("三步装好").font(V3.sans(12, weight: .medium)).foregroundStyle(V3.txt).padding(.top, 4)
            VStack(alignment: .leading, spacing: 25) {
                step("1", "解压到固定目录", Text("不能直接把 ZIP 拖进浏览器；解压后别移动。"))
                step("2", "打开扩展管理页", Text("地址栏输入 \(code("chrome://extensions"))。\nEdge 用 \(code("edge://extensions"))。"))
                step("3", "加载并固定到工具栏", Text("打开「开发者模式」→「加载已解压的扩展程序」→\n选择包含 \(code("manifest.json")) 的目录，再把插件固定到工具栏。"))
            }.padding(.top, 20)
            line.padding(.top, 24)
            Text("\(Text("装好后：").fontWeight(.medium).foregroundStyle(V3.txt))登录后点工具栏图标打开侧栏：在 BOSS 岗位页把岗位加入我的岗位，在其他网申页用求职画像填写。插件不会自动投递或批量采集。")
                .font(V3.sans(12)).foregroundStyle(V3.fnt).lineHeight(12, 18).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            Spacer(minLength: 12)
            HStack(spacing: 12) {
                Text("以后有新版本，侧栏会提示，点「更新」就能装好").font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
                Spacer(minLength: 8)
                Button("完成", action: close).buttonStyle(CareerPillStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 60).padding(.top, 55).padding(.bottom, 42)
        .frame(width: 640, height: 638)
        .background(.white)
        .task { await load() }
    }

    private var line: some View { Rectangle().fill(V3.line).frame(height: 1) }
    private func code(_ text: String) -> Text { Text(text).font(.system(size: 12, design: .monospaced)) }

    private var stateText: String {
        if failed { return "暂时无法获取插件安装包，请稍后重试。" }
        switch status {
        case nil: return "正在检查安装包…"
        case "unpublished": return "暂未提供插件安装包"
        default: return "支持 Chrome / Edge"
        }
    }

    private func step(_ index: String, _ title: String, _ body: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(index).font(V3.number(12, weight: .regular)).foregroundStyle(V3.fnt).frame(width: 32, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(V3.sans(15, weight: .medium)).foregroundStyle(V3.txt)
                body.font(V3.sans(13.5)).foregroundStyle(V3.fnt).lineHeight(13.5, 22).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func load() async {
        do {
            let result = try await api.careerRequest(path: "/api/plugin-releases/current", method: "GET", query: [:], body: nil)
            status = result.text("status") == "available" && result["release"] != nil ? "available" : "unpublished"
        } catch { failed = true }
    }
}

/// 03 弹窗里 Figma 直接取值的灰阶与分隔线（V3 令牌里没有的几档）。
private enum ImportInk {
    static let hint = Color(hex: 0x8A8A86)
    static let placeholder = Color(hex: 0xA8A8A4)
    static let divider = Color(hex: 0xE6E6E3)
}
