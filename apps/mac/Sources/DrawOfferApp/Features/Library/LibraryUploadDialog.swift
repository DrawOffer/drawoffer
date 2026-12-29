import DrawOfferCore
import PDFKit
import SwiftUI

/// 上传资料：先把文件放进来看一遍（格式、大小、PDF 页数和要扣的积分），点「上传」弹窗就关，进度在文件夹列表最上面。
struct LibraryUploadDialog: View {
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let folder: String
    let dropped: [URL]
    let model: LibraryModel
    let close: () -> Void

    private struct Item: Identifiable {
        let url: URL, size: Int64, error: String?
        var id: String { url.lastPathComponent + "\(size)" }
        var pdf: Bool { url.pathExtension.lowercased() == "pdf" }
    }
    @State private var items: [Item] = []
    /// PDF 页数；读过但读不出来的存 nil，由服务端再查
    @State private var pages: [String: Int?] = [:]
    @State private var over = false
    @State private var note: String?

    var body: some View {
        let limits = model.limits, sendable = items.filter { error($0) == nil }
        let reading = items.contains { $0.pdf && $0.error == nil && pages[$0.id] == nil }
        let points = LibraryBoard.PdfPlan(pageCounts: sendable.filter(\.pdf).map { pages[$0.id] ?? nil }, limits: limits).points
        let balance = model.billing.flatMap { Double($0.available) }, short = points > 0 && balance.map { $0 < points } == true
        V3StandardDialog(title: "上传资料", subtitle: "支持 DOCX、PDF、Markdown、TXT 和音视频。PDF 最多 \(limits.pdfPages) 页。", close: close) {
            drop
            if !items.isEmpty {
                ScrollView { LazyVStack(spacing: 0) { ForEach(items) { row($0) } } }
                    .frame(height: min(244, CGFloat(items.count) * 60)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(V3.cl))
            }
            if let note { Text(note).font(V3.sans(12)).foregroundStyle(V3.warn) }
        } note: {
            if short, let balance {
                Text("本次需要 \(number(points)) 积分，当前剩余 \(number(balance)) · ").foregroundStyle(V3.red)
                Button("充值") { close(); router?.jump(.packs) }.buttonStyle(.plain).foregroundStyle(V3.link).pointingHandCursor()
            } else if points > 0 { Text("本次扣 \(number(points)) 积分") }
        } actions: {
            Button("取消", action: close).buttonStyle(V3ButtonStyle(height: 36))
            Button(sendable.count > 1 ? "上传 \(sendable.count) 个文件" : "上传") {
                let files = sendable.map(\.url)
                close(); Task { await model.upload(files, into: folder) }
            }.buttonStyle(V3ButtonStyle(kind: .dark, height: 36)).disabled(sendable.isEmpty || reading || short)
        }
        .monospacedDigit().onAppear { add(dropped) }
    }

    private var drop: some View {
        Button { add(LibraryFiles.pick(model.limits)) } label: {
            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 18)).foregroundStyle(over ? V3.blue : V3.sub).frame(height: 22)
                (over ? Text("松开即可添加") : Text("拖入文件，或") + Text("点击选择").foregroundColor(V3.link).underline()).font(V3.sans(14)).foregroundStyle(V3.txt).frame(height: 22)
            }
            .frame(maxWidth: .infinity).frame(height: items.isEmpty ? 144 : 96)
            .background(over ? V3.blueSoft : V3.stage, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(over ? V3.blue : V3.fnt2, style: StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [8, 6])).padding(5) }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain).accessibilityLabel("选择要上传的资料")
        .onDrop(of: [.fileURL], isTargeted: $over) { providers in CareerDrop.batch(providers) { add($0) }; return true }
    }

    private func row(_ item: Item) -> some View {
        let problem = error(item), count = pages[item.id] ?? nil
        return HStack(spacing: 12) {
            FileTypeIcon(format: item.url.pathExtension, size: 32).opacity(problem == nil ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: item.url.lastPathComponent).font(V3.sans(14)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.middle).frame(height: 20)
                Text(verbatim: problem ?? [count.map { "\($0) 页" }, JobProjects.size(Double(item.size))].compactMap { $0 }.joined(separator: " · "))
                    .font(V3.sans(12)).foregroundStyle(problem == nil ? V3.fnt : V3.red).lineLimit(1).frame(height: 18)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { items.removeAll { $0.id == item.id }; note = nil } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 28, height: 28).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("移除 \(item.url.lastPathComponent)")
        }.padding(.leading, 14).padding(.trailing, 12).frame(height: 60)
    }

    private func error(_ item: Item) -> String? {
        if let error = item.error { return error }
        guard let count = pages[item.id] ?? nil, count > model.limits.pdfPages else { return nil }
        return "\(count) 页，超过 \(model.limits.pdfPages) 页，不会上传"
    }

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) }

    /// 同名同大小的只收一次；超出一批上限的不收。
    private func add(_ urls: [URL]) {
        note = nil
        for url in urls {
            let size = LibraryModel.size(url), item = Item(url: url, size: size, error: model.limits.error(url.lastPathComponent, size: size))
            if items.contains(where: { $0.id == item.id }) { continue }
            guard items.count < model.limits.batch else { note = "每批最多 \(model.limits.batch) 个文件，超出的没有加入。"; break }
            items.append(item)
            guard item.pdf, item.error == nil else { continue }
            Task {
                let count = await Task.detached { PDFDocument(url: url)?.pageCount }.value
                pages.updateValue(count, forKey: item.id)
            }
        }
    }
}

