import DrawOfferCore
import SwiftUI

/// 资料库的全部弹窗。
struct LibraryDialogView: View {
    let dialog: LibraryModel.Dialog
    let model: LibraryModel
    var body: some View {
        let close = { model.dialog = nil; model.askConflict() }
        switch dialog {
        case .folder(let folder, let items):
            LibraryFolderDialog(folder: folder, close: close) { name, color in
                let error = await model.saveFolder(folder, name: name, color: color)
                if error == nil { model.dialog = items.isEmpty ? nil : .move(items) }
                return error
            }
        case .archive(let archive): LibraryArchiveDialog(archive: archive, model: model, close: close)
        case .deleteFolder(let folder):
            let count = max(folder.datasetCount, model.byFolder[folder.id]?.count ?? 0)
            LibraryConfirm(title: "删除文件夹「\(folder.name)」？",
                           detail: count > 0 ? "里面的 \(count) 份资料会一起永久删除（包括源文件和 AI 读取结果），无法恢复。想保留的资料，请先移到别的文件夹。" : "这个文件夹里没有资料，删除后无法恢复。",
                           action: count > 0 ? "连同资料一起删除" : "删除", close: close) { await model.deleteFolder(folder) }
        case .deleteArchive(let archive):
            LibraryConfirm(title: "删除岗位档案「\(archive.name)」？", detail: "只是从资料库里移除这个档案。里面的资料、面试记录和投递都还在，可以随时重新新建。", action: "删除档案", close: close) { await model.deleteArchive(archive) }
        case .delete(let items):
            LibraryConfirm(title: items.count == 1 ? "永久删除「\(items[0].displayName)」？" : "永久删除所选资料（\(items.count) 份）？",
                           detail: items.count == 1 ? "删除后将移除源文件、AI 读取结果和资料记录，且无法恢复。" : "将删除所选 \(items.count) 份资料，移除源文件、AI 读取结果和资料记录，且无法恢复。",
                           action: items.count == 1 ? "永久删除" : "永久删除所选", close: close) { await model.delete(items) }
        case .rename(let item): LibraryRenameDialog(item: item, model: model, close: close)
        case .move(let items): LibraryMoveDialog(items: items, model: model, close: close)
        case .associate(let items): LibraryAssociateDialog(items: items, model: model, close: close)
        case .upload(let folder, let files): LibraryUploadDialog(folder: folder, dropped: files, model: model, close: close)
        case .conflict(let id):
            if let item = model.uploads.first(where: { $0.id == id }) { LibraryConflictDialog(item: item, existing: model.existing(item), model: model) }
        }
    }
}

/// 弹窗底部的「取消」和主按钮。
struct LibraryActions: View {
    let title: String
    var kind = V3ButtonStyle.Kind.dark
    var busy = false
    var disabled = false
    let cancel: () -> Void
    let submit: () -> Void
    var body: some View {
        Button("取消", action: cancel).buttonStyle(V3ButtonStyle(height: 36)).disabled(busy)
        Button(title, action: submit).buttonStyle(V3ButtonStyle(kind: kind, height: 36)).disabled(busy || disabled)
    }
}

private struct LibraryConfirm: View {
    let title: String, detail: String, action: String
    let close: () -> Void
    let run: () async -> Void
    @State private var busy = false
    var body: some View {
        V3StandardDialog(title: title, subtitle: detail, width: 400, close: { if !busy { close() } }) { EmptyView() } actions: {
            LibraryActions(title: busy ? "正在删除…" : action, kind: .danger, busy: busy, cancel: close) { busy = true; Task { await run(); close() } }
        }
    }
}

