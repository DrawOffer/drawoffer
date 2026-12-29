import DrawOfferCore
import SwiftUI

/// 资料列表的一行（Web `DatasetListRow`）：类型图标、文件名和状态、一行灰字；悬停浮成白卡，右侧出现「下载」和 ⋯。
/// 批量操作时行尾换成勾选框，左边不动。
struct LibraryRow: View {
    let item: DatasetRecord
    /// 在「全部资料」里写上它在哪个文件夹
    var folder: String? = nil
    let model: LibraryModel
    let download: () -> Void

    var body: some View {
        let batch = model.batch, selected = batch && model.selected.contains(item.id), openable = LibraryBoard.openable(item)
        LibraryRowFrame(batch: batch, selected: selected) { hovering in
            HStack(spacing: 14) {
                let act = { if batch { toggle(selected) } else if openable { model.go(.dataset(item.id)) } }
                LibraryRowCopy(format: item.raw.text("asset_kind") == "video" ? "mp4" : item.format, faded: item.raw.text("upload_status") == "uploading", name: item.displayName,
                               linked: hovering && !batch, folder: folder, meta: LibraryBoard.meta(item)) { status }
                    .help(item.name).onTapGesture(perform: act).accessibilityAction(named: batch ? "选择" : "打开", act)
                if batch {
                    Toggle("", isOn: Binding(get: { selected }, set: { _ in toggle(selected) })).toggleStyle(.checkbox).labelsHidden().tint(V3.txt)
                        .accessibilityLabel("选择「\(item.displayName)」")
                } else if hovering {
                    HStack(spacing: 8) {
                        if openable { Button("下载", action: download).buttonStyle(.plain).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.link).pointingHandCursor() }
                        menu
                    }
                }
            }
        }
    }

    private func toggle(_ selected: Bool) { if selected { model.selected.remove(item.id) } else { model.selected.insert(item.id) } }

    @ViewBuilder private var status: some View {
        if let status = LibraryBoard.status(item) {
            HStack(spacing: 4) {
                Text(status.text)
                if status.retry, !model.batch {
                    Text("·")
                    Button("重试") { Task { await model.retry(item) } }.buttonStyle(.plain).foregroundStyle(V3.link).pointingHandCursor()
                }
            }
            .foregroundStyle(status.busy ? V3.link : V3.warn).opacity(model.retrying == item.id ? 0.5 : 1)
        }
    }

    private var menu: some View {
        Menu {
            Button("重命名") { model.dialog = .rename(item) }
            Button("移动到…") { model.dialog = .move([item]) }
            Button("关联面试") { model.dialog = .associate([item]) }.disabled(item.raw.text("upload_status") != "succeeded")
            Divider()
            Button("删除", role: .destructive) { model.dialog = .delete([item]) }.disabled(LibraryBoard.reading(item))
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("打开「\(item.displayName)」操作菜单")
    }
}

/// 正在上传、没传上去的一行，排在资料前面。
struct LibraryUploadRow: View {
    let item: LibraryModel.Upload
    let model: LibraryModel
    var body: some View {
        let name = item.file.name, waiting = item.state == .waiting || item.state == .sending
        LibraryRowFrame(batch: false, selected: false) { _ in
            HStack(spacing: 14) {
                LibraryRowCopy(format: (name as NSString).pathExtension, faded: true, name: (name as NSString).deletingPathExtension, linked: false, folder: nil,
                               meta: [item.message ?? (item.state == .conflict ? "文件夹里已有同名文件" : JobProjects.size(Double(item.size)))]) {
                    Text(waiting ? "上传中" + (item.percent.map { " \($0)%" } ?? "") : item.state == .conflict ? "等你确认" : item.state == .unknown ? "结果未确认" : "上传失败")
                        .monospacedDigit().foregroundStyle(waiting ? V3.link : V3.warn)
                }
                if !waiting {
                    HStack(spacing: 12) {
                        Button(item.state == .conflict ? "处理" : "重试") { model.retryUpload(item.id) }.foregroundStyle(V3.link)
                        Button("移除") { model.removeUpload(item.id) }.foregroundStyle(V3.sub)
                    }.buttonStyle(.plain).font(V3.sans(13, weight: .medium))
                }
            }
        }
    }
}