/// 文件夹里已有同名文件：替换掉，或者换个名字两份都留。
struct LibraryConflictDialog: View {
    let item: LibraryModel.Upload
    let existing: DatasetRecord?
    let model: LibraryModel
    @State private var replace = false
    @State private var name = ""
    @State private var error: String?

    private var ext: String { (item.file.name as NSString).pathExtension }
    /// 录音录像不能替换，只能两份都留
    private var replaceable: Bool { existing.map { !$0.media && !LibraryBoard.reading($0) } ?? false }

    var body: some View {
        V3StandardDialog(title: "文件夹里已有同名文件", subtitle: "「\(item.file.name)」已经存在，选择要怎么处理。", error: item.message, close: cancel) {
            VStack(alignment: .leading, spacing: 10) {
                if replaceable { choice(true, "替换现有文件", "替换会先删除原文件和解析内容，再上传新文件；失败后不会恢复原文件。") }
                choice(false, "保留两份", "给新文件换个名字。")
            }
            if !replace { ResumeDialogInput(label: "新文件名", placeholder: "", text: $name, error: error, submit: submit).onChange(of: name) { error = nil } }
        } note: { EmptyView() } actions: {
            LibraryActions(title: replace ? "替换并上传" : "保留两份", kind: replace ? .danger : .dark, cancel: cancel, submit: submit)
        }
        .onAppear { name = suggested }
    }

    private func choice(_ value: Bool, _ title: String, _ detail: String) -> some View {
        let on = replace == value
        return Button { replace = value } label: {
            HStack(alignment: .top, spacing: 12) {
                Circle().strokeBorder(on ? V3.txt : V3.fnt2, lineWidth: on ? 5 : 1).frame(width: 16, height: 16).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                    Text(detail).font(V3.sans(12)).foregroundStyle(V3.fnt).lineHeight(12, 18).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14).background(on ? V3.page : .white, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? V3.txt : V3.cl)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var suggested: String {
        let base = (item.file.name as NSString).deletingPathExtension, tail = ext.isEmpty ? "" : "." + ext
        let taken = Set((model.byFolder[item.file.folder] ?? []).map { ($0.name as NSString).deletingPathExtension.lowercased() })
        let free = (2...99).lazy.map { "\(base) (\($0))" }.first { !taken.contains($0.lowercased()) }
        // 只比主名：录音压缩后扩展名会变
        return free.map { $0 + tail } ?? item.file.name
    }

    private func cancel() { model.dialog = nil; model.removeUpload(item.id); model.askConflict() }

    private func submit() {
        if replace, let existing { model.resolve(item.id, replacing: existing, name: ""); return }
        var next = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !next.isEmpty, next.rangeOfCharacter(from: CharacterSet(charactersIn: "\r\n\"\\/")) == nil else { error = "文件名不能为空，也不能包含引号和斜杠。"; return }
        // 扩展名要和原文件一样
        if !ext.isEmpty, !next.lowercased().hasSuffix("." + ext.lowercased()) { next += "." + ext }
        if next == item.file.name { error = "换一个和原文件不同的名字。"; return }
        model.resolve(item.id, replacing: nil, name: next)
    }
}