/// 七个色点，选中的外面一圈同色细环。
private struct LibraryColorField: View {
    @Binding var color: LibraryColor
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("颜色").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.sub)
            HStack(spacing: 12) {
                ForEach(LibraryColor.choices, id: \.color) { choice in
                    let on = choice.color == color
                    Button { color = choice.color } label: {
                        ZStack {
                            Circle().fill(choice.color.tint).frame(width: on ? 18 : 22, height: on ? 18 : 22)
                            if on { Circle().strokeBorder(choice.color.tint, lineWidth: 2) }
                        }.frame(width: 28, height: 28).contentShape(Circle())
                    }.buttonStyle(.plain).accessibilityLabel(choice.label).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

private struct LibraryFolderDialog: View {
    let folder: LibraryFolder?
    let close: () -> Void
    /// 返回要显示的原因，空就是存好了
    let save: (String, LibraryColor) async -> String?
    @State private var name = ""
    @State private var color = LibraryColor.blue
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        V3StandardDialog(title: folder == nil ? "新建文件夹" : "编辑文件夹", close: { if !busy { close() } }) {
            ResumeDialogInput(label: "文件夹名称", placeholder: "例如：秋招笔记", text: $name, error: error, disabled: busy, maxLength: 64, submit: submit).onChange(of: name) { error = nil }
            LibraryColorField(color: $color).disabled(busy)
        } note: { EmptyView() } actions: {
            LibraryActions(title: busy ? "正在保存…" : folder == nil ? "创建" : "保存", busy: busy, cancel: close, submit: submit)
        }
        .onAppear { name = folder?.name ?? ""; color = folder?.tint ?? .blue }
    }
    private func submit() {
        guard !busy else { return }
        busy = true; error = nil
        Task { error = await save(name, color); busy = false }
    }
}

/// 新建、编辑岗位档案：新建时先选岗位，名称没改过就跟着岗位走。
private struct LibraryArchiveDialog: View {
    let archive: LibraryBoard.Archive?
    let model: LibraryModel
    let close: () -> Void
    @State private var job: JobProjects.Project?
    @State private var name = ""
    @State private var edited = false
    @State private var color = LibraryColor.blue
    @State private var picking = false
    @State private var query = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        let taken = Set(model.archives.map(\.id)), running = model.projects.filter { !LibraryBoard.ended($0.application) }
        let choices = running.filter { !taken.contains($0.id) } + running.filter { taken.contains($0.id) }
        V3StandardDialog(title: archive == nil ? "新建岗位档案" : "编辑岗位档案", close: { if picking { picking = false } else if !busy { close() } }) {
            VStack(alignment: .leading, spacing: 8) {
                Text("岗位").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.sub)
                HStack(spacing: 16) {
                    Text(verbatim: job?.name ?? "投递看板里还没有进行中的岗位").font(V3.sans(14)).foregroundStyle(V3.txt).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if archive == nil, !choices.isEmpty {
                        Button { picking.toggle() } label: { HStack(spacing: 4) { Text("更换"); Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)) }.contentShape(Rectangle()) }
                            .buttonStyle(.plain).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.link).disabled(busy)
                            .popover(isPresented: $picking, arrowEdge: .bottom) { menu(choices, taken) }
                    }
                }.frame(height: 22)
            }
            ResumeDialogInput(label: "档案名称", placeholder: "", text: Binding(get: { name }, set: { if $0 != name { name = $0; edited = true; error = nil } }), error: error, disabled: busy || job == nil, maxLength: 64, focusOnAppear: archive != nil, submit: submit)
            LibraryColorField(color: $color).disabled(busy)
        } note: { EmptyView() } actions: {
            LibraryActions(title: busy ? "正在保存…" : archive == nil ? "创建" : "保存", busy: busy, disabled: job == nil, cancel: close, submit: submit)
        }
        .onAppear {
            job = archive?.project ?? choices.first { !taken.contains($0.id) }
            name = String((archive?.name ?? job?.name ?? "").prefix(64)); edited = archive != nil; color = archive?.color ?? .blue
        }
    }

    private func menu(_ choices: [JobProjects.Project], _ taken: Set<String>) -> some View {
        let shown = choices.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        return VStack(spacing: 6) {
            V3SearchField(text: $query, placeholder: "搜索公司或岗位", width: nil, height: 32)
            if shown.isEmpty { LineEmpty(text: "没有匹配的岗位") }
            else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { item in
                            let used = taken.contains(item.id)
                            Button {
                                job = item; picking = false; query = ""
                                if !edited { name = String(item.name.prefix(64)) }
                            } label: {
                                HoverRegion { hovering in
                                    HStack(spacing: 12) {
                                        Text(verbatim: item.name).foregroundStyle(V3.txt).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                        Text(verbatim: used ? "已有档案" : item.statusLabel).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1).fixedSize()
                                    }
                                    .font(V3.sans(13)).padding(.horizontal, 10).frame(height: 36)
                                    .background(hovering && !used ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                                }
                            }.buttonStyle(.plain).disabled(used).opacity(used ? 0.5 : 1)
                        }
                    }
                }.frame(height: min(288, CGFloat(shown.count) * 36))
            }
        }.padding(10).frame(width: 340)
    }

    private func submit() {
        guard !busy, let job else { return }
        busy = true; error = nil
        Task {
            error = await model.saveArchive(job.id, name: name, color: color, new: archive == nil); busy = false
            if error == nil { close() }
        }
    }
}

