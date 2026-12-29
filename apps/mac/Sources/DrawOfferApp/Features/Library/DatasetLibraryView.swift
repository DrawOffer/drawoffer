import AppKit
import DrawOfferCore
import SwiftUI
import UniformTypeIdentifiers

/// 资料库（Web `features/datasets/DatasetsPage.tsx`）：首页「我的资料库 / 岗位档案」两排文件夹，点进去是资料列表，再点是资料预览页。
struct DatasetLibraryView: View {
    @Environment(SessionStore.self) private var session
    /// 别处要打开某一份资料（`WorkspaceRouter.Jump.dataset`）：进资料预览页后清空。
    var openDataset: Binding<String?> = .constant(nil)
    var body: some View {
        // 换了账号整页重来
        let account = if case .signedIn(let user) = session.phase { user.id } else { "" }
        LibraryPage(api: session.api, openDataset: openDataset).id(account)
    }
}

private struct LibraryPage: View {
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    @Binding var openDataset: String?
    @State private var model: LibraryModel
    @State private var dropping = false

    init(api: any APIClient, openDataset: Binding<String?>) {
        _openDataset = openDataset; _model = State(initialValue: LibraryModel(api: api))
    }

    var body: some View {
        @Bindable var model = model
        GeometryReader { geometry in
            let gutter = V3Page<EmptyView>.gutter(card: geometry.size.width), width = max(0, geometry.size.width - gutter * 2)
            switch model.place {
            case .mine, .jobs: home(width, gutter, geometry.size.height)
            case .files, .folder, .archive: list(width, gutter, geometry.size.height)
            case .dataset(let id): viewer(id)
            }
        }
        .overlay { if dropping, let folder = dropFolder { LibraryDropCover(folder: folder, papers: model.byFolder[folder.id] ?? []) } }
        .overlay(alignment: .top) { NoticeToast(item: $model.notice).padding(.top, 20) }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            CareerDrop.batch(providers) { take($0) }
            return true
        }
        .centeredSheet(item: $model.dialog) { LibraryDialogView(dialog: $0, model: model) }
        .task { await model.open() }
        .task(id: model.busy) { await model.poll() }
        .task(id: model.bytes) { await model.loadBilling() }
        .onChange(of: openDataset, initial: true) { _, id in if let id { if DatasetRequest.id(id) { model.go(.dataset(id)) }; openDataset = nil } }
        .onDisappear { model.close() }
    }

    // MARK: 首页

    @ViewBuilder private func home(_ width: CGFloat, _ gutter: CGFloat, _ height: CGFloat) -> some View {
        @Bindable var model = model
        let jobs = model.place == .jobs, phase = jobs && model.phase == .ready ? model.jobsPhase : model.phase
        let keyword = model.query.trimmingCharacters(in: .whitespaces)
        let blank = phase == .ready && (jobs ? model.archives.isEmpty : model.folders.isEmpty)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                V3PageHead(title: "资料库") { if !blank, phase != .failed { V3HeadStats(items: stats(jobs, ready: phase == .ready)).accessibilityLabel("资料库统计") } }
                LibraryBar {
                    LibraryTab(label: "我的资料库", count: model.phase == .ready && !model.folders.isEmpty ? model.folders.count : nil, loading: model.phase == .loading, active: !jobs) { model.go(.mine); model.query = "" }
                    LibraryTab(label: "岗位档案", count: model.jobsPhase == .ready && !model.archives.isEmpty ? model.archives.count : nil, loading: model.jobsPhase == .loading, active: jobs) { model.go(.jobs); model.query = "" }
                } actions: {
                    if !blank, phase != .failed {
                        V3SearchField(text: $model.query, placeholder: jobs ? "搜索公司或岗位" : "搜索文件夹和资料", height: 32)
                        Button { model.dialog = jobs ? .archive(nil) : .folder(nil, thenMove: []) } label: { Image(systemName: "plus").font(.system(size: 11, weight: .medium)); Text(jobs ? "新建岗位档案" : "新建文件夹") }
                            .buttonStyle(V3ToolButtonStyle(dark: true)).disabled(phase != .ready)
                    }
                }.padding(.top, V3PageMetrics.bar)
            }.frame(width: width).padding(.horizontal, gutter).pageTop(V3PageMetrics.top)
            ScrollView {
                Group {
                    switch phase {
                    case .loading: FolderSkeletons(width: width, label: jobs ? "正在加载岗位档案…" : "正在加载资料…").padding(.top, 20)
                    case .failed: V3LoadFailed { Task { await model.open() } }
                    case .ready: if jobs { archives(width, keyword) } else { folders(width, keyword) }
                    }
                }.frame(width: width, alignment: .topLeading).padding(.horizontal, gutter).padding(.bottom, 48)
            }
        }.contentCanvas(height: height)
    }

    private func stats(_ jobs: Bool, ready: Bool) -> [V3HeadStats.Item] {
        let count = jobs ? model.archives.count : model.folders.count
        let files = jobs ? model.archives.reduce(0) { $0 + $1.project.datasetCount } : model.datasets.count
        var items: [V3HeadStats.Item] = [.init(label: jobs ? "岗位档案" : "文件夹", value: ready ? "\(count)" : nil), .init(label: "资料", value: ready ? "\(files)" : nil)]
        if let space = model.billing?.storage {
            // 任一类用到八成就标橙；悬停看两类各用多少
            let warn = [(space.datasetBytesUsed, space.datasetBytesLimit), (space.mediaBytesUsed, space.mediaBytesLimit)].contains { $0.1 > 0 && $0.0 / $0.1 >= 0.8 }
            let size = JobProjects.size
            items.append(.init(label: "已用 · 共 \(size(space.limit))", value: size(space.used), labelTint: warn ? V3.warn : V3.fnt,
                               help: "资料 \(size(space.datasetBytesUsed)) / \(size(space.datasetBytesLimit)) · 音视频 \(size(space.mediaBytesUsed)) / \(size(space.mediaBytesLimit))"))
        }
        return items
    }

    @ViewBuilder private func folders(_ width: CGFloat, _ keyword: String) -> some View {
        let shown = model.folders.filter { keyword.isEmpty || $0.name.localizedCaseInsensitiveContains(keyword) }
            .map { folder in (folder, max(JobProjects.time(folder.updatedAt), JobProjects.time(model.byFolder[folder.id]?.first?.raw.text("created_at")))) }
            .sorted { $0.1 > $1.1 }.map(\.0)
        let matches = keyword.isEmpty ? 0 : model.datasets.filter { LibraryBoard.matches($0, keyword) }.count
        if model.folders.isEmpty {
            SceneEmpty(scene: "folder", title: "还没有文件夹", detail: "把同一件事的资料放在一起，例如一次面试准备或一份作品集。") {
                Button("新建文件夹") { model.dialog = .folder(nil, thenMove: []) }.buttonStyle(.scene(.dark))
            }
        } else if shown.isEmpty, matches == 0 { noMatch }
        else {
            VStack(alignment: .leading, spacing: 24) {
                if !shown.isEmpty {
                    FolderGrid(width: width) {
                        ForEach(shown) { folder in
                            let papers = model.byFolder[folder.id] ?? []
                            FolderTile(name: folder.name, meta: LibraryBoard.folderMeta(folder.datasetCount, latest: papers.first?.raw.text("created_at")), color: folder.tint, papers: Array(papers.prefix(3)), api: model.api,
                                       open: { model.go(.folder(folder.id)) }, openPaper: { model.go(.dataset($0.id)) }) {
                                Button("编辑文件夹") { model.dialog = .folder(folder, thenMove: []) }
                                Divider()
                                Button("删除文件夹", role: .destructive) { model.dialog = .deleteFolder(folder) }
                            }
                        }
                    }
                }
                if matches > 0 {
                    HStack(spacing: 6) {
                        Text("资料里有 \(matches) 份包含“\(keyword)”")
                        Button("查看") { model.go(.files) }.buttonStyle(.plain).foregroundStyle(V3.link).pointingHandCursor()
                    }.font(V3.sans(13)).foregroundStyle(V3.sub)
                }
            }.padding(.top, 20)
        }
    }

    @ViewBuilder private func archives(_ width: CGFloat, _ keyword: String) -> some View {
        let shown = model.archives.filter { keyword.isEmpty || $0.name.localizedCaseInsensitiveContains(keyword) || $0.project.name.localizedCaseInsensitiveContains(keyword) }
        if model.archives.isEmpty {
            SceneEmpty(scene: "archive", title: "还没有岗位档案", detail: "为投递的岗位建立档案，笔试题、录音和复盘会按轮次归在一起。") {
                Button("新建岗位档案") { model.dialog = .archive(nil) }.buttonStyle(.scene(.dark))
            }
        } else if shown.isEmpty { noMatch }
        else {
            FolderGrid(width: width) {
                ForEach(shown) { archive in
                    FolderTile(name: archive.name, meta: archive.meta(), color: archive.color, papers: Array(archive.datasets.prefix(3)), logo: logo(archive),
                               strong: archive.project.offer && !archive.ended, faded: archive.ended, api: model.api,
                               open: { model.go(.archive(archive.id)) }, openPaper: { model.go(.dataset($0.id)) }) {
                        Button("编辑档案") { model.dialog = .archive(archive) }
                        Divider()
                        Button("删除档案", role: .destructive) { model.dialog = .deleteArchive(archive) }
                    }
                }
            }.padding(.top, 20)
        }
    }

    private func logo(_ archive: LibraryBoard.Archive) -> FolderLogo {
        .init(name: archive.project.application.text("company_name_snapshot").nonEmptyValue ?? archive.name, url: archive.project.application.text("company_logo_url"))
    }

    private var noMatch: some View {
        SpotEmpty(spot: "search", title: "没有找到“\(model.query.trimmingCharacters(in: .whitespaces))”", detail: "更换关键词后再试。") { Button("清除搜索") { model.query = "" }.buttonStyle(.spot) }
    }

    // MARK: 文件夹、岗位档案、全部资料

    @ViewBuilder private func list(_ width: CGFloat, _ gutter: CGFloat, _ height: CGFloat) -> some View {
        let archive: LibraryBoard.Archive? = if case .archive(let id) = model.place { model.archive(id) } else { nil }
        let folder: LibraryFolder? = if case .folder(let id) = model.place { model.folder(id) } else { nil }
        let inJobs = if case .archive = model.place { true } else { false }
        let phase = inJobs && model.phase == .ready ? model.jobsPhase : model.phase
        let scope = archive?.datasets ?? folder.map { model.byFolder[$0.id] ?? [] } ?? (inJobs ? [] : model.datasets)
        let keyword = model.query.trimmingCharacters(in: .whitespaces)
        let found = scope.filter { LibraryBoard.matches($0, keyword) }, shown = found.filter(model.filter.includes)
        let uploads = folder.map { folder in model.uploads.filter { $0.file.folder == folder.id && $0.file.session == nil } } ?? []
        let blank = folder != nil && scope.isEmpty && uploads.isEmpty
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                MockBackCrumb(label: inJobs ? "岗位档案" : "资料库") { model.go(inJobs ? .jobs : .mine) }
                HStack(alignment: .center, spacing: 24) {
                    HStack(spacing: 12) {
                        if let archive { CompanyLogo(name: logo(archive).name, url: logo(archive).url, api: model.api, size: 36, corner: 8) }
                        Text(verbatim: folder?.name ?? archive?.name ?? (inJobs ? "岗位档案" : keyword.isEmpty ? "全部资料" : "搜索“\(keyword)”"))
                            .font(V3.serif(28)).foregroundStyle(V3.txt).lineLimit(1).accessibilityAddTraits(.isHeader).help(folder?.name ?? archive?.name ?? "")
                    }
                    Spacer(minLength: 0)
                    if phase == .ready, !blank, !(inJobs && archive == nil) {
                        Text(verbatim: archive?.summary() ?? "\(folder == nil ? found.count : scope.count) 份资料" + (folder == nil ? "" : " · 共 " + JobProjects.size(scope.reduce(0) { $0 + ($1.raw["file_size"]?.numberValue ?? 0) })))
                            .font(V3.sans(13)).monospacedDigit().foregroundStyle(V3.sub).lineLimit(1).fixedSize()
                    }
                }.frame(height: V3PageMetrics.head).padding(.top, 12)
                if phase == .ready, !blank, !(inJobs && archive == nil) {
                    LibraryBar {
                        ForEach(LibraryBoard.TypeFilter.allCases, id: \.self) { type in
                            LibraryTab(label: type.label, count: found.filter(type.includes).count, active: model.filter == type) { model.filter = type }
                        }
                    } actions: { tools(folder: folder, archive: archive, empty: shown.isEmpty) }.padding(.top, 12)
                }
            }.frame(width: width).padding(.horizontal, gutter).pageTop(40)
            ScrollView {
                Group {
                    switch phase {
                    case .loading: V3Loading("正在加载资料…", retry: { Task { await model.open() } }).frame(maxWidth: .infinity).padding(.top, 120)
                    case .failed: V3LoadFailed { Task { await model.open() } }
                    case .ready:
                        if inJobs {
                            if let archive { rounds(archive, shown: Set(shown.map(\.id)), searching: !keyword.isEmpty && found.isEmpty) }
                            else {
                                SpotEmpty(spot: "gone", title: "没有找到这个岗位档案", detail: "档案可能已被删除，或链接不完整。") { Button("返回岗位档案") { model.go(.jobs) }.buttonStyle(.spot) }
                            }
                        } else if blank, let folder {
                            SceneEmpty(scene: "drop", title: "这个文件夹还没有资料", detail: "把文件拖到这里，或点击上传。") {
                                Button("上传资料") { model.dialog = .upload(folder: folder.id, files: []) }.buttonStyle(.scene(.dark)).disabled(model.uploading)
                            }
                        } else if shown.isEmpty, uploads.isEmpty {
                            if keyword.isEmpty { noKind(folder) } else { noMatch }
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(uploads) { LibraryUploadRow(item: $0, model: model) }
                                ForEach(shown) { row($0, folder: folder == nil ? model.folder($0.folder)?.name ?? $0.raw.text("interview_label").nonEmptyValue : nil) }
                            }.padding(.horizontal, -15).padding(.top, 10)
                        }
                    }
                }.frame(width: width, alignment: .topLeading).padding(.horizontal, gutter).padding(.bottom, model.batch ? 126 : 48)
            }
        }
        .contentCanvas(height: height)
        .overlay(alignment: .bottom) {
            if model.batch { LibraryBatchBar(model: model, shown: shown) }
            else if model.roundUploading {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("正在上传资料…") }.font(V3.sans(13)).foregroundStyle(V3.txt)
                    .padding(.horizontal, 16).frame(height: 40).glass().padding(.bottom, 32).accessibilityElement(children: .combine)
            }
        }
    }

    private func row(_ item: DatasetRecord, folder: String? = nil) -> some View {
        LibraryRow(item: item, folder: folder, model: model) {
            let panel = NSSavePanel(); panel.nameFieldStringValue = item.name
            if panel.runModal() == .OK, let url = panel.url { Task { await model.download(item, to: url) } }
        }
    }

    private func noKind(_ folder: LibraryFolder?) -> some View {
        let media = model.filter == .media
        return SpotEmpty(spot: media ? "media" : "doc", title: media ? "这里还没有音视频" : "这里还没有文档", detail: media ? "上传录音或视频后会显示在这里。" : "上传 PDF、Word 等文件后会显示在这里。") {
            if let folder { Button("上传资料") { model.dialog = .upload(folder: folder.id, files: []) }.buttonStyle(.spot).disabled(model.uploading) }
        }
    }

    @ViewBuilder private func tools(folder: LibraryFolder?, archive: LibraryBoard.Archive?, empty: Bool) -> some View {
        @Bindable var model = model
        if model.batch {
            Button("完成") { model.setBatch(false) }.buttonStyle(V3ToolButtonStyle(dark: true))
        } else {
            V3SearchField(text: $model.query, placeholder: "搜索资料", height: 32)
            Button { model.setBatch(true) } label: { Image(systemName: "checkmark.circle").font(.system(size: 12)); Text("批量操作") }.buttonStyle(V3ToolButtonStyle()).disabled(empty)
            if let folder {
                Button { model.dialog = .upload(folder: folder.id, files: []) } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 12)); Text("上传资料") }
                    .buttonStyle(V3ToolButtonStyle(dark: true)).disabled(model.uploading).help(model.uploading ? "上一批资料还在上传" : "")
            } else if let archive {
                Menu {
                    Section("上传到哪一轮") {
                        ForEach(archive.rounds, id: \.key) { node in Button([node.label, LibraryBoard.shortDay(node.date)].filter { !$0.isEmpty }.joined(separator: "　")) { pick(node) } }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 12)); Text(model.roundUploading ? "正在上传…" : "上传资料"); Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
                }
                .menuStyle(.button).buttonStyle(V3ToolButtonStyle(dark: true)).menuIndicator(.hidden).fixedSize()
                .disabled(model.roundUploading || archive.rounds.isEmpty).help(archive.rounds.isEmpty ? "先在投递看板里添加一轮面试或笔试" : "")
            }
        }
    }

    /// 岗位档案按轮次分组，最近的在上；没有资料的只留下一场。
    @ViewBuilder private func rounds(_ archive: LibraryBoard.Archive, shown: Set<String>, searching: Bool) -> some View {
        let groups = archive.project.nodes.reversed().map { node in (node, LibraryBoard.recent(node.datasets.filter { shown.contains($0.id) })) }.filter { !$0.1.isEmpty || $0.0.state == .current }
        if searching { noMatch }
        else if groups.isEmpty {
            if archive.datasets.isEmpty { SpotEmpty(spot: "doc", title: "这个档案还没有资料", detail: archive.rounds.isEmpty ? "先在投递看板里添加一轮面试或笔试，再把资料传进来。" : "点右上角「上传资料」，选它属于哪一轮。") }
            else { noKind(nil) }
        } else {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(groups, id: \.0.key) { node, items in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: node.label).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).accessibilityAddTraits(.isHeader)
                            Text(verbatim: LibraryBoard.groupNote(node)).font(V3.sans(13)).monospacedDigit().foregroundStyle(V3.sub)
                        }.frame(height: 20)
                        if items.isEmpty { LineEmpty(text: "这一轮还没有资料", link: model.batch || model.roundUploading || node.sessionID == nil ? nil : ("上传资料", { pick(node) })) }
                        else { VStack(spacing: 0) { ForEach(items) { row($0) } }.padding(.horizontal, -15) }
                    }
                }
            }.padding(.top, 12)
        }
    }

    // MARK: 预览、选文件、拖文件

    private func viewer(_ id: String) -> some View {
        DatasetViewerPage(datasetID: id, api: model.api, reload: model.reload, backLabel: { model.home(of: $0).label }, back: { model.leaveDataset($0) },
                          rename: { model.dialog = .rename($0) }, move: { model.dialog = .move([$0]) }, associate: { model.dialog = .associate([$0]) }, remove: { model.dialog = .delete([$0]) },
                          practice: { record in
                              guard let source = DatasetViewer.experienceSource(record) else { return }
                              router?.jump(.mock(PracticeFocus(kind: "experience", ref: source.entry, label: record.displayName, resumeID: source.resume, scope: "packaged")))
                          })
    }

    private func pick(_ node: JobProjects.Node) {
        guard let session = node.sessionID else { return }
        let files = LibraryFiles.pick(model.limits)
        if !files.isEmpty { Task { await model.upload(files, round: session) } }
    }

    private var dropFolder: LibraryFolder? { if model.dialog == nil, !model.uploading, case .folder(let id) = model.place { model.folder(id) } else { nil } }

    /// 拖进来的文件先进上传弹窗。
    private func take(_ files: [URL]) {
        guard !files.isEmpty, model.dialog == nil else { return }
        if let folder = dropFolder { model.dialog = .upload(folder: folder.id, files: files) }
        else if model.uploading { model.notice = .attention("上一批资料还在上传，完成后再拖进来。") }
        else { model.notice = .attention("请先打开一个文件夹再上传资料。") }
    }
}

