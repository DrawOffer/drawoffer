import DrawOfferCore
import SwiftUI

/// 我的收藏（稿 01.13、01.14）。
struct NoteFavoritesPage: View {
    @Environment(SessionStore.self) private var session
    let back: () -> Void
    let open: (String) -> Void
    @State private var page: NotePage?
    @State private var failed = false
    @State private var tick = 0
    @State private var loadingMore = false

    var body: some View {
        PoolPage {
            VStack(alignment: .leading, spacing: 0) {
                NoteShelfHead(title: "我的收藏", back: back)
                if failed { V3LoadFailed { tick += 1 }.padding(.top, 28) }
                else if let page {
                    if page.items.isEmpty {
                        NoteEmpty(title: "还没有收藏面经", message: "在面经详情页点击「收藏」，之后可以在这里查看。") { Button("浏览面经", action: back).buttonStyle(CareerPillStyle(kind: .dark)) }
                    } else {
                        NoteCards(items: page.items, open: open).padding(.top, 28)
                        NoteMore(cursor: page.nextCursor, loading: loadingMore, more: more)
                    }
                } else { V3Loading("正在加载我的收藏…").frame(maxWidth: .infinity).padding(.top, 180) }
            }
        }
        .task(id: tick) {
            failed = false
            do { page = try await session.api.send(InterviewNotesAPI.favorites()) } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private func more() async {
        guard let cursor = page?.nextCursor, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        guard let next = try? await session.api.send(InterviewNotesAPI.favorites(cursor: cursor)), page?.nextCursor == cursor else { return }
        page?.items += next.items; page?.nextCursor = next.nextCursor
    }
}

private struct NoteShelfHead: View {
    let title: String
    let back: () -> Void
    var body: some View {
        PoolCrumbs(label: "面经题库", back: back, current: title)
        Text(title).font(V3.serif(28)).foregroundStyle(V3.txt).frame(height: V3PageMetrics.head).padding(.top, 20).accessibilityAddTraits(.isHeader)
    }
}

/// 我的投稿（稿 01.10、01.11）：按状态看，已发布的可以下架、待审核的可以撤回。
struct NoteMinePage: View {
    typealias Tab = InterviewNotesAPI.MineTab
    @Environment(SessionStore.self) private var session
    @Environment(WorkspaceRouter.self) private var router: WorkspaceRouter?
    let back: () -> Void
    let open: (String) -> Void
    /// 下架或撤回后，题库要重新读
    let changed: () -> Void
    @State private var tab = Tab.all
    @State private var page: MyNotePage?
    @State private var failed = false
    @State private var tick = 0
    @State private var loadingMore = false
    @State private var confirming: MyNote?
    @State private var working = false
    @State private var notice: MockNotice?

    var body: some View {
        PoolPage {
            VStack(alignment: .leading, spacing: 0) {
                NoteShelfHead(title: "我的投稿", back: back)
                tabs.padding(.top, 22)
                if failed { V3LoadFailed { tick += 1 }.padding(.top, 28) }
                else if let page {
                    if !page.items.isEmpty {
                        VStack(spacing: 0) { ForEach(page.items) { row($0) } }.padding(.top, 12)
                        NoteMore(cursor: page.nextCursor, loading: loadingMore, more: more)
                    } else if tab == .all {
                        NoteEmpty(title: "还没有投稿", message: "完成的模拟面试可以整理成面经投稿。") { Button("查看面试记录") { router?.jump(.mockRecords) }.buttonStyle(CareerPillStyle(kind: .dark)) }
                    } else {
                        NoteEmpty(title: "这里还没有投稿", message: "更换上方的状态后再试。") { EmptyView() }
                    }
                } else { V3Loading("正在加载我的投稿…").frame(maxWidth: .infinity).padding(.top, 180) }
            }
        }
        .overlay { MockNoticeToast(notice: $notice) }
        .centeredSheet(item: $confirming) { note in
            let live = note.status == .published
            MockConfirmCard(title: live ? "下架这份面经？" : "撤回这份投稿？",
                            desc: live ? "下架后其他人不会再看到它，已收藏的人也打不开了。" : "撤回后投稿会删除，之后还可以重新投稿这场面试。",
                            confirm: live ? "下架" : "撤回", busy: working, onConfirm: { Task { await withdraw(note) } }, onCancel: { confirming = nil })
        }
        .task(id: "\(tab.rawValue):\(tick)") { await load() }
    }

    private var tabs: some View {
        HStack(spacing: 26) {
            ForEach(Tab.allCases, id: \.self) { item in
                let active = item == tab
                Button { if tab != item { page = nil; tab = item } } label: {
                    HStack(alignment: .top, spacing: 4) {
                        Text(Self.label(item)).font(V3.sans(14, weight: active ? .medium : .regular)).foregroundStyle(active ? V3.txt : V3.sub)
                        if let page, page.count(.all) > 0 { Text("\(page.count(item))").font(V3.number(11, weight: .regular)).foregroundStyle(V3.fnt) }
                    }
                    .fixedSize().padding(.bottom, 12).overlay(alignment: .bottom) { if active { Rectangle().fill(V3.txt).frame(height: 2) } }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }.background(alignment: .bottom) { Rectangle().fill(V3.line).frame(height: 1) }
    }

    private static func label(_ tab: Tab) -> String { switch tab { case .all: "全部"; case .published: "已发布"; case .pending: "待审核"; case .rejected: "未通过" } }

    private static func status(_ status: NoteStatus) -> (String, Color) {
        switch status {
        case .published: ("已发布", V3.sub)
        case .pending: ("待审核", V3.blue)
        case .rejected: ("未通过", V3.warnText)
        case .takenDown: ("已下架", V3.warnText)
        case .withdrawn, .unknown: ("已撤下", V3.sub)
        }
    }

    private func row(_ note: MyNote) -> some View {
        let status = Self.status(note.status)
        let day = CareerApplication.date(note.submittedAt).map { Beijing.text($0, "yyyy-MM-dd", locale: Beijing.posix) } ?? String(note.submittedAt.prefix(10))
        var meta = [note.card.sourceType.label, "\(note.card.questionCount) 题", "\(day) 提交"].map { AnyView(Text($0)) }
        if note.status == .published { meta.append(AnyView(HStack(spacing: 4) { Image(systemName: "heart").font(.system(size: 11)); Text("\(note.card.likeCount) 人点赞") })) }
        return HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button { open(note.id) } label: {
                        Text([note.card.companyName ?? "", note.card.heading].filter { !$0.isEmpty }.joined(separator: " · ")).font(V3.sans(15, weight: .medium)).foregroundStyle(V3.txt).lineLimit(1).contentShape(Rectangle())
                    }.buttonStyle(.plain).pointingHandCursor()
                    Text(status.0).font(V3.sans(12)).foregroundStyle(status.1).fixedSize()
                }
                PoolMetaLine(parts: meta).font(V3.sans(13)).foregroundStyle(V3.sub)
                if note.status == .pending { Text("审核通常 1 个工作日内完成，通过前只有你能看到。").font(V3.sans(13)).foregroundStyle(V3.fnt) }
                if let result = note.resultText?.nonEmptyValue { Text(result).font(V3.sans(13)).foregroundStyle(V3.warnText).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if note.status == .published || note.status == .pending {
                Button(note.status == .published ? "下架" : "撤回") { confirming = note }.buttonStyle(MockLinkStyle(color: V3.txt))
            }
        }.padding(.horizontal, 16).padding(.vertical, 20)
    }

    private func load() async {
        failed = false; page = nil
        do {
            let next = try await session.api.send(InterviewNotesAPI.mine(tab))
            if !Task.isCancelled { page = next }
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func more() async {
        guard let cursor = page?.nextCursor, !loadingMore else { return }
        let asked = tab
        loadingMore = true
        defer { loadingMore = false }
        guard let next = try? await session.api.send(InterviewNotesAPI.mine(asked, cursor: cursor)), asked == tab, page?.nextCursor == cursor else { return }
        page?.items += next.items; page?.nextCursor = next.nextCursor
    }

    private func withdraw(_ note: MyNote) async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            let result = try await session.api.send(InterviewNotesAPI.withdraw(note.id))
            notice = MockNotice(kind: .success, title: result.result == .deleted ? "已撤回投稿" : "已下架，其他人不会再看到这份面经")
            tick += 1; changed()
        } catch { notice = MockNotice(title: InterviewNotesAPI.errorMessage(error, fallback: "操作没有完成，请稍后再试。")) }
        confirming = nil
    }
}