private struct LibraryRenameDialog: View {
    let item: DatasetRecord
    let model: LibraryModel
    let close: () -> Void
    @State private var name = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        V3StandardDialog(title: "重命名资料", subtitle: "只修改资料显示名称，不改变文件格式或已保存的内容。", close: { if !busy { close() } }) {
            ResumeDialogInput(label: "资料名称", placeholder: "", text: $name, error: error, disabled: busy, submit: submit).onChange(of: name) { error = nil }
        } note: { EmptyView() } actions: { LibraryActions(title: busy ? "正在保存…" : "保存名称", busy: busy, cancel: close, submit: submit) }
        .onAppear { name = item.displayName }
    }
    private func submit() {
        guard !busy else { return }
        busy = true; error = nil
        Task { error = await model.rename(item, to: name); busy = false; if error == nil { close() } }
    }
}

/// 移动到…：一行一个文件夹，现在所在的排最前、不能选。
private struct LibraryMoveDialog: View {
    let items: [DatasetRecord]
    let model: LibraryModel
    let close: () -> Void
    @State private var target: LibraryFolder?
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        let homes = Set(items.map(\.folder)), current = homes.count == 1 ? homes.first : nil
        let folders = model.folders.filter { $0.id == current } + model.folders.filter { $0.id != current }
        V3StandardDialog(title: "移动到…", subtitle: items.count == 1 ? items[0].displayName : "已选 \(items.count) 份资料", width: 460, error: error, close: { if !busy { close() } }) {
            if folders.isEmpty { LineEmpty(text: "还没有其他文件夹", link: ("新建文件夹", { model.dialog = .folder(nil, thenMove: items) })) }
            else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(folders) { folder in
                            let here = folder.id == current, on = target?.id == folder.id
                            Button { target = folder } label: {
                                HoverRegion { hovering in
                                    HStack(spacing: 14) {
                                        FolderArt(color: folder.tint, papers: Array((model.byFolder[folder.id] ?? []).prefix(3)), width: 36).opacity(here ? 0.45 : 1)
                                        Text(verbatim: folder.name).font(V3.sans(15, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).opacity(here ? 0.45 : 1).frame(maxWidth: .infinity, alignment: .leading)
                                        Text(here ? "当前位置" : "\(folder.datasetCount) 份").font(V3.sans(12)).monospacedDigit().foregroundStyle(V3.fnt)
                                    }
                                    .padding(.leading, 12).padding(.trailing, 16).frame(height: 47)
                                    .background(on ? V3.field : hovering && !here ? V3.page : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                                }
                            }.buttonStyle(.plain).disabled(here || busy).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }.frame(height: min(296, CGFloat(folders.count) * 47)).padding(.horizontal, -12)
            }
        } note: { EmptyView() } actions: {
            LibraryActions(title: busy ? "正在移动…" : "移动", busy: busy, disabled: target == nil, cancel: close) {
                guard let target else { return }
                busy = true; error = nil
                Task { error = await model.move(items, to: target); busy = false; if error == nil { close() } }
            }
        }
    }
}

/// 关联面试：一份资料只能挂在一场上；批量时都挂到同一场。
private struct LibraryAssociateDialog: View {
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let items: [DatasetRecord]
    let model: LibraryModel
    let close: () -> Void
    @State private var sessions: [JSONValue]?
    @State private var failed = false
    @State private var picked = ""
    @State private var query = ""
    @State private var busy = false
    @State private var error: String?

    /// 单份资料现在挂着的那一场
    private var current: String { items.count == 1 ? items[0].raw.display("interview_session_id") : "" }