enum LibraryFiles {
    /// 系统文件面板，只能选得了能上传的格式。
    @MainActor static func pick(_ limits: LibraryBoard.Limits) -> [URL] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
        panel.allowedContentTypes = (limits.documents + limits.media).compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.urls : []
    }
}

/// 页头下面的一条：左边标签，右边搜索和按钮，44 高带底线。
private struct LibraryBar<Tabs: View, Actions: View>: View {
    @ViewBuilder let tabs: () -> Tabs
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        HStack(alignment: .bottom, spacing: 24) {
            HStack(spacing: 24, content: tabs)
            Spacer(minLength: 0)
            HStack(spacing: 8, content: actions).padding(.bottom, 6)
        }
        .frame(height: 44, alignment: .bottom).overlay(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
    }
}

private struct LibraryTab: View {
    let label: String
    var count: Int? = nil
    var loading = false
    let active: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label).font(V3.sans(14, weight: .medium)).foregroundStyle(active ? V3.txt : V3.fnt)
                if let count { Text("\(count)").font(V3.number(11.5, weight: .regular)).foregroundStyle(V3.fnt) } else if loading { V3Skeleton(width: 18, height: 10, radius: 3) }
            }
            .lineLimit(1).fixedSize().frame(height: 36)
            .overlay(alignment: .bottom) { if active { Capsule().fill(V3.txt).frame(height: 2) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// 文件拖到打开的文件夹上：深色遮罩 + 打开的文件夹。
private struct LibraryDropCover: View {
    let folder: LibraryFolder
    let papers: [DatasetRecord]
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            Color(hex: 0x1D1D1B).opacity(0.55)
            VStack(spacing: 24) {
                FolderArt(color: folder.tint, papers: Array(papers.prefix(3)), width: 240, open: true)
                Text("松开，放进“\(folder.name)”").font(V3.sans(18, weight: .medium)).foregroundStyle(.white)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
