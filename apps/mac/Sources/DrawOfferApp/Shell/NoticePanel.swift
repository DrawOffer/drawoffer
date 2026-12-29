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

/// 通知面板（Figma「12 · 用户通知」01）：360 宽，头部「通知」+ 右侧「N 条未读」；一张平铺列表，不分组、不带类型图标。
/// 正在导入和上传的在最上面，接着是需要处理和传完的录音，公告与站内消息从新到旧。高度不超过窗口，超出的在面板里滚。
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

    /// 头部占高（上 16 + 标题 24 + 下 8）与列表底部留白
    private static let headHeight: CGFloat = 48, bottom: CGFloat = 12

    var body: some View {
        let list = (center.items.map(NoticeEntry.announcement) + center.messages.map(NoticeEntry.message))
            .sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
        let importing = imports.items.filter(\.working), importFailed = imports.items.filter { !$0.working }
        let uploading = uploads.items.filter(\.running), uploaded = uploads.items.filter { !$0.running }
        let background = !uploads.items.isEmpty || !imports.items.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("通知").font(V3.sans(16, weight: .medium)).foregroundStyle(V3.txt).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                // 传完还没看过的录音也算一条未读
                let fresh = list.filter { center.freshIDs.contains($0.id) }.count + uploaded.filter { $0.status == .done && !$0.seen }.count
                if let summary = uploads.bell.summary ?? (importing.isEmpty ? nil : "\(importing.count) 场正在处理") ?? (fresh > 0 ? "\(fresh) 条未读" : nil) {
                    Text(summary).font(V3.sans(13)).foregroundStyle(V3.quiet)
                }
            }.frame(height: 24).padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 8)
            if list.isEmpty && !background {
                empty
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // Web 顺序：导入面试记录在最上面，再是上传
                        if !importing.isEmpty || !uploading.isEmpty {
                            TimelineView(.periodic(from: .now, by: 2)) { context in
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(importing) { item in
                                        let percent = Int(item.progress(now: context.date) * 100)
                                        NoticeRunningRow(title: item.runningTitle, percent: percent, meta: item.stepText,
                                                         label: "\(item.company)面试记录导入进度（估算）")
                                    }
                                    ForEach(uploading) { item in
                                        NoticeRunningRow(title: item.runningTitle, percent: item.percent, meta: item.runningMeta(now: context.date),
                                                         label: "\(item.fileName) 上传进度", cancel: { uploads.dismiss(item.id) })
                                    }
                                }
                            }
                        }
                        ForEach(importFailed) { item in
                            NoticeCenterRow(category: "需要处理", fresh: true, title: item.failedTitle, time: RecordImport.ago(item.since, now: Date()),
                                            summary: item.error ?? "", action: item.retryable ? "重试" : nil,
                                            open: { if item.retryable { imports.retry(item.id) } }, remove: { imports.dismiss(item.id) })
                        }
                        ForEach(uploaded) { item in uploadRow(item) }
                        ForEach(list) { entry in row(entry) }
                    }.padding(.horizontal, 8).padding(.bottom, Self.bottom)
                }
                .frame(maxHeight: max(80, maxHeight - Self.headHeight)).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var empty: some View {
        switch center.status {
        case .ready:
            Text("暂无通知").font(V3.sans(14)).foregroundStyle(V3.sub)
                .frame(maxWidth: .infinity).padding(.top, 28).padding(.bottom, 36)
        case .error:
            VStack(spacing: 6) {
                Text("通知暂时无法读取").font(V3.sans(14)).foregroundStyle(V3.sub)
                Text("稍后再打开试试").font(V3.sans(13)).foregroundStyle(V3.quiet)
            }.frame(maxWidth: .infinity).padding(.top, 28).padding(.bottom, 36)
        default:
            // 三条占位：标题、时间、一行摘要
            VStack(alignment: .leading, spacing: 24) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { V3Skeleton(width: 170, height: 10); Spacer(); V3Skeleton(width: 60, height: 9) }
                        V3Skeleton(height: 9)
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
                .accessibilityElement().accessibilityLabel("正在读取通知…")
        }
    }

    @ViewBuilder private func row(_ entry: NoticeEntry) -> some View {
        let fresh = center.freshIDs.contains(entry.id)
        switch entry {
        case .announcement(let item):
            NoticeCenterRow(category: item.categoryLabel, fresh: fresh, important: item.important, title: item.title, time: Self.time(item.publishedAt),
                            summary: item.summary, action: "查看全文",
                            open: { let ids = center.items.map(\.id); pick(ids, ids.firstIndex(of: item.id) ?? 0) },
                            remove: { center.removeAnnouncement(item.id, api: session.api) })
        case .message(let item):
            NoticeCenterRow(category: item.categoryLabel, fresh: fresh, title: item.title, time: Self.time(item.createdAt), summary: item.body, action: item.action,
                            open: { pickMessage(item) },
                            remove: { center.removeMessage(item.id, api: session.api) })
        }
    }

    /// 稿里的时间写法「12月24日 16:20」，跨年再带上年份；按北京时间。
    private static func time(_ date: Date?) -> String {
        guard let date else { return "" }
        let calendar = Beijing.calendar
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let text = "\(parts.month ?? 0)月\(parts.day ?? 0)日 " + String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        return parts.year == calendar.component(.year, from: Date()) ? text : "\(parts.year ?? 0)年" + text
    }

    /// 05.3 / 05.4：传完（查看）、没传完（重试）、中断（选择文件）。
    private func uploadRow(_ item: BackgroundUpload) -> some View {
        NoticeCenterRow(category: item.resultCategory, fresh: !item.seen, title: item.resultTitle, time: "刚刚",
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

/// 通知条目：标题与时间一行，下面两行以内的正文和蓝色动作文字；未读在标题左侧点一个蓝点。
/// 整条可点，悬停 4% 黑底，时间换成 × 删除这一条。
private struct NoticeCenterRow: View {
    /// 类型不画出来，只念给读屏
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
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        if important { NoticeImportantChip() }
                        Text(title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).help(title)
                        Spacer(minLength: 0)
                        Text(time).font(V3.sans(12)).foregroundStyle(V3.quiet).fixedSize().opacity(hover ? 0 : 1)
                    }.frame(height: 22)
                    if !summary.isEmpty {
                        Text(summary).font(V3.sans(13)).foregroundStyle(V3.sub).lineLimit(2).lineHeight(13, 20)
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let action { Text(action).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.link).frame(height: 22).padding(.top, 2) }
                }
                .padding(8)
                .background(hover ? .black.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint(category)
                // 点画在文字左边的留白里：距面板边 3，和标题第一行居中
                .overlay(alignment: .topLeading) {
                    if fresh { Circle().fill(V3.blue).frame(width: 6, height: 6).offset(x: -5, y: 16).accessibilityLabel("新") }
                }
                .overlay(alignment: .topTrailing) {
                    if hover {
                        Button(action: remove) {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle())
                        }.buttonStyle(NoticeRemoveStyle()).help("删除这条通知").accessibilityLabel("删除这条通知").padding(.top, 7).padding(.trailing, 4)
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

/// 正在上传或导入的一行（01.06）：标题、4pt 进度条、灰字说明；上传的能取消。
private struct NoticeRunningRow: View {
    let title: String
    let percent: Int
    let meta: String
    let label: String
    var cancel: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title).font(V3.sans(14, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).truncationMode(.middle).help(title)
                Spacer(minLength: 0)
                if let cancel { Button("取消", action: cancel).buttonStyle(.plain).font(V3.sans(14)).foregroundStyle(V3.sub).accessibilityLabel("取消：\(title)") }
            }.frame(height: 22)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(NoticeUploadPalette.line)
                    Capsule().fill(V3.blue).frame(width: proxy.size.width * CGFloat(percent) / 100).animation(.easeOut(duration: 0.3), value: percent)
                }
            }.frame(height: 4).accessibilityElement().accessibilityLabel(label).accessibilityValue("\(percent)%")
            Text(meta).font(V3.sans(12)).foregroundStyle(V3.quiet).lineLimit(1).help(meta)
        }.padding(8)
    }
}