    var body: some View {
        V3StandardDialog(title: "关联面试", subtitle: items.count == 1 ? "「\(items[0].displayName)」可以关联到一场面试，关联后在求职记录里也能看到它。" : "所选 \(items.count) 份资料会关联到同一场面试，关联后在求职记录里也能看到。",
                         error: error, close: { if !busy { close() } }) {
            LibraryLinkArt(format: items[0].format).frame(maxWidth: .infinity)
            V3SearchField(text: $query, placeholder: "搜索公司、岗位或轮次…", width: nil, height: 36)
            VStack(alignment: .leading, spacing: 8) {
                HStack { Text("选择要关联的面试").fontWeight(.medium).foregroundStyle(V3.sub); Spacer(); Text("一份资料只能关联一场").font(V3.sans(12)).foregroundStyle(V3.fnt) }
                list.frame(height: 240).frame(maxWidth: .infinity).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(V3.cl))
            }
        } note: {
            if !current.isEmpty { Button("取消关联") { save(nil) }.buttonStyle(.plain).foregroundStyle(V3.red).disabled(busy) }
        } actions: {
            LibraryActions(title: busy ? "正在保存…" : "保存", busy: busy, disabled: picked.isEmpty || picked == current, cancel: close) { save(sessions?.first { $0.display("id") == picked }) }
        }
        .task { picked = current; await load() }
    }

    @ViewBuilder private var list: some View {
        if failed { LineEmpty(text: "面试列表没有加载出来", link: ("重新加载", { Task { await load() } })) }
        else if let sessions {
            let shown = sessions.filter { query.isEmpty || "\($0.text("company_name")) \($0.text("job_title")) \($0.text("stage_label"))".localizedCaseInsensitiveContains(query) }
            if sessions.isEmpty { LineEmpty(text: "还没有面试安排", link: ("前往投递看板", { close(); router?.jump(.section(.jobs)) })) }
            else if shown.isEmpty { LineEmpty(text: "没有匹配的面试") }
            else { ScrollView { LazyVStack(spacing: 2) { ForEach(shown, id: \.["id"]) { row($0) } }.padding(6) } }
        } else { VStack(spacing: 18) { ForEach(0..<4, id: \.self) { _ in V3Skeleton(height: 32, radius: 8) } }.padding(16) }
    }

    private func row(_ item: JSONValue) -> some View {
        let id = item.display("id"), on = picked == id
        return Button { picked = id } label: {
            HoverRegion { hovering in
                HStack(spacing: 12) {
                    Circle().strokeBorder(on ? V3.txt : V3.fnt2, lineWidth: on ? 5 : 1).frame(width: 16, height: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "\(item.text("company_name")) · \(item.text("job_title"))").font(V3.sans(13, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).frame(height: 20)
                        Text(verbatim: LibraryBoard.sessionMeta(item)).font(V3.sans(12)).monospacedDigit().foregroundStyle(V3.fnt).lineLimit(1).frame(height: 18)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if id == current { V3Chip(label: "当前") }
                }
                .padding(.horizontal, 10).frame(height: 52).background(on ? V3.field : hovering ? V3.page : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }
        }.buttonStyle(.plain).disabled(busy).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func load() async {
        failed = false; sessions = nil
        do {
            let all = try await model.allSessions().map { ($0, JobProjects.time($0.text("start_at"))) }.sorted { $0.1 > $1.1 }.map(\.0)
            sessions = all.filter { $0.display("id") == current } + all.filter { $0.display("id") != current }
        } catch { if !(error is CancellationError) { failed = true } }
    }

    private func save(_ session: JSONValue?) {
        busy = true; error = nil
        Task { error = await model.associate(items, session: session); busy = false; if error == nil { close() } }
    }
}

/// 资料卡、虚线上的链接圆点、面试卡，240×96。
private struct LibraryLinkArt: View {
    let format: String
    var body: some View {
        ZStack {
            Path { $0.move(to: CGPoint(x: 82, y: 48)); $0.addLine(to: CGPoint(x: 158, y: 48)) }.stroke(V3.fnt2, style: StrokeStyle(lineWidth: 1.4, dash: [3, 3]))
            HStack {
                card { FileTypeIcon(format: format, size: 24) }
                Spacer()
                card { CareerIcon(name: "calendar", size: 14, template: true).foregroundStyle(V3.blue).frame(width: 24, height: 24).background(V3.blueSoft, in: RoundedRectangle(cornerRadius: 6)) }
            }
            Image(systemName: "link").font(.system(size: 11)).foregroundStyle(V3.sub).frame(width: 24, height: 24).background(.white, in: Circle()).overlay(Circle().strokeBorder(V3.cl))
        }.frame(width: 240, height: 96).accessibilityHidden(true)
    }
    private func card(@ViewBuilder _ mark: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { mark(); VStack(alignment: .leading, spacing: 6) { bar(26, 4); bar(20, 4) } }
            bar(56, 3)
        }
        .padding(10).frame(width: 76, height: 52, alignment: .topLeading).background(.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(V3.cl)).shadow(color: .black.opacity(0.06), radius: 8, y: 6)
    }
    private func bar(_ width: CGFloat, _ height: CGFloat) -> some View { Capsule().fill(V3.line).frame(width: width, height: height) }
}
