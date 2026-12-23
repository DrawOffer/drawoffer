import AppKit
import DrawOfferCore
import SwiftUI

/// 列表里的一条：公告或站内消息，按时间混排。
private enum NoticeEntry: Identifiable {
    case announcement(Announcement), message(InboxMessage)
    var id: String {
        switch self {
        case .announcement(let item): item.id
        case .message(let item): AnnouncementCenter.messageKey(item.id)
        }
    }
    var at: Date? {
        switch self {
        case .announcement(let item): item.publishedAt
        case .message(let item): item.createdAt
        }
    }
}

/// 通知面板（17 页 03 · A2）：头部「通知」+「N 条未读」；正在上传和导入的在最上面，公告与站内消息从新到旧，分「今天」「更早」两组。
/// 高度不超过窗口，超出的在面板里滚。
struct NoticeCenterList: View {
    @Environment(SessionStore.self) private var session
    @Environment(AnnouncementCenter.self) private var center
    @Environment(BackgroundUploads.self) private var uploads
    @Environment(RecordImports.self) private var imports
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let maxHeight: CGFloat
    let pick: ([String], Int) -> Void
    let pickMessage: (InboxMessage) -> Void
    let leave: () -> Void
    @State private var mismatch: Set<String> = []

    private static let headHeight: CGFloat = 40, top: CGFloat = 6, bottom: CGFloat = 8