/// 行的外框：70 高，比正文左右各宽出 15；悬停是白底细边，选中是浅灰底。
private struct LibraryRowFrame<Content: View>: View {
    let batch: Bool
    let selected: Bool
    @ViewBuilder let content: (Bool) -> Content
    var body: some View {
        HoverRegion { hovering in
            let shape = RoundedRectangle(cornerRadius: 12), raised = hovering && !batch
            content(hovering).padding(.leading, 18).padding(.trailing, 16).frame(minHeight: 70)
                .background {
                    shape.fill(selected ? V3.field : raised ? .white : hovering ? V3.page : .clear).shadow(color: .black.opacity(raised ? 0.05 : 0), radius: 8, y: 4)
                    if raised { shape.strokeBorder(V3.cl) }
                }
                .contentShape(shape)
        }
    }
}

private struct LibraryRowCopy<Status: View>: View {
    let format: String
    let faded: Bool
    let name: String
    let linked: Bool
    let folder: String?
    let meta: [String]
    @ViewBuilder let status: () -> Status
    var body: some View {
        HStack(spacing: 14) {
            FileTypeIcon(format: format).opacity(faded ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: name).font(V3.sans(15, weight: .medium)).foregroundStyle(linked ? V3.link : V3.txt).lineLimit(1).truncationMode(.middle)
                    status().font(V3.sans(12)).lineLimit(1).fixedSize()
                }.frame(height: 22)
                HStack(spacing: 8) {
                    if let folder { HStack(spacing: 5) { Image(systemName: "folder").font(.system(size: 11)); Text(verbatim: folder) }; line }
                    ForEach(Array(meta.enumerated()), id: \.offset) { index, part in
                        if index > 0 { line }
                        Text(verbatim: part).foregroundStyle(index == meta.count - 1 ? V3.fnt : V3.sub)
                    }
                }.font(V3.sans(13)).monospacedDigit().foregroundStyle(V3.sub).lineLimit(1).frame(height: 20)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(Rectangle())
    }
    private var line: some View { Rectangle().fill(V3.cl).frame(width: 1, height: 11) }
}

/// 批量操作时底部居中的操作条（Web `BatchBar`）。
struct LibraryBatchBar: View {
    let model: LibraryModel
    /// 现在列出来的
    let shown: [DatasetRecord]
    var body: some View {
        let items = shown.filter { model.selected.contains($0.id) }, uploaded = items.filter { $0.raw.text("upload_status") == "succeeded" }
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text("已选 \(items.count) 份").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).frame(height: 20)
                HStack(spacing: 4) {
                    Text("共 \(shown.count) 份 ·")
                    Button(items.count == shown.count ? "取消全选" : "全选") { model.selected = items.count == shown.count ? [] : Set(shown.map(\.id)) }
                        .buttonStyle(.plain).foregroundStyle(V3.link).pointingHandCursor()
                }.font(V3.sans(12)).foregroundStyle(V3.sub).frame(height: 18)
            }.monospacedDigit().frame(minWidth: 96, alignment: .leading).padding(.trailing, 12)
            line
            action("folder", "移动到…") { model.dialog = .move(items) }.disabled(items.isEmpty)
            action("link", "关联面试") { model.dialog = .associate(uploaded) }.disabled(uploaded.isEmpty)
            action("trash", "删除", V3.red) { remove(items) }.disabled(items.isEmpty)
            line
            Button { model.setBatch(false) } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(V3.fnt).frame(width: 32, height: 32).contentShape(Rectangle()) }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("退出批量操作")
        }
        .fixedSize().padding(.leading, 20).padding(.trailing, 12).frame(height: 70)
        .background(.white, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(V3.cl))
        .shadow(color: .black.opacity(0.12), radius: 16, y: 8).padding(.bottom, 32)
        .accessibilityElement(children: .contain).accessibilityLabel("批量操作")
    }

    private var line: some View { Rectangle().fill(V3.line).frame(width: 1, height: 28).padding(.horizontal, 8) }

    private func action(_ icon: String, _ label: String, _ color: Color = V3.txt, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { VStack(spacing: 4) { Image(systemName: icon).font(.system(size: 15)).frame(height: 18); Text(label).font(V3.sans(13)) } }.buttonStyle(BarStyle(color: color))
    }

    private func remove(_ items: [DatasetRecord]) {
        let reading = items.filter(LibraryBoard.reading).count
        if reading > 0 { model.notice = .attention("有 \(reading) 份资料还在 AI 读取，读取完成后才能删除。") } else { model.dialog = .delete(items) }
    }

    private struct BarStyle: ButtonStyle {
        let color: Color
        @Environment(\.isEnabled) private var enabled
        func makeBody(configuration: Configuration) -> some View {
            HoverRegion { hovering in
                configuration.label.foregroundStyle(color).padding(.horizontal, 10).frame(minWidth: 80).frame(height: 52)
                    .background(enabled && (hovering || configuration.isPressed) ? V3.field : .clear, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle()).opacity(enabled ? 1 : 0.4)
            }
        }
    }
}