    var body: some View {
        let list = (center.items.map(NoticeEntry.announcement) + center.messages.map(NoticeEntry.message))
            .sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
        let today = list.filter { NoticeTime.isToday($0.at) }, earlier = list.filter { !NoticeTime.isToday($0.at) }
        let importing = imports.items.filter(\.working), importFailed = imports.items.filter { !$0.working }
        let uploading = uploads.items.filter(\.running), uploaded = uploads.items.filter { !$0.running }
        let background = !uploads.items.isEmpty || !imports.items.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("通知").font(V3.sans(15, weight: .medium)).foregroundStyle(V3.txt)
                let fresh = list.filter { center.freshIDs.contains($0.id) }.count
                if let summary = uploads.bell.summary ?? (importing.isEmpty ? nil : "\(importing.count) 场正在处理") ?? (fresh > 0 ? "\(fresh) 条未读" : nil) {
                    Text(summary).font(V3.sans(12)).foregroundStyle(V3.fnt)
                }
            }.frame(height: Self.headHeight).padding(.horizontal, 10)
            if list.isEmpty && !background {
                empty
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // Web 顺序：导入面试记录在最上面，再是上传
                        if !importing.isEmpty || !uploading.isEmpty {
                            group("正在处理")
                            TimelineView(.periodic(from: .now, by: 2)) { context in
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(importing) { item in
                                        let percent = Int(item.progress(now: context.date) * 100)
                                        NoticeRunningRow(symbol: "square.and.arrow.down", title: item.runningTitle, percent: percent, meta: item.stepText,
                                                         label: "\(item.company)面试记录导入进度（估算）")
                                    }
                                    ForEach(uploading) { item in
                                        NoticeRunningRow(symbol: "waveform", title: item.runningTitle, percent: item.percent, meta: item.runningMeta(now: context.date),
                                                         label: "\(item.fileName) 上传进度", cancel: { uploads.dismiss(item.id) })
                                    }
                                }
                            }
                        }
                        if !today.isEmpty || !importFailed.isEmpty || !uploaded.isEmpty {
                            group("今天")
                            ForEach(importFailed) { item in
                                NoticeCenterRow(kind: .warn, category: "需要处理", fresh: true, title: item.failedTitle, time: RecordImport.ago(item.since, now: Date()),
                                                summary: item.error ?? "", action: item.retryable ? "重试" : nil,
                                                open: { if item.retryable { imports.retry(item.id) } }, remove: { imports.dismiss(item.id) })
                            }
                            ForEach(uploaded) { item in uploadRow(item) }
                            ForEach(today) { entry in row(entry) }
                        }
                        if !earlier.isEmpty {
                            group("更早")
                            ForEach(earlier) { entry in row(entry) }
                        }
                    }
                }
                .frame(maxHeight: max(80, maxHeight - Self.headHeight - Self.top - Self.bottom)).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.horizontal, 9).padding(.top, Self.top).padding(.bottom, Self.bottom).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var empty: some View {
        switch center.status {
        case .ready, .error:
            VStack(spacing: 8) {
                Text(center.status == .error ? "通知暂时无法读取" : "暂时没有通知").font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt)
                Text(center.status == .error ? "稍后再打开试试" : "模拟面试出报告、面试前的提醒和产品更新，都会出现在这里。")
                    .font(V3.sans(13)).foregroundStyle(V3.fnt).lineSpacing(4).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 30)
        default:
            // 15 页 03「加载中 · 公告列表」：三条占位，左边类型块、右边标题与摘要
            VStack(alignment: .leading, spacing: 24) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(alignment: .top, spacing: 12) {
                        V3Skeleton(width: 30, height: 30, radius: 9)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack { V3Skeleton(width: 170, height: 10); Spacer(); V3Skeleton(width: 40, height: 9) }
                            V3Skeleton(height: 9)
                        }.padding(.top, 5)
                    }
                }
            }.padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 18)
                .accessibilityElement().accessibilityLabel("正在读取通知…")
        }
    }

    private func group(_ title: String) -> some View {
        Text(title).font(V3.sans(12)).foregroundStyle(V3.fnt).padding(.leading, 10).padding(.top, 8).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func row(_ entry: NoticeEntry) -> some View {
        let fresh = center.freshIDs.contains(entry.id)
        switch entry {
        case .announcement(let item):
            NoticeCenterRow(kind: .news, category: item.categoryLabel, fresh: fresh, important: item.important, title: item.title, time: NoticeTime.text(item.publishedAt),
                            summary: item.summary, action: "查看全文",
                            open: { let ids = center.items.map(\.id); pick(ids, ids.firstIndex(of: item.id) ?? 0) },
                            remove: { center.removeAnnouncement(item.id, api: session.api) })
        case .message(let item):
            NoticeCenterRow(kind: ["interview", "idle"].contains(item.category) ? .reminder : .report, category: item.categoryLabel, fresh: fresh,
                            title: item.title, time: NoticeTime.text(item.createdAt), summary: item.body, action: item.action,
                            open: { pickMessage(item) },
                            remove: { center.removeMessage(item.id, api: session.api) })
        }
    }

    /// 05.3 / 05.4：传完（查看）、没传完（重试）、中断（选择文件）。
    private func uploadRow(_ item: BackgroundUpload) -> some View {
        NoticeCenterRow(kind: item.status == .done ? .recording : .warn, category: item.resultCategory, fresh: !item.seen, title: item.resultTitle, time: "刚刚",
                        summary: item.resultBody(mismatch: mismatch.contains(item.id)), action: item.resultAction,
                        open: { open(item) }, remove: { uploads.dismiss(item.id) })
    }

    private func open(_ item: BackgroundUpload) {
        switch item.status {
        case .done:
            // Web `navigateTo(careerMaterialsPath(applicationId, sessionId))`：去这场面试的资料页
            uploads.dismiss(item.id); leave()
            if !item.applicationID.isEmpty { router?.jump(.materials(application: item.applicationID, session: item.sessionID)) }
        case .interrupted:
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
            panel.message = "选回 \(item.fileName)，从断点接着传"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            Task {
                let same = await uploads.resume(item.id, file: url)
                if same { mismatch.remove(item.id) } else { mismatch.insert(item.id) }
            }
        default:
            if item.retryable { uploads.retry(item.id) }
        }
    }
}

/// 一条通知左边的类型块：30 方块、圆角 9，颜色按类型分。
private struct NoticeKindTile: View {
    enum Kind { case report, reminder, news, recording, warn }
    let symbol: String
    let tint: Color
    let fill: Color

    init(symbol: String, tint: Color = V3.blue, fill: Color = V3.blueSoft) { self.symbol = symbol; self.tint = tint; self.fill = fill }
    init(_ kind: Kind) {
        switch kind {
        case .report: self.init(symbol: "doc.text")
        case .recording: self.init(symbol: "waveform")
        case .reminder: self.init(symbol: "bell", tint: Color(hex: 0xB86014), fill: V3.orangeSoft)
        case .warn: self.init(symbol: "exclamationmark.triangle", tint: Color(hex: 0xB86014), fill: V3.orangeSoft)
        case .news: self.init(symbol: "megaphone", tint: V3.fnt, fill: Color(hex: 0xF1F1EE))
        }
    }

    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(tint)
            .frame(width: 30, height: 30).background(fill, in: RoundedRectangle(cornerRadius: 9))
    }
}

/// 通知条目：左边类型块；右边未读蓝点 + 标题、时间，两行以内的正文，蓝色动作文字。整条可点，悬停 4% 黑底，时间换成 × 删除这一条。
private struct NoticeCenterRow: View {
    let kind: NoticeKindTile.Kind
    let category: String
    let fresh: Bool
    var important = false
    let title: String
    let time: String
    let summary: String
    let action: String?
    let open: () -> Void
    let remove: () -> Void

    var body: some View {
        HoverRegion { hover in
            Button(action: open) {
                HStack(alignment: .top, spacing: 12) {
                    NoticeKindTile(kind).accessibilityLabel(category)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            // 需要处理的是橙点，其余蓝点（Web `.ann-item-dot.is-warn`）
                            if fresh { Circle().fill(kind == .warn ? NoticeUploadPalette.warn : V3.blue).frame(width: 6, height: 6).accessibilityLabel("新") }
                            if important { NoticeImportantChip() }
                            Text(title).font(V3.sans(13.5, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).help(title)
                            Spacer(minLength: 6)
                            Text(time).font(V3.sans(12)).foregroundStyle(V3.fnt).fixedSize().opacity(hover ? 0 : 1)
                        }.frame(height: 20)
                        if !summary.isEmpty {
                            Text(summary).font(V3.sans(13)).foregroundStyle(V3.sub).lineLimit(2).lineHeight(13, 19)
                                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let action { Text(action).font(V3.sans(13, weight: .medium)).foregroundStyle(V3.link).frame(height: 20) }
                    }
                }
                .padding(10)
                .background(hover ? .black.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .overlay(alignment: .topTrailing) {
                    if hover {
                        Button(action: remove) {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle())
                        }.buttonStyle(NoticeRemoveStyle()).help("删除这条通知").accessibilityLabel("删除这条通知").padding(.top, 8).padding(.trailing, 4)
                    }
                }
        }
        .accessibilityAction(named: "删除这条通知", remove)
    }
}

private struct NoticeRemoveStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverRegion { hover in configuration.label.foregroundStyle(hover || configuration.isPressed ? V3.txt : V3.fnt) }
    }
}

/// 正在上传或导入的一行（05.2）：标题、3pt 进度条、灰字说明；上传的能取消。
private struct NoticeRunningRow: View {
    let symbol: String
    let title: String
    let percent: Int
    let meta: String
    let label: String
    var cancel: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NoticeKindTile(symbol: symbol).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(title).font(V3.sans(13.5, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let cancel { Button("取消", action: cancel).buttonStyle(.plain).font(V3.sans(12)).foregroundStyle(V3.sub).accessibilityLabel("取消：\(title)") }
                }.frame(height: 20)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(NoticeUploadPalette.line)
                        Capsule().fill(V3.blue).frame(width: proxy.size.width * CGFloat(percent) / 100).animation(.easeOut(duration: 0.3), value: percent)
                    }
                }.frame(height: 3).accessibilityElement().accessibilityLabel(label).accessibilityValue("\(percent)%")
                Text(meta).font(V3.sans(12)).foregroundStyle(V3.fnt).lineLimit(1)
            }
        }.padding(10)
    }
}
